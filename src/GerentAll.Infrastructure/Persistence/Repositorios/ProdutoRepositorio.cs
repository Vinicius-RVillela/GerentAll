using GerentAll.Application.Produtos;
using GerentAll.Domain.Entities;
using GerentAll.Domain.ValueObjects;
using GerentAll.Domain.Vendas;
using Microsoft.EntityFrameworkCore;

namespace GerentAll.Infrastructure.Persistence.Repositorios;

public class ProdutoRepositorio(AppDbContext db) : IProdutoRepositorio
{
    public async Task<bool> TemMovimentacaoAsync(Guid produtoId, CancellationToken ct) =>
        await db.Movimentacoes.AnyAsync(m => m.ProdutoId == produtoId, ct)
        || await db.Set<ItemDaVenda>().AnyAsync(i => i.ProdutoId == produtoId, ct);

    private IQueryable<Produto> ComVinculos =>
        db.Produtos.Include(p => p.Categoria).Include(p => p.Fornecedor);

    public async Task<List<Produto>> ListarAsync(FiltroDeProdutos filtro, CancellationToken ct)
    {
        var consulta = ComVinculos;

        if (!filtro.IncluirInativos)
            consulta = consulta.Where(p => p.Ativo);
        if (filtro.CategoriaId is { } categoria)
            consulta = consulta.Where(p => p.CategoriaId == categoria);
        if (filtro.FornecedorId is { } fornecedor)
            consulta = consulta.Where(p => p.FornecedorId == fornecedor);

        if (!string.IsNullOrWhiteSpace(filtro.Busca))
        {
            var termo = filtro.Busca.Trim();
            // EAN completo, código interno ou parte do nome.
            if (CodigoBarras.TentarCriar(termo, out var ean))
                consulta = consulta.Where(p => p.CodigoBarras == ean);
            else if (int.TryParse(termo, out var codigo))
                consulta = consulta.Where(p => p.Codigo == codigo || EF.Functions.Like(p.Nome, Busca.Contendo(termo)));
            else
                consulta = consulta.Where(p => EF.Functions.Like(p.Nome, Busca.Contendo(termo))
                                               || (p.Descricao != null && EF.Functions.Like(p.Descricao, Busca.Contendo(termo))));
        }

        // Lista só para mostrar: sem rastrear as entidades (quem altera usa BuscarAsync).
        return await consulta.AsNoTracking().OrderBy(p => p.Nome).ToListAsync(ct);
    }

    public Task<Produto?> BuscarAsync(Guid id, CancellationToken ct) =>
        ComVinculos.FirstOrDefaultAsync(p => p.Id == id, ct);

    public async Task<List<AlteracaoLida>> HistoricoAsync(Guid produtoId, int limite, CancellationToken ct)
    {
        var linhas = await (from h in db.Historico
                            where h.ProdutoId == produtoId
                            join u in db.Usuarios on h.UsuarioId equals u.Id into ju
                            from u in ju.DefaultIfEmpty()
                            orderby h.AlteradoEm descending, h.Id descending
                            select new { h.Campo, h.ValorAntigo, h.ValorNovo, Usuario = u == null ? null : u.Nome, h.AlteradoEm })
                           .Take(limite).ToListAsync(ct);
        return linhas.Select(l => new AlteracaoLida(l.Campo, l.ValorAntigo, l.ValorNovo, l.Usuario, l.AlteradoEm)).ToList();
    }

    public Task<Produto?> BuscarPorCodigoAsync(int codigo, CancellationToken ct) =>
        ComVinculos.FirstOrDefaultAsync(p => p.Codigo == codigo, ct);

    public Task<bool> CodigoBarrasEmUsoAsync(CodigoBarras codigo, Guid? ignorarId, CancellationToken ct) =>
        db.Produtos.AnyAsync(p => p.CodigoBarras == codigo && (ignorarId == null || p.Id != ignorarId), ct);

    public Task<Produto?> BuscarPorCodigoBarrasAsync(CodigoBarras codigo, CancellationToken ct) =>
        ComVinculos.FirstOrDefaultAsync(p => p.CodigoBarras == codigo, ct);

    public void Adicionar(Produto produto) => db.Produtos.Add(produto);

    public Task SalvarAsync(CancellationToken ct) => db.SaveChangesAsync(ct);
}
