using GerentAll.Application.Lojas;
using GerentAll.Domain.Empresa;

namespace GerentAll.Application.Empresa;

public record ModuloDto(Modulo Codigo, string Nome, string Descricao, bool Ativo, bool LigadoNoRamo,
    string? Impedimento);

public record ModulosDto(RamoDoNegocio Ramo, string NomeDoRamo, List<ModuloDto> Modulos);

public record ModuloAlterado(Modulo Codigo, bool Ativo);

public record AlterarModulosRequest(List<ModuloAlterado> Modulos);

/// <summary>O que trocar de ramo mudaria nos módulos, se os padrões forem aplicados.</summary>
public record PreviaDoRamoDto(RamoDoNegocio Ramo, string NomeDoRamo, List<ModuloDto> Ligar, List<ModuloDto> Desligar);

public record AlterarRamoRequest(RamoDoNegocio Ramo, bool AplicarPadroes);

public interface IModuloRepositorio
{
    Task<List<ModuloDaEmpresa>> ListarAsync(CancellationToken ct);
    void Adicionar(ModuloDaEmpresa modulo);
    Task SalvarAsync(CancellationToken ct);
}

/// <summary>
/// Diz por que um módulo não pode ser desligado agora (ex.: fiado com conta em
/// aberto). Cada módulo que tem esse tipo de regra registra a sua.
/// </summary>
public interface IImpedimentoDeDesligar
{
    Modulo Modulo { get; }
    Task<string?> MotivoAsync(CancellationToken ct);
}

/// <summary>
/// Guarda por pouco tempo quais módulos estão ligados: toda requisição a uma rota
/// de módulo consulta isto. Esquecido na hora quando um módulo muda nesta API; uma
/// outra API (a reserva) vê a mudança em até <see cref="Validade"/>.
/// </summary>
public class CacheDeModulos(TimeProvider relogio)
{
    public static readonly TimeSpan Validade = TimeSpan.FromSeconds(30);

    private readonly Lock _trava = new();
    private Dictionary<Modulo, bool>? _estados;
    private DateTimeOffset _ate;

    public Dictionary<Modulo, bool>? Ler()
    {
        lock (_trava)
            return _estados is not null && relogio.GetUtcNow() < _ate ? _estados : null;
    }

    public void Guardar(Dictionary<Modulo, bool> estados)
    {
        lock (_trava)
        {
            _estados = estados;
            _ate = relogio.GetUtcNow() + Validade;
        }
    }

    public void Esquecer()
    {
        lock (_trava)
            _estados = null;
    }
}

/// <summary>Consulta rápida: o módulo está ligado?</summary>
public class ModulosAtivos(IModuloRepositorio repositorio, CacheDeModulos cache)
{
    public async Task<bool> EstaAtivoAsync(Modulo modulo, CancellationToken ct) =>
        (await EstadosAsync(ct))[modulo];

    public async Task<Dictionary<Modulo, bool>> EstadosAsync(CancellationToken ct)
    {
        if (cache.Ler() is { } guardados)
            return guardados;
        var linhas = await repositorio.ListarAsync(ct);
        var estados = Enum.GetValues<Modulo>().ToDictionary(
            m => m, m => PadroesDoRamo.Disponivel(m) && (linhas.FirstOrDefault(l => l.Codigo == m)?.Ativo ?? LigadoSemLinha(m)));
        cache.Guardar(estados);
        return estados;
    }

    /// <summary>
    /// Sem linha no banco, o módulo fica como era na 1.0: tudo ligado, menos
    /// Serviços e NFC-e, que não existiam. Quem atualiza vê o sistema igual a antes.
    /// </summary>
    public static bool LigadoSemLinha(Modulo modulo) =>
        modulo is not (Modulo.Servicos or Modulo.Nfce) && PadroesDoRamo.Disponivel(modulo);
}

