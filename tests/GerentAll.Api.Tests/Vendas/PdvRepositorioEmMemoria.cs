using GerentAll.Api.Tests.Estoque;
using GerentAll.Application.Vendas;
using GerentAll.Domain.Vendas;

namespace GerentAll.Api.Tests.Vendas;

/// <summary>Repositório falso do PDV. As saídas da venda vão para o estoque de mentira, como faria o EF.</summary>
public class PdvRepositorioEmMemoria(EstoqueRepositorioEmMemoria estoque) : IPdvRepositorio
{
    public readonly List<SessaoDeCaixa> Sessoes = [];
    public readonly List<SangriaDeCaixa> Sangrias = [];
    public readonly List<SuprimentoDeCaixa> Suprimentos = [];
    public readonly List<Venda> Vendas = [];
    public readonly List<RelatorioDeFechamento> Fotografias = [];

    public Task<(byte Id, string Nome)> CaixaAsync(CancellationToken ct) => Task.FromResult(((byte)1, "Caixa 1"));

    public Task<SessaoDeCaixa?> SessaoAbertaAsync(byte caixaId, CancellationToken ct) =>
        Task.FromResult(Sessoes.FirstOrDefault(s => s.CaixaId == caixaId && s.Aberta));

    public Task<ResumoDaSessao> ResumoAsync(Guid sessaoId, CancellationToken ct)
    {
        var vendas = Vendas.Where(v => v.SessaoDeCaixaId == sessaoId && v.Status == StatusDaVenda.Finalizada).ToList();
        return Task.FromResult(new ResumoDaSessao(vendas.Count, vendas.Sum(v => v.Total),
            vendas.SelectMany(v => v.Pagamentos).GroupBy(p => p.Forma)
                .ToDictionary(g => g.Key, g => g.Sum(p => p.Valor - p.Troco))));
    }

    /// <summary>Nome dos usuários por id (o "join" que o banco faria).</summary>
    public Func<Guid, string?> NomeDoUsuario { get; set; } = _ => "Operadora do caixa";

    /// <summary>Nome dos clientes por id (o "join" que o banco faria).</summary>
    public Func<Guid, string?> NomeDoCliente { get; set; } = _ => null;

    public Task<decimal> TotalSangriasAsync(Guid sessaoId, CancellationToken ct) =>
        Task.FromResult(Sangrias.Where(s => s.SessaoDeCaixaId == sessaoId).Sum(s => s.Valor));

    public Task<List<SangriaDto>> SangriasAsync(Guid sessaoId, CancellationToken ct) =>
        Task.FromResult(Sangrias.Where(s => s.SessaoDeCaixaId == sessaoId)
            .OrderByDescending(s => s.OcorridaEm)
            .Select(s => new SangriaDto(s.Id, s.Valor, s.Motivo, NomeDoUsuario(s.UsuarioId) ?? "", s.OcorridaEm))
            .ToList());

    public Task<decimal> TotalSuprimentosAsync(Guid sessaoId, CancellationToken ct) =>
        Task.FromResult(Suprimentos.Where(s => s.SessaoDeCaixaId == sessaoId).Sum(s => s.Valor));

    public Task<List<SuprimentoDto>> SuprimentosAsync(Guid sessaoId, CancellationToken ct) =>
        Task.FromResult(Suprimentos.Where(s => s.SessaoDeCaixaId == sessaoId)
            .OrderByDescending(s => s.OcorridaEm)
            .Select(s => new SuprimentoDto(s.Id, s.Valor, s.Motivo, NomeDoUsuario(s.UsuarioId) ?? "", s.OcorridaEm))
            .ToList());

    public Task<string> NomeDoUsuarioAsync(Guid usuarioId, CancellationToken ct) =>
        Task.FromResult(NomeDoUsuario(usuarioId) ?? "");

    public Task<List<VendaDoTurnoDto>> VendasAsync(Guid sessaoId, CancellationToken ct) =>
        Task.FromResult(Vendas.Where(v => v.SessaoDeCaixaId == sessaoId && v.Status == StatusDaVenda.Finalizada)
            .OrderByDescending(v => v.Numero)
            .Select(v => Pdv.VendaDoTurno(v, v.ClienteId is { } id ? NomeDoCliente(id) : null))
            .ToList());

    public Task<Venda?> VendaFinalizadaAsync(long numero, CancellationToken ct) =>
        Task.FromResult(Vendas.FirstOrDefault(v => v.Numero == numero && v.Status == StatusDaVenda.Finalizada));

    public Task<Venda?> VendaPorChaveAsync(Guid chave, CancellationToken ct) =>
        Task.FromResult(Vendas.FirstOrDefault(v => v.ChaveDeIdempotencia == chave));

    public Task<SangriaDeCaixa?> SangriaPorChaveAsync(Guid chave, CancellationToken ct) =>
        Task.FromResult(Sangrias.FirstOrDefault(s => s.ChaveDeIdempotencia == chave));

    public Task<SuprimentoDeCaixa?> SuprimentoPorChaveAsync(Guid chave, CancellationToken ct) =>
        Task.FromResult(Suprimentos.FirstOrDefault(s => s.ChaveDeIdempotencia == chave));

    public void Adicionar(SessaoDeCaixa sessao) => Sessoes.Add(sessao);

    public void Adicionar(SangriaDeCaixa sangria) => Sangrias.Add(sangria);

    public void Adicionar(SuprimentoDeCaixa suprimento) => Suprimentos.Add(suprimento);

    public Task<SessaoDeCaixa?> SessaoAsync(Guid sessaoId, CancellationToken ct) =>
        Task.FromResult(Sessoes.FirstOrDefault(s => s.Id == sessaoId));

    public Task<RelatorioDeFechamento?> FotografiaAsync(Guid sessaoId, CancellationToken ct) =>
        Task.FromResult(Fotografias.FirstOrDefault(f => f.SessaoDeCaixaId == sessaoId));

    public void Adicionar(RelatorioDeFechamento fotografia) => Fotografias.Add(fotografia);

    public Task<SessaoDeCaixa?> SessaoParaAlterarAsync(Guid sessaoId, CancellationToken ct) =>
        Task.FromResult(Sessoes.FirstOrDefault(s => s.Id == sessaoId));

    public Task<string> NomeDoCaixaAsync(byte caixaId, CancellationToken ct) => Task.FromResult("Caixa 1");

    public long ProximoNumeroNormal { get; set; } = 1;
    public long ProximoNumeroDaContingencia { get; set; } = Venda.PrimeiroNumeroDaContingencia;

    public Task<long> ProximoNumeroDeVendaAsync(bool contingencia, CancellationToken ct) =>
        Task.FromResult(contingencia ? ProximoNumeroDaContingencia++ : ProximoNumeroNormal++);

    public void Adicionar(Venda venda)
    {
        Vendas.Add(venda);
        foreach (var saida in venda.Saidas)
            estoque.Adicionar(saida);
    }

    public Task TravarSessaoAsync(Guid sessaoId, CancellationToken ct) => Task.CompletedTask;
    public Task<T> ComProdutosTravadosAsync<T>(Guid sessaoId, IReadOnlyCollection<Guid> produtos,
        Func<Task<T>> acao, CancellationToken ct, Guid? clienteId = null) => acao();

    public Task SalvarAsync(CancellationToken ct) => Task.CompletedTask;
}