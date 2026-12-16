using System.Net;
using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Text.RegularExpressions;
using Mercadinho.Api.Tests.Fornecedores;
using Mercadinho.Application.Autenticacao;
using Mercadinho.Application.Fornecedores;
using Mercadinho.Domain.Entities;
using Mercadinho.Domain.Enums;
using Mercadinho.Infrastructure.Seguranca;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.TestHost;
using Microsoft.Extensions.DependencyInjection;

namespace Mercadinho.Api.Tests.Autenticacao;

public class AutenticacaoApiTests : IDisposable
{
    private const string SenhaDoAdmin = "senha-do-admin-1";
    private const string Entrar = "/api/autenticacao/entrar";
    private const string Esqueci = "/api/autenticacao/esqueci-senha";
    private const string Redefinir = "/api/autenticacao/redefinir-senha";

    private readonly ApiFactory _factory = new();
    private readonly HttpClient _client;
    private readonly UsuarioRepositorioEmMemoria _usuarios = new();
    private readonly CaixaDeEntradaFalsa _emails = new();
    private readonly RelogioDeTeste _relogio = new(DateTimeOffset.UtcNow);

    public AutenticacaoApiTests()
    {
        _usuarios.Adicionar(new Usuario("Villela", "villela@teste.local",
            new HasherPbkdf2().Gerar(SenhaDoAdmin), Perfil.Admin));
        _usuarios.Adicionar(new Usuario("Ana Souza", "ana@teste.local",
            new HasherPbkdf2().Gerar("senha-da-ana-1"), Perfil.Gerente));

        _client = _factory.WithWebHostBuilder(b => b.ConfigureTestServices(s =>
        {
            s.AddSingleton<IUsuarioRepositorio>(_usuarios);
            s.AddSingleton<IEnviadorDeEmail>(_emails);
            s.AddSingleton<TimeProvider>(_relogio);
            s.AddSingleton<IFornecedorRepositorio, FornecedorRepositorioEmMemoria>();
        })).CreateClient();
    }

    public void Dispose()
    {
        _client.Dispose();
        _factory.Dispose();
    }

    private Task<HttpResponseMessage> Login(string login, string senha) =>
        _client.PostAsJsonAsync(Entrar, new EntrarRequest(login, senha));

    private static async Task<string?> Detalhe(HttpResponseMessage r) =>
        (await r.Content.ReadFromJsonAsync<ProblemDetails>())?.Detail;

    private string UltimoCodigo() =>
        Regex.Match(_emails.Recebidos[^1].Texto, @"\b\d{6}\b").Value;

    [Theory]
    [InlineData("Villela")]
    [InlineData("villela")]
    [InlineData("  VILLELA@teste.local ")]
    public async Task Entra_pelo_nome_ou_pelo_email(string login)
    {
        var resposta = await Login(login, SenhaDoAdmin);

        Assert.Equal(HttpStatusCode.OK, resposta.StatusCode);
        var sessao = await resposta.Content.ReadFromJsonAsync<SessaoDto>();
        Assert.Equal("Villela", sessao?.Nome);
        Assert.Equal("Admin", sessao?.Perfil);
        Assert.False(string.IsNullOrEmpty(sessao?.Token));
    }

    [Fact]
    public async Task Gerente_recebe_o_proprio_perfil()
    {
        var sessao = await (await Login("ana@teste.local", "senha-da-ana-1"))
            .Content.ReadFromJsonAsync<SessaoDto>();

        Assert.Equal("Gerente", sessao?.Perfil);
    }

    [Fact]
    public async Task Codigo_do_pdv_errado_vai_para_o_registro_de_acessos()
    {
        _usuarios.Adicionar(Usuario.NovoOperador("Caixa Bia", 7, new HasherPbkdf2().Gerar("sorteada-123")));

        var certo = await _client.PostAsJsonAsync("/api/autenticacao/pdv", new EntrarNoPdvRequest("0007"));
        var errado = await _client.PostAsJsonAsync("/api/autenticacao/pdv", new EntrarNoPdvRequest("8"));

        Assert.Equal("Caixa Bia", (await certo.Content.ReadFromJsonAsync<SessaoDto>())!.Nome);
        Assert.Equal(HttpStatusCode.Unauthorized, errado.StatusCode);
        Assert.Contains(_usuarios.Acessos, a => a.LoginInformado == "PDV 0007" && a.Sucesso);
        // Código que não existe entra como "não cadastrado" (o registro não guarda o que foi chutado).
        Assert.Contains(_usuarios.Acessos, a => a.UsuarioId is null && !a.Sucesso);
    }

    [Theory]
    [InlineData("Villela", "senha-errada")]
    [InlineData("ninguem", "senha-do-admin-1")]
    public async Task Login_recusado_tem_a_mesma_mensagem(string login, string senha)
    {
        var resposta = await Login(login, senha);

        Assert.Equal(HttpStatusCode.Unauthorized, resposta.StatusCode);
        Assert.Equal("Usuário ou senha inválidos.", await Detalhe(resposta));
    }

