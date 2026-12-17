using System.Net;
using System.Net.Http.Json;
using GerentAll.Api.Tests.Auditoria;
using GerentAll.Api.Tests.Banco;
using GerentAll.Api.Tests.Clientes;
using GerentAll.Api.Tests.Estoque;
using GerentAll.Api.Tests.Fornecedores;
using GerentAll.Api.Tests.Produtos;
using GerentAll.Api.Tests.Vendas;
using GerentAll.Application.Auditoria;
using GerentAll.Application.Clientes;
using GerentAll.Application.Contingencia;
using GerentAll.Application.Estoque;
using GerentAll.Application.Lojas;
using GerentAll.Application.Produtos;
using GerentAll.Application.Vendas;
using GerentAll.Domain.Auditoria;
using GerentAll.Domain.Entities;
using GerentAll.Domain.Enums;
using GerentAll.Domain.Vendas;
using GerentAll.Api.Banco;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.AspNetCore.TestHost;
using Microsoft.Extensions.DependencyInjection;

namespace GerentAll.Api.Tests.Contingencia;

/// <summary>A conferência na API principal (9.6): importa pela chave, não duplica e abre pendências.</summary>
public class ConferenciaApiTests : IDisposable
{
    private readonly ApiFactory _factory = new();
    private readonly InstalacaoDeTeste _inst = new();
    private readonly WebApplicationFactory<Program> _app;
    private readonly HttpClient _admin;
    private readonly HttpClient _gerente;
    private readonly HttpClient _operador;
    private readonly ContingenciaRepositorioEmMemoria _repo;
    private readonly PdvRepositorioEmMemoria _pdv;
    private readonly AuditoriaRepositorioEmMemoria _auditoria;

    private sealed class RelogioQueAvanca : TimeProvider
    {
        private DateTimeOffset _agora = DateTimeOffset.UtcNow;
        public override DateTimeOffset GetUtcNow() => _agora = _agora.AddSeconds(2);
    }

    private static readonly Guid Contingencia = Guid.NewGuid();
    private static readonly DateTime Inicio = new(2026, 12, 3, 15, 0, 0, DateTimeKind.Utc);

    public ConferenciaApiTests()
    {
        var estoque = new EstoqueRepositorioEmMemoria();
        _pdv = new PdvRepositorioEmMemoria(estoque);
        _app = _factory.WithWebHostBuilder(b => b.ConfigureTestServices(s =>
        {
            s.AddSingleton<IComandosDoBanco>(_inst.Comandos);
            s.AddSingleton(_inst.Opcoes);
            s.AddSingleton(_inst.Atualizacao);
            s.AddSingleton<IEstoqueRepositorio>(estoque);
            s.AddSingleton<IPdvRepositorio>(_pdv);
            s.AddSingleton<IProdutoRepositorio, ProdutoRepositorioEmMemoria>();
            s.AddSingleton<ILojaRepositorio, LojaRepositorioEmMemoria>();
            s.AddSingleton<IClienteRepositorio, ClienteRepositorioEmMemoria>();
            // Cada leitura do relógio avança 2 s: dois backups seguidos não caem no mesmo segundo.
            s.AddSingleton<TimeProvider>(new RelogioQueAvanca());
        }));
        _repo = (ContingenciaRepositorioEmMemoria)_app.Services.GetRequiredService<IContingenciaRepositorio>();
        _repo.AoGravarSessao = (sessao, aberta) =>
        {
            // Na vida real o conferidor e o caixa leem o mesmo banco: o turno gravado aparece para o fechamento.
            var nova = new SessaoDeCaixa(sessao.CaixaId, sessao.ValorAbertura, sessao.AbertaPor, sessao.AbertaEm);
            typeof(SessaoDeCaixa).GetProperty(nameof(SessaoDeCaixa.Id))!.SetValue(nova, sessao.Id);
            _pdv.Adicionar(nova);
        };
        _auditoria = (AuditoriaRepositorioEmMemoria)_app.Services.GetRequiredService<IAuditoriaRepositorio>();
        _admin = Cliente(Perfil.Admin);
        _gerente = Cliente(Perfil.Gerente);
        _operador = Cliente(Perfil.Operador);
    }

