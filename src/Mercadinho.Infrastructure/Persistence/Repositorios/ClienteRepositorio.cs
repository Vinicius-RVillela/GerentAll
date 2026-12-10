using Mercadinho.Application.Clientes;
using Mercadinho.Domain.Clientes;
using Mercadinho.Domain.ValueObjects;
using Microsoft.EntityFrameworkCore;

namespace Mercadinho.Infrastructure.Persistence.Repositorios;

public class ClienteRepositorio(AppDbContext db) : IClienteRepositorio
{
    public async Task<List<Cliente>> ListarAsync(string? busca, FiltroDeCliente filtro, CancellationToken ct)
    {
        IQueryable<Cliente> consulta = db.Clientes;

        consulta = filtro switch
        {
            FiltroDeCliente.Bloqueados => consulta.Where(c => c.Bloqueado),
            FiltroDeCliente.ComDesconto => consulta.Where(c => c.DescontoPercentual > 0),
            _ => consulta,
        };

        if (!string.IsNullOrWhiteSpace(busca))
        {
            var termo = busca.Trim();
            // CPF (com ou sem pontuação) acha só ele; 4 letras/números podem ser o código ou parte do nome.
            if (Cpf.TentarCriar(termo, out var cpf))
                consulta = consulta.Where(c => c.Cpf == cpf);
            else if (CodigoDeCliente.TentarCriar(termo, out var codigo))
                consulta = consulta.Where(c => c.Codigo == codigo || EF.Functions.Like(c.Nome, Busca.Contendo(termo)));
            else
                consulta = consulta.Where(c => EF.Functions.Like(c.Nome, Busca.Contendo(termo)));
        }

        return await consulta.OrderBy(c => c.Nome).ToListAsync(ct);
    }

    public Task<Cliente?> BuscarAsync(Guid id, CancellationToken ct) =>
        db.Clientes.FirstOrDefaultAsync(c => c.Id == id, ct);

    public Task<Cliente?> BuscarPorCodigoAsync(CodigoDeCliente codigo, CancellationToken ct) =>
        db.Clientes.FirstOrDefaultAsync(c => c.Codigo == codigo, ct);

    public Task<bool> CodigoEmUsoAsync(CodigoDeCliente codigo, CancellationToken ct) =>
        db.Clientes.AnyAsync(c => c.Codigo == codigo, ct);

    public Task<bool> CpfEmUsoAsync(Cpf cpf, Guid? ignorarId, CancellationToken ct) =>
        db.Clientes.AnyAsync(c => c.Cpf == cpf && (ignorarId == null || c.Id != ignorarId), ct);

    public void Adicionar(Cliente cliente) => db.Clientes.Add(cliente);
    public void Remover(Cliente cliente) => db.Clientes.Remove(cliente);

    public Task SalvarAsync(CancellationToken ct) => db.SaveChangesAsync(ct);
}
