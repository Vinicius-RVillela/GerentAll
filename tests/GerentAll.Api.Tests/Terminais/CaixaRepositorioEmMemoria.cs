using GerentAll.Application.Terminais;

namespace GerentAll.Api.Tests.Terminais;

/// <summary>Os caixas de mentira. Começa com o "Caixa 1", como a loja recém-instalada.</summary>
public class CaixaRepositorioEmMemoria : ICaixaRepositorio
{
    public readonly List<CaixaDto> Dados = [new CaixaDto(1, "Caixa 1", true, false, 0)];

    public Task<List<CaixaDto>> ListarAsync(CancellationToken ct) => Task.FromResult(Dados.OrderBy(c => c.Id).ToList());

    public Task<CaixaDto?> BuscarAsync(byte id, CancellationToken ct) => Task.FromResult(Dados.FirstOrDefault(c => c.Id == id));

    public Task<bool> NomeEmUsoAsync(string nome, byte? ignorarId, CancellationToken ct) =>
        Task.FromResult(Dados.Any(c => c.Id != ignorarId && string.Equals(c.Nome, nome, StringComparison.OrdinalIgnoreCase)));

    public Task<byte> CriarAsync(string nome, CancellationToken ct)
    {
        var id = (byte)(Dados.Max(c => c.Id) + 1);
        Dados.Add(new CaixaDto(id, nome, true, false, 0));
        return Task.FromResult(id);
    }

    public Task RenomearAsync(byte id, string nome, CancellationToken ct)
    {
        Trocar(id, c => c with { Nome = nome });
        return Task.CompletedTask;
    }

    public Task DefinirAtivoAsync(byte id, bool ativo, CancellationToken ct)
    {
        Trocar(id, c => c with { Ativo = ativo });
        return Task.CompletedTask;
    }

    /// <summary>O que o banco calcula (turno aberto e terminais ativos), para os testes ajustarem.</summary>
    public void Situacao(byte id, bool aberto, int terminais) => Trocar(id, c => c with { Aberto = aberto, Terminais = terminais });

    private void Trocar(byte id, Func<CaixaDto, CaixaDto> mudanca)
    {
        var i = Dados.FindIndex(c => c.Id == id);
        Dados[i] = mudanca(Dados[i]);
    }
}
