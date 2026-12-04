using System.Net;
using System.Net.Http.Json;
using Mercadinho.Application.Autenticacao;
using Mercadinho.Application.Usuarios;
using Mercadinho.Domain.Entities;
using Mercadinho.Domain.Enums;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.Extensions.DependencyInjection;

namespace Mercadinho.Api.Tests.Autenticacao;

public class UsuariosApiTests : IDisposable
{
    private const string Rota = "/api/usuarios";
    private readonly ApiFactory _factory = new();
    private readonly HttpClient _admin;

    public UsuariosApiTests()
    {
        _admin = _factory.CreateClient();
        _admin.DefaultRequestHeaders.Authorization = ApiFactory.CabecalhoDeAdmin(_factory.Services);
    }

    public void Dispose()
    {
        _admin.Dispose();
        _factory.Dispose();
    }

    private UsuarioRepositorioEmMemoria Repositorio =>
        (UsuarioRepositorioEmMemoria)_factory.Services.GetRequiredService<IUsuarioRepositorio>();

    private Guid IdDoAdmin => Repositorio.Usuarios.Single(u => u.Email == "admin@teste.local").Id;

    private async Task<UsuarioDto> Criar(string nome, string email, string perfil, string senha = "senha-boa-123")
    {
        var r = await _admin.PostAsJsonAsync(Rota, new CriarUsuarioRequest(nome, email, perfil, senha));
        Assert.Equal(HttpStatusCode.Created, r.StatusCode);
        return (await r.Content.ReadFromJsonAsync<UsuarioDto>())!;
    }

    private async Task<HttpResponseMessage> Entrar(string login, string senha) =>
        await _factory.CreateClient().PostAsJsonAsync("/api/autenticacao/entrar", new EntrarRequest(login, senha));

    private HttpClient ClienteDe(Usuario u)
    {
        var c = _factory.CreateClient();
        c.DefaultRequestHeaders.Authorization = ApiFactory.Cabecalho(_factory.Services, u);
        return c;
    }

    [Fact]
    public async Task Admin_cria_operador_que_ja_consegue_entrar()
    {
        var ana = await Criar("Ana Souza", " Ana@Loja.com ", "Operador");

        Assert.Equal("ana@loja.com", ana.Email);
        Assert.Equal("Operador", ana.Perfil);
        Assert.True(ana.Ativo);
        var lista = await _admin.GetFromJsonAsync<List<UsuarioDto>>(Rota);
        Assert.Contains(lista!, u => u.Email == "ana@loja.com");

        var login = await Entrar("ana@loja.com", "senha-boa-123");
        Assert.Equal(HttpStatusCode.OK, login.StatusCode);
        Assert.Equal("Operador", (await login.Content.ReadFromJsonAsync<SessaoDto>())!.Perfil);
    }

    [Theory]
    [InlineData("Ana", "ana@loja.com", "Operador", "curta", HttpStatusCode.BadRequest)]      // senha < 8
    [InlineData("Ana", "nao-e-email", "Operador", "senha-boa-123", HttpStatusCode.BadRequest)]
    [InlineData("Ana", "ana@loja.com", "Chefe", "senha-boa-123", HttpStatusCode.BadRequest)] // perfil que não existe
    [InlineData("Ana", "ana@loja.com", "2", "senha-boa-123", HttpStatusCode.BadRequest)]     // número não vale
    [InlineData("", "ana@loja.com", "Operador", "senha-boa-123", HttpStatusCode.BadRequest)]
    public async Task Cadastro_invalido_responde_400(string nome, string email, string perfil, string senha,
        HttpStatusCode esperado)
    {
        var r = await _admin.PostAsJsonAsync(Rota, new CriarUsuarioRequest(nome, email, perfil, senha));

        Assert.Equal(esperado, r.StatusCode);
    }

    [Fact]
    public async Task Email_repetido_responde_409()
    {
        await Criar("Ana", "ana@loja.com", "Operador");

        var r = await _admin.PostAsJsonAsync(Rota, new CriarUsuarioRequest("Outra Ana", "ANA@loja.com", "Gerente", "senha-boa-123"));

        Assert.Equal(HttpStatusCode.Conflict, r.StatusCode);
    }

    [Fact]
    public async Task So_o_admin_mexe_em_usuarios()
    {
        using var gerente = ClienteDe(new Usuario("Gê", "gerente@loja.com", "hash-qualquer", Perfil.Gerente));

        Assert.Equal(HttpStatusCode.Forbidden, (await gerente.GetAsync(Rota)).StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden,
            (await gerente.PostAsJsonAsync(Rota, new CriarUsuarioRequest("X", "x@loja.com", "Admin", "senha-boa-123"))).StatusCode);
    }

