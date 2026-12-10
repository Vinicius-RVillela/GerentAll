using Mercadinho.Application.Fornecedores;
using Mercadinho.Domain.Entities;
using Mercadinho.Domain.ValueObjects;

namespace Mercadinho.Api.Tests.Fornecedores;

/// <summary>
/// Repositório falso, em memória: testa a API inteira (rotas, validação,
/// códigos HTTP) sem precisar do MariaDB.
/// </summary>
public class FornecedorRepositorioEmMemoria : IFornecedorRepositorio
{
    private readonly List<Fornecedor> _dados = [];

    public Task<List<Fornecedor>> ListarAsync(
        string? busca, bool incluirInativos, CancellationToken ct)
    {
        var lista = _dados
            .Where(f => incluirInativos || f.Ativo)
            .Where(f => string.IsNullOrWhiteSpace(busca)
                        || f.RazaoSocial.Contains(busca, StringComparison.OrdinalIgnoreCase)
                        || f.Documento == busca
                        || f.Codigo.ToString() == busca)
            .OrderBy(f => f.RazaoSocial)
            .ToList();
        return Task.FromResult(lista);
    }

    public Task<Fornecedor?> BuscarAsync(Guid id, CancellationToken ct) =>
        Task.FromResult(_dados.FirstOrDefault(f => f.Id == id));

    public Task<Fornecedor?> BuscarPorDocumentoAsync(string documento, CancellationToken ct) =>
        Task.FromResult(_dados.FirstOrDefault(f => f.Documento == documento));

    public Task<bool> CnpjEmUsoAsync(Cnpj cnpj, Guid? ignorarId, CancellationToken ct) =>
        Task.FromResult(_dados.Any(f => f.Cnpj == cnpj && f.Id != ignorarId));

    public Task<bool> CpfEmUsoAsync(Cpf cpf, Guid? ignorarId, CancellationToken ct) =>
        Task.FromResult(_dados.Any(f => f.Cpf == cpf && f.Id != ignorarId));

    // Imita o AUTO_INCREMENT da coluna codigo.
    public void Adicionar(Fornecedor fornecedor)
    {
        Sequencia.Dar(fornecedor, _dados.Count + 1);
        _dados.Add(fornecedor);
    }

    public HashSet<Guid> ComNotas { get; } = [];

    public Task<bool> TemNotasAsync(Guid id, CancellationToken ct) => Task.FromResult(ComNotas.Contains(id));

    public HashSet<Guid> ComContas { get; } = [];

    public Task<bool> TemContasAsync(Guid id, CancellationToken ct) => Task.FromResult(ComContas.Contains(id));

    public Task ApagarAsync(Fornecedor fornecedor, CancellationToken ct)
    {
        _dados.Remove(fornecedor);
        return Task.CompletedTask;
    }

    public Task SalvarAsync(CancellationToken ct) => Task.CompletedTask;
}
