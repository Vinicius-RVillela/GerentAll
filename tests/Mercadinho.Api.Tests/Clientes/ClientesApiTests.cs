using System.Net;
using System.Net.Http.Json;
using Mercadinho.Application.Clientes;
using Mercadinho.Domain.Clientes;
using Mercadinho.Domain.Entities;
using Mercadinho.Domain.Enums;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.AspNetCore.TestHost;
using Microsoft.Extensions.DependencyInjection;

namespace Mercadinho.Api.Tests.Clientes;

public class ClientesApiTests : IDisposable
{
    private readonly ApiFactory _factory = new();
    private readonly WebApplicationFactory<Program> _app;
    private readonly HttpClient _gestao;
    private readonly HttpClient _operador;
    private readonly ClienteRepositorioEmMemoria _clientes = new();

    private static readonly EnderecoDto Endereco =
        new("01001-000", "Praça da Sé", "100", "Apto 12", "Sé", "São Paulo", "sp");

    public ClientesApiTests()
    {
        _app = _factory.WithWebHostBuilder(b => b.ConfigureTestServices(s =>
            s.AddSingleton<IClienteRepositorio>(_clientes)));
        _gestao = _app.CreateClient();
        _gestao.DefaultRequestHeaders.Authorization = ApiFactory.CabecalhoDeAdmin(_app.Services);
        _operador = _app.CreateClient();
        _operador.DefaultRequestHeaders.Authorization = ApiFactory.Cabecalho(_app.Services,
            new Usuario("Operador de teste", "operador@teste.local", "hash-qualquer", Perfil.Operador));
    }

    public void Dispose()
    {
        _gestao.Dispose();
        _operador.Dispose();
        _factory.Dispose();
    }

    private async Task<ClienteDto> Criar(SalvarClienteRequest dados)
    {
        var r = await _gestao.PostAsJsonAsync("/api/clientes", dados);
        Assert.Equal(HttpStatusCode.Created, r.StatusCode);
        return (await r.Content.ReadFromJsonAsync<ClienteDto>())!;
    }

    private static async Task<string?> Detalhe(HttpResponseMessage r) =>
        (await r.Content.ReadFromJsonAsync<ProblemDetails>())?.Detail;

    [Fact]
    public async Task Cadastro_sorteia_o_codigo_e_acha_por_ele()
    {
        var maria = await Criar(new SalvarClienteRequest("  Maria da Silva ", "529.982.247-25", Endereco,
            DescontoPercentual: 10));

        Assert.True(CodigoDeCliente.TentarCriar(maria.Codigo, out _), maria.Codigo);
        Assert.Equal("Maria da Silva", maria.Nome);
        Assert.Equal("529.982.247-25", maria.Cpf);
        Assert.Equal("São Paulo/SP", maria.Cidade);
        Assert.Equal(new EnderecoDto("01001000", "Praça da Sé", "100", "Apto 12", "Sé", "São Paulo", "SP"), maria.Endereco);
        Assert.Equal(10, maria.DescontoPercentual);
        Assert.False(maria.Bloqueado);

        var peloCodigo = await _gestao.GetFromJsonAsync<ClienteDto>($"/api/clientes/codigo/{maria.Codigo.ToLowerInvariant()}");
        Assert.Equal(maria.Id, peloCodigo!.Id);
        Assert.Equal(HttpStatusCode.NotFound, (await _gestao.GetAsync("/api/clientes/codigo/ZZZZ")).StatusCode);

        foreach (var busca in new[] { "silva", maria.Codigo, "52998224725" })
            Assert.Equal(maria.Id, Assert.Single((await _gestao.GetFromJsonAsync<List<ClienteDto>>($"/api/clientes?busca={busca}"))!).Id);
    }

    [Fact]
    public async Task Sem_cpf_e_cpf_que_nao_se_repete()
    {
        var semCpf = await Criar(new SalvarClienteRequest("João", null, Endereco));
        Assert.Null(semCpf.Cpf);
        await Criar(new SalvarClienteRequest("Ana", "52998224725", Endereco));

        var repetido = await _gestao.PostAsJsonAsync("/api/clientes", new SalvarClienteRequest("Outra Ana", "529.982.247-25", Endereco));
        Assert.Equal(HttpStatusCode.Conflict, repetido.StatusCode);
        Assert.Equal("Já existe um cliente com o CPF 529.982.247-25.", await Detalhe(repetido));
    }

