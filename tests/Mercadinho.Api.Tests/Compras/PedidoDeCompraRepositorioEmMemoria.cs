using Mercadinho.Api.Tests.Notas;
using Mercadinho.Application.Compras;
using Mercadinho.Application.Fornecedores;
using Mercadinho.Application.Produtos;
using Mercadinho.Domain.Compras;
using Mercadinho.Domain.Entities;
using Mercadinho.Domain.Notas;

namespace Mercadinho.Api.Tests.Compras;

/// <summary>Pedidos em memória. Ao salvar, numera os pedidos novos como o AUTO_INCREMENT do banco.</summary>
public class PedidoDeCompraRepositorioEmMemoria(
    NotaRepositorioEmMemoria notas, IFornecedorRepositorio fornecedores, IProdutoRepositorio produtos)
    : IPedidoDeCompraRepositorio
{
    public readonly List<PedidoDeCompra> Pedidos = [];
    private readonly List<PedidoDeCompra> _novos = [];
    private int _proximo = 1;

    private async Task<PedidoCompleto> Completo(PedidoDeCompra p, CancellationToken ct) =>
        new(p, (await fornecedores.BuscarAsync(p.FornecedorId, ct))!, notas.Notas.FirstOrDefault(n => n.Id == p.NotaEntradaId)?.Numero);

    public async Task<PedidoCompleto?> BuscarAsync(Guid id, CancellationToken ct) =>
        Pedidos.FirstOrDefault(p => p.Id == id) is { } p ? await Completo(p, ct) : null;

    public async Task<List<PedidoCompleto>> ListarAsync(StatusDoPedido? status, Guid? fornecedorId, CancellationToken ct)
    {
        var lista = new List<PedidoCompleto>();
        foreach (var p in Pedidos.Where(p => (status is null || p.Status == status) && (fornecedorId is null || p.FornecedorId == fornecedorId))
                     .OrderByDescending(p => p.CriadoEm).ThenByDescending(p => p.Numero))
            lista.Add(await Completo(p, ct));
        return lista;
    }

    public Task<List<PedidoDeCompra>> AbertosAsync(Guid fornecedorId, CancellationToken ct) =>
        Task.FromResult(Pedidos.Where(p => p.FornecedorId == fornecedorId && p.Aberto).ToList());

    public Task<List<UltimaCompra>> UltimasComprasAsync(Guid fornecedorId, CancellationToken ct) =>
        Task.FromResult(notas.Notas
            .Where(n => n.FornecedorId == fornecedorId && n.Status != StatusDaNota.Cancelada)
            .SelectMany(n => n.Itens.Where(i => i.ProdutoId != null).Select(i => (n, i)))
            .OrderByDescending(x => x.n.DataEmissao).ThenBy(x => x.i.NumeroItem)
            .GroupBy(x => x.i.ProdutoId!.Value).Select(g => g.First())
            .Select(x => new UltimaCompra(x.i.ProdutoId!.Value, x.i.CodigoFornecedor, x.i.Descricao, x.i.UnidadeComercial,
                x.i.FatorConversao, x.i.ValorUnitario, x.n.DataEmissao))
            .ToList());

    public async Task<List<Produto>> ProdutosAsync(IReadOnlyCollection<Guid> ids, Guid? fornecedorPrincipal, CancellationToken ct)
    {
        var todos = await produtos.ListarAsync(new FiltroDeProdutos(IncluirInativos: true), ct);
        return todos.Where(p => ids.Contains(p.Id) || (fornecedorPrincipal != null && p.FornecedorId == fornecedorPrincipal && p.Ativo))
            .ToList();
    }

    public void Adicionar(PedidoDeCompra pedido)
    {
        Pedidos.Add(pedido);
        _novos.Add(pedido);
    }

    public void Remover(PedidoDeCompra pedido) => Pedidos.Remove(pedido);

    public Task SalvarAsync(CancellationToken ct)
    {
        foreach (var p in _novos)
            typeof(PedidoDeCompra).GetProperty(nameof(PedidoDeCompra.Numero))!.SetValue(p, _proximo++);
        _novos.Clear();
        var id = typeof(ItemDoPedido).GetProperty(nameof(ItemDoPedido.Id))!;
        var proximoItem = Pedidos.SelectMany(p => p.Itens).Select(i => i.Id).DefaultIfEmpty(0).Max() + 1;
        foreach (var item in Pedidos.SelectMany(p => p.Itens).Where(i => i.Id == 0))
            id.SetValue(item, proximoItem++);
        return Task.CompletedTask;
    }
}
