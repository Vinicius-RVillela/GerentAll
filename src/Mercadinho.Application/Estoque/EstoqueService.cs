using Mercadinho.Application.Comum;
using Mercadinho.Application.Lojas;
using Mercadinho.Application.Produtos;
using Mercadinho.Domain.Entities;
using Mercadinho.Domain.Estoque;
using Mercadinho.Domain.Precos;

namespace Mercadinho.Application.Estoque;

/// <summary>
/// Estoque: saldo por produto, extrato, lotes e as movimentações feitas à
/// mão (entrada sem nota, avaria e ajuste de inventário). Entrada por nota
/// fiscal fica no serviço de notas.
/// </summary>
public class EstoqueService(
    IEstoqueRepositorio estoque,
    IProdutoRepositorio produtos,
    ILojaRepositorio lojas,
    TimeProvider relogio)
{
    public const int LimiteDoExtrato = 300;

    public async Task<List<SaldoDto>> ListarAsync(FiltroDeEstoque filtro, CancellationToken ct)
    {
        var lista = await produtos.ListarAsync(
            new FiltroDeProdutos(filtro.Busca, filtro.CategoriaId, filtro.FornecedorId, filtro.IncluirInativos), ct);
        var ids = lista.Select(p => p.Id).ToList();
        var saldos = await estoque.SaldosAsync(ids, ct);
        var lotes = await estoque.ValidadesComSaldoAsync(ids, ct);

        var hoje = Hoje();
        var dias = (await lojas.BuscarAsync(ct))?.DiasAlertaValidade ?? 7;

        var resultado = lista.Select(p =>
        {
            var saldo = saldos.GetValueOrDefault(p.Id);
            var validades = lotes.GetValueOrDefault(p.Id) ?? [];
            DateOnly? proxima = validades.Count == 0 ? null : validades.Min();
            return new SaldoDto(
                p.Id, p.Codigo, p.Nome, p.Unidade, p.Categoria?.Nome,
                p.Fornecedor?.Codigo, p.Fornecedor?.NomeFantasia ?? p.Fornecedor?.RazaoSocial,
                saldo, p.EstoqueMinimo, Situacao(saldo, p.EstoqueMinimo), p.PrecoCusto,
                saldo > 0 ? Arredondar.Centavos(saldo * p.PrecoCusto) : 0,
                proxima, proxima is { } d ? d.DayNumber - hoje.DayNumber : null,
                validades.Count(v => v.DayNumber - hoje.DayNumber <= dias),
                p.Ativo);
        });

        return filtro.Situacao switch
        {
            FiltroDeSituacao.AbaixoDoMinimo => resultado.Where(s => s.Situacao != SituacaoDoEstoque.Ok).ToList(),
            FiltroDeSituacao.Zerado => resultado.Where(s => s.Situacao == SituacaoDoEstoque.Zerado).ToList(),
            FiltroDeSituacao.Vencendo => resultado.Where(s => s.LotesVencendo > 0).ToList(),
            _ => resultado.ToList(),
        };
    }

    /// <summary>Extrato do produto, com o saldo depois de cada movimentação.</summary>
    public async Task<List<MovimentacaoDto>> MovimentacoesAsync(Guid produtoId, CancellationToken ct)
    {
        await Carregar(produtoId, ct);
        var saldo = await estoque.SaldoAsync(produtoId, ct);
        var lista = new List<MovimentacaoDto>();
        foreach (var (m, usuario) in await estoque.MovimentacoesAsync(produtoId, LimiteDoExtrato, ct))
        {
            lista.Add(new MovimentacaoDto(m.Id, m.Tipo, m.Quantidade, saldo, m.CustoUnitario, m.Motivo,
                m.Lote?.Codigo, m.Lote?.Validade, m.NotaEntradaId, usuario, m.OcorridoEm));
            saldo -= m.Quantidade;   // vai voltando no tempo
        }
        return lista;
    }

    public async Task<List<LoteDto>> LotesAsync(Guid produtoId, CancellationToken ct)
    {
        await Carregar(produtoId, ct);
        var hoje = Hoje();
        return (await estoque.LotesAsync(produtoId, soComSaldo: false, ct))
            .OrderBy(l => l.Lote.Validade ?? DateOnly.MaxValue)
            .Select(l => new LoteDto(l.Lote.Id, l.Lote.Codigo, l.Lote.Validade,
                l.Lote.Validade is { } v ? v.DayNumber - hoje.DayNumber : null, l.Saldo))
            .ToList();
    }

    public async Task<MovimentacaoDto> EntradaAsync(Guid produtoId, EntradaRequest dados, Guid usuarioId, CancellationToken ct)
    {
        var produto = await Carregar(produtoId, ct);
        var lote = await estoque.LoteParaEntradaAsync(produto.Id, dados.LoteCodigo, dados.Validade, ct);
        var mov = MovimentacaoDeEstoque.Entrada(produto, dados.Quantidade, dados.CustoUnitario, usuarioId, Agora(),
            lote, motivo: dados.Motivo);
        if (dados.AtualizarCusto && dados.CustoUnitario is { } custo)
            produto.DefinirPrecos(Arredondar.Centavos(custo), produto.PrecoVenda);

        estoque.Adicionar(mov);
        await estoque.SalvarAsync(ct);
        return await Depois(mov, ct);
    }

    public async Task<MovimentacaoDto> AvariaAsync(Guid produtoId, AvariaRequest dados, Guid usuarioId, CancellationToken ct)
    {
        var produto = await Carregar(produtoId, ct);
        var mov = await estoque.ComProdutoTravadoAsync(produtoId, async () =>
        {
            Lote? lote = null;
            decimal? saldoDoLote = null;
            if (dados.LoteId is { } loteId)
            {
                var doLote = (await estoque.LotesAsync(produtoId, false, ct)).FirstOrDefault(l => l.Lote.Id == loteId)
                    ?? throw new ArgumentException("Lote não encontrado neste produto.", "loteId");
                (lote, saldoDoLote) = (doLote.Lote, doLote.Saldo);
            }
            var m = MovimentacaoDeEstoque.Avaria(produto, dados.Quantidade, dados.Motivo,
                await estoque.SaldoAsync(produtoId, ct), usuarioId, Agora(), lote, saldoDoLote);
            estoque.Adicionar(m);
            await estoque.SalvarAsync(ct);
            return m;
        }, ct);
        return await Depois(mov, ct);
    }

    public async Task<MovimentacaoDto> VendaAsync(Guid produtoId, VendaRequest dados, Guid usuarioId, CancellationToken ct)
    {
        var produto = await Carregar(produtoId, ct);
        var mov = await estoque.ComProdutoTravadoAsync(produtoId, async () =>
        {
            Lote? lote = null;
            decimal? saldoDoLote = null;
            if (dados.LoteId is { } loteId)
            {
                var doLote = (await estoque.LotesAsync(produtoId, false, ct)).FirstOrDefault(l => l.Lote.Id == loteId)
                    ?? throw new ArgumentException("Lote não encontrado neste produto.", "loteId");
                (lote, saldoDoLote) = (doLote.Lote, doLote.Saldo);
            }
            var m = MovimentacaoDeEstoque.Venda(produto, dados.Quantidade,
                await estoque.SaldoAsync(produtoId, ct), usuarioId, Agora(), lote, saldoDoLote, dados.Motivo);
            estoque.Adicionar(m);
            await estoque.SalvarAsync(ct);
            return m;
        }, ct);
        return await Depois(mov, ct);
    }

    public async Task<MovimentacaoDto> AjusteAsync(Guid produtoId, AjusteRequest dados, Guid usuarioId, CancellationToken ct)
    {
        var produto = await Carregar(produtoId, ct);
        // Travado: dois inventários ao mesmo tempo não calculam a diferença sobre o mesmo saldo antigo.
        var mov = await estoque.ComProdutoTravadoAsync(produtoId, async () =>
        {
            var m = MovimentacaoDeEstoque.Ajuste(produto, dados.SaldoContado,
                await estoque.SaldoAsync(produtoId, ct), dados.Motivo, usuarioId, Agora());
            estoque.Adicionar(m);
            await estoque.SalvarAsync(ct);
            return m;
        }, ct);
        return await Depois(mov, ct);
    }

    private async Task<MovimentacaoDto> Depois(MovimentacaoDeEstoque m, CancellationToken ct) =>
        new(m.Id, m.Tipo, m.Quantidade, await estoque.SaldoAsync(m.ProdutoId, ct), m.CustoUnitario, m.Motivo,
            m.Lote?.Codigo, m.Lote?.Validade, m.NotaEntradaId, null, m.OcorridoEm);

    private static SituacaoDoEstoque Situacao(decimal saldo, decimal minimo) =>
        saldo <= 0 ? SituacaoDoEstoque.Zerado
        : saldo < minimo ? SituacaoDoEstoque.AbaixoDoMinimo
        : SituacaoDoEstoque.Ok;

    private async Task<Produto> Carregar(Guid id, CancellationToken ct) =>
        await produtos.BuscarAsync(id, ct)
        ?? throw new RecursoNaoEncontradoException($"Produto {id} não encontrado.");

    private DateOnly Hoje() => DateOnly.FromDateTime(relogio.GetLocalNow().DateTime);
    private DateTime Agora() => relogio.GetUtcNow().UtcDateTime;
}
