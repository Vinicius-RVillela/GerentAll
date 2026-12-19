using System.Net;
using System.Net.Http.Json;
using GerentAll.Api.Tests.Auditoria;
using GerentAll.Application.Auditoria;
using GerentAll.Application.Terminais;
using GerentAll.Application.Vendas;
using GerentAll.Domain.Auditoria;
using GerentAll.Domain.Entities;
using GerentAll.Domain.Enums;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.AspNetCore.TestHost;
using Microsoft.Extensions.DependencyInjection;

namespace GerentAll.Api.Tests.Terminais;

/// <summary>Vários caixas: criar, renomear, desativar, e o terminal que escolhe o caixa dele.</summary>
public class CaixasApiTests : IDisposable
{
    private readonly ApiFactory _factory = new();
    private readonly WebApplicationFactory<Program> _app;
    private readonly HttpClient _admin;
    private readonly HttpClient _gerente;
    private readonly HttpClient _operador;
    private readonly CaixaRepositorioEmMemoria _caixas;

    public CaixasApiTests()
    {
        _app = _factory.WithWebHostBuilder(b =>
        {
            b.UseSetting("Jwt:HorasDeValidade", "100000");
            b.ConfigureTestServices(s =>
            {
                var estoque = new GerentAll.Api.Tests.Estoque.EstoqueRepositorioEmMemoria();
                s.AddSingleton<IPdvRepositorio>(new GerentAll.Api.Tests.Vendas.PdvRepositorioEmMemoria(estoque));
            });
        });
        _caixas = (CaixaRepositorioEmMemoria)_app.Services.GetRequiredService<ICaixaRepositorio>();
        _admin = _app.CreateClient();
        _admin.DefaultRequestHeaders.Authorization = ApiFactory.CabecalhoDeAdmin(_app.Services);
        _gerente = _app.CreateClient();
        _gerente.DefaultRequestHeaders.Authorization = ApiFactory.Cabecalho(_app.Services,
            new Usuario("Gerente de teste", "gerente@teste.local", "hash-qualquer", Perfil.Gerente));
        _operador = _app.CreateClient();
        _operador.DefaultRequestHeaders.Authorization = ApiFactory.Cabecalho(_app.Services,
            new Usuario("Caixa de teste", "caixa@teste.local", "hash-qualquer", Perfil.Operador));
    }

    public void Dispose()
    {
        _admin.Dispose();
        _gerente.Dispose();
        _operador.Dispose();
        _factory.Dispose();
    }

    private static async Task<string?> Detalhe(HttpResponseMessage r) =>
        (await r.Content.ReadFromJsonAsync<ProblemDetails>())?.Detail;

    private async Task<CaixaDto> Criar(string nome)
    {
        var r = await _admin.PostAsJsonAsync("/api/caixas", new SalvarCaixaRequest(nome));
        Assert.Equal(HttpStatusCode.Created, r.StatusCode);
        return (await r.Content.ReadFromJsonAsync<CaixaDto>())!;
    }

    [Fact]
    public async Task Admin_cria_e_renomeia_e_a_gestao_lista()
    {
        var segundo = await Criar("  Balcão  ");
        Assert.Equal(("Balcão", true, false, 0), (segundo.Nome, segundo.Ativo, segundo.Aberto, segundo.Terminais));

        var renomeado = await _admin.PutAsJsonAsync($"/api/caixas/{segundo.Id}", new SalvarCaixaRequest("Caixa 2"));
        Assert.Equal("Caixa 2", (await renomeado.Content.ReadFromJsonAsync<CaixaDto>())!.Nome);

        var lista = (await _gerente.GetFromJsonAsync<List<CaixaDto>>("/api/caixas"))!;
        Assert.Equal(["Caixa 1", "Caixa 2"], lista.Select(c => c.Nome));
    }

    [Fact]
    public async Task So_o_admin_mexe_nos_caixas_e_o_operador_nem_lista()
    {
        Assert.Equal(HttpStatusCode.Forbidden,
            (await _gerente.PostAsJsonAsync("/api/caixas", new SalvarCaixaRequest("Caixa 2"))).StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden,
            (await _gerente.PutAsJsonAsync("/api/caixas/1", new SalvarCaixaRequest("Outro"))).StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden, (await _gerente.PostAsync("/api/caixas/1/desativar", null)).StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden, (await _operador.GetAsync("/api/caixas")).StatusCode);
    }

    [Fact]
    public async Task Nome_vazio_longo_ou_repetido_e_recusado()
    {
        Assert.Equal(HttpStatusCode.BadRequest,
            (await _admin.PostAsJsonAsync("/api/caixas", new SalvarCaixaRequest("   "))).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest,
            (await _admin.PostAsJsonAsync("/api/caixas", new SalvarCaixaRequest(new string('x', 41)))).StatusCode);

        var repetido = await _admin.PostAsJsonAsync("/api/caixas", new SalvarCaixaRequest("caixa 1"));
        Assert.Equal(HttpStatusCode.Conflict, repetido.StatusCode);
        Assert.Contains("Já existe", await Detalhe(repetido));
    }