    private HttpClient Cliente(Perfil perfil)
    {
        var c = _app.CreateClient();
        c.DefaultRequestHeaders.Authorization = perfil == Perfil.Admin
            ? ApiFactory.CabecalhoDeAdmin(_app.Services)
            : ApiFactory.Cabecalho(_app.Services, new Usuario($"{perfil}", $"{perfil}@teste.local".ToLowerInvariant(), "hash-qualquer", perfil));
        return c;
    }

    public void Dispose()
    {
        _admin.Dispose();
        _gerente.Dispose();
        _operador.Dispose();
        _factory.Dispose();
        _inst.Dispose();
    }

    private static async Task<T> Ok<T>(Task<HttpResponseMessage> chamada)
    {
        var r = await chamada;
        Assert.True(r.IsSuccessStatusCode, await r.Content.ReadAsStringAsync());
        return (await r.Content.ReadFromJsonAsync<T>())!;
    }

    private static async Task<string?> Detalhe(HttpResponseMessage r) => (await r.Content.ReadFromJsonAsync<ProblemDetails>())?.Detail;

    private static SessaoExportada Turno(Guid? id = null, bool fechado = false, decimal contado = 150m, string? justificativa = null) =>
        new(id ?? Guid.NewGuid(), 1, Guid.NewGuid(), Inicio, 100m, fechado ? Guid.NewGuid() : null,
            fechado ? Inicio.AddHours(8) : null, fechado ? contado : null, justificativa);

    private static VendaExportada Venda(Guid sessao, long numero, Guid? chave = null, string conteudo = "a", decimal total = 20m) =>
        new(Guid.NewGuid(), numero, sessao, Guid.NewGuid(), null, total, 0m, 0m, null, chave ?? Guid.NewGuid(), conteudo,
            Inicio.AddMinutes(numero - 899_999), Inicio.AddMinutes(numero - 899_999),
            [new ItemExportado(Guid.NewGuid(), null, 1m, total, 0m, null)], [new PagamentoExportado("PIX", total, 0m, Inicio)]);

    private static MovimentoExportado Mov(Guid sessao, decimal valor = 30m, int minuto = 30) =>
        new(Guid.NewGuid(), sessao, Guid.NewGuid(), valor, "Depósito", Inicio.AddMinutes(minuto), Guid.NewGuid());

    private static PacoteDaContingencia Pacote(List<SessaoExportada> sessoes, List<VendaExportada>? vendas = null,
        List<MovimentoExportado>? sangrias = null, List<MovimentoExportado>? suprimentos = null, List<TrocaExportada>? trocas = null) =>
        new(1, Contingencia, Inicio, Inicio.AddHours(9), sessoes, vendas ?? [], sangrias ?? [], suprimentos ?? [], trocas ?? []);

    private Task<HttpResponseMessage> Conferir(PacoteDaContingencia p, HttpClient? quem = null) =>
        (quem ?? _admin).PostAsJsonAsync("/api/contingencia/conferir", p);

    private async Task<List<PendenciaDto>> Pendencias(bool abertas = true) =>
        await Ok<List<PendenciaDto>>(_gerente.GetAsync($"/api/contingencia/pendencias?abertas={abertas}".ToLowerInvariant()));

    private void TurnoNaPrincipal(Guid id, bool aberta = true) => _repo.Sessoes[id] = new SessaoNaPrincipal(id, 1, aberta);

    [Fact]
    public async Task Importa_vendas_sangria_e_suprimento_com_backup_antes_e_fecha_a_numeracao()
    {
        var turno = Turno(fechado: false);
        TurnoNaPrincipal(turno.Id);
        var v1 = Venda(turno.Id, 900_000);
        var v2 = Venda(turno.Id, 900_001);

        var r = await Ok<ResultadoDaConferenciaDto>(Conferir(Pacote([turno], [v1, v2], [Mov(turno.Id)], [Mov(turno.Id, 20m, 10)])));

        Assert.Equal(2, r.VendasImportadas);
        Assert.Equal(1, r.SangriasImportadas);
        Assert.Equal(1, r.SuprimentosImportados);
        Assert.Equal(0, r.Pendencias);
        Assert.Equal(900_002, r.ProximoNumeroDaContingencia);
        Assert.Contains("antes-de-conferir", r.BackupAntes);
        Assert.True(File.Exists(Path.Combine(_inst.Pasta, r.BackupAntes!)));
        Assert.Equal(2, _repo.Vendas.Count);
        var auditoria = _auditoria.Linhas.Single(l => l.Acao == AcaoDaAuditoria.ContingenciaConferida);
        Assert.Contains("\"importadas\":2", auditoria.Depois);
    }

