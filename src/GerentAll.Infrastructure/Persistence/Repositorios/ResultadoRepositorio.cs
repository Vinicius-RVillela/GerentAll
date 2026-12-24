using GerentAll.Application.Relatorios;
using GerentAll.Domain.Estoque;
using GerentAll.Domain.Financeiro;
using GerentAll.Domain.Vendas;
using FormaDePagamentoDaVenda = GerentAll.Domain.Vendas.FormaDePagamento;
using Microsoft.EntityFrameworkCore;

namespace GerentAll.Infrastructure.Persistence.Repositorios;

/// <summary>Leituras para o resultado, o fluxo de caixa e o relatório dos operadores. Só leitura.</summary>
public class ResultadoRepositorio(AppDbContext db) : IResultadoRepositorio
{
    public Task<List<Venda>> VendasAsync(DateTime deUtc, DateTime ateUtc, CancellationToken ct) =>
        db.Vendas.AsNoTracking().AsSplitQuery().Include(v => v.Itens).Include(v => v.Pagamentos)
            .Where(v => v.Status == StatusDaVenda.Finalizada && v.FinalizadaEm >= deUtc && v.FinalizadaEm < ateUtc)
            .ToListAsync(ct);

    public Task<List<Venda>> VendasDasSessoesAsync(IReadOnlyCollection<Guid> sessoes, CancellationToken ct) =>
        db.Vendas.AsNoTracking().AsSplitQuery().Include(v => v.Itens).Include(v => v.Pagamentos)
            .Where(v => v.Status == StatusDaVenda.Finalizada && sessoes.Contains(v.SessaoDeCaixaId))
            .ToListAsync(ct);

    public async Task<Dictionary<Guid, decimal>> CustoDosLotesAsync(IReadOnlyCollection<Guid> lotes, CancellationToken ct)
    {
        // O custo do lote é o da entrada que o criou (a primeira com custo gravado).
        var linhas = await db.Movimentacoes.AsNoTracking()
            .Where(m => m.Tipo == TipoDeMovimentacao.Entrada && m.LoteId != null && lotes.Contains(m.LoteId.Value)
                        && m.CustoUnitario != null)
            .Select(m => new { Lote = m.LoteId!.Value, Custo = m.CustoUnitario!.Value, m.OcorridoEm })
            .ToListAsync(ct);
        return linhas.GroupBy(l => l.Lote).ToDictionary(g => g.Key, g => g.OrderBy(l => l.OcorridoEm).First().Custo);
    }

    public async Task<List<DevolucaoLida>> DevolucoesAsync(DateTime deUtc, DateTime ateUtc, CancellationToken ct)
    {
        var lista = await db.DevolucoesDeCliente.AsNoTracking().Include(d => d.Itens)
            .Where(d => d.OcorridaEm >= deUtc && d.OcorridaEm < ateUtc)
            .ToListAsync(ct);
        return lista.Select(d => new DevolucaoLida(d.OcorridaEm, d.Valor, d.Ressarcimento,
            d.Itens.Select(i => new ItemDevolvidoLido(i.ProdutoId, Math.Abs(i.Quantidade), i.LoteId)).ToList(),
            d.AbatidoNoFiado)).ToList();
    }

    public async Task<List<PagamentoDeContaLido>> PagamentosDeContasAsync(DateOnly de, DateOnly ate, CancellationToken ct)
    {
        var contas = await db.ContasAPagar.AsNoTracking().Include(c => c.Pagamentos)
            .Where(c => c.Pagamentos.Any(p => p.PagoEm >= de && p.PagoEm <= ate))
            .ToListAsync(ct);
        return contas.SelectMany(c => c.Pagamentos.Where(p => p.PagoEm >= de && p.PagoEm <= ate)
                .Select(p => new PagamentoDeContaLido(p.PagoEm, p.Valor, p.Juros, p.Forma, c.Descricao, null,
                    c.NotaEntradaId is not null || c.PedidoCompraId is not null)))
            .ToList();
    }

    public async Task<List<ContaEmAbertoLida>> ContasEmAbertoAsync(CancellationToken ct)
    {
        var contas = await new ContaAPagarRepositorio(db).ListarAsync(null, null, null, null, comSaldo: true, ct);
        return contas.Select(c => new ContaEmAbertoLida(c.Conta.Id, c.Conta.Descricao, c.Fornecedor, c.Conta.Vencimento,
            c.Conta.Saldo)).ToList();
    }

    public async Task<List<RecebimentoLido>> RecebimentosAsync(DateTime deUtc, DateTime ateUtc, CancellationToken ct)
    {
        var linhas = await (from r in db.Recebimentos.AsNoTracking()
                            where r.EstornadoEm == null && r.RecebidoEm >= deUtc && r.RecebidoEm < ateUtc
                            join c in db.ContasAReceber.AsNoTracking() on r.ContaId equals c.Id
                            join cl in db.Clientes.AsNoTracking() on c.ClienteId equals cl.Id
                            select new { r.RecebidoEm, r.Forma, r.ValorPrincipal, r.Multa, r.Juros, r.Desconto, c.Numero, cl.Nome })
            .ToListAsync(ct);
        return linhas.Select(l => new RecebimentoLido(l.RecebidoEm, DaVenda(l.Forma),
            l.ValorPrincipal + l.Multa + l.Juros - l.Desconto, l.Numero, l.Nome, l.Multa + l.Juros - l.Desconto)).ToList();
    }

