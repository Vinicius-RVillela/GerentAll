using Mercadinho.Application.Categorias;
using Mercadinho.Domain.Entities;

namespace Mercadinho.Api.Tests.Categorias;

/// <summary>
/// Repositório falso, em memória. Compara nomes sem diferenciar
/// maiúsculas, imitando a collation utf8mb4_unicode_ci do MariaDB.
/// </summary>
public class CategoriaRepositorioEmMemoria : ICategoriaRepositorio
{
    private readonly List<Categoria> _dados = [];

    public Task<List<Categoria>> ListarAsync(
        string? busca, bool incluirInativas, CancellationToken ct)
    {
        var lista = _dados
            .Where(c => incluirInativas || c.Ativo)
            .Where(c => string.IsNullOrWhiteSpace(busca)
                        || c.Nome.Contains(busca.Trim(), StringComparison.OrdinalIgnoreCase))
            .OrderBy(c => c.Nome)
            .ToList();
        return Task.FromResult(lista);
    }

    public Task<Categoria?> BuscarAsync(Guid id, CancellationToken ct) =>
        Task.FromResult(_dados.FirstOrDefault(c => c.Id == id));

    public Task<bool> NomeEmUsoAsync(string nome, Guid? ignorarId, CancellationToken ct) =>
        Task.FromResult(_dados.Any(c =>
            string.Equals(c.Nome, nome, StringComparison.OrdinalIgnoreCase)
            && c.Id != ignorarId));

    public void Adicionar(Categoria categoria) => _dados.Add(categoria);

    public Task SalvarAsync(CancellationToken ct) => Task.CompletedTask;
}