    [Fact]
    public async Task Conferir_de_novo_com_o_mesmo_pacote_nao_importa_nada()
    {
        var turno = Turno();
        TurnoNaPrincipal(turno.Id);
        var pacote = Pacote([turno], [Venda(turno.Id, 900_000)], [Mov(turno.Id)]);
        await Ok<ResultadoDaConferenciaDto>(Conferir(pacote));

        var segunda = await Ok<ResultadoDaConferenciaDto>(Conferir(pacote));

        Assert.Equal(0, segunda.VendasImportadas);
        Assert.Equal(1, segunda.VendasJaExistiam);
        Assert.Equal(0, segunda.SangriasImportadas);
        Assert.Equal(0, segunda.Pendencias);
        Assert.Single(_repo.Vendas);
    }

    [Fact]
    public async Task Mesma_chave_com_conteudo_diferente_nao_importa_e_abre_pendencia_critica_uma_vez_so()
    {
        var turno = Turno();
        TurnoNaPrincipal(turno.Id);
        var chave = Guid.NewGuid();
        await Ok<ResultadoDaConferenciaDto>(Conferir(Pacote([turno], [Venda(turno.Id, 900_000, chave, "original")])));
        var adulterada = Pacote([turno], [Venda(turno.Id, 900_000, chave, "outro-conteudo")]);

        var r = await Ok<ResultadoDaConferenciaDto>(Conferir(adulterada));
        var de_novo = await Ok<ResultadoDaConferenciaDto>(Conferir(adulterada));

        Assert.Equal(1, r.VendasRecusadas);
        Assert.Equal(1, r.PendenciasCriticas);
        Assert.Equal(0, de_novo.Pendencias);   // a mesma pendência não abre duas vezes
        var pendencia = Assert.Single(await Pendencias());
        Assert.Equal(TipoDePendencia.ChaveConflitante, pendencia.Tipo);
        Assert.Equal(GravidadeDaPendencia.Critica, pendencia.Gravidade);
        Assert.Equal(chave, pendencia.Chave);
        Assert.Single(_repo.Vendas);
    }

    [Fact]
    public async Task Estoque_que_faltou_importa_a_venda_e_abre_pendencia_de_ajuste()
    {
        var turno = Turno();
        TurnoNaPrincipal(turno.Id);
        var venda = Venda(turno.Id, 900_000);
        _repo.Faltas[venda.Chave] = [new FaltaDeEstoque(venda.Itens[0].ProdutoId, "Café", 1m, 0m, "Estoque insuficiente na principal")];

        var r = await Ok<ResultadoDaConferenciaDto>(Conferir(Pacote([turno], [venda])));

        Assert.Equal(1, r.VendasImportadas);
        var pendencia = Assert.Single(await Pendencias());
        Assert.Equal(TipoDePendencia.Estoque, pendencia.Tipo);
        Assert.Equal(GravidadeDaPendencia.Atencao, pendencia.Gravidade);
        Assert.Equal(900_000, pendencia.Numero);
        Assert.Contains("Café", pendencia.Detalhes);
    }

    [Fact]
    public async Task Venda_que_o_banco_recusou_vira_pendencia_critica_e_as_outras_entram()
    {
        var turno = Turno();
        TurnoNaPrincipal(turno.Id);
        var ruim = Venda(turno.Id, 900_000);
        _repo.ChavesRecusadas.Add(ruim.Chave);

        var r = await Ok<ResultadoDaConferenciaDto>(Conferir(Pacote([turno], [ruim, Venda(turno.Id, 900_001)])));

        Assert.Equal(1, r.VendasImportadas);
        Assert.Equal(1, r.VendasRecusadas);
        var pendencia = Assert.Single(await Pendencias());
        Assert.Equal(TipoDePendencia.NaoImportada, pendencia.Tipo);
        Assert.Contains("não existe na principal", pendencia.Descricao);
    }

    [Fact]
    public async Task Turno_aberto_na_reserva_que_a_principal_nao_conhece_trava_a_conferencia_inteira()
    {
        var desconhecido = Turno(fechado: false);   // aberto lá, e a principal não o tem

        var r = await Conferir(Pacote([desconhecido], [Venda(desconhecido.Id, 900_000)]));

        Assert.Equal(HttpStatusCode.Conflict, r.StatusCode);
        Assert.Contains("Feche o caixa na reserva", await Detalhe(r));
        Assert.Empty(_repo.Vendas);
        Assert.Empty(_repo.Conferencias);
    }

