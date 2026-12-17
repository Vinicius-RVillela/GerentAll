using System.Net;
using System.Net.Http.Json;
using GerentAll.Api.Tests.Auditoria;
using GerentAll.Application.Auditoria;
using GerentAll.Application.Clientes;
using GerentAll.Application.Estoque;
using GerentAll.Application.Lojas;
using GerentAll.Application.Produtos;
using GerentAll.Application.Terminais;
using GerentAll.Application.Vendas;
using GerentAll.Domain.Auditoria;
using GerentAll.Domain.Entities;
using GerentAll.Domain.Enums;
using GerentAll.Domain.Vendas;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.AspNetCore.TestHost;
using Microsoft.Extensions.DependencyInjection;

namespace GerentAll.Api.Tests.Terminais;

/// <summary>RN-6.1, RN-6.2, RN-6.4 e RN-6.9: terminais registrados, versão mínima e troca de API.</summary>
public class TerminaisApiTests : IDisposable
{
    private sealed class RelogioMutavel : TimeProvider
    {
        public DateTimeOffset Agora { get; set; } = new(2026, 12, 3, 15, 0, 0, TimeSpan.Zero);
        public override DateTimeOffset GetUtcNow() => Agora;
    }

    private readonly ApiFactory _factory = new();
    private readonly RelogioMutavel _relogio = new();
    private readonly WebApplicationFactory<Program> _app;
    private readonly HttpClient _admin;
    private readonly HttpClient _operador;
    private readonly HttpClient _pdvSemLogin;

    public TerminaisApiTests(string? versaoMinima = null)
    {
        _app = _factory.WithWebHostBuilder(b =>
        {
            b.UseSetting("Pdv:ExigirTerminal", "true");
            b.UseSetting("Pdv:VersaoMinima", versaoMinima ?? "");
            b.UseSetting("Jwt:HorasDeValidade", "100000");
            b.ConfigureTestServices(s =>
            {
                s.AddSingleton<TimeProvider>(_relogio);
                var estoque = new GerentAll.Api.Tests.Estoque.EstoqueRepositorioEmMemoria();
                s.AddSingleton<IEstoqueRepositorio>(estoque);
                s.AddSingleton<IPdvRepositorio>(new GerentAll.Api.Tests.Vendas.PdvRepositorioEmMemoria(estoque));
                s.AddSingleton<IProdutoRepositorio, GerentAll.Api.Tests.Produtos.ProdutoRepositorioEmMemoria>();
                s.AddSingleton<ILojaRepositorio, GerentAll.Api.Tests.Fornecedores.LojaRepositorioEmMemoria>();
                s.AddSingleton<IClienteRepositorio, GerentAll.Api.Tests.Clientes.ClienteRepositorioEmMemoria>();
            });
        });
        _admin = _app.CreateClient();
        _admin.DefaultRequestHeaders.Authorization = ApiFactory.CabecalhoDeAdmin(_app.Services);
        _operador = _app.CreateClient();
        _operador.DefaultRequestHeaders.Authorization = ApiFactory.Cabecalho(_app.Services,
            new Usuario("Operadora", "ana@teste.local", "hash-qualquer", Perfil.Operador));
        _pdvSemLogin = _app.CreateClient();
    }

    public void Dispose()
    {
        _admin.Dispose();
        _operador.Dispose();
        _pdvSemLogin.Dispose();
        _factory.Dispose();
    }

    private static async Task<T> Ok<T>(Task<HttpResponseMessage> chamada)
    {
        var r = await chamada;
        Assert.True(r.IsSuccessStatusCode, await r.Content.ReadAsStringAsync());
        return (await r.Content.ReadFromJsonAsync<T>())!;
    }

    internal static async Task<string?> Detalhe(HttpResponseMessage r) =>
        (await r.Content.ReadFromJsonAsync<ProblemDetails>())?.Detail;

    private Task<CodigoDePareamentoDto> GerarCodigo(string nome = "Caixa da frente") =>
        Ok<CodigoDePareamentoDto>(_admin.PostAsJsonAsync("/api/terminais/codigos", new GerarCodigoRequest(nome)));

    private Task<HttpResponseMessage> Parear(string codigo) =>
        _pdvSemLogin.PostAsJsonAsync("/api/terminais/parear", new ParearRequest(codigo));

    private async Task<TerminalPareadoDto> Registrar(string nome = "Caixa da frente")
    {
        var codigo = await GerarCodigo(nome);
        return await Ok<TerminalPareadoDto>(Parear(codigo.Codigo));
    }