/// <summary>Ramo do negócio e módulos ligados (tela Configurações › Empresa e módulos).</summary>
public class ModulosService(
    IModuloRepositorio repositorio,
    ILojaRepositorio lojas,
    IEnumerable<IImpedimentoDeDesligar> impedimentos,
    CacheDeModulos cache,
    TimeProvider relogio)
{
    public async Task<ModulosDto> ListarAsync(CancellationToken ct)
    {
        var ramo = (await lojas.BuscarAsync(ct))?.Ramo ?? RamoDoNegocio.Mercado;
        var estados = await Estados(ct);
        var lista = new List<ModuloDto>();
        foreach (var m in PadroesDoRamo.DestaVersao)
            lista.Add(Dto(m, estados[m], ramo, estados[m] ? await Impedimento(m, ct) : null));
        return new ModulosDto(ramo, PadroesDoRamo.Nome(ramo), lista);
    }

    /// <summary>Liga e desliga módulos. Tudo ou nada: se um não puder, nenhum muda.</summary>
    public async Task<ModulosDto> AlterarAsync(AlterarModulosRequest dados, Guid usuarioId, CancellationToken ct)
    {
        if (dados.Modulos is not { Count: > 0 })
            throw new ArgumentException("Diga quais módulos mudam.", "modulos");
        foreach (var m in dados.Modulos)
            if (!Enum.IsDefined(m.Codigo))
                throw new ArgumentException("Módulo inválido.", "modulos");
        foreach (var m in dados.Modulos)
            if (PadroesDoRamo.VersaoEmQueChega(m.Codigo) is { } versao)
                throw new ArgumentException($"{PadroesDoRamo.Nome(m.Codigo)} chega na versão {versao}.", "modulos");
        if (dados.Modulos.DistinctBy(m => m.Codigo).Count() != dados.Modulos.Count)
            throw new ArgumentException("Cada módulo só pode aparecer uma vez.", "modulos");

        await Aplicar(dados.Modulos, usuarioId, ct);
        return await ListarAsync(ct);
    }

    /// <summary>O que mudaria nos módulos com os padrões do ramo. Não muda nada.</summary>
    public async Task<PreviaDoRamoDto> PreviaDoRamoAsync(RamoDoNegocio ramo, CancellationToken ct)
    {
        PadroesDoRamo.Conferir(ramo);
        var estados = await Estados(ct);
        var ligar = new List<ModuloDto>();
        var desligar = new List<ModuloDto>();
        foreach (var m in PadroesDoRamo.DestaVersao)
        {
            var padrao = PadroesDoRamo.Liga(ramo, m);
            if (padrao && !estados[m])
                ligar.Add(Dto(m, false, ramo, null));
            else if (!padrao && estados[m])
                desligar.Add(Dto(m, true, ramo, await Impedimento(m, ct)));
        }
        return new PreviaDoRamoDto(ramo, PadroesDoRamo.Nome(ramo), ligar, desligar);
    }

    /// <summary>
    /// Troca o ramo. Os módulos só mudam com <see cref="AlterarRamoRequest.AplicarPadroes"/>,
    /// depois de o Admin ver a prévia: trocar de ramo sozinho não liga nem desliga nada.
    /// </summary>
    public async Task<ModulosDto> AlterarRamoAsync(AlterarRamoRequest dados, Guid usuarioId, CancellationToken ct)
    {
        var loja = await lojas.BuscarAsync(ct)
            ?? throw new ArgumentException("Cadastre os dados da empresa antes de escolher o ramo.", "ramo");
        loja.AlterarRamo(dados.Ramo);
        if (dados.AplicarPadroes)
        {
            var estados = await Estados(ct);
            var mudancas = PadroesDoRamo.DestaVersao
                .Where(m => PadroesDoRamo.Liga(dados.Ramo, m) != estados[m])
                .Select(m => new ModuloAlterado(m, PadroesDoRamo.Liga(dados.Ramo, m)))
                .ToList();
            await Aplicar(mudancas, usuarioId, ct);
        }
        await lojas.SalvarAsync(ct);
        return await ListarAsync(ct);
    }

    private async Task Aplicar(List<ModuloAlterado> mudancas, Guid usuarioId, CancellationToken ct)
    {
        foreach (var m in mudancas.Where(m => !m.Ativo))
            if (await Impedimento(m.Codigo, ct) is { } motivo)
                throw new ArgumentException($"{PadroesDoRamo.Nome(m.Codigo)} não pode ser desligado: {motivo}", "modulos");

        var linhas = await repositorio.ListarAsync(ct);
        var agora = relogio.GetUtcNow().UtcDateTime;
        foreach (var m in mudancas)
        {
            var linha = linhas.FirstOrDefault(l => l.Codigo == m.Codigo);
            if (linha is null)
            {
                linha = new ModuloDaEmpresa(m.Codigo, true);
                repositorio.Adicionar(linha);
            }
            linha.Alterar(m.Ativo, usuarioId, agora);
        }
        await repositorio.SalvarAsync(ct);
        cache.Esquecer();
    }

    private async Task<Dictionary<Modulo, bool>> Estados(CancellationToken ct)
    {
        cache.Esquecer();   // a tela de configuração sempre vê o banco
        return await new ModulosAtivos(repositorio, cache).EstadosAsync(ct);
    }

    private async Task<string?> Impedimento(Modulo modulo, CancellationToken ct)
    {
        foreach (var i in impedimentos.Where(i => i.Modulo == modulo))
            if (await i.MotivoAsync(ct) is { } motivo)
                return motivo;
        return null;
    }

    private static ModuloDto Dto(Modulo m, bool ativo, RamoDoNegocio ramo, string? impedimento) =>
        new(m, PadroesDoRamo.Nome(m), PadroesDoRamo.Descricao(m), ativo, PadroesDoRamo.Liga(ramo, m), impedimento);
}