    [Fact]
    public async Task Cinco_senhas_erradas_bloqueiam_ate_a_senha_certa()
    {
        for (var i = 0; i < 5; i++)
            await Login("Villela", "senha-errada");

        var resposta = await Login("Villela", SenhaDoAdmin);

        Assert.Equal(HttpStatusCode.Unauthorized, resposta.StatusCode);
        Assert.Contains("Muitas senhas erradas", await Detalhe(resposta));

        _relogio.Agora = _relogio.Agora.AddMinutes(16);
        Assert.Equal(HttpStatusCode.OK, (await Login("Villela", SenhaDoAdmin)).StatusCode);
    }

    [Fact]
    public async Task Cada_tentativa_fica_registrada()
    {
        await Login("Villela", "senha-errada");
        await Login("Villela", SenhaDoAdmin);

        Assert.Equal([false, true], _usuarios.Acessos.Select(a => a.Sucesso));
    }

    [Fact]
    public async Task Login_inexistente_nao_fica_gravado_no_registro()
    {
        // Quem digita a senha no campo de login não pode deixá-la no banco.
        await Login("minha-senha-secreta", "qualquer");
        await Login("Villela", "senha-errada");

        Assert.Equal(RegistroDeAcesso.LoginNaoCadastrado, _usuarios.Acessos[0].LoginInformado);
        Assert.Null(_usuarios.Acessos[0].UsuarioId);
        Assert.Equal("Villela", _usuarios.Acessos[1].LoginInformado);
    }

    [Fact]
    public async Task Cadastros_exigem_login()
    {
        var semToken = await _client.GetAsync("/api/fornecedores");
        Assert.Equal(HttpStatusCode.Unauthorized, semToken.StatusCode);

        var sessao = await (await Login("Villela", SenhaDoAdmin)).Content.ReadFromJsonAsync<SessaoDto>();
        _client.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", sessao!.Token);

        var comToken = await _client.GetAsync("/api/fornecedores");
        Assert.Equal(HttpStatusCode.OK, comToken.StatusCode);
    }

    [Fact]
    public async Task Token_antigo_cai_quando_a_senha_muda_ou_o_usuario_e_desativado()
    {
        var sessao = await (await Login("Villela", SenhaDoAdmin)).Content.ReadFromJsonAsync<SessaoDto>();
        _client.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", sessao!.Token);
        Assert.Equal(HttpStatusCode.OK, (await _client.GetAsync("/api/fornecedores")).StatusCode);

        var villela = _usuarios.Usuarios.Single(u => u.Nome == "Villela");
        villela.DefinirSenhaHash(villela.SenhaHash + "x");   // senha nova: carimbo novo
        Assert.Equal(HttpStatusCode.Unauthorized, (await _client.GetAsync("/api/fornecedores")).StatusCode);

        var nova = await (await Login("Ana Souza", "senha-da-ana-1")).Content.ReadFromJsonAsync<SessaoDto>();
        _client.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", nova!.Token);
        _usuarios.Usuarios.Single(u => u.Nome == "Ana Souza").Desativar();
        Assert.Equal(HttpStatusCode.Unauthorized, (await _client.GetAsync("/api/fornecedores")).StatusCode);
    }

    [Fact]
    public async Task Token_falso_e_recusado()
    {
        _client.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", "abc.def.ghi");

        var resposta = await _client.GetAsync("/api/fornecedores");

        Assert.Equal(HttpStatusCode.Unauthorized, resposta.StatusCode);
    }

    [Fact]
    public async Task Esqueci_a_senha_responde_igual_para_login_que_nao_existe()
    {
        var existe = await _client.PostAsJsonAsync(Esqueci, new EsqueciSenhaRequest("Villela"));
        var naoExiste = await _client.PostAsJsonAsync(Esqueci, new EsqueciSenhaRequest("ninguem"));

        Assert.Equal(HttpStatusCode.Accepted, existe.StatusCode);
        Assert.Equal(HttpStatusCode.Accepted, naoExiste.StatusCode);
        Assert.Equal(await existe.Content.ReadAsStringAsync(), await naoExiste.Content.ReadAsStringAsync());
        var email = Assert.Single(_emails.Recebidos);
        Assert.Equal("villela@teste.local", email.Para);
        Assert.Matches(@"\b\d{6}\b", email.Texto);
    }

