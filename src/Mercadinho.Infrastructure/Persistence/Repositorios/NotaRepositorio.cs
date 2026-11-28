using Mercadinho.Application.Comum;
using Mercadinho.Application.Notas;
using Mercadinho.Domain.Notas;
using Mercadinho.Domain.ValueObjects;
using Microsoft.EntityFrameworkCore;
using MySql.Data.MySqlClient;

namespace Mercadinho.Infrastructure.Persistence.Repositorios;

public class NotaRepositorio(AppDbContext db) : INotaRepositorio
{
    public Task<NotaDeEntrada?> BuscarPorChaveAsync(string chave, CancellationToken ct) =>
        ChaveDeAcesso.TentarCriar(chave, out var c)
            ? db.Notas.FirstOrDefaultAsync(n => n.ChaveAcesso == c, ct)
            : Task.FromResult<NotaDeEntrada?>(null);

    public Task<NotaDeEntrada?> BuscarAsync(Guid id, CancellationToken ct) =>
        db.Notas.Include(n => n.Itens).Include(n => n.Fornecedor).FirstOrDefaultAsync(n => n.Id == id, ct);

    public Task<List<NotaDeEntrada>> ListarAsync(StatusDaNota? status, CancellationToken ct)
    {
        var consulta = db.Notas.Include(n => n.Itens).Include(n => n.Fornecedor).AsQueryable();
        if (status is { } s)
            consulta = consulta.Where(n => n.Status == s);
        return consulta.OrderByDescending(n => n.ImportadaEm).Take(500).ToListAsync(ct);
    }

    public async Task<VinculoAnterior?> UltimoVinculoAsync(Guid fornecedorId, string codigoFornecedor, CancellationToken ct)
    {
        var item = await (from i in db.Set<ItemDaNota>()
                          join n in db.Notas on i.NotaEntradaId equals n.Id
                          where n.FornecedorId == fornecedorId && i.CodigoFornecedor == codigoFornecedor && i.ProdutoId != null
                          orderby n.ImportadaEm descending
                          select new { i.ProdutoId, i.FatorConversao, i.UnidadeComercial }).FirstOrDefaultAsync(ct);
        return item is null ? null : new VinculoAnterior(item.ProdutoId!.Value, item.FatorConversao, item.UnidadeComercial);
    }

    public void Adicionar(NotaDeEntrada nota) => db.Notas.Add(nota);

    public async Task SalvarAsync(CancellationToken ct)
    {
        try
        {
            await db.SaveChangesAsync(ct);
        }
        catch (DbUpdateException e) when (e.InnerException is MySqlException { SqlState: "45000" } regra)
        {
            throw new RegraDoBancoException(regra.Message);
        }
        catch (DbUpdateException e) when (e.InnerException is MySqlException { Number: 1062 } duplicado
                                          && duplicado.Message.Contains("uq_nota_chave"))
        {
            throw new ConflitoException("Esta nota já foi importada.");
        }
    }
}
