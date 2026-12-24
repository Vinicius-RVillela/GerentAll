using GerentAll.Application.Clientes;
using GerentAll.Domain.Vendas;
using Microsoft.EntityFrameworkCore;

namespace GerentAll.Infrastructure.Persistence.Repositorios;

/// <summary>Leitura das vendas de um cliente para o extrato. Só leitura.</summary>
public class ExtratoRepositorio(AppDbContext db) : IExtratoRepositorio
{
    public Task<List<AbatimentoDoExtrato>> AbatimentosDoClienteAsync(Guid clienteId, CancellationToken ct) =>
        (from d in db.DevolucoesDeCliente.AsNoTracking()
         join c in db.ContasAReceber.AsNoTracking() on (Guid?)d.VendaId equals c.VendaId
         join v in db.Vendas.AsNoTracking() on d.VendaId equals v.Id
         where c.ClienteId == clienteId && d.AbatidoNoFiado > 0
         select new AbatimentoDoExtrato(d.Numero, v.Numero, d.OcorridaEm, d.AbatidoNoFiado)).ToListAsync(ct);

    public async Task<List<VendaDoExtrato>> VendasDoClienteAsync(Guid clienteId, CancellationToken ct)
    {
        var vendas = await db.Vendas.AsNoTracking().Include(v => v.Pagamentos)
            .Where(v => v.ClienteId == clienteId && v.Status == StatusDaVenda.Finalizada)
            .ToListAsync(ct);
        return vendas.Select(v => new VendaDoExtrato(v.Id, v.Numero, v.FinalizadaEm ?? v.IniciadaEm, v.Total,
            v.Pagamentos.Select(p => new PagamentoDoExtrato(p.Forma, p.Valor - p.Troco)).ToList())).ToList();
    }
}