    internal static HttpRequestMessage Abrir(string? token, string? versao = null)
    {
        var pedido = new HttpRequestMessage(HttpMethod.Post, "/api/pdv/caixa/abrir")
        {
            Content = JsonContent.Create(new AbrirCaixaRequest(50m)),
        };
        if (token is not null)
            pedido.Headers.Add("X-Terminal", token);
        if (versao is not null)
            pedido.Headers.Add("X-Versao-Pdv", versao);
        return pedido;
    }

    /// <summary>Para os testes da versão mínima: um terminal já pareado e os clientes do Admin e do operador.</summary>
    internal async Task<(HttpClient Admin, HttpClient Operador, string Token)> Preparar() =>
        (_admin, _operador, (await Registrar()).Token);

    [Fact]
    public async Task Sem_terminal_registrado_nao_abre_caixa_nem_vende_mas_consulta()
    {
        var abrir = await _operador.SendAsync(Abrir(null));
        Assert.Equal(HttpStatusCode.Forbidden, abrir.StatusCode);
        Assert.Contains("não está registrado", await Detalhe(abrir));

        foreach (var (rota, corpo) in new (string, object)[]
        {
            ("/api/pdv/vendas", new NovaVendaRequest(null, [], [])),
            ("/api/pdv/caixa/fechar", new FecharCaixaRequest(0m)),
            ("/api/pdv/caixa/sangrias", new RegistrarSangriaRequest(1m, "x")),
            ("/api/pdv/caixa/suprimentos", new RegistrarSuprimentoRequest(1m, "x")),
        })
            Assert.Equal(HttpStatusCode.Forbidden, (await _operador.PostAsJsonAsync(rota, corpo)).StatusCode);

        // Só ler o estado do caixa não exige terminal.
        Assert.Equal(HttpStatusCode.NoContent, (await _operador.GetAsync("/api/pdv/caixa")).StatusCode);
    }

    [Fact]
    public async Task Admin_gera_codigo_o_pdv_troca_pelo_token_e_abre_o_caixa()
    {
        var codigo = await GerarCodigo();
        Assert.Matches(@"^\d{6}$", codigo.Codigo);
        Assert.Equal(_relogio.Agora.UtcDateTime.AddMinutes(10), codigo.ExpiraEm);
        var pendente = Assert.Single(await Ok<List<TerminalDto>>(_admin.GetAsync("/api/terminais")));
        Assert.Equal("Aguardando pareamento", pendente.Situacao);

        var terminal = await Ok<TerminalPareadoDto>(Parear(codigo.Codigo));
        Assert.Equal(codigo.TerminalId, terminal.Id);
        Assert.Equal("Caixa da frente", terminal.Nome);
        Assert.NotEmpty(terminal.Token);

        var aberto = await _operador.SendAsync(Abrir(terminal.Token));
        Assert.Equal(HttpStatusCode.OK, aberto.StatusCode);
        var ativo = Assert.Single(await Ok<List<TerminalDto>>(_admin.GetAsync("/api/terminais")));
        Assert.Equal("Ativo", ativo.Situacao);
        Assert.NotNull(ativo.PareadoEm);
    }

    [Fact]
    public async Task So_o_admin_gera_lista_e_revoga()
    {
        var terminal = await Registrar();

        Assert.Equal(HttpStatusCode.Forbidden, (await _operador.PostAsJsonAsync("/api/terminais/codigos", new GerarCodigoRequest("x"))).StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden, (await _operador.GetAsync("/api/terminais")).StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden, (await _operador.DeleteAsync($"/api/terminais/{terminal.Id}")).StatusCode);
        using var anonimo = _app.CreateClient();
        Assert.Equal(HttpStatusCode.Unauthorized, (await anonimo.GetAsync("/api/terminais")).StatusCode);
        Assert.Equal(HttpStatusCode.Unauthorized, (await anonimo.PostAsJsonAsync("/api/terminais/codigos", new GerarCodigoRequest("x"))).StatusCode);
    }

    [Fact]
    public async Task Codigo_vale_uma_vez_so()
    {
        var codigo = await GerarCodigo();

        Assert.Equal(HttpStatusCode.OK, (await Parear(codigo.Codigo)).StatusCode);
        var segunda = await Parear(codigo.Codigo);

        Assert.Equal(HttpStatusCode.BadRequest, segunda.StatusCode);
        Assert.Contains("inválido ou vencido", await Detalhe(segunda));
    }

