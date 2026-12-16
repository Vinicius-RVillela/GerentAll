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

    private async Task<HttpResponseMessage> EntrarNoPdv(string codigo) =>
        await _factory.CreateClient().PostAsJsonAsync("/api/autenticacao/pdv", new EntrarNoPdvRequest(codigo));

    private async Task<UsuarioDto> CriarOperador(string nome)
    {
        var r = await _admin.PostAsJsonAsync(Rota, new CriarUsuarioRequest(nome, null, "Operador", null));
        Assert.Equal(HttpStatusCode.Created, r.StatusCode);
        return (await r.Content.ReadFromJsonAsync<UsuarioDto>())!;
    }

    [Fact]
    public async Task Admin_cria_operador_com_codigo_em_sequencia_que_so_entra_no_pdv()
    {
        var ana = await CriarOperador("Ana Souza");
        var bia = await CriarOperador("Bia Lima");

        Assert.Equal(("0001", "0002"), (ana.CodigoPdv, bia.CodigoPdv));
        Assert.Null(ana.Email);
        Assert.Equal("Operador", ana.Perfil);

        // "1" é o 0001: entra no PDV, e o token só abre o caixa.
        var login = await EntrarNoPdv("1");
        Assert.Equal(HttpStatusCode.OK, login.StatusCode);
        var sessao = (await login.Content.ReadFromJsonAsync<SessaoDto>())!;
        Assert.Equal(("Ana Souza", "Operador"), (sessao.Nome, sessao.Perfil));
        using var caixa = _factory.CreateClient();
        caixa.DefaultRequestHeaders.Authorization = new("Bearer", sessao.Token);
        Assert.NotEqual(HttpStatusCode.Forbidden, (await caixa.GetAsync("/api/pdv/caixa")).StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden, (await caixa.GetAsync("/api/produtos")).StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden, (await caixa.GetAsync("/api/clientes")).StatusCode);

        Assert.Equal(HttpStatusCode.Unauthorized, (await EntrarNoPdv("0003")).StatusCode);
        Assert.Equal(HttpStatusCode.Unauthorized, (await EntrarNoPdv("12345")).StatusCode);
        Assert.Equal(HttpStatusCode.Unauthorized, (await EntrarNoPdv("abc")).StatusCode);
    }

    [Fact]
    public async Task Operador_nao_entra_no_gerenciamento_nem_tem_senha()
    {
        // Operador antigo, com e-mail e senha: o login normal recusa.
        var hasher = _factory.Services.GetRequiredService<IHasherDeSenha>();
        Repositorio.Adicionar(new Usuario("Antigo", "antigo@loja.com", hasher.Gerar("senha-boa-123"), Perfil.Operador));
        var r = await Entrar("antigo@loja.com", "senha-boa-123");
        Assert.Equal(HttpStatusCode.Unauthorized, r.StatusCode);
        Assert.Contains("botão PDV", await r.Content.ReadAsStringAsync());

        var ana = await CriarOperador("Ana");
        Assert.Equal(HttpStatusCode.BadRequest,
            (await _admin.PostAsJsonAsync($"{Rota}/{ana.Id}/senha", new DefinirSenhaRequest("outra-senha-456"))).StatusCode);
        // Virar Gerente (ou o contrário) é outro cadastro.
        Assert.Equal(HttpStatusCode.BadRequest, (await _admin.PutAsJsonAsync($"{Rota}/{ana.Id}",
            new AlterarUsuarioRequest("Ana", "ana@loja.com", "Gerente"))).StatusCode);
        var renomeada = await _admin.PutAsJsonAsync($"{Rota}/{ana.Id}", new AlterarUsuarioRequest("Ana Paula", null, "Operador"));
        Assert.Equal(HttpStatusCode.OK, renomeada.StatusCode);
        Assert.Equal("0001", (await renomeada.Content.ReadFromJsonAsync<UsuarioDto>())!.CodigoPdv);
    }

    [Theory]
    [InlineData("Ana", "ana@loja.com", "Gerente", "curta", HttpStatusCode.BadRequest)]      // senha < 8
    [InlineData("Ana", "nao-e-email", "Gerente", "senha-boa-123", HttpStatusCode.BadRequest)]
    [InlineData("Ana", null, "Gerente", "senha-boa-123", HttpStatusCode.BadRequest)]        // gerente precisa de e-mail
    [InlineData("Ana", "ana@loja.com", "Chefe", "senha-boa-123", HttpStatusCode.BadRequest)] // perfil que não existe
    [InlineData("Ana", "ana@loja.com", "2", "senha-boa-123", HttpStatusCode.BadRequest)]     // número não vale
    [InlineData("", "ana@loja.com", "Operador", "senha-boa-123", HttpStatusCode.BadRequest)]
    public async Task Cadastro_invalido_responde_400(string nome, string? email, string perfil, string senha,
        HttpStatusCode esperado)
    {
        var r = await _admin.PostAsJsonAsync(Rota, new CriarUsuarioRequest(nome, email, perfil, senha));

        Assert.Equal(esperado, r.StatusCode);
    }

    [Fact]
    public async Task Email_repetido_responde_409()
    {
        await Criar("Ana", "ana@loja.com", "Gerente");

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
            new AlterarUsuarioRequest("Gê", "gerente@loja.com", "Admin"));

        Assert.Equal("Admin", (await r.Content.ReadFromJsonAsync<UsuarioDto>())!.Perfil);
        Assert.Equal(HttpStatusCode.Unauthorized, (await gerente.GetAsync("/api/sistema/versao")).StatusCode);
    }

    [Fact]
    public async Task Desativar_tira_o_acesso_e_ativar_devolve()
    {
        var ana = await Criar("Ana", "ana@loja.com", "Gerente");
        var bia = await CriarOperador("Bia");

        Assert.Equal(HttpStatusCode.NoContent, (await _admin.PostAsync($"{Rota}/{ana.Id}/desativar", null)).StatusCode);
        Assert.Equal(HttpStatusCode.NoContent, (await _admin.PostAsync($"{Rota}/{bia.Id}/desativar", null)).StatusCode);
        Assert.Equal(HttpStatusCode.Unauthorized, (await Entrar("ana@loja.com", "senha-boa-123")).StatusCode);
        Assert.Equal(HttpStatusCode.Unauthorized, (await EntrarNoPdv(bia.CodigoPdv!)).StatusCode);

        Assert.Equal(HttpStatusCode.NoContent, (await _admin.PostAsync($"{Rota}/{ana.Id}/ativar", null)).StatusCode);
        Assert.Equal(HttpStatusCode.NoContent, (await _admin.PostAsync($"{Rota}/{bia.Id}/ativar", null)).StatusCode);
        Assert.Equal(HttpStatusCode.OK, (await Entrar("ana@loja.com", "senha-boa-123")).StatusCode);
        Assert.Equal(HttpStatusCode.OK, (await EntrarNoPdv(bia.CodigoPdv!)).StatusCode);
    }

    [Fact]
    public async Task Admin_define_senha_nova_e_a_antiga_para_de_valer()
    {
        var ana = await Criar("Ana", "ana@loja.com", "Gerente");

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
