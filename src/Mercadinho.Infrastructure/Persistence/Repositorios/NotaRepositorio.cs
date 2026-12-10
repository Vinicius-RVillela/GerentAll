using Mercadinho.Application.Comum;
using Mercadinho.Application.Notas;
using Mercadinho.Domain.Notas;
using Mercadinho.Domain.ValueObjects;
using Microsoft.EntityFrameworkCore;

namespace Mercadinho.Infrastructure.Persistence.Repositorios;

public class NotaRepositorio(AppDbContext db) : INotaRepositorio
{
    public Task<NotaDeEntrada?> BuscarPorChaveAsync(string chave, CancellationToken ct) =>
        ChaveDeAcesso.TentarCriar(chave, out var c)
            ? db.Notas.FirstOrDefaultAsync(n => n.ChaveAcesso == c, ct)
            : Task.FromResult<NotaDeEntrada?>(null);

    public Task<NotaDeEntrada?> BuscarAsync(Guid id, CancellationToken ct) =>
        db.Notas.Include(n => n.Itens).Include(n => n.Fornecedor).FirstOrDefaultAsync(n => n.Id == id, ct);

    public async Task<List<NotaResumida>> ListarAsync(StatusDaNota? status, CancellationToken ct, Guid? fornecedorId = null)
    {
        var consulta = db.Notas.AsNoTracking().Include(n => n.Fornecedor).AsQueryable();
        if (status is { } s)
            consulta = consulta.Where(n => n.Status == s);
        if (fornecedorId is { } fid)
            consulta = consulta.Where(n => n.FornecedorId == fid);
        // Os itens não vêm: a lista só mostra quantos são (um COUNT no banco).
        var lista = await consulta.OrderByDescending(n => n.ImportadaEm).Take(500)
            .Select(n => new { Nota = n, Itens = n.Itens.Count() })
            .ToListAsync(ct);
        return lista.Select(x => new NotaResumida(x.Nota, x.Itens)).ToList();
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

    // Os erros do banco (trigger, índice único) o AppDbContext já traduz.
    public Task SalvarAsync(CancellationToken ct) => db.SaveChangesAsync(ct);
}
