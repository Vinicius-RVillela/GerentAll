using System.Net;
using System.Net.Http.Json;
using GerentAll.Api.Autenticacao;
using GerentAll.Api.Tests.Relatorios;
using GerentAll.Application.Auditoria;
using GerentAll.Domain.Auditoria;
using GerentAll.Domain.Entities;
using GerentAll.Domain.Enums;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.AspNetCore.TestHost;
using Microsoft.Extensions.DependencyInjection;

namespace GerentAll.Api.Tests.Auditoria;

/// <summary>Consulta (só Admin), conferência da cadeia de hash e limpeza de 5 anos.</summary>
public class AuditoriaApiTests : IDisposable
{
    private readonly ApiFactory _factory = new();
    private readonly WebApplicationFactory<Program> _app;
    private readonly HttpClient _admin;
    private readonly AuditoriaRepositorioEmMemoria _auditoria = new();
    private readonly Usuario _gerente = new("Gerente Gil", "gil@teste.local", "hash-qualquer", Perfil.Gerente);
    private readonly Usuario _operador = new("Operadora Ana", "ana@teste.local", "hash-qualquer", Perfil.Operador);
    private readonly Guid _arroz = Guid.NewGuid();
    private readonly Guid _cliente = Guid.NewGuid();

    public AuditoriaApiTests()
    {
        _app = _factory.WithWebHostBuilder(b => b.UseSetting("Jwt:HorasDeValidade", "100000").ConfigureTestServices(s =>
        {
            s.AddSingleton<IAuditoriaRepositorio>(_auditoria);
            s.AddSingleton<TimeProvider, RelogioDeBrasilia>();
        }));
        _admin = _app.CreateClient();
        _admin.DefaultRequestHeaders.Authorization = ApiFactory.CabecalhoDeAdmin(_app.Services);
        _auditoria.Nomes[_gerente.Id] = _gerente.Nome;
        _auditoria.Nomes[_operador.Id] = _operador.Nome;
        _auditoria.Nomes[_arroz] = "Arroz 5kg";
        _auditoria.Nomes[_cliente] = "Maria Cliente";
    }

    public void Dispose()
    {
        _admin.Dispose();
        _factory.Dispose();
    }

    private static async Task<T> Ok<T>(Task<HttpResponseMessage> chamada)
    {
        var r = await chamada;
        Assert.True(r.IsSuccessStatusCode, await r.Content.ReadAsStringAsync());
        return (await r.Content.ReadFromJsonAsync<T>())!;
    }

    /// <summary>Quatro registros: 01/12 23h (Brasília) a sangria; 02/12 o resto.</summary>
    private void Registros()
    {
        _auditoria.Gravar(AcaoDaAuditoria.CaixaSangria, "sessao_caixa", Guid.NewGuid().ToString(), null,
            """{"valor": 50.00, "motivo": "Depósito no banco"}""", _operador.Id, OrigemDaAuditoria.Pdv,
            quando: new DateTime(2026, 12, 2, 2, 0, 0, DateTimeKind.Utc));
        _auditoria.Gravar(AcaoDaAuditoria.ProdutoAlterado, "produto", _arroz.ToString(),
            """{"preco_venda": 25.00}""", """{"preco_venda": 27.90}""", _gerente.Id,
            quando: new DateTime(2026, 12, 2, 13, 0, 0, DateTimeKind.Utc));
        _auditoria.Gravar(AcaoDaAuditoria.UsuarioPerfil, "usuario", _operador.Id.ToString(),
            """{"perfil_id": 3}""", """{"perfil_id": 2}""", null,
            quando: new DateTime(2026, 12, 2, 14, 0, 0, DateTimeKind.Utc));
        _auditoria.Gravar(AcaoDaAuditoria.ClienteBloqueio, "cliente", _cliente.ToString(),
            """{"bloqueado": false}""", """{"bloqueado": true}""", _gerente.Id,
            quando: new DateTime(2026, 12, 2, 15, 0, 0, DateTimeKind.Utc));
    }

    [Fact]
    public async Task So_o_admin_ve_a_auditoria()
    {
        using var gerente = _app.CreateClient();
        gerente.DefaultRequestHeaders.Authorization = ApiFactory.Cabecalho(_app.Services, _gerente);
        using var operador = _app.CreateClient();
        operador.DefaultRequestHeaders.Authorization = ApiFactory.Cabecalho(_app.Services, _operador);

        Assert.Equal(HttpStatusCode.Forbidden, (await gerente.GetAsync("/api/auditoria")).StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden, (await gerente.GetAsync("/api/auditoria/conferencia")).StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden, (await operador.GetAsync("/api/auditoria")).StatusCode);
        Assert.Equal(HttpStatusCode.Unauthorized, (await _app.CreateClient().GetAsync("/api/auditoria")).StatusCode);
        Assert.Equal(HttpStatusCode.OK, (await _admin.GetAsync("/api/auditoria")).StatusCode);
    }

