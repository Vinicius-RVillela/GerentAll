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

    /// <summary>Pelo CNPJ ou CPF, só os dígitos (e as letras do CNPJ novo).</summary>
    Task<Fornecedor?> BuscarPorDocumentoAsync(string documento, CancellationToken ct);

    /// <summary>Existe outro fornecedor com este CNPJ (fora o <paramref name="ignorarId"/>)?</summary>
    Task<bool> CnpjEmUsoAsync(Cnpj cnpj, Guid? ignorarId, CancellationToken ct);

    Task<bool> CpfEmUsoAsync(Cpf cpf, Guid? ignorarId, CancellationToken ct);

    void Adicionar(Fornecedor fornecedor);

    /// <summary>Alguma nota de compra dele já foi importada?</summary>
    Task<bool> TemNotasAsync(Guid id, CancellationToken ct);

    /// <summary>Tem conta a pagar lançada para ele (mesmo à mão, sem nota)?</summary>
    Task<bool> TemContasAsync(Guid id, CancellationToken ct);

    /// <summary>Marca para apagar no próximo SalvarAsync, tirando-o dos produtos que o tinham.</summary>
    Task ApagarAsync(Fornecedor fornecedor, CancellationToken ct);

    Task SalvarAsync(CancellationToken ct);
}
