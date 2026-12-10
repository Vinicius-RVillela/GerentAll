using Mercadinho.Application.Fornecedores;
using Mercadinho.Domain.Entities;
using Mercadinho.Domain.ValueObjects;
using Microsoft.EntityFrameworkCore;

namespace Mercadinho.Infrastructure.Persistence.Repositorios;

public class FornecedorRepositorio(AppDbContext db) : IFornecedorRepositorio
{
    public async Task<List<Fornecedor>> ListarAsync(
        string? busca, bool incluirInativos, CancellationToken ct)
    {
        IQueryable<Fornecedor> consulta = db.Fornecedores;

        if (!incluirInativos)
            consulta = consulta.Where(f => f.Ativo);

        if (!string.IsNullOrWhiteSpace(busca))
        {
            var termo = busca.Trim();
            // Busca por CNPJ ou CPF (com ou sem pontuação), pelo código ou por parte do nome.
            if (Cnpj.TentarCriar(termo, out var cnpj))
                consulta = consulta.Where(f => f.Cnpj == cnpj);
            else if (Cpf.TentarCriar(termo, out var cpf))
                consulta = consulta.Where(f => f.Cpf == cpf);
            else if (int.TryParse(termo, out var codigo))
                consulta = consulta.Where(f => f.Codigo == codigo || EF.Functions.Like(f.RazaoSocial, Busca.Contendo(termo)));
            else
                consulta = consulta.Where(f =>
                    EF.Functions.Like(f.RazaoSocial, Busca.Contendo(termo))
                    || (f.NomeFantasia != null && EF.Functions.Like(f.NomeFantasia, Busca.Contendo(termo))));
        }

        return await consulta.OrderBy(f => f.RazaoSocial).ToListAsync(ct);
    }

    public Task<Fornecedor?> BuscarAsync(Guid id, CancellationToken ct) =>
        db.Fornecedores.FirstOrDefaultAsync(f => f.Id == id, ct);

    public Task<Fornecedor?> BuscarPorDocumentoAsync(string documento, CancellationToken ct) =>
        Cnpj.TentarCriar(documento, out var cnpj) ? db.Fornecedores.FirstOrDefaultAsync(f => f.Cnpj == cnpj, ct)
        : Cpf.TentarCriar(documento, out var cpf) ? db.Fornecedores.FirstOrDefaultAsync(f => f.Cpf == cpf, ct)
        : Task.FromResult<Fornecedor?>(null);

    public Task<bool> CnpjEmUsoAsync(Cnpj cnpj, Guid? ignorarId, CancellationToken ct) =>
        db.Fornecedores.AnyAsync(
            f => f.Cnpj == cnpj && (ignorarId == null || f.Id != ignorarId), ct);

    public Task<bool> CpfEmUsoAsync(Cpf cpf, Guid? ignorarId, CancellationToken ct) =>
        db.Fornecedores.AnyAsync(
            f => f.Cpf == cpf && (ignorarId == null || f.Id != ignorarId), ct);

    public void Adicionar(Fornecedor fornecedor) => db.Fornecedores.Add(fornecedor);

    public Task<bool> TemNotasAsync(Guid id, CancellationToken ct) =>
        db.Notas.AnyAsync(n => n.FornecedorId == id, ct);

    public Task<bool> TemContasAsync(Guid id, CancellationToken ct) =>
        db.ContasAPagar.AnyAsync(c => c.FornecedorId == id, ct);

    public async Task ApagarAsync(Fornecedor fornecedor, CancellationToken ct)
    {
        // Pelo EF, não pelo ON DELETE: assim o trigger registra no histórico de cada produto.
        foreach (var produto in await db.Produtos.Where(p => p.FornecedorId == fornecedor.Id).ToListAsync(ct))
            produto.DefinirFornecedor(null);
        db.Fornecedores.Remove(fornecedor);
    }

    public Task SalvarAsync(CancellationToken ct) => db.SaveChangesAsync(ct);
}
