using GerentAll.Application.Auditoria;
using GerentAll.Application.Comum;
using GerentAll.Domain.Auditoria;

namespace GerentAll.Application.Terminais;

/// <summary>Um caixa da loja (Caixa 1, Caixa 2...). <c>Aberto</c>: tem turno aberto agora.</summary>
public record CaixaDto(byte Id, string Nome, bool Ativo, bool Aberto, int Terminais);

public record SalvarCaixaRequest(string? Nome);

public interface ICaixaRepositorio
{
    Task<List<CaixaDto>> ListarAsync(CancellationToken ct);
    Task<CaixaDto?> BuscarAsync(byte id, CancellationToken ct);
    Task<bool> NomeEmUsoAsync(string nome, byte? ignorarId, CancellationToken ct);
    Task<byte> CriarAsync(string nome, CancellationToken ct);
    Task RenomearAsync(byte id, string nome, CancellationToken ct);
    Task DefinirAtivoAsync(byte id, bool ativo, CancellationToken ct);
}

/// <summary>
/// Os caixas da loja: cada computador registrado representa um (RN-6.1) e cada caixa tem o seu turno,
/// a sua gaveta e o seu fechamento. O Admin cria, renomeia e desativa; a gestão só consulta.
/// </summary>
public class CaixasService(ICaixaRepositorio caixas, AuditoriaService auditoria)
{
    public const int Maximo = 20;
    public const int TamanhoMaximoDoNome = 40;

    public Task<List<CaixaDto>> ListarAsync(CancellationToken ct) => caixas.ListarAsync(ct);

    public async Task<CaixaDto> CriarAsync(SalvarCaixaRequest dados, CancellationToken ct)
    {
        var nome = Nome(dados);
        if ((await caixas.ListarAsync(ct)).Count >= Maximo)
            throw new ArgumentException($"A loja pode ter até {Maximo} caixas.", "nome");
        if (await caixas.NomeEmUsoAsync(nome, null, ct))
            throw new ConflitoException("Já existe um caixa com este nome.");
        var id = await caixas.CriarAsync(nome, ct);
        await auditoria.RegistrarAsync(AcaoDaAuditoria.CaixaCriado, "caixa", id.ToString(), null, new { nome }, ct);
        return await Achar(id, ct);
    }

    public async Task<CaixaDto> RenomearAsync(byte id, SalvarCaixaRequest dados, CancellationToken ct)
    {
        var atual = await Achar(id, ct);
        var nome = Nome(dados);
        if (nome == atual.Nome)
            return atual;
        if (await caixas.NomeEmUsoAsync(nome, id, ct))
            throw new ConflitoException("Já existe um caixa com este nome.");
        await caixas.RenomearAsync(id, nome, ct);
        await auditoria.RegistrarAsync(AcaoDaAuditoria.CaixaAlterado, "caixa", id.ToString(),
            new { nome = atual.Nome }, new { nome }, ct);
        return await Achar(id, ct);
    }

    /// <summary>Um caixa desativado não recebe terminais novos. Não dá enquanto tem turno aberto ou terminal ativo.</summary>
    public async Task<CaixaDto> DesativarAsync(byte id, CancellationToken ct)
    {
        var caixa = await Achar(id, ct);
        if (!caixa.Ativo)
            return caixa;
        if (caixa.Aberto)
            throw new ConflitoException($"{caixa.Nome} está aberto: feche o caixa antes de desativar.");
        if (caixa.Terminais > 0)
            throw new ConflitoException($"{caixa.Nome} ainda tem computador registrado: revogue o terminal antes de desativar.");
        if ((await caixas.ListarAsync(ct)).Count(c => c.Ativo) <= 1)
            throw new ConflitoException("A loja precisa de pelo menos um caixa ativo.");
        await caixas.DefinirAtivoAsync(id, false, ct);
        await auditoria.RegistrarAsync(AcaoDaAuditoria.CaixaAlterado, "caixa", id.ToString(),
            new { ativo = true }, new { ativo = false }, ct);
        return await Achar(id, ct);
    }

    public async Task<CaixaDto> AtivarAsync(byte id, CancellationToken ct)
    {
        var caixa = await Achar(id, ct);
        if (caixa.Ativo)
            return caixa;
        await caixas.DefinirAtivoAsync(id, true, ct);
        await auditoria.RegistrarAsync(AcaoDaAuditoria.CaixaAlterado, "caixa", id.ToString(),
            new { ativo = false }, new { ativo = true }, ct);
        return await Achar(id, ct);
    }

    private async Task<CaixaDto> Achar(byte id, CancellationToken ct) =>
        await caixas.BuscarAsync(id, ct) ?? throw new RecursoNaoEncontradoException("Caixa não encontrado.");

    private static string Nome(SalvarCaixaRequest dados)
    {
        var nome = (dados.Nome ?? "").Trim();
        if (nome.Length == 0)
            throw new ArgumentException("Dê um nome ao caixa (Caixa 2, Balcão...).", "nome");
        if (nome.Length > TamanhoMaximoDoNome)
            throw new ArgumentException($"O nome pode ter até {TamanhoMaximoDoNome} letras.", "nome");
        return nome;
    }
}