    [Fact]
    public async Task Trocar_o_perfil_derruba_o_login_aberto_da_pessoa()
    {
        var gerenteDeVerdade = new Usuario("Gê", "gerente@loja.com", "hash-qualquer", Perfil.Gerente);
        using var gerente = ClienteDe(gerenteDeVerdade);
        Assert.Equal(HttpStatusCode.OK, (await gerente.GetAsync("/api/sistema/versao")).StatusCode);

        var r = await _admin.PutAsJsonAsync($"{Rota}/{gerenteDeVerdade.Id}",
            new AlterarUsuarioRequest("Gê", "gerente@loja.com", "Operador"));

        Assert.Equal("Operador", (await r.Content.ReadFromJsonAsync<UsuarioDto>())!.Perfil);
        Assert.Equal(HttpStatusCode.Unauthorized, (await gerente.GetAsync("/api/sistema/versao")).StatusCode);
    }

    [Fact]
    public async Task Desativar_tira_o_acesso_e_ativar_devolve()
    {
        var ana = await Criar("Ana", "ana@loja.com", "Operador");

        Assert.Equal(HttpStatusCode.NoContent, (await _admin.PostAsync($"{Rota}/{ana.Id}/desativar", null)).StatusCode);
        Assert.Equal(HttpStatusCode.Unauthorized, (await Entrar("ana@loja.com", "senha-boa-123")).StatusCode);

        Assert.Equal(HttpStatusCode.NoContent, (await _admin.PostAsync($"{Rota}/{ana.Id}/ativar", null)).StatusCode);
        Assert.Equal(HttpStatusCode.OK, (await Entrar("ana@loja.com", "senha-boa-123")).StatusCode);
    }

    [Fact]
    public async Task Admin_define_senha_nova_e_a_antiga_para_de_valer()
    {
        var ana = await Criar("Ana", "ana@loja.com", "Operador");

        var r = await _admin.PostAsJsonAsync($"{Rota}/{ana.Id}/senha", new DefinirSenhaRequest("outra-senha-456"));

        Assert.Equal(HttpStatusCode.NoContent, r.StatusCode);
        Assert.Equal(HttpStatusCode.Unauthorized, (await Entrar("ana@loja.com", "senha-boa-123")).StatusCode);
        Assert.Equal(HttpStatusCode.OK, (await Entrar("ana@loja.com", "outra-senha-456")).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest,
            (await _admin.PostAsJsonAsync($"{Rota}/{ana.Id}/senha", new DefinirSenhaRequest("curta"))).StatusCode);
    }

    [Fact]
    public async Task Admin_nao_se_desativa_nem_tira_o_proprio_perfil()
    {
        var desativar = await _admin.PostAsync($"{Rota}/{IdDoAdmin}/desativar", null);
        var rebaixar = await _admin.PutAsJsonAsync($"{Rota}/{IdDoAdmin}",
            new AlterarUsuarioRequest("Admin de teste", "admin@teste.local", "Gerente"));

        Assert.Equal(HttpStatusCode.BadRequest, desativar.StatusCode);
        Assert.Contains("próprio usuário", await desativar.Content.ReadAsStringAsync());
        Assert.Equal(HttpStatusCode.BadRequest, rebaixar.StatusCode);
        Assert.Contains("próprio perfil", await rebaixar.Content.ReadAsStringAsync());
    }

    [Fact]
    public async Task Com_dois_admins_um_pode_rebaixar_ou_desativar_o_outro()
    {
        var outro = await Criar("Outro Admin", "outro@loja.com", "Admin");

        var r = await _admin.PutAsJsonAsync($"{Rota}/{outro.Id}",
            new AlterarUsuarioRequest("Outro Admin", "outro@loja.com", "Gerente"));

        Assert.Equal(HttpStatusCode.OK, r.StatusCode);
        Assert.Equal(HttpStatusCode.NoContent, (await _admin.PostAsync($"{Rota}/{outro.Id}/desativar", null)).StatusCode);
    }

    [Fact]
    public async Task Lista_nunca_mostra_o_hash_da_senha()
    {
        await Criar("Ana", "ana@loja.com", "Operador");

        var texto = await _admin.GetStringAsync(Rota);

        Assert.DoesNotContain("senha", texto, StringComparison.OrdinalIgnoreCase);
        Assert.DoesNotContain("hash", texto, StringComparison.OrdinalIgnoreCase);
    }
}
