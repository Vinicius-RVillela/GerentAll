using GerentAll.Application.Unidades;
using GerentAll.Domain.Enums;

namespace GerentAll.Api.Tests.Unidades;

/// <summary>Tabela unidade de mentira: começa com as do sistema, como o banco.</summary>
public class UnidadeRepositorioEmMemoria : IUnidadeRepositorio
{
    public List<Unidade> Linhas { get; } = [.. Unidade.DoSistemaTodas];
    public Dictionary<byte, int> Uso { get; } = [];

    public Task<List<Unidade>> ListarAsync(CancellationToken ct) => Task.FromResult(Linhas.ToList());
    public Task<Dictionary<byte, int>> ProdutosPorUnidadeAsync(CancellationToken ct) => Task.FromResult(new Dictionary<byte, int>(Uso));

    public Task AdicionarAsync(Unidade unidade, CancellationToken ct)
    {
        Linhas.Add(unidade);
        return Task.CompletedTask;
    }

    public Task AtualizarAsync(Unidade unidade, CancellationToken ct)
    {
        Linhas[Linhas.FindIndex(u => u.Id == unidade.Id)] = unidade;
        return Task.CompletedTask;
    }

    public Task RemoverAsync(byte id, CancellationToken ct)
    {
        Linhas.RemoveAll(u => u.Id == id);
        return Task.CompletedTask;
    }
}
