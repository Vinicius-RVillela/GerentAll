using GerentAll.Application.Auditoria;
using GerentAll.Application.Comum;
using GerentAll.Application.Vendas;
using GerentAll.Domain.Auditoria;
using GerentAll.Domain.Vendas;

namespace GerentAll.Application.Terminais;

/// <summary>CaixaId vazio: o primeiro caixa ativo (o da loja com um caixa só).</summary>
public record GerarCodigoRequest(string? Nome, byte? CaixaId = null);

/// <summary>O código aparece só aqui, uma vez: o banco guarda só o hash dele.</summary>
public record CodigoDePareamentoDto(Guid TerminalId, string Nome, string Codigo, DateTime ExpiraEm, byte CaixaId = 0,
    string? Caixa = null);

public record ParearRequest(string? Codigo);

/// <summary>O token aparece só aqui, uma vez: o PDV guarda no armazenamento seguro do sistema.</summary>
public record TerminalPareadoDto(Guid Id, string Nome, string Token, byte CaixaId);

public record TerminalDto(
    Guid Id, string Nome, byte CaixaId, string Situacao, DateTime CriadoEm, DateTime? CodigoExpiraEm,
    DateTime? PareadoEm, DateTime? RevogadoEm, string? Caixa = null);

/// <summary>O PDV avisa que trocou de API (RN-6.9). De e Para: "principal" ou "reserva".</summary>
public record TrocaDeApiRequest(string? De, string? Para, string? Motivo);

public interface ITerminalRepositorio
{
    Task AdicionarAsync(TerminalDoPdv terminal, CancellationToken ct);
    Task<bool> CodigoEmUsoAsync(string codigoHash, CancellationToken ct);

    /// <summary>
    /// Troca o código pelo token numa instrução só: o código vale uma vez, e
    /// duas tentativas ao mesmo tempo (ou em duas APIs) não passam as duas.
    /// null se o código não existe, venceu, já foi usado ou o terminal foi revogado.
    /// </summary>
    Task<TerminalDoPdv?> ParearAsync(string codigoHash, string tokenHash, DateTime agoraUtc, CancellationToken ct);

    /// <summary>O terminal pareado e não revogado deste token.</summary>
    Task<TerminalDoPdv?> PorTokenAsync(string tokenHash, CancellationToken ct);

    Task<List<TerminalDoPdv>> ListarAsync(CancellationToken ct);
    Task<TerminalDoPdv?> BuscarAsync(Guid id, CancellationToken ct);

    /// <summary>Revoga se ainda não estava revogado. false se não havia o que revogar.</summary>
    Task<bool> RevogarAsync(Guid id, Guid por, DateTime agoraUtc, CancellationToken ct);
}

/// <summary>O terminal da requisição atual (null se ela não trouxe um token válido).</summary>
public interface ITerminalAtual
{
    Guid? Id { get; }
    byte? CaixaId { get; }
}

