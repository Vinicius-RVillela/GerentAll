using GerentAll.Application.Auditoria;
using GerentAll.Domain.Auditoria;

namespace GerentAll.Api.Tests.Auditoria;

/// <summary>
/// A auditoria em memória, fazendo o papel do gatilho tg_auditoria_cadeia:
/// põe a hora (em microssegundos) e encadeia o hash com a mesma conta.
/// </summary>
public class AuditoriaRepositorioEmMemoria : IAuditoriaRepositorio
{
    private readonly object _trava = new();
    public List<RegistroDeAuditoria> Linhas { get; } = [];
    public string UltimoHash { get; set; } = RegistroDeAuditoria.HashInicial;
    public DateTime Agora { get; set; } = new(2026, 12, 3, 15, 0, 0, DateTimeKind.Utc);
    public Dictionary<Guid, string> Nomes { get; } = [];

    /// <summary>Como os gatilhos dos dados gravariam (sem passar pelo serviço).</summary>
    public RegistroDeAuditoria Gravar(string acao, string entidade, string? entidadeId = null, string? antes = null,
        string? depois = null, Guid? usuarioId = null, string origem = OrigemDaAuditoria.Gerenciamento,
        string? ip = "10.0.0.2", DateTime? quando = null)
    {
        lock (_trava)
        {
            var hora = quando ?? Agora;
            hora = new DateTime(hora.Ticks - hora.Ticks % 10, DateTimeKind.Utc);   // DATETIME(6)
            var grupo = AcaoDaAuditoria.Todas[acao].Grupo;
            var hash = RegistroDeAuditoria.Calcular(UltimoHash, hora, usuarioId, origem, grupo, acao, entidade,
                entidadeId, antes, depois, ip);
            var linha = new RegistroDeAuditoria(Linhas.Count == 0 ? 1 : Linhas[^1].Id + 1, hora, usuarioId, origem,
                grupo, acao, entidade, entidadeId, antes, depois, ip, UltimoHash, hash);
            Linhas.Add(linha);
            UltimoHash = hash;
            return linha;
        }
    }

    public Task RegistrarAsync(NovoRegistroDeAuditoria r, CancellationToken ct)
    {
        Gravar(r.Acao, r.Entidade, r.EntidadeId, r.Antes, r.Depois, r.UsuarioId, r.Origem, r.Ip);
        return Task.CompletedTask;
    }

    public Task<bool> ExisteAsync(string acao, string entidadeId, CancellationToken ct) =>
        Task.FromResult(Linhas.Any(l => l.Acao == acao && l.EntidadeId == entidadeId));

    public Task<(IReadOnlyList<RegistroDeAuditoria> Itens, int Total)> BuscarAsync(FiltroDaAuditoria f, CancellationToken ct)
    {
        static bool Tem(string? campo, string texto) => campo?.Contains(texto, StringComparison.OrdinalIgnoreCase) == true;
        var achados = Linhas.Where(l => (f.DeUtc is null || l.Quando >= f.DeUtc) && (f.AteUtc is null || l.Quando < f.AteUtc)
                                        && (f.UsuarioId is null || l.UsuarioId == f.UsuarioId)
                                        && (f.Grupo is null || l.Grupo == f.Grupo)
                                        && (f.Texto is null || f.AcoesPelaDescricao.Contains(l.Acao) || Tem(l.Acao, f.Texto)
                                            || Tem(l.EntidadeId, f.Texto) || Tem(l.Antes, f.Texto) || Tem(l.Depois, f.Texto)))
            .OrderByDescending(l => l.Id).ToList();
        return Task.FromResult<(IReadOnlyList<RegistroDeAuditoria>, int)>(
            (achados.Skip(f.Pular).Take(f.Tamanho).ToList(), achados.Count));
    }

    public async IAsyncEnumerable<RegistroDeAuditoria> EmOrdemAsync(
        [System.Runtime.CompilerServices.EnumeratorCancellation] CancellationToken ct)
    {
        foreach (var l in Linhas.OrderBy(l => l.Id).ToList())
        {
            await Task.Yield();
            yield return l;
        }
    }

    public Task<string?> UltimoHashDaCadeiaAsync(CancellationToken ct) => Task.FromResult<string?>(UltimoHash);

    public Task<(int Quantas, string? UltimoHash)> AntesDeAsync(DateTime limiteUtc, CancellationToken ct)
    {
        var antigas = Linhas.Where(l => l.Quando < limiteUtc).OrderBy(l => l.Id).ToList();
        return Task.FromResult((antigas.Count, antigas.LastOrDefault()?.Hash));
    }

    public Task<int> ApagarAntesDeAsync(DateTime limiteUtc, CancellationToken ct) =>
        Task.FromResult(Linhas.RemoveAll(l => l.Quando < limiteUtc));

    public Task<Dictionary<Guid, string>> NomesAsync(IReadOnlyCollection<Guid> ids, CancellationToken ct) =>
        Task.FromResult(Nomes.Where(n => ids.Contains(n.Key)).ToDictionary());
}
