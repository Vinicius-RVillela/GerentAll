using GerentAll.Api.Tests.Vendas;
using GerentAll.Application.Relatorios;
using GerentAll.Domain.Vendas;

namespace GerentAll.Api.Tests.Relatorios;

/// <summary>
/// Leituras de mentira dos relatórios financeiros: as vendas, os turnos, as
/// sangrias e os suprimentos vêm do PDV de mentira; o resto, das listas daqui.
/// </summary>
public class ResultadoRepositorioEmMemoria(PdvRepositorioEmMemoria pdv) : IResultadoRepositorio
{
    public readonly Dictionary<Guid, decimal> CustoDosLotes = [];
    public readonly List<DevolucaoLida> Devolucoes = [];
    public readonly List<PagamentoDeContaLido> Pagamentos = [];
    public readonly List<ContaEmAbertoLida> ContasEmAberto = [];
    public readonly List<RecebimentoLido> Recebimentos = [];
    public readonly List<ContaAReceberEmAbertoLida> ContasAReceberEmAberto = [];
    public readonly Dictionary<Guid, decimal> RecebidoEmDinheiroPorTurno = [];
    public readonly Dictionary<Guid, string> Nomes = [];

    private IEnumerable<Venda> Finalizadas => pdv.Vendas.Where(v => v.Status == StatusDaVenda.Finalizada);

    public Task<List<Venda>> VendasAsync(DateTime deUtc, DateTime ateUtc, CancellationToken ct) =>
        Task.FromResult(Finalizadas.Where(v => v.FinalizadaEm >= deUtc && v.FinalizadaEm < ateUtc).ToList());

    public Task<List<Venda>> VendasDasSessoesAsync(IReadOnlyCollection<Guid> sessoes, CancellationToken ct) =>
        Task.FromResult(Finalizadas.Where(v => sessoes.Contains(v.SessaoDeCaixaId)).ToList());

    public Task<Dictionary<Guid, decimal>> CustoDosLotesAsync(IReadOnlyCollection<Guid> lotes, CancellationToken ct) =>
        Task.FromResult(CustoDosLotes.Where(c => lotes.Contains(c.Key)).ToDictionary(c => c.Key, c => c.Value));

    public Task<List<DevolucaoLida>> DevolucoesAsync(DateTime deUtc, DateTime ateUtc, CancellationToken ct) =>
        Task.FromResult(Devolucoes.Where(d => d.QuandoUtc >= deUtc && d.QuandoUtc < ateUtc).ToList());

    public Task<List<PagamentoDeContaLido>> PagamentosDeContasAsync(DateOnly de, DateOnly ate, CancellationToken ct) =>
        Task.FromResult(Pagamentos.Where(p => p.PagoEm >= de && p.PagoEm <= ate).ToList());

    public Task<List<ContaEmAbertoLida>> ContasEmAbertoAsync(CancellationToken ct) => Task.FromResult(ContasEmAberto.ToList());

    public Task<List<RecebimentoLido>> RecebimentosAsync(DateTime deUtc, DateTime ateUtc, CancellationToken ct) =>
        Task.FromResult(Recebimentos.Where(r => r.QuandoUtc >= deUtc && r.QuandoUtc < ateUtc).ToList());

    public Task<List<ContaAReceberEmAbertoLida>> ContasAReceberEmAbertoAsync(CancellationToken ct) =>
        Task.FromResult(ContasAReceberEmAberto.ToList());

    public Task<List<SessaoLida>> SessoesAsync(DateTime deUtc, DateTime ateUtc, CancellationToken ct) =>
        Task.FromResult(pdv.Sessoes.Where(s => s.AbertaEm >= deUtc && s.AbertaEm < ateUtc).Select(s =>
        {
            var sangrias = pdv.Sangrias.Where(x => x.SessaoDeCaixaId == s.Id).ToList();
            var suprimentos = pdv.Suprimentos.Where(x => x.SessaoDeCaixaId == s.Id).ToList();
            return new SessaoLida(s.Id, "Caixa 1", s.AbertaPor, s.AbertaEm, s.FechadaEm, s.ValorAbertura,
                s.ValorFechamentoInformado, s.JustificativaDaDiferenca, sangrias.Count, sangrias.Sum(x => x.Valor),
                suprimentos.Count, suprimentos.Sum(x => x.Valor), pdv.Fotografias.Any(f => f.SessaoDeCaixaId == s.Id),
                RecebidoEmDinheiroPorTurno.GetValueOrDefault(s.Id));
        }).ToList());

    public Task<Dictionary<Guid, string>> NomesDosUsuariosAsync(IReadOnlyCollection<Guid> usuarios, CancellationToken ct) =>
        Task.FromResult(usuarios.ToDictionary(u => u, u => Nomes.GetValueOrDefault(u) ?? pdv.NomeDoUsuario(u) ?? ""));
}

public class CondicaoDaFormaRepositorioEmMemoria : ICondicaoDaFormaRepositorio
{
    public readonly List<CondicaoDaForma> Linhas = [];
    public Task<List<CondicaoDaForma>> ListarAsync(CancellationToken ct) => Task.FromResult(Linhas.ToList());
    public void Adicionar(CondicaoDaForma condicao) => Linhas.Add(condicao);
    public Task SalvarAsync(CancellationToken ct) => Task.CompletedTask;
}