    [Fact]
    public async Task Troca_a_senha_com_o_codigo_do_email()
    {
        await _client.PostAsJsonAsync(Esqueci, new EsqueciSenhaRequest("Villela"));

        var troca = await _client.PostAsJsonAsync(Redefinir,
            new RedefinirSenhaRequest("Villela", UltimoCodigo(), "senha-nova-123"));

        Assert.Equal(HttpStatusCode.NoContent, troca.StatusCode);
        Assert.Equal(HttpStatusCode.Unauthorized, (await Login("Villela", SenhaDoAdmin)).StatusCode);
        Assert.Equal(HttpStatusCode.OK, (await Login("Villela", "senha-nova-123")).StatusCode);
    }

    [Fact]
    public async Task O_codigo_so_vale_uma_vez()
    {
        await _client.PostAsJsonAsync(Esqueci, new EsqueciSenhaRequest("Villela"));
        var codigo = UltimoCodigo();
        await _client.PostAsJsonAsync(Redefinir, new RedefinirSenhaRequest("Villela", codigo, "senha-nova-123"));

        var deNovo = await _client.PostAsJsonAsync(Redefinir,
            new RedefinirSenhaRequest("Villela", codigo, "outra-senha-456"));

        Assert.Equal(HttpStatusCode.BadRequest, deNovo.StatusCode);
        Assert.Equal("Código inválido ou expirado.", await Detalhe(deNovo));
    }

    [Fact]
    public async Task Codigo_vencido_nao_vale()
    {
        await _client.PostAsJsonAsync(Esqueci, new EsqueciSenhaRequest("Villela"));
        _relogio.Agora = _relogio.Agora.AddMinutes(16);

        var troca = await _client.PostAsJsonAsync(Redefinir,
            new RedefinirSenhaRequest("Villela", UltimoCodigo(), "senha-nova-123"));

        Assert.Equal(HttpStatusCode.BadRequest, troca.StatusCode);
    }

    [Fact]
    public async Task Codigo_errado_nao_troca_a_senha()
    {
        await _client.PostAsJsonAsync(Esqueci, new EsqueciSenhaRequest("Villela"));
        var errado = UltimoCodigo() == "000000" ? "111111" : "000000";

        var troca = await _client.PostAsJsonAsync(Redefinir,
            new RedefinirSenhaRequest("Villela", errado, "senha-nova-123"));

        Assert.Equal(HttpStatusCode.BadRequest, troca.StatusCode);
        Assert.Equal(HttpStatusCode.OK, (await Login("Villela", SenhaDoAdmin)).StatusCode);
    }

    [Fact]
    public async Task Senha_nova_curta_e_recusada()
    {
        await _client.PostAsJsonAsync(Esqueci, new EsqueciSenhaRequest("Villela"));

        var troca = await _client.PostAsJsonAsync(Redefinir,
            new RedefinirSenhaRequest("Villela", UltimoCodigo(), "1234567"));

        Assert.Equal(HttpStatusCode.BadRequest, troca.StatusCode);
        Assert.Equal("A senha precisa ter pelo menos 8 caracteres.", await Detalhe(troca));
    }

    [Fact]
    public async Task Quarto_pedido_na_hora_nao_manda_email_e_responde_igual()
    {
        var respostas = new List<string>();
        for (var i = 0; i < 4; i++)
        {
            var r = await _client.PostAsJsonAsync(Esqueci, new EsqueciSenhaRequest("Villela"));
            Assert.Equal(HttpStatusCode.Accepted, r.StatusCode);
            respostas.Add(await r.Content.ReadAsStringAsync());
        }

        Assert.Equal(CodigosDeRedefinicao.CodigosPorHora, _emails.Recebidos.Count);
        Assert.Single(respostas.Distinct());   // quem pediu não percebe a diferença
    }

    [Fact]
    public async Task Pedir_outro_codigo_nao_da_mais_chutes()
    {
        await _client.PostAsJsonAsync(Esqueci, new EsqueciSenhaRequest("Villela"));
        var errado = UltimoCodigo() == "000000" ? "111111" : "000000";
        for (var i = 0; i < CodigosDeRedefinicao.TentativasMaximas; i++)
            await _client.PostAsJsonAsync(Redefinir, new RedefinirSenhaRequest("Villela", errado, "senha-nova-123"));

        await _client.PostAsJsonAsync(Esqueci, new EsqueciSenhaRequest("Villela"));
        var troca = await _client.PostAsJsonAsync(Redefinir,
            new RedefinirSenhaRequest("Villela", UltimoCodigo(), "senha-nova-123"));

        Assert.Equal(HttpStatusCode.BadRequest, troca.StatusCode);
        Assert.Equal(HttpStatusCode.OK, (await Login("Villela", SenhaDoAdmin)).StatusCode);
    }

    [Fact]
    public async Task Muitos_pedidos_seguidos_sao_barrados()
    {
        HttpResponseMessage ultima = null!;
        for (var i = 0; i < 11; i++)
            ultima = await _client.PostAsJsonAsync(Esqueci, new EsqueciSenhaRequest("ninguem"));

        Assert.Equal(HttpStatusCode.TooManyRequests, ultima.StatusCode);
    }
}