    [Fact]
    public async Task Duas_tentativas_ao_mesmo_tempo_so_uma_pareia()
    {
        var codigo = await GerarCodigo();

        var respostas = await Task.WhenAll(Enumerable.Range(0, 8).Select(_ => Parear(codigo.Codigo)));

        Assert.Equal(1, respostas.Count(r => r.StatusCode == HttpStatusCode.OK));
        Assert.Equal(7, respostas.Count(r => r.StatusCode is HttpStatusCode.BadRequest or HttpStatusCode.TooManyRequests));
        Assert.Equal("Ativo", Assert.Single(await Ok<List<TerminalDto>>(_admin.GetAsync("/api/terminais"))).Situacao);
    }

    [Fact]
    public async Task Codigo_vencido_errado_ou_mal_escrito_nao_pareia()
    {
        var codigo = await GerarCodigo();
        var errado = codigo.Codigo == "000000" ? "000001" : "000000";
        foreach (var ruim in new[] { errado, "12345", "1234567", "abcdef", "", " ", "12 456" })
            Assert.Equal(HttpStatusCode.BadRequest, (await Parear(ruim)).StatusCode);

        _relogio.Agora += TimeSpan.FromMinutes(10);   // vence na hora exata
        Assert.Equal(HttpStatusCode.BadRequest, (await Parear(codigo.Codigo)).StatusCode);
        Assert.Equal("Código vencido", Assert.Single(await Ok<List<TerminalDto>>(_admin.GetAsync("/api/terminais"))).Situacao);
    }

    [Fact]
    public async Task Ultimo_minuto_antes_de_vencer_ainda_pareia()
    {
        var codigo = await GerarCodigo();
        _relogio.Agora += TimeSpan.FromMinutes(9) + TimeSpan.FromSeconds(59);
        Assert.Equal(HttpStatusCode.OK, (await Parear(codigo.Codigo)).StatusCode);
    }

    [Fact]
    public async Task Revogar_derruba_o_terminal_na_hora_e_mata_o_codigo_que_sobrou()
    {
        var terminal = await Registrar();
        var pendente = await GerarCodigo("Outro computador");

        Assert.Equal(HttpStatusCode.NoContent, (await _admin.DeleteAsync($"/api/terminais/{terminal.Id}")).StatusCode);
        Assert.Equal(HttpStatusCode.NoContent, (await _admin.DeleteAsync($"/api/terminais/{pendente.TerminalId}")).StatusCode);

        var depois = await _operador.SendAsync(Abrir(terminal.Token));
        Assert.Equal(HttpStatusCode.Forbidden, depois.StatusCode);
        Assert.Contains("(ou não está mais) registrado", await Detalhe(depois));
        Assert.Equal(HttpStatusCode.BadRequest, (await Parear(pendente.Codigo)).StatusCode);

        // Revogar de novo: 409. Terminal que não existe: 404.
        Assert.Equal(HttpStatusCode.Conflict, (await _admin.DeleteAsync($"/api/terminais/{terminal.Id}")).StatusCode);
        Assert.Equal(HttpStatusCode.NotFound, (await _admin.DeleteAsync($"/api/terminais/{Guid.NewGuid()}")).StatusCode);
        Assert.All(await Ok<List<TerminalDto>>(_admin.GetAsync("/api/terminais")), t => Assert.Equal("Revogado", t.Situacao));
    }

    [Fact]
    public async Task Token_inventado_ou_de_outro_nome_e_recusado_ate_nas_consultas()
    {
        foreach (var ruim in new[] { "inventado", new string('a', 101), "a b" })
        {
            var consulta = new HttpRequestMessage(HttpMethod.Get, "/api/pdv/caixa");
            consulta.Headers.TryAddWithoutValidation("X-Terminal", ruim);
            Assert.Equal(HttpStatusCode.Forbidden, (await _operador.SendAsync(consulta)).StatusCode);
        }
    }

    [Fact]
    public async Task O_banco_guarda_so_o_hash_do_codigo_e_do_token()
    {
        var codigo = await GerarCodigo();
        var repositorio = (TerminalRepositorioEmMemoria)_app.Services.GetRequiredService<ITerminalRepositorio>();
        Assert.Equal(TerminalDoPdv.Hash(codigo.Codigo), repositorio.Terminais.Single().CodigoHash);

        var terminal = await Ok<TerminalPareadoDto>(Parear(codigo.Codigo));
        var guardado = repositorio.Terminais.Single();
        Assert.Equal(TerminalDoPdv.Hash(terminal.Token), guardado.TokenHash);
        Assert.NotEqual(terminal.Token, guardado.TokenHash);
        Assert.Null(guardado.CodigoHash);   // o código some ao parear
    }