    [Fact]
    public async Task Turno_que_nasceu_na_reserva_e_fechou_entra_aberto_se_o_caixa_esta_livre()
    {
        var turno = Turno(fechado: true, contado: 100m);   // a principal não o conhece, mas ele já fechou lá

        var r = await Ok<ResultadoDaConferenciaDto>(Conferir(Pacote([turno], [Venda(turno.Id, 900_000)], [Mov(turno.Id)])));

        // Entrou aberto, para a sangria passar pelas regras do banco, e a principal o fechou no fim.
        Assert.Equal(turno.Id, Assert.Single(_repo.SessoesGravadas).Id);
        Assert.Equal(1, r.TurnosFechados);
        Assert.Empty(await Pendencias());
    }

    [Fact]
    public async Task Turno_da_reserva_com_outro_turno_aberto_no_mesmo_caixa_entra_fechado_com_pendencia()
    {
        TurnoNaPrincipal(Guid.NewGuid());           // outro turno aberto no caixa 1 da principal
        var turno = Turno(fechado: true);

        await Ok<ResultadoDaConferenciaDto>(Conferir(Pacote([turno], [Venda(turno.Id, 900_000)])));

        Assert.False(_repo.Sessoes[turno.Id].Aberta);
        var pendencia = Assert.Single(await Pendencias());
        Assert.Equal(TipoDePendencia.TurnoFechado, pendencia.Tipo);
    }

    [Fact]
    public async Task Pacote_fora_da_faixa_ou_de_outra_versao_ou_incompleto_volta_400()
    {
        var turno = Turno();
        TurnoNaPrincipal(turno.Id);
        var normal = Venda(turno.Id, 5);                     // número da faixa normal: não é de contingência
        var semItens = Venda(turno.Id, 900_000) with { Itens = [] };
        var repetida = Venda(turno.Id, 900_001);

        foreach (var ruim in new[]
        {
            Pacote([turno], [normal]), Pacote([turno], [semItens]), Pacote([turno], [repetida, repetida]),
            Pacote([turno]) with { Versao = 2 }, Pacote([turno]) with { ContingenciaId = Guid.Empty },
            Pacote([turno with { FechadaEm = Inicio.AddHours(1) }]),                  // fechado sem quem nem quanto
            Pacote([turno], sangrias: [Mov(turno.Id, 0m)]),
        })
            Assert.Equal(HttpStatusCode.BadRequest, (await Conferir(ruim)).StatusCode);
        Assert.Empty(_repo.Conferencias);
    }

    [Fact]
    public async Task So_o_admin_confere_e_so_a_gestao_ve_e_resolve_pendencias()
    {
        var pacote = Pacote([]);

        Assert.Equal(HttpStatusCode.Forbidden, (await Conferir(pacote, _gerente)).StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden, (await Conferir(pacote, _operador)).StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden, (await _operador.GetAsync("/api/contingencia/pendencias")).StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden, (await _operador.PostAsJsonAsync("/api/contingencia/pendencias/1/resolver", new ResolverPendenciaRequest(null))).StatusCode);
        using var anonimo = _app.CreateClient();
        Assert.Equal(HttpStatusCode.Unauthorized, (await anonimo.PostAsJsonAsync("/api/contingencia/conferir", pacote)).StatusCode);
    }

    [Fact]
    public async Task Resolver_pendencia_registra_na_auditoria_e_nao_resolve_duas_vezes()
    {
        var turno = Turno();
        TurnoNaPrincipal(turno.Id);
        var chave = Guid.NewGuid();
        await Conferir(Pacote([turno], [Venda(turno.Id, 900_000, chave, "x")]));
        await Conferir(Pacote([turno], [Venda(turno.Id, 900_000, chave, "y")]));
        var id = Assert.Single(await Pendencias()).Id;

        var resolver = await _gerente.PostAsJsonAsync($"/api/contingencia/pendencias/{id}/resolver", new ResolverPendenciaRequest(" Conferi com o cliente "));
        var denovo = await _gerente.PostAsJsonAsync($"/api/contingencia/pendencias/{id}/resolver", new ResolverPendenciaRequest(null));
        var inexistente = await _gerente.PostAsJsonAsync("/api/contingencia/pendencias/999/resolver", new ResolverPendenciaRequest(null));
        var longa = await _gerente.PostAsJsonAsync($"/api/contingencia/pendencias/{id}/resolver", new ResolverPendenciaRequest(new string('x', 201)));

        Assert.Equal(HttpStatusCode.NoContent, resolver.StatusCode);
        Assert.Equal(HttpStatusCode.Conflict, denovo.StatusCode);
        Assert.Equal(HttpStatusCode.NotFound, inexistente.StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, longa.StatusCode);
        Assert.Empty(await Pendencias());
        Assert.Single(await Pendencias(abertas: false));
        Assert.Single(_auditoria.Linhas, l => l.Acao == AcaoDaAuditoria.PendenciaResolvida);
    }