    [Fact]
    public async Task Lista_do_mais_novo_com_os_nomes_de_agora_e_os_filtros()
    {
        Registros();

        var tudo = await Ok<PaginaDaAuditoriaDto>(_admin.GetAsync("/api/auditoria"));
        Assert.Equal(4, tudo.Total);
        Assert.Equal([4L, 3, 2, 1], tudo.Itens.Select(i => i.Id));
        var bloqueio = tudo.Itens[0];
        Assert.Equal("Gerente Gil", bloqueio.Usuario);
        Assert.Equal("Maria Cliente", bloqueio.Referente);   // RN-5.3: o nome vem do cadastro, na hora
        Assert.Equal(GrupoDaAuditoria.Pessoas, bloqueio.Grupo);
        Assert.Equal("Cliente bloqueado ou desbloqueado", bloqueio.Descricao);
        Assert.Equal("Arroz 5kg", tudo.Itens[2].Referente);
        Assert.Equal("Operadora Ana", tudo.Itens[1].Referente);
        Assert.Null(tudo.Itens[1].Usuario);
        Assert.Equal(OrigemDaAuditoria.Pdv, tudo.Itens[3].Origem);
        Assert.Equal(DateTimeKind.Utc, tudo.Itens[3].Quando.Kind);

        Assert.Equal([1L], (await Ok<PaginaDaAuditoriaDto>(_admin.GetAsync("/api/auditoria?grupo=caixa"))).Itens.Select(i => i.Id));
        Assert.Equal([4L, 2], (await Ok<PaginaDaAuditoriaDto>(_admin.GetAsync($"/api/auditoria?usuario={_gerente.Id}"))).Itens.Select(i => i.Id));
        // "preço" acha pela descrição da ação; "depósito" pelo que foi gravado.
        Assert.Equal([2L], (await Ok<PaginaDaAuditoriaDto>(_admin.GetAsync("/api/auditoria?texto=pre%C3%A7o"))).Itens.Select(i => i.Id));
        Assert.Equal([1L], (await Ok<PaginaDaAuditoriaDto>(_admin.GetAsync("/api/auditoria?texto=Dep%C3%B3sito"))).Itens.Select(i => i.Id));
        // A sangria foi às 23h de 01/12 em Brasília (02/12 em UTC): fica fora do dia 02.
        Assert.Equal(3, (await Ok<PaginaDaAuditoriaDto>(_admin.GetAsync("/api/auditoria?de=2026-12-02&ate=2026-12-02"))).Total);
        Assert.Equal([1L], (await Ok<PaginaDaAuditoriaDto>(_admin.GetAsync("/api/auditoria?ate=2026-12-01"))).Itens.Select(i => i.Id));

        var pagina2 = await Ok<PaginaDaAuditoriaDto>(_admin.GetAsync("/api/auditoria?pagina=2&tamanho=3"));
        Assert.Equal(4, pagina2.Total);
        Assert.Equal([1L], pagina2.Itens.Select(i => i.Id));
    }

    [Theory]
    [InlineData("grupo=FIADO")]
    [InlineData("tamanho=101")]
    [InlineData("tamanho=0")]
    [InlineData("pagina=0")]
    [InlineData("de=2026-12-02&ate=2026-12-01")]
    public async Task Filtro_invalido_volta_400(string filtro) =>
        Assert.Equal(HttpStatusCode.BadRequest, (await _admin.GetAsync($"/api/auditoria?{filtro}")).StatusCode);

    [Fact]
    public async Task Texto_longo_demais_volta_400() =>
        Assert.Equal(HttpStatusCode.BadRequest,
            (await _admin.GetAsync($"/api/auditoria?texto={new string('a', AuditoriaService.TamanhoMaximoDoTexto + 1)}")).StatusCode);

    [Fact]
    public async Task Conferencia_aponta_linha_alterada_linha_tirada_e_fim_apagado()
    {
        Registros();
        var originais = _auditoria.Linhas.ToList();
        var ultimo = _auditoria.UltimoHash;

        var inteira = await Ok<ConferenciaDaAuditoriaDto>(_admin.GetAsync("/api/auditoria/conferencia"));
        Assert.True(inteira.Integra);
        Assert.Equal(4, inteira.Conferidas);

        // Alguém troca o preço novo direto no banco (o hash fica o antigo).
        var l = originais[1];
        _auditoria.Linhas[1] = new RegistroDeAuditoria(l.Id, l.Quando, l.UsuarioId, l.Origem, l.Grupo, l.Acao,
            l.Entidade, l.EntidadeId, l.Antes, """{"preco_venda": 19.90}""", l.Ip, l.HashAnterior, l.Hash);
        var alterada = await Ok<ConferenciaDaAuditoriaDto>(_admin.GetAsync("/api/auditoria/conferencia"));
        Assert.False(alterada.Integra);
        Assert.Equal(2, alterada.PrimeiraLinhaComProblema);
        Assert.Contains("alterado", alterada.Problema);

        // Tira uma linha do meio.
        _auditoria.Linhas.Clear();
        _auditoria.Linhas.AddRange(originais.Where(x => x.Id != 3));
        var cortada = await Ok<ConferenciaDaAuditoriaDto>(_admin.GetAsync("/api/auditoria/conferencia"));
        Assert.Equal(4, cortada.PrimeiraLinhaComProblema);
        Assert.Contains("cortada", cortada.Problema);

        // Tira a última (a cadeia ainda guarda o hash dela).
        _auditoria.Linhas.Clear();
        _auditoria.Linhas.AddRange(originais.Take(3));
        _auditoria.UltimoHash = ultimo;
        var semFim = await Ok<ConferenciaDaAuditoriaDto>(_admin.GetAsync("/api/auditoria/conferencia"));
        Assert.False(semFim.Integra);
        Assert.Equal(3, semFim.PrimeiraLinhaComProblema);
        Assert.Contains("fim", semFim.Problema);

        // Tira a primeira sem a limpeza de 5 anos.
        _auditoria.Linhas.Clear();
        _auditoria.Linhas.AddRange(originais.Skip(1));
        var semComeco = await Ok<ConferenciaDaAuditoriaDto>(_admin.GetAsync("/api/auditoria/conferencia"));
        Assert.Equal(2, semComeco.PrimeiraLinhaComProblema);
        Assert.Contains("primeiros", semComeco.Problema);
    }