/// <summary>Registro dos computadores que podem abrir caixa (RN-6.1 e RN-6.2).</summary>
public class TerminaisService(ITerminalRepositorio repositorio, IPdvRepositorio pdv, ICaixaRepositorio caixas,
    AuditoriaService auditoria, TimeProvider relogio)
{
    private DateTime Agora => relogio.GetUtcNow().UtcDateTime;

    /// <summary>O Admin gera o código; o terminal só existe de verdade depois que o PDV o usar.</summary>
    public async Task<CodigoDePareamentoDto> GerarCodigoAsync(GerarCodigoRequest dados, Guid adminId, CancellationToken ct)
    {
        byte caixaId;
        string caixaNome;
        if (dados.CaixaId is { } pedido)
        {
            var escolhido = await caixas.BuscarAsync(pedido, ct)
                ?? throw new ArgumentException("Caixa não encontrado.", "caixaId");
            if (!escolhido.Ativo)
                throw new ArgumentException($"{escolhido.Nome} está desativado: ative o caixa antes.", "caixaId");
            (caixaId, caixaNome) = (escolhido.Id, escolhido.Nome);
        }
        else
        {
            (caixaId, caixaNome) = await pdv.CaixaAsync(ct);
        }
        string codigo;
        string hash;
        do
        {
            codigo = TerminalDoPdv.NovoCodigo();
            hash = TerminalDoPdv.Hash(codigo);
        } while (await repositorio.CodigoEmUsoAsync(hash, ct));

        var terminal = new TerminalDoPdv(dados.Nome ?? "", caixaId, hash, adminId, Agora);
        await repositorio.AdicionarAsync(terminal, ct);
        return new CodigoDePareamentoDto(terminal.Id, terminal.Nome, codigo, terminal.CodigoExpiraEm!.Value, caixaId, caixaNome);
    }

    /// <summary>O PDV troca o código de 6 dígitos pelo token do terminal.</summary>
    public async Task<TerminalPareadoDto> ParearAsync(ParearRequest dados, CancellationToken ct)
    {
        const string Invalido = "Código inválido ou vencido. Peça um novo ao Admin.";
        var codigo = (dados.Codigo ?? "").Trim();
        if (!TerminalDoPdv.CodigoValido(codigo))
            throw new ArgumentException(Invalido, "codigo");
        var token = TerminalDoPdv.NovoToken();
        var terminal = await repositorio.ParearAsync(TerminalDoPdv.Hash(codigo), TerminalDoPdv.Hash(token), Agora, ct)
            ?? throw new ArgumentException(Invalido, "codigo");
        return new TerminalPareadoDto(terminal.Id, terminal.Nome, token, terminal.CaixaId);
    }

    /// <summary>O terminal do token do cabeçalho, ou null se não existe ou foi revogado.</summary>
    public Task<TerminalDoPdv?> ConferirTokenAsync(string? token, CancellationToken ct) =>
        string.IsNullOrWhiteSpace(token) || token.Length > 100
            ? Task.FromResult<TerminalDoPdv?>(null)
            : repositorio.PorTokenAsync(TerminalDoPdv.Hash(token.Trim()), ct);

    public async Task<List<TerminalDto>> ListarAsync(CancellationToken ct)
    {
        var agora = Agora;
        var nomes = (await caixas.ListarAsync(ct)).ToDictionary(c => c.Id, c => c.Nome);
        return (await repositorio.ListarAsync(ct)).Select(t => new TerminalDto(
            t.Id, t.Nome, t.CaixaId,
            t.Revogado ? "Revogado" : t.Pareado ? "Ativo" : t.CodigoExpiraEm > agora ? "Aguardando pareamento" : "Código vencido",
            t.CriadoEm, t.PareadoEm is null && !t.Revogado ? t.CodigoExpiraEm : null, t.PareadoEm, t.RevogadoEm,
            nomes.GetValueOrDefault(t.CaixaId, $"Caixa {t.CaixaId}"))).ToList();
    }

    public async Task RevogarAsync(Guid id, Guid adminId, CancellationToken ct)
    {
        _ = await repositorio.BuscarAsync(id, ct) ?? throw new RecursoNaoEncontradoException("Terminal não encontrado.");
        if (!await repositorio.RevogarAsync(id, adminId, Agora, ct))
            throw new ConflitoException("Este terminal já foi revogado.");
    }

    /// <summary>RN-6.9: toda troca de API fica na auditoria, com o motivo.</summary>
    public Task RegistrarTrocaDeApiAsync(TrocaDeApiRequest dados, Guid? terminalId, CancellationToken ct)
    {
        string[] lados = ["principal", "reserva"];
        var de = (dados.De ?? "").Trim().ToLowerInvariant();
        var para = (dados.Para ?? "").Trim().ToLowerInvariant();
        if (!lados.Contains(de) || !lados.Contains(para) || de == para)
            throw new ArgumentException("Diga de qual API para qual (principal ou reserva).", "para");
        var motivo = (dados.Motivo ?? "").Trim();
        if (motivo.Length == 0)
            throw new ArgumentException("Informe o motivo da troca.", "motivo");
        if (motivo.Length > 200)
            throw new ArgumentException("O motivo pode ter até 200 letras.", "motivo");
        return auditoria.RegistrarAsync(AcaoDaAuditoria.ApiTrocada, "terminal_pdv", terminalId?.ToString(),
            new { api = de }, new { api = para, motivo }, ct);
    }
}
