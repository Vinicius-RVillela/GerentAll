using System.Net;
using System.Net.Http.Json;
using GerentAll.Api.Atualizacao;
using GerentAll.Api.Tests.Estoque;
using GerentAll.Api.Tests.Vendas;
using GerentAll.Api.Tests.Terminais;
using GerentAll.Application.Terminais;
using GerentAll.Application.Vendas;
using GerentAll.Domain.Entities;
using GerentAll.Domain.Enums;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.AspNetCore.TestHost;
using Microsoft.Extensions.DependencyInjection;

namespace GerentAll.Api.Tests.Atualizacao;

/// <summary>As rotas: quem pode pedir a atualização e quando.</summary>
public sealed class AtualizacaoApiTests : IDisposable
{
    private readonly VersaoDeTeste _versao = new(versaoApi: "2.5.0", versaoApp: "99.0.0");
    private readonly ApiFactory _fabrica = new();

    private WebApplicationFactory<Program> Api(bool noWindows = false) => _fabrica.WithWebHostBuilder(b =>
    {
        b.UseSetting("Atualizacao:Origem", "Pasta");
        b.UseSetting("Atualizacao:Pasta", _versao.Origem);
        b.UseSetting("Atualizacao:PastaDeInstalacao", _versao.Instalacao);
        b.UseSetting("Atualizacao:ChavePublica", _versao.ChavePublica);
        b.UseSetting("Atualizacao:NoWindows", noWindows.ToString());
        b.UseSetting("Pdv:ExigirTerminal", "true");
        b.ConfigureTestServices(s =>
            s.AddSingleton<IPdvRepositorio>(new PdvRepositorioEmMemoria(new EstoqueRepositorioEmMemoria())));
    });

    private static HttpClient Cliente(WebApplicationFactory<Program> api, Perfil perfil, string? terminal = null)
    {
        var c = api.CreateClient();
        c.DefaultRequestHeaders.Authorization = ApiFactory.Cabecalho(api.Services,
            new Usuario("Teste", $"{Guid.NewGuid():N}@teste.local", "hash", perfil));
        if (terminal is not null)
            c.DefaultRequestHeaders.Add("X-Terminal", terminal);
        return c;
    }

    private static async Task<string> Parear(WebApplicationFactory<Program> api)
    {
        var codigo = await (await Cliente(api, Perfil.Admin).PostAsJsonAsync("/api/terminais/codigos",
            new GerarCodigoRequest("Caixa 1"))).Content.ReadFromJsonAsync<CodigoDePareamentoDto>();
        var terminal = await (await api.CreateClient().PostAsJsonAsync("/api/terminais/parear",
            new ParearRequest(codigo!.Codigo))).Content.ReadFromJsonAsync<TerminalPareadoDto>();
        return terminal!.Token;
    }

    [Fact]
    public async Task No_Windows_nao_prepara_com_caixa_aberto()
    {
        var api = Api(noWindows: true);
        var admin = Cliente(api, Perfil.Admin);
        var caixas = (CaixaRepositorioEmMemoria)api.Services.GetRequiredService<ICaixaRepositorio>();
        caixas.Situacao(1, aberto: true, terminais: 1);

        var resposta = await admin.PostAsJsonAsync("/api/sistema/atualizacao/preparar", new PrepararAtualizacaoRequest("1.0.0"));

        Assert.Equal(HttpStatusCode.Conflict, resposta.StatusCode);
        Assert.Contains("feche os caixas", await resposta.Content.ReadAsStringAsync());
        Assert.False(Directory.Exists(Path.Combine(_versao.Instalacao, "atualizacao")));

        caixas.Situacao(1, aberto: false, terminais: 1);
        var depois = await admin.PostAsJsonAsync("/api/sistema/atualizacao/preparar", new PrepararAtualizacaoRequest("1.0.0"));
        Assert.Equal(HttpStatusCode.OK, depois.StatusCode);
    }

    [Fact]
    public async Task So_a_gestao_num_terminal_registrado_baixa_o_PDV()
    {
        var api = Api();
        var token = await Parear(api);
        const string rota = "/api/pdv/atualizacao/preparar?versao=1.0.0&sistema=linux";

        var operador = await Cliente(api, Perfil.Operador, token).PostAsync(rota, null);
        var semTerminal = await Cliente(api, Perfil.Gerente).PostAsync(rota, null);
        var gerente = Cliente(api, Perfil.Gerente, token);
        var resposta = await gerente.PostAsync(rota, null);
        Assert.True(resposta.IsSuccessStatusCode, await resposta.Content.ReadAsStringAsync());
        var preparo = await resposta.Content.ReadFromJsonAsync<PreparoDoPdvDto>();

        Assert.Equal(HttpStatusCode.Forbidden, operador.StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden, semTerminal.StatusCode);
        Assert.Equal("99.0.0", preparo!.Versao);
        foreach (var nome in preparo.Arquivos)
        {
            var baixado = await gerente.GetByteArrayAsync($"/api/pdv/atualizacao/arquivos/99.0.0/linux/{nome}");
            Assert.Equal(File.ReadAllBytes(Path.Combine(_versao.Origem, nome)), baixado);
        }
        var fora = await gerente.GetAsync("/api/pdv/atualizacao/arquivos/99.0.0/linux/..%2F..%2Fatualizador.sh");
        Assert.Equal(HttpStatusCode.NotFound, fora.StatusCode);
        var semSistema = await gerente.GetAsync("/api/pdv/atualizacao?versao=1.0.0");
        Assert.Equal(HttpStatusCode.BadRequest, semSistema.StatusCode);
    }

    public void Dispose()
    {
        _fabrica.Dispose();
        _versao.Dispose();
    }
}