    [Fact]
    public async Task Limpeza_tira_so_o_que_passou_de_5_anos_anota_e_a_cadeia_continua_inteira()
    {
        _auditoria.Gravar(AcaoDaAuditoria.Backup, "backup", "a", quando: new DateTime(2020, 1, 1, 0, 0, 0, DateTimeKind.Utc));
        _auditoria.Gravar(AcaoDaAuditoria.Backup, "backup", "b", quando: new DateTime(2021, 11, 1, 0, 0, 0, DateTimeKind.Utc));
        _auditoria.Gravar(AcaoDaAuditoria.Backup, "backup", "c", quando: new DateTime(2022, 1, 1, 0, 0, 0, DateTimeKind.Utc));

        using (var escopo = _app.Services.CreateScope())
            Assert.Equal(2, await escopo.ServiceProvider.GetRequiredService<AuditoriaService>().LimparAsync(default));

        Assert.Equal(["c", null], _auditoria.Linhas.Select(l => l.EntidadeId));
        var limpeza = _auditoria.Linhas[^1];
        Assert.Equal(AcaoDaAuditoria.Limpeza, limpeza.Acao);
        Assert.Equal(OrigemDaAuditoria.Sistema, limpeza.Origem);   // fora de uma requisição
        Assert.Null(limpeza.UsuarioId);
        Assert.Contains("\"apagadas\":2", limpeza.Depois);
        Assert.True((await Ok<ConferenciaDaAuditoriaDto>(_admin.GetAsync("/api/auditoria/conferencia"))).Integra);

        // De novo no mesmo dia: nada a apagar, nada anotado.
        using (var escopo = _app.Services.CreateScope())
            Assert.Equal(0, await escopo.ServiceProvider.GetRequiredService<AuditoriaService>().LimparAsync(default));
        Assert.Equal(2, _auditoria.Linhas.Count);
    }

    [Fact]
    public async Task Registrar_uma_vez_nao_repete_a_versao_em_uso()
    {
        using var escopo = _app.Services.CreateScope();
        var servico = escopo.ServiceProvider.GetRequiredService<AuditoriaService>();

        Assert.True(await servico.RegistrarUmaVezAsync(AcaoDaAuditoria.VersaoEmUso, "sistema", "2.0.0", new { versao = "2.0.0" }, default));
        Assert.False(await servico.RegistrarUmaVezAsync(AcaoDaAuditoria.VersaoEmUso, "sistema", "2.0.0", new { versao = "2.0.0" }, default));
        Assert.True(await servico.RegistrarUmaVezAsync(AcaoDaAuditoria.VersaoEmUso, "sistema", "2.0.1", new { versao = "2.0.1" }, default));
        Assert.Equal(2, _auditoria.Linhas.Count);
        await Assert.ThrowsAsync<InvalidOperationException>(() => servico.RegistrarAsync("INVENTADA", "x", ct: default));
    }

    [Theory]
    [InlineData("/api/pdv/vendas", OrigemDaAuditoria.Pdv)]
    [InlineData("/api/pdv/leitor", OrigemDaAuditoria.Coletor)]
    [InlineData("/api/pdv/leitor/123", OrigemDaAuditoria.Coletor)]
    [InlineData("/api/pdvx", OrigemDaAuditoria.Gerenciamento)]
    [InlineData("/api/produtos/1", OrigemDaAuditoria.Gerenciamento)]
    public void Origem_vem_da_rota(string rota, string origem) =>
        Assert.Equal(origem, UsuarioAtualHttp.OrigemDaRota(new PathString(rota)));

    [Fact]
    public void Fora_de_uma_requisicao_a_origem_e_o_sistema() =>
        Assert.Equal(OrigemDaAuditoria.Sistema, UsuarioAtualHttp.OrigemDaRota(null));
}
