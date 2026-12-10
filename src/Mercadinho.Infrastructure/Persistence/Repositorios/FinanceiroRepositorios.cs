using Mercadinho.Application.Financeiro;
using Mercadinho.Application.Notas;
using Mercadinho.Domain.Financeiro;
using Mercadinho.Domain.Notas;
using Microsoft.EntityFrameworkCore;

namespace Mercadinho.Infrastructure.Persistence.Repositorios;

public class ContaAPagarRepositorio(AppDbContext db) : IContaAPagarRepositorio
{
    // Junta o nome do fornecedor e o número da nota numa consulta só.
    private IQueryable<ContaResumida> ComDados(IQueryable<ContaAPagar> contas) =>
        from c in contas
        join f in db.Fornecedores on c.FornecedorId equals f.Id into fs
        from f in fs.DefaultIfEmpty()
        join n in db.Notas on c.NotaEntradaId equals n.Id into ns
        from n in ns.DefaultIfEmpty()
        join p in db.Pedidos on c.PedidoCompraId equals p.Id into ps
        from p in ps.DefaultIfEmpty()
        select new ContaResumida(c, f == null ? null : f.NomeFantasia ?? f.RazaoSocial, n == null ? null : n.Numero,
            p == null ? null : p.Numero);

    public Task<ContaResumida?> BuscarAsync(Guid id, CancellationToken ct) =>
        ComDados(db.ContasAPagar.Include(c => c.Pagamentos).Where(c => c.Id == id)).FirstOrDefaultAsync(ct);

    public Task<List<ContaResumida>> ListarAsync(DateOnly? vencimentoDe, DateOnly? vencimentoAte, Guid? fornecedorId,
        Guid? notaEntradaId, bool? comSaldo, CancellationToken ct, Guid? pedidoCompraId = null)
    {
        var consulta = db.ContasAPagar.AsNoTracking().Include(c => c.Pagamentos).AsQueryable();
        if (pedidoCompraId is { } pid)
            consulta = consulta.Where(c => c.PedidoCompraId == pid);
        if (vencimentoDe is { } de)
            consulta = consulta.Where(c => c.Vencimento >= de);
        if (vencimentoAte is { } ate)
            consulta = consulta.Where(c => c.Vencimento <= ate);
        if (fornecedorId is { } fid)
            consulta = consulta.Where(c => c.FornecedorId == fid);
        if (notaEntradaId is { } nid)
            consulta = consulta.Where(c => c.NotaEntradaId == nid);
        if (comSaldo == true)
            consulta = consulta.Where(c => c.Valor > c.Pagamentos.Sum(p => p.Valor));
        else if (comSaldo == false)
            consulta = consulta.Where(c => c.Valor <= c.Pagamentos.Sum(p => p.Valor));
        // Pagas: as mais recentes primeiro, para o limite cortar as antigas, não as de agora.
        var ordenada = comSaldo == false
            ? consulta.OrderByDescending(c => c.Vencimento)
            : consulta.OrderBy(c => c.Vencimento);
        return ComDados(ordenada.Take(2000)).ToListAsync(ct);
    }

    public Task<List<ContaAPagar>> DaNotaAsync(Guid notaEntradaId, CancellationToken ct) =>
        db.ContasAPagar.Include(c => c.Pagamentos).Where(c => c.NotaEntradaId == notaEntradaId).ToListAsync(ct);

    public Task<List<ContaAPagar>> DoPedidoAsync(Guid pedidoCompraId, CancellationToken ct) =>
        db.ContasAPagar.Include(c => c.Pagamentos).Where(c => c.PedidoCompraId == pedidoCompraId).ToListAsync(ct);

    public void Adicionar(ContaAPagar conta) => db.ContasAPagar.Add(conta);

    public void Remover(ContaAPagar conta) => db.ContasAPagar.Remove(conta);

    public Task SalvarAsync(CancellationToken ct) => db.SaveChangesAsync(ct);
}

public class DevolucaoRepositorio(AppDbContext db) : IDevolucaoRepositorio
{
    private IQueryable<DevolucaoCompleta> ComDados(IQueryable<Devolucao> devolucoes) =>
        from d in devolucoes
        join n in db.Notas on d.NotaEntradaId equals n.Id
        join f in db.Fornecedores on d.FornecedorId equals f.Id
        select new DevolucaoCompleta(d, n, f);

    public Task<DevolucaoCompleta?> BuscarAsync(Guid id, CancellationToken ct) =>
        ComDados(db.Devolucoes.Include(d => d.Itens).Where(d => d.Id == id)).FirstOrDefaultAsync(ct);

    public Task<List<DevolucaoCompleta>> ListarAsync(StatusDaDevolucao? status, Guid? notaEntradaId, CancellationToken ct)
    {
        var consulta = db.Devolucoes.AsNoTracking().Include(d => d.Itens).AsQueryable();
        if (status is { } s)
            consulta = consulta.Where(d => d.Status == s);
        if (notaEntradaId is { } nid)
            consulta = consulta.Where(d => d.NotaEntradaId == nid);
        return ComDados(consulta.OrderByDescending(d => d.CriadaEm).Take(500)).AsNoTracking().ToListAsync(ct);
    }

    public void Adicionar(Devolucao devolucao) => db.Devolucoes.Add(devolucao);

    public Task SalvarAsync(CancellationToken ct) => db.SaveChangesAsync(ct);
}