    private static FormaDePagamentoDaVenda DaVenda(FormaDeRecebimento forma) => forma switch
    {
        FormaDeRecebimento.Pix => FormaDePagamentoDaVenda.Pix,
        FormaDeRecebimento.Debito => FormaDePagamentoDaVenda.Debito,
        FormaDeRecebimento.Credito => FormaDePagamentoDaVenda.Credito,
        _ => FormaDePagamentoDaVenda.Dinheiro,
    };

    public async Task<List<ContaAReceberEmAbertoLida>> ContasAReceberEmAbertoAsync(CancellationToken ct)
    {
        var contas = await db.ContasAReceber.AsNoTracking().Include(c => c.Recebimentos)
            .Where(c => c.Situacao == SituacaoDaContaAReceber.Aberta || c.Situacao == SituacaoDaContaAReceber.Parcial)
            .ToListAsync(ct);
        var ids = contas.Select(c => c.ClienteId).Distinct().ToList();
        var nomes = await db.Clientes.AsNoTracking().Where(c => ids.Contains(c.Id)).ToDictionaryAsync(c => c.Id, c => c.Nome, ct);
        return contas.Where(c => c.Saldo > 0)
            .Select(c => new ContaAReceberEmAbertoLida(c.Numero, nomes.GetValueOrDefault(c.ClienteId) ?? "", c.Vencimento, c.Saldo))
            .ToList();
    }

    public async Task<List<SessaoLida>> SessoesAsync(DateTime deUtc, DateTime ateUtc, CancellationToken ct)
    {
        var sessoes = await db.SessoesDeCaixa.AsNoTracking()
            .Where(s => s.AbertaEm >= deUtc && s.AbertaEm < ateUtc)
            .ToListAsync(ct);
        if (sessoes.Count == 0)
            return [];
        var ids = sessoes.Select(s => s.Id).ToList();
        var sangrias = await db.SangriasDeCaixa.AsNoTracking().Where(s => ids.Contains(s.SessaoDeCaixaId))
            .GroupBy(s => s.SessaoDeCaixaId)
            .Select(g => new { Sessao = g.Key, Quantas = g.Count(), Total = g.Sum(s => s.Valor) })
            .ToDictionaryAsync(x => x.Sessao, ct);
        var suprimentos = await db.SuprimentosDeCaixa.AsNoTracking().Where(s => ids.Contains(s.SessaoDeCaixaId))
            .GroupBy(s => s.SessaoDeCaixaId)
            .Select(g => new { Sessao = g.Key, Quantas = g.Count(), Total = g.Sum(s => s.Valor) })
            .ToDictionaryAsync(x => x.Sessao, ct);
        // Sem os estornados, como está hoje: um estorno feito depois do fechamento muda este esperado, mas não a
        // fotografia do PDV nem a 2ª via (que guardam o que valia na hora de fechar).
        var recebidosEmDinheiro = (await db.Recebimentos.AsNoTracking()
                .Where(r => r.SessaoDeCaixaId != null && ids.Contains(r.SessaoDeCaixaId!.Value)
                            && r.Forma == FormaDeRecebimento.Dinheiro && r.EstornadoEm == null)
                .Select(r => new { Sessao = r.SessaoDeCaixaId!.Value, Valor = r.ValorPrincipal + r.Multa + r.Juros - r.Desconto })
                .ToListAsync(ct))
            .GroupBy(r => r.Sessao).ToDictionary(g => g.Key, g => g.Sum(r => r.Valor));
        var fotografias = (await db.RelatoriosDeFechamento.AsNoTracking().Where(r => ids.Contains(r.SessaoDeCaixaId))
            .Select(r => r.SessaoDeCaixaId).ToListAsync(ct)).ToHashSet();
        var caixas = (await db.Database.SqlQuery<LinhaDoCaixa>($"SELECT CAST(id AS SIGNED) AS Id, nome AS Nome FROM caixa")
            .ToListAsync(ct)).ToDictionary(c => c.Id, c => c.Nome);

        return sessoes.Select(s =>
        {
            var sangria = sangrias.GetValueOrDefault(s.Id);
            var suprimento = suprimentos.GetValueOrDefault(s.Id);
            return new SessaoLida(s.Id, caixas.GetValueOrDefault(s.CaixaId) ?? $"Caixa {s.CaixaId}", s.AbertaPor,
                s.AbertaEm, s.FechadaEm, s.ValorAbertura, s.ValorFechamentoInformado, s.JustificativaDaDiferenca,
                sangria?.Quantas ?? 0, sangria?.Total ?? 0, suprimento?.Quantas ?? 0, suprimento?.Total ?? 0,
                fotografias.Contains(s.Id), recebidosEmDinheiro.GetValueOrDefault(s.Id));
        }).ToList();
    }

    public Task<Dictionary<Guid, string>> NomesDosUsuariosAsync(IReadOnlyCollection<Guid> usuarios, CancellationToken ct) =>
        db.Usuarios.AsNoTracking().Where(u => usuarios.Contains(u.Id)).ToDictionaryAsync(u => u.Id, u => u.Nome, ct);

    private sealed class LinhaDoCaixa
    {
        public long Id { get; set; }
        public string Nome { get; set; } = "";
    }
}

public class CondicaoDaFormaRepositorio(AppDbContext db) : ICondicaoDaFormaRepositorio
{
    public Task<List<CondicaoDaForma>> ListarAsync(CancellationToken ct) => db.CondicoesDasFormas.ToListAsync(ct);
    public void Adicionar(CondicaoDaForma condicao) => db.CondicoesDasFormas.Add(condicao);
    public Task SalvarAsync(CancellationToken ct) => db.SaveChangesAsync(ct);
}