    [Fact]
    public async Task Sem_backup_de_seguranca_da_principal_a_conferencia_nao_roda()
    {
        _inst.Comandos.Motivo = "O cliente do MariaDB não está instalado.";
        var turno = Turno();
        TurnoNaPrincipal(turno.Id);

        var r = await Conferir(Pacote([turno], [Venda(turno.Id, 900_000)]));

        Assert.Equal(HttpStatusCode.Conflict, r.StatusCode);
        Assert.Contains("backup de segurança", await Detalhe(r));
        Assert.Empty(_repo.Vendas);
        Assert.Empty(_repo.Conferencias);
    }

    [Fact]
    public async Task As_trocas_de_api_da_reserva_vao_para_a_auditoria_da_principal_uma_vez_so()
    {
        var turno = Turno();
        TurnoNaPrincipal(turno.Id);
        var pacote = Pacote([turno], trocas: [new TrocaExportada(Inicio.AddMinutes(1),
            "{\"api\":\"principal\"}", "{\"api\":\"reserva\",\"motivo\":\"A principal caiu\"}")]);

        await Conferir(pacote);
        await Conferir(pacote);

        var troca = Assert.Single(_auditoria.Linhas, l => l.Acao == AcaoDaAuditoria.ApiTrocada);
        Assert.Contains("A principal caiu", troca.Depois);
        Assert.Contains("reserva em contingência", troca.Depois);
    }

    [Fact]
    public async Task O_fechamento_da_reserva_fecha_o_turno_na_principal_e_sem_justificativa_vira_pendencia()
    {
        // O turno de verdade da principal (aberto pelo caixa), e a reserva o fechou lá.
        var sessao = await Ok<SessaoDeCaixaDto>(_operador.PostAsJsonAsync("/api/pdv/caixa/abrir", new AbrirCaixaRequest(100m)));
        TurnoNaPrincipal(sessao.Id);
        var fechado = Turno(sessao.Id, fechado: true, contado: 100m);

        // 100 contados e 100 de abertura: bate com o esperado da principal (sem vendas em dinheiro).
        var ok = await Ok<ResultadoDaConferenciaDto>(Conferir(Pacote([fechado])));
        Assert.Equal(1, ok.TurnosFechados);
        Assert.Equal(HttpStatusCode.NoContent, (await _operador.GetAsync("/api/pdv/caixa")).StatusCode);   // não há turno aberto

        // Outro turno: a diferença passa da tolerância e a reserva não justificou.
        var sessao2 = await Ok<SessaoDeCaixaDto>(_operador.PostAsJsonAsync("/api/pdv/caixa/abrir", new AbrirCaixaRequest(100m)));
        TurnoNaPrincipal(sessao2.Id);
        var errado = await Ok<ResultadoDaConferenciaDto>(Conferir(Pacote([Turno(sessao2.Id, fechado: true, contado: 10m)])));

        Assert.Equal(0, errado.TurnosFechados);
        var pendencia = Assert.Single(await Pendencias());
        Assert.Equal(TipoDePendencia.FechamentoNaReserva, pendencia.Tipo);
        Assert.Contains("justificativa", pendencia.Descricao);
        Assert.Equal(HttpStatusCode.OK, (await _operador.GetAsync("/api/pdv/caixa")).StatusCode);   // o turno segue aberto
    }
}

/// <summary>RN-6.8: a reserva com banco próprio só aceita operações de caixa, com chave e numeração própria.</summary>
public class ReservaApiTests : IDisposable
{
    private readonly ApiFactory _factory = new();
    private readonly WebApplicationFactory<Program> _app;
    private readonly HttpClient _admin;
    private readonly HttpClient _caixa;
    private readonly ContingenciaRepositorioEmMemoria _repo;
    private readonly PdvRepositorioEmMemoria _pdv;
    private readonly EstoqueRepositorioEmMemoria _estoque = new();

