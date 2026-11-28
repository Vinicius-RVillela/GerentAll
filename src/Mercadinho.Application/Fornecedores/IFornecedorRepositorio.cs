using Mercadinho.Domain.Entities;
using Mercadinho.Domain.ValueObjects;

namespace Mercadinho.Application.Fornecedores;

/// <summary>
/// Acesso aos fornecedores guardados. A Application só conhece esta
/// interface; quem implementa com o banco é a Infrastructure.
/// </summary>
public interface IFornecedorRepositorio
{
    Task<List<Fornecedor>> ListarAsync(
        string? busca, bool incluirInativos, CancellationToken ct);

    Task<Fornecedor?> BuscarAsync(Guid id, CancellationToken ct);

    /// <summary>Existe outro fornecedor com este CNPJ (fora o <paramref name="ignorarId"/>)?</summary>
    Task<bool> CnpjEmUsoAsync(Cnpj cnpj, Guid? ignorarId, CancellationToken ct);

    Task<bool> CpfEmUsoAsync(Cpf cpf, Guid? ignorarId, CancellationToken ct);

    void Adicionar(Fornecedor fornecedor);

    Task SalvarAsync(CancellationToken ct);
}