    [Fact]
    public async Task A_loja_tem_no_maximo_vinte_caixas()
    {
        for (var i = 2; i <= CaixasService.Maximo; i++)
            await Criar($"Caixa {i}");

        var demais = await _admin.PostAsJsonAsync("/api/caixas", new SalvarCaixaRequest("Caixa 21"));

        Assert.Equal(HttpStatusCode.BadRequest, demais.StatusCode);
        Assert.Contains("até 20", await Detalhe(demais));
    }

    [Fact]
    public async Task Desativar_exige_caixa_fechado_sem_terminal_e_pelo_menos_outro_ativo()
    {
        var segundo = await Criar("Caixa 2");

        _caixas.Situacao(segundo.Id, aberto: true, terminais: 0);
        var aberto = await _admin.PostAsync($"/api/caixas/{segundo.Id}/desativar", null);
        Assert.Equal(HttpStatusCode.Conflict, aberto.StatusCode);
        Assert.Contains("feche o caixa", await Detalhe(aberto));

        _caixas.Situacao(segundo.Id, aberto: false, terminais: 1);
        var comTerminal = await _admin.PostAsync($"/api/caixas/{segundo.Id}/desativar", null);
        Assert.Equal(HttpStatusCode.Conflict, comTerminal.StatusCode);
        Assert.Contains("revogue o terminal", await Detalhe(comTerminal));

        _caixas.Situacao(segundo.Id, aberto: false, terminais: 0);
        var ok = await _admin.PostAsync($"/api/caixas/{segundo.Id}/desativar", null);
        Assert.False((await ok.Content.ReadFromJsonAsync<CaixaDto>())!.Ativo);

        // Sobrou só o Caixa 1 ativo: este não sai.
        var ultimo = await _admin.PostAsync("/api/caixas/1/desativar", null);
        Assert.Equal(HttpStatusCode.Conflict, ultimo.StatusCode);
        Assert.Contains("pelo menos um caixa ativo", await Detalhe(ultimo));

        var volta = await _admin.PostAsync($"/api/caixas/{segundo.Id}/ativar", null);
        Assert.True((await volta.Content.ReadFromJsonAsync<CaixaDto>())!.Ativo);
        Assert.Equal(HttpStatusCode.NotFound, (await _admin.PostAsync("/api/caixas/99/ativar", null)).StatusCode);
    }

    [Fact]
    public async Task Terminal_nasce_no_caixa_escolhido_e_a_lista_mostra_o_nome()
    {
        var segundo = await Criar("Balcão");

        var codigo = (await (await _admin.PostAsJsonAsync("/api/terminais/codigos",
            new GerarCodigoRequest("Computador do balcão", segundo.Id))).Content.ReadFromJsonAsync<CodigoDePareamentoDto>())!;
        Assert.Equal((segundo.Id, "Balcão"), (codigo.CaixaId, codigo.Caixa));

        var padrao = (await (await _admin.PostAsJsonAsync("/api/terminais/codigos",
            new GerarCodigoRequest("Sem escolher"))).Content.ReadFromJsonAsync<CodigoDePareamentoDto>())!;
        Assert.Equal((byte)1, padrao.CaixaId);

        var terminais = (await _admin.GetFromJsonAsync<List<TerminalDto>>("/api/terminais"))!;
        Assert.Equal("Balcão", terminais.Single(t => t.Nome == "Computador do balcão").Caixa);
    }

    [Fact]
    public async Task Terminal_em_caixa_inexistente_ou_desativado_e_recusado()
    {
        var segundo = await Criar("Balcão");
        await _admin.PostAsync($"/api/caixas/{segundo.Id}/desativar", null);

        var desativado = await _admin.PostAsJsonAsync("/api/terminais/codigos", new GerarCodigoRequest("X", segundo.Id));
        Assert.Equal(HttpStatusCode.BadRequest, desativado.StatusCode);
        Assert.Contains("desativado", await Detalhe(desativado));

        var inexistente = await _admin.PostAsJsonAsync("/api/terminais/codigos", new GerarCodigoRequest("X", 99));
        Assert.Equal(HttpStatusCode.BadRequest, inexistente.StatusCode);
    }

    [Fact]
    public async Task Criar_renomear_e_desativar_ficam_na_auditoria()
    {
        var auditoria = (AuditoriaRepositorioEmMemoria)_app.Services.GetRequiredService<IAuditoriaRepositorio>();
        var segundo = await Criar("Balcão");
        await _admin.PutAsJsonAsync($"/api/caixas/{segundo.Id}", new SalvarCaixaRequest("Caixa 2"));
        await _admin.PostAsync($"/api/caixas/{segundo.Id}/desativar", null);

        var acoes = auditoria.Linhas.Select(r => r.Acao).ToList();

        Assert.Equal([AcaoDaAuditoria.CaixaCriado, AcaoDaAuditoria.CaixaAlterado, AcaoDaAuditoria.CaixaAlterado], acoes);
    }
}