    public ReservaApiTests()
    {
        _pdv = new PdvRepositorioEmMemoria(_estoque);
        _app = _factory.WithWebHostBuilder(b =>
        {
            b.UseSetting("Reserva:BancoProprio", "true");
            b.ConfigureTestServices(s =>
            {
                s.AddSingleton<IEstoqueRepositorio>(_estoque);
                s.AddSingleton<IPdvRepositorio>(_pdv);
                s.AddSingleton<IProdutoRepositorio, ProdutoRepositorioEmMemoria>();
                s.AddSingleton<ILojaRepositorio, LojaRepositorioEmMemoria>();
                s.AddSingleton<IClienteRepositorio, ClienteRepositorioEmMemoria>();
            });
        });
        _repo = (ContingenciaRepositorioEmMemoria)_app.Services.GetRequiredService<IContingenciaRepositorio>();
        _admin = _app.CreateClient();
        _admin.DefaultRequestHeaders.Authorization = ApiFactory.CabecalhoDeAdmin(_app.Services);
        _caixa = _app.CreateClient();
        _caixa.DefaultRequestHeaders.Authorization = ApiFactory.Cabecalho(_app.Services,
            new Usuario("Operadora", "ana@teste.local", "hash-qualquer", Perfil.Operador));
    }

    public void Dispose()
    {
        _admin.Dispose();
        _caixa.Dispose();
        _factory.Dispose();
    }

    private static async Task<string?> Detalhe(HttpResponseMessage r) => (await r.Content.ReadFromJsonAsync<ProblemDetails>())?.Detail;

    [Fact]
    public async Task Cadastros_precos_e_ajustes_ficam_congelados_mas_ler_continua()
    {
        foreach (var (metodo, rota) in new[]
        {
            (HttpMethod.Post, "/api/produtos"), (HttpMethod.Put, "/api/produtos/" + Guid.NewGuid()),
            (HttpMethod.Post, "/api/clientes"), (HttpMethod.Post, "/api/usuarios"), (HttpMethod.Delete, "/api/fornecedores/" + Guid.NewGuid()),
            (HttpMethod.Post, "/api/estoque/" + Guid.NewGuid() + "/entrada"),
            (HttpMethod.Post, "/api/terminais/parear"), (HttpMethod.Post, "/api/contingencia/conferir"),
        })
        {
            var r = await _admin.SendAsync(new HttpRequestMessage(metodo, rota) { Content = JsonContent.Create(new { }) });
            Assert.Equal(HttpStatusCode.Conflict, r.StatusCode);
            Assert.Contains("só as operações de caixa", await Detalhe(r));
        }
        Assert.Equal(HttpStatusCode.OK, (await _admin.GetAsync("/api/produtos")).StatusCode);
        Assert.Equal(HttpStatusCode.OK, (await _admin.GetAsync("/api/contingencia")).StatusCode);
        Assert.Null(_repo.Contingencia);   // nada disso inicia a contingência
    }

    [Fact]
    public async Task O_login_do_operador_e_a_consulta_do_cliente_passam_pelo_portao()
    {
        // O PDV reiniciado durante a contingência entra pelo código e consulta cliente: nada disso grava.
        using var anonimo = _app.CreateClient();
        foreach (var rota in new[] { "/api/autenticacao/pdv", "/api/pdv/cliente" })
        {
            var r = await anonimo.PostAsJsonAsync(rota, new { codigo = "1" });
            Assert.NotEqual(HttpStatusCode.Conflict, r.StatusCode);   // passou pelo portão (e parou na autenticação ou na validação)
        }
        Assert.Null(_repo.Contingencia);
    }