    [Theory]
    [InlineData("123.456.789-00", "CPF inválido.")]
    [InlineData(null, "O CEP precisa ter 8 números.", "0100-100")]
    [InlineData(null, "UF inválida.", null, "XX")]
    public async Task Recusa_dados_invalidos(string? cpf, string erro, string? cep = null, string? uf = null)
    {
        var endereco = Endereco with { Cep = cep ?? Endereco.Cep, Uf = uf ?? Endereco.Uf };
        var r = await _gestao.PostAsJsonAsync("/api/clientes", new SalvarClienteRequest("Pedro", cpf, endereco));
        Assert.Equal(HttpStatusCode.BadRequest, r.StatusCode);
        Assert.Equal(erro, await Detalhe(r));
    }

    [Fact]
    public async Task Bloqueio_exige_motivo_e_desconto_personalizado()
    {
        var semMotivo = await _gestao.PostAsJsonAsync("/api/clientes",
            new SalvarClienteRequest("Carlos", null, Endereco, Bloqueado: true, MotivoBloqueio: "  "));
        Assert.Equal("Diga o motivo do bloqueio.", await Detalhe(semMotivo));
        var descontoDemais = await _gestao.PostAsJsonAsync("/api/clientes",
            new SalvarClienteRequest("Carlos", null, Endereco, DescontoPercentual: 100));
        Assert.Equal(HttpStatusCode.BadRequest, descontoDemais.StatusCode);

        var carlos = await Criar(new SalvarClienteRequest("Carlos", null, Endereco, true, "Cheque devolvido", 12.5m));
        Assert.True(carlos.Bloqueado);
        Assert.Equal(12.5m, carlos.DescontoPercentual);
        Assert.Single((await _gestao.GetFromJsonAsync<List<ClienteDto>>("/api/clientes?filtro=Bloqueados"))!);

        // Liberado: o motivo some, e o código não muda.
        var r = await _gestao.PutAsJsonAsync($"/api/clientes/{carlos.Id}",
            new SalvarClienteRequest("Carlos Souza", null, Endereco, false, "Cheque devolvido", 0));
        var liberado = (await r.Content.ReadFromJsonAsync<ClienteDto>())!;
        Assert.False(liberado.Bloqueado);
        Assert.Null(liberado.MotivoBloqueio);
        Assert.Equal(carlos.Codigo, liberado.Codigo);
        Assert.Empty((await _gestao.GetFromJsonAsync<List<ClienteDto>>("/api/clientes?filtro=Bloqueados"))!);
    }

    [Fact]
    public async Task Operador_ve_so_o_necessario_e_nao_cadastra()
    {
        var maria = await Criar(new SalvarClienteRequest("Maria", "52998224725", Endereco, true, "Conta em aberto", 15));

        var vista = Assert.Single((await _operador.GetFromJsonAsync<List<ClienteDto>>("/api/clientes"))!);
        Assert.Equal("***.982.247-**", vista.Cpf);
        Assert.Null(vista.Endereco);
        Assert.Null(vista.MotivoBloqueio);
        Assert.True(vista.Bloqueado);
        Assert.Equal(15, vista.DescontoPercentual);
        Assert.Equal(maria.Codigo, vista.Codigo);
        Assert.Null((await _operador.GetFromJsonAsync<ClienteDto>($"/api/clientes/codigo/{maria.Codigo}"))!.Endereco);

        Assert.Equal(HttpStatusCode.Forbidden,
            (await _operador.PostAsJsonAsync("/api/clientes", new SalvarClienteRequest("X", null, Endereco))).StatusCode);
    }

    [Fact]
    public async Task Apagar_tira_o_cliente_do_cadastro()
    {
        var joao = await Criar(new SalvarClienteRequest("João", null, Endereco));

        Assert.Equal(HttpStatusCode.NoContent, (await _gestao.DeleteAsync($"/api/clientes/{joao.Id}")).StatusCode);
        Assert.Equal(HttpStatusCode.NotFound, (await _gestao.GetAsync($"/api/clientes/{joao.Id}")).StatusCode);
    }
}
