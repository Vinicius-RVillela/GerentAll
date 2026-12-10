using Mercadinho.Application.Compras;
using Mercadinho.Domain.Compras;
using Mercadinho.Domain.Entities;
using Mercadinho.Domain.Notas;
using Microsoft.EntityFrameworkCore;

namespace Mercadinho.Infrastructure.Persistence.Repositorios;

public class PedidoDeCompraRepositorio(AppDbContext db) : IPedidoDeCompraRepositorio
{
    // Junta o fornecedor e o número da nota numa consulta só.
    private IQueryable<PedidoCompleto> ComDados(IQueryable<PedidoDeCompra> pedidos) =>
        from p in pedidos
        join f in db.Fornecedores on p.FornecedorId equals f.Id
        join n in db.Notas on p.NotaEntradaId equals n.Id into ns
        from n in ns.DefaultIfEmpty()
        select new PedidoCompleto(p, f, n == null ? null : n.Numero);

    public Task<PedidoCompleto?> BuscarAsync(Guid id, CancellationToken ct) =>
        ComDados(db.Pedidos.Include(p => p.Itens).Where(p => p.Id == id)).FirstOrDefaultAsync(ct);

    public Task<List<PedidoCompleto>> ListarAsync(StatusDoPedido? status, Guid? fornecedorId, CancellationToken ct)
    {
        var consulta = db.Pedidos.AsNoTracking().Include(p => p.Itens).AsQueryable();
        if (status is { } s)
            consulta = consulta.Where(p => p.Status == s);
        if (fornecedorId is { } fid)
            consulta = consulta.Where(p => p.FornecedorId == fid);
        return ComDados(consulta.OrderByDescending(p => p.CriadoEm).Take(500)).AsNoTracking().ToListAsync(ct);
    }

    public Task<List<PedidoDeCompra>> AbertosAsync(Guid fornecedorId, CancellationToken ct) =>
        db.Pedidos.Include(p => p.Itens)
            .Where(p => p.FornecedorId == fornecedorId
                        && (p.Status == StatusDoPedido.Rascunho || p.Status == StatusDoPedido.Enviado))
            .ToListAsync(ct);

    public async Task<List<UltimaCompra>> UltimasComprasAsync(Guid fornecedorId, CancellationToken ct)
    {
        // As compras mais recentes de cada produto; o limite segura fornecedor com anos de notas.
        var linhas = await (
                from i in db.Set<ItemDaNota>()
                join n in db.Notas on i.NotaEntradaId equals n.Id
                where n.FornecedorId == fornecedorId && i.ProdutoId != null && n.Status != StatusDaNota.Cancelada
                orderby n.DataEmissao descending, i.NumeroItem
                select new
                {
                    ProdutoId = i.ProdutoId!.Value, i.CodigoFornecedor, i.Descricao, i.UnidadeComercial, i.FatorConversao,
                    i.ValorUnitario, n.DataEmissao,
                })
            .AsNoTracking().Take(5000).ToListAsync(ct);
        return linhas.GroupBy(l => l.ProdutoId).Select(g => g.First())
            .Select(l => new UltimaCompra(l.ProdutoId, l.CodigoFornecedor, l.Descricao, l.UnidadeComercial, l.FatorConversao,
                l.ValorUnitario, l.DataEmissao))
            .ToList();
    }

    public Task<List<Produto>> ProdutosAsync(IReadOnlyCollection<Guid> ids, Guid? fornecedorPrincipal, CancellationToken ct) =>
        db.Produtos.AsNoTracking()
            .Where(p => ids.Contains(p.Id) || (fornecedorPrincipal != null && p.FornecedorId == fornecedorPrincipal && p.Ativo))
            .ToListAsync(ct);

    public void Adicionar(PedidoDeCompra pedido) => db.Pedidos.Add(pedido);

    public void Remover(PedidoDeCompra pedido) => db.Pedidos.Remove(pedido);

    public Task SalvarAsync(CancellationToken ct) => db.SaveChangesAsync(ct);
}
