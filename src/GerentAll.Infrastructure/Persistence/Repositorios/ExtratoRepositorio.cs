using GerentAll.Application.Clientes;
using GerentAll.Domain.Vendas;
using Microsoft.EntityFrameworkCore;

namespace GerentAll.Infrastructure.Persistence.Repositorios;

/// <summary>Leitura das vendas de um cliente para o extrato. Só leitura.</summary>
public class ExtratoRepositorio(AppDbContext db) : IExtratoRepositorio
{
    public async Task<List<VendaDoExtrato>> VendasDoClienteAsync(Guid clienteId, CancellationToken ct)
    {
        var vendas = await db.Vendas.AsNoTracking().Include(v => v.Pagamentos)
            .Where(v => v.ClienteId == clienteId && v.Status == StatusDaVenda.Finalizada)
            .ToListAsync(ct);
        return vendas.Select(v => new VendaDoExtrato(v.Id, v.Numero, v.FinalizadaEm ?? v.IniciadaEm, v.Total,
            v.Pagamentos.Select(p => new PagamentoDoExtrato(p.Forma, p.Valor - p.Troco)).ToList())).ToList();
    }
}
