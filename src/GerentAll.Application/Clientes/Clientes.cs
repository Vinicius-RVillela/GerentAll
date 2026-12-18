using System.Text.Json.Serialization;
using GerentAll.Domain.Clientes;
using GerentAll.Domain.ValueObjects;

namespace GerentAll.Application.Clientes;

public record EnderecoDto(
    string Cep,
    string Logradouro,
    string Numero,
    string? Complemento,
    string Bairro,
    string Municipio,
    string Uf)
{
    public static EnderecoDto De(Endereco e) =>
        new(e.Cep, e.Logradouro, e.Numero, e.Complemento, e.Bairro, e.Municipio, e.Uf);

    public Endereco ParaDominio() => Endereco.Criar(Cep, Logradouro, Numero, Complemento, Bairro, Municipio, Uf);
}

/// <summary>
/// O que a API devolve sobre um cliente. Para o Operador vai só o que ele usa
/// no balcão (<see cref="ParaConsulta"/>): sem endereço, sem o motivo do
/// bloqueio e com o CPF mascarado (LGPD, art. 6º, III: só o necessário).
/// </summary>
public record ClienteDto(
    Guid Id,
    string Codigo,
    string Nome,
    // 123.456.789-09 para a Gestão; ***.456.789-** para o Operador.
    string? Cpf,
    // Cidade/UF: aparece para todos, ajuda a distinguir clientes com o mesmo nome.
    string Cidade,
    EnderecoDto? Endereco,
    bool Bloqueado,
    string? MotivoBloqueio,
    decimal DescontoPercentual,
    DateTime CriadoEm,
    bool FiadoLiberado = false,
    decimal LimiteDeCredito = 0m,
    int PrazoDias = Cliente.PrazoPadraoDoFiado,
    bool FiadoSuspenso = false)
{
    public static ClienteDto De(Cliente c) => new(
        c.Id, c.Codigo.Valor, c.Nome, c.Cpf?.Formatado, $"{c.Endereco.Municipio}/{c.Endereco.Uf}",
        EnderecoDto.De(c.Endereco), c.Bloqueado, c.MotivoBloqueio, c.DescontoPercentual, c.CriadoEm,
        c.FiadoLiberado, c.LimiteDeCredito, c.PrazoDias, c.FiadoSuspensoEm is not null);

    public ClienteDto ParaConsulta() =>
        this with { Cpf = Mascarar(Cpf), Endereco = null, MotivoBloqueio = null, LimiteDeCredito = 0m };

    // 123.456.789-09 → ***.456.789-**: dá para conferir com o documento sem expor o número todo.
    private static string? Mascarar(string? cpf) => cpf is { Length: 14 } ? $"***{cpf[3..11]}-**" : cpf;
}

/// <summary>Dados para cadastrar ou alterar um cliente. O código não vem: quem sorteia é a API.</summary>
public record SalvarClienteRequest(
    string Nome,
    string? Cpf,
    EnderecoDto Endereco,
    bool Bloqueado = false,
    string? MotivoBloqueio = null,
    decimal DescontoPercentual = 0,
    // Null mantém o que está guardado (clientes que ainda não mandam o fiado).
    bool? FiadoLiberado = null,
    decimal? LimiteDeCredito = null,
    int? PrazoDias = null);

[JsonConverter(typeof(JsonStringEnumConverter<FiltroDeCliente>))]
public enum FiltroDeCliente { Todos, Bloqueados, ComDesconto }

public interface IClienteRepositorio
{
    /// <summary>Busca por parte do nome, pelo código (K7QM) ou pelo CPF.</summary>
    Task<List<Cliente>> ListarAsync(string? busca, FiltroDeCliente filtro, CancellationToken ct);

    Task<Cliente?> BuscarAsync(Guid id, CancellationToken ct);
    Task<Cliente?> BuscarPorCodigoAsync(CodigoDeCliente codigo, CancellationToken ct);
    Task<bool> CodigoEmUsoAsync(CodigoDeCliente codigo, CancellationToken ct);

    /// <summary>Existe outro cliente com este CPF (fora o <paramref name="ignorarId"/>)?</summary>
    Task<bool> CpfEmUsoAsync(Cpf cpf, Guid? ignorarId, CancellationToken ct);

    void Adicionar(Cliente cliente);
    void Remover(Cliente cliente);
    Task SalvarAsync(CancellationToken ct);
}
