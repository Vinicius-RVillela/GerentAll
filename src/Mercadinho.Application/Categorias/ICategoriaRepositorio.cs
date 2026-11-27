using Mercadinho.Domain.Entities;

namespace Mercadinho.Application.Categorias;

/// <summary>
/// Acesso às categorias guardadas. A Application só conhece esta
/// interface; quem implementa com o banco é a Infrastructure.
/// </summary>
public interface ICategoriaRepositorio
{
    Task<List<Categoria>> ListarAsync(
        string? busca, bool incluirInativas, CancellationToken ct);

    Task<Categoria?> BuscarAsync(Guid id, CancellationToken ct);

    /// <summary>
    /// Existe outra categoria com este nome (fora a <paramref name="ignorarId"/>)?
    /// Maiúsculas não importam: "bebidas" e "Bebidas" são o mesmo nome.
    /// </summary>
    Task<bool> NomeEmUsoAsync(string nome, Guid? ignorarId, CancellationToken ct);

    void Adicionar(Categoria categoria);

    Task SalvarAsync(CancellationToken ct);
}