    [Fact]
    public async Task Nome_vazio_ou_comprido_demais_volta_400()
    {
        foreach (var nome in new[] { "", "   ", new string('x', TerminalDoPdv.TamanhoMaximoDoNome + 1) })
            Assert.Equal(HttpStatusCode.BadRequest,
                (await _admin.PostAsJsonAsync("/api/terminais/codigos", new GerarCodigoRequest(nome))).StatusCode);
        Assert.Empty(await Ok<List<TerminalDto>>(_admin.GetAsync("/api/terminais")));
    }

    [Fact]
    public async Task Parear_tem_limite_de_tentativas_por_ip()
    {
        var respostas = new List<HttpStatusCode>();
        for (var i = 0; i < 15; i++)
            respostas.Add((await Parear("000000")).StatusCode);

        Assert.Contains(HttpStatusCode.TooManyRequests, respostas);
        Assert.Equal(HttpStatusCode.BadRequest, respostas[0]);
    }

    [Fact]
    public async Task Troca_de_api_vai_para_a_auditoria_com_origem_pdv_e_valida_o_pedido()
    {
        var terminal = await Registrar();
        var auditoria = (AuditoriaRepositorioEmMemoria)_app.Services.GetRequiredService<IAuditoriaRepositorio>();

        var pedido = new HttpRequestMessage(HttpMethod.Post, "/api/pdv/troca-de-api")
        {
            Content = JsonContent.Create(new TrocaDeApiRequest("Principal", "reserva", "A principal não respondeu duas vezes")),
        };
        pedido.Headers.Add("X-Terminal", terminal.Token);
        Assert.Equal(HttpStatusCode.NoContent, (await _operador.SendAsync(pedido)).StatusCode);

        var linha = auditoria.Linhas.Single(l => l.Acao == AcaoDaAuditoria.ApiTrocada);
        Assert.Equal(OrigemDaAuditoria.Pdv, linha.Origem);
        Assert.Equal(GrupoDaAuditoria.Sistema, linha.Grupo);
        Assert.Equal(terminal.Id.ToString(), linha.EntidadeId);
        Assert.Contains("\"motivo\":\"A principal não respondeu duas vezes\"", linha.Depois);
        Assert.Contains("\"api\":\"principal\"", linha.Antes);
        Assert.Contains("\"api\":\"reserva\"", linha.Depois);

        foreach (var ruim in new[]
        {
            new TrocaDeApiRequest("principal", "principal", "x"), new TrocaDeApiRequest("principal", "terceira", "x"),
            new TrocaDeApiRequest(null, "reserva", "x"), new TrocaDeApiRequest("principal", "reserva", "  "),
            new TrocaDeApiRequest("principal", "reserva", new string('m', 201)),
        })
            Assert.Equal(HttpStatusCode.BadRequest, (await _operador.PostAsJsonAsync("/api/pdv/troca-de-api", ruim)).StatusCode);
        Assert.Single(auditoria.Linhas, l => l.Acao == AcaoDaAuditoria.ApiTrocada);
    }
}

/// <summary>RN-6.4: a versão mínima do PDV (Pdv:VersaoMinima).</summary>
public class VersaoMinimaDoPdvTests : IDisposable
{
    private readonly TerminaisApiTests _base = new("2.1.0");

    public void Dispose() => _base.Dispose();

    [Fact]
    public async Task Pdv_mais_antigo_que_o_minimo_nao_abre_caixa_e_a_versao_aparece_na_api()
    {
        var (admin, operador, token) = await _base.Preparar();

        foreach (var antiga in new[] { "2.0.9", "1.0.0", "lixo" })
        {
            var r = await operador.SendAsync(TerminaisApiTests.Abrir(token, antiga));
            Assert.Equal(HttpStatusCode.Conflict, r.StatusCode);
            Assert.Contains("mais antiga que a mínima exigida (2.1.0)", await TerminaisApiTests.Detalhe(r));
        }
        Assert.Equal(HttpStatusCode.OK, (await operador.SendAsync(TerminaisApiTests.Abrir(token, "2.1.0"))).StatusCode);

        var versao = await admin.GetFromJsonAsync<SistemaVersao>("/api/sistema/versao");
        Assert.Equal("2.1.0", versao!.VersaoMinimaDoPdv);
    }

    [Fact]
    public async Task Versao_nova_abre_caixa()
    {
        var (_, operador, token) = await _base.Preparar();
        Assert.Equal(HttpStatusCode.OK, (await operador.SendAsync(TerminaisApiTests.Abrir(token, "3.0.0"))).StatusCode);
    }

    private record SistemaVersao(string Versao, string Ambiente, string? VersaoMinimaDoPdv);
}