    [Fact]
    public async Task Venda_sangria_e_suprimento_exigem_chave_e_a_venda_usa_a_faixa_da_contingencia()
    {
        Assert.Equal(HttpStatusCode.OK, (await _caixa.PostAsJsonAsync("/api/pdv/caixa/abrir", new AbrirCaixaRequest(100m))).StatusCode);

        var semChaveVenda = await _caixa.PostAsJsonAsync("/api/pdv/vendas", new NovaVendaRequest(null, [new ItemDaVendaRequest(Guid.NewGuid(), 1)], []));
        var semChaveSangria = await _caixa.PostAsJsonAsync("/api/pdv/caixa/sangrias", new RegistrarSangriaRequest(5m, "x"));
        var semChaveSuprimento = await _caixa.PostAsJsonAsync("/api/pdv/caixa/suprimentos", new RegistrarSuprimentoRequest(5m, "x"));

        foreach (var r in new[] { semChaveVenda, semChaveSangria, semChaveSuprimento })
        {
            Assert.Equal(HttpStatusCode.BadRequest, r.StatusCode);
            Assert.Contains("chave de idempotência", await Detalhe(r));
        }
        Assert.Equal(HttpStatusCode.OK, (await _caixa.PostAsJsonAsync("/api/pdv/caixa/sangrias",
            new RegistrarSangriaRequest(5m, "x", Guid.NewGuid()))).StatusCode);
    }

    [Fact]
    public async Task A_primeira_operacao_de_caixa_marca_o_inicio_da_contingencia_uma_vez()
    {
        var antes = await _admin.GetFromJsonAsync<SituacaoDaContingenciaDto>("/api/contingencia");
        Assert.Equal(new SituacaoDaContingenciaDto(true, false, null), antes);

        await _caixa.PostAsJsonAsync("/api/pdv/caixa/abrir", new AbrirCaixaRequest(100m));
        var primeira = _repo.Contingencia;
        await _caixa.PostAsJsonAsync("/api/pdv/caixa/sangrias", new RegistrarSangriaRequest(5m, "x", Guid.NewGuid()));

        Assert.NotNull(primeira);
        Assert.Same(primeira, _repo.Contingencia);   // a segunda operação não cria outra
        var depois = await _admin.GetFromJsonAsync<SituacaoDaContingenciaDto>("/api/contingencia");
        Assert.True(depois!.Ativa);
        Assert.Equal(primeira!.IniciadaEm, depois.IniciadaEm);
        var auditoria = (AuditoriaRepositorioEmMemoria)_app.Services.GetRequiredService<IAuditoriaRepositorio>();
        Assert.Single(auditoria.Linhas, l => l.Acao == AcaoDaAuditoria.ContingenciaIniciada);
    }

    [Fact]
    public async Task Requisicao_sem_login_nao_inicia_contingencia()
    {
        using var anonimo = _app.CreateClient();

        var r = await anonimo.PostAsJsonAsync("/api/pdv/caixa/abrir", new AbrirCaixaRequest(100m));

        Assert.Equal(HttpStatusCode.Unauthorized, r.StatusCode);
        Assert.Null(_repo.Contingencia);
    }

    [Fact]
    public async Task Exportacao_e_so_do_admin_e_so_depois_de_a_contingencia_comecar()
    {
        var antes = await _admin.GetAsync("/api/contingencia/exportacao");
        Assert.Equal(HttpStatusCode.Conflict, antes.StatusCode);
        Assert.Contains("ainda não entrou em contingência", await Detalhe(antes));

        await _caixa.PostAsJsonAsync("/api/pdv/caixa/abrir", new AbrirCaixaRequest(100m));

        Assert.Equal(HttpStatusCode.Forbidden, (await _caixa.GetAsync("/api/contingencia/exportacao")).StatusCode);
        var pacote = await _admin.GetFromJsonAsync<PacoteDaContingencia>("/api/contingencia/exportacao");
        Assert.Equal(1, pacote!.Versao);
        Assert.Equal(_repo.Contingencia!.Id, pacote.ContingenciaId);
    }

    [Fact]
    public async Task Na_principal_a_exportacao_e_recusada_e_a_situacao_diz_que_nao_e_reserva()
    {
        using var principal = new ApiFactory();
        using var cliente = principal.CreateClient();
        cliente.DefaultRequestHeaders.Authorization = ApiFactory.CabecalhoDeAdmin(principal.Services);

        var exportar = await cliente.GetAsync("/api/contingencia/exportacao");
        var situacao = await cliente.GetFromJsonAsync<SituacaoDaContingenciaDto>("/api/contingencia");

        Assert.Equal(HttpStatusCode.Conflict, exportar.StatusCode);
        Assert.Equal(new SituacaoDaContingenciaDto(false, false, null), situacao);
    }

    [Fact]
    public void A_reserva_numera_as_vendas_a_partir_de_900_000()
    {
        Assert.Equal(900_000, Domain_PrimeiroNumero());
        static long Domain_PrimeiroNumero() => GerentAll.Domain.Vendas.Venda.PrimeiroNumeroDaContingencia;
    }
}
