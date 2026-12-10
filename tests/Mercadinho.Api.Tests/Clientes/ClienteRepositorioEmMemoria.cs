using Mercadinho.Application.Clientes;
using Mercadinho.Domain.Clientes;
using Mercadinho.Domain.ValueObjects;

namespace Mercadinho.Api.Tests.Clientes;

/// <summary>Repositório falso, em memória: testa a API inteira sem o MariaDB.</summary>
public class ClienteRepositorioEmMemoria : IClienteRepositorio
{
    public readonly List<Cliente> Dados = [];

    /// <summary>Códigos que o "banco" diz estarem ocupados (para testar o sorteio de novo).</summary>
    public readonly HashSet<string> CodigosOcupados = [];

    public Task<List<Cliente>> ListarAsync(string? busca, FiltroDeCliente filtro, CancellationToken ct)
    {
        var termo = busca?.Trim();
        var cpf = Cpf.TentarCriar(termo, out var c) ? c : (Cpf?)null;
        var codigo = CodigoDeCliente.TentarCriar(termo, out var k) ? k : (CodigoDeCliente?)null;
        return Task.FromResult(Dados
            .Where(x => filtro switch
            {
                FiltroDeCliente.Bloqueados => x.Bloqueado,
                FiltroDeCliente.ComDesconto => x.DescontoPercentual > 0,
                _ => true,
            })
            .Where(x => string.IsNullOrEmpty(termo)
                        || (cpf is not null ? x.Cpf == cpf
                            : x.Codigo == codigo || x.Nome.Contains(termo, StringComparison.OrdinalIgnoreCase)))
            .OrderBy(x => x.Nome)
            .ToList());
    }

    public Task<Cliente?> BuscarAsync(Guid id, CancellationToken ct) =>
        Task.FromResult(Dados.FirstOrDefault(x => x.Id == id));

    public Task<Cliente?> BuscarPorCodigoAsync(CodigoDeCliente codigo, CancellationToken ct) =>
        Task.FromResult(Dados.FirstOrDefault(x => x.Codigo == codigo));

    public Task<bool> CodigoEmUsoAsync(CodigoDeCliente codigo, CancellationToken ct) =>
        Task.FromResult(CodigosOcupados.Contains(codigo.Valor) || Dados.Any(x => x.Codigo == codigo));

    public Task<bool> CpfEmUsoAsync(Cpf cpf, Guid? ignorarId, CancellationToken ct) =>
        Task.FromResult(Dados.Any(x => x.Cpf == cpf && x.Id != ignorarId));

    public void Adicionar(Cliente cliente) => Dados.Add(cliente);
    public void Remover(Cliente cliente) => Dados.Remove(cliente);
    public Task SalvarAsync(CancellationToken ct) => Task.CompletedTask;
}
