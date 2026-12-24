using System.Net;
using System.Net.Http.Json;
using GerentAll.Api.Tests.Financeiro;
using GerentAll.Api.Tests.Fornecedores;
using GerentAll.Application.Financeiro;
using GerentAll.Domain.Financeiro;
using GerentAll.Application.Empresa;
using GerentAll.Application.Lojas;
using GerentAll.Domain.Empresa;
using GerentAll.Domain.Entities;
using GerentAll.Domain.Enums;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.AspNetCore.TestHost;
using Microsoft.Extensions.DependencyInjection;

namespace GerentAll.Api.Tests.Empresa;

public class ModulosApiTests : IDisposable
{
    private readonly ApiFactory _factory = new();
    private readonly WebApplicationFactory<Program> _app;
    private readonly HttpClient _admin;
    private readonly HttpClient _gerente;
    private readonly ModuloRepositorioEmMemoria _modulos = new();
    private readonly LojaRepositorioEmMemoria _lojas = new();
    private readonly ImpedimentoFalso _balanca = new(Modulo.Balanca);

    public ModulosApiTests()
    {
        _app = _factory.WithWebHostBuilder(b => b.ConfigureTestServices(s =>
        {
            s.AddSingleton<IModuloRepositorio>(_modulos);
            s.AddSingleton<ILojaRepositorio>(_lojas);
            s.AddSingleton<IImpedimentoDeDesligar>(_balanca);
        }));
        _admin = _app.CreateClient();
        _admin.DefaultRequestHeaders.Authorization = ApiFactory.CabecalhoDeAdmin(_app.Services);
        _gerente = _app.CreateClient();
        _gerente.DefaultRequestHeaders.Authorization = ApiFactory.Cabecalho(_app.Services,
            new Usuario("Gerente de teste", "gerente@teste.local", "hash-qualquer", Perfil.Gerente));
    }

    public void Dispose()
    {
        _admin.Dispose();
        _gerente.Dispose();
        _factory.Dispose();
    }

    [Fact]
    public async Task Fiado_nao_desliga_com_divida_em_aberto_nem_pela_troca_de_ramo()
    {
        var contas = (ContaAReceberRepositorioEmMemoria)_app.Services.GetRequiredService<IContaAReceberRepositorio>();
        var conta = ContaAReceber.Manual(Guid.NewGuid(), "Serviço a prazo", 80m, new DateOnly(2027, 1, 10),
            Guid.NewGuid(), DateTime.UtcNow);
        contas.Dados.Add(conta);
        _lojas.Loja = new Loja("Loja de teste");

        var direto = await Alterar(new ModuloAlterado(Modulo.Fiado, false));
        Assert.Equal(HttpStatusCode.BadRequest, direto.StatusCode);
        Assert.Contains("R$ 80,00 em aberto em 1 conta(s)", await Detalhe(direto));
        Assert.Contains("80,00", (await Listar()).Modulos.Single(m => m.Codigo == Modulo.Fiado).Impedimento);

        var peloRamo = await _admin.PutAsJsonAsync("/api/modulos/ramo",
            new AlterarRamoRequest(RamoDoNegocio.Farmacia, AplicarPadroes: true));
        Assert.Equal(HttpStatusCode.BadRequest, peloRamo.StatusCode);
        Assert.True((await Listar()).Modulos.Single(m => m.Codigo == Modulo.Fiado).Ativo);

        conta.Receber(80m, default, false, FormaDeRecebimento.Pix, null, Guid.NewGuid(), DateTime.UtcNow);
        Assert.Equal(HttpStatusCode.OK, (await Alterar(new ModuloAlterado(Modulo.Fiado, false))).StatusCode);
    }

    private async Task<ModulosDto> Listar() => (await _admin.GetFromJsonAsync<ModulosDto>("/api/modulos"))!;

    private Task<HttpResponseMessage> Alterar(params ModuloAlterado[] mudancas) =>
        _admin.PutAsJsonAsync("/api/modulos", new AlterarModulosRequest([.. mudancas]));

    private static async Task<string?> Detalhe(HttpResponseMessage r) =>
        (await r.Content.ReadFromJsonAsync<ProblemDetails>())?.Detail;

    [Fact]
    public async Task Sem_nada_guardado_fica_como_na_1_0_e_o_ramo_e_mercado()
    {
        var lista = await Listar();

        Assert.Equal(RamoDoNegocio.Mercado, lista.Ramo);
        Assert.Equal(Enum.GetValues<Modulo>().Length, lista.Modulos.Count);
        // Serviços e NFC-e não existiam na 1.0: sem linha no banco, ficam desligados.
        Assert.All(lista.Modulos, m => Assert.Equal(m.Codigo is not (Modulo.Servicos or Modulo.Nfce), m.Ativo));
        Assert.False(lista.Modulos.Single(m => m.Codigo == Modulo.Servicos).LigadoNoRamo);
        Assert.False(lista.Modulos.Single(m => m.Codigo == Modulo.Nfce).LigadoNoRamo);
    }

    [Fact]
    public async Task Modulo_desligado_fecha_as_rotas_dele_e_religado_abre_de_novo()
    {
        Assert.Equal(HttpStatusCode.OK, (await Alterar(new ModuloAlterado(Modulo.Pdv, false), new ModuloAlterado(Modulo.NfeEntrada, false))).StatusCode);

        var caixa = await _admin.GetAsync("/api/pdv/caixa");
        Assert.Equal(HttpStatusCode.Forbidden, caixa.StatusCode);
        Assert.Equal("O módulo PDV (frente de caixa) está desligado nas configurações da empresa.", await Detalhe(caixa));
        var loginPdv = await _app.CreateClient().PostAsJsonAsync("/api/autenticacao/pdv", new { codigo = "1" });
        Assert.Equal(HttpStatusCode.Forbidden, loginPdv.StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden, (await _admin.GetAsync("/api/notas")).StatusCode);

        Assert.Equal(HttpStatusCode.OK, (await Alterar(new ModuloAlterado(Modulo.NfeEntrada, true))).StatusCode);
        Assert.NotEqual(HttpStatusCode.Forbidden, (await _admin.GetAsync("/api/notas")).StatusCode);
        var linha = Assert.Single(_modulos.Linhas, l => l.Codigo == Modulo.Pdv);
        Assert.False(linha.Ativo);
        Assert.NotNull(linha.AlteradoPor);
    }

    [Fact]
    public async Task Coletor_desligado_fecha_o_leitor_do_celular_mesmo_com_o_pdv_ligado()
    {
        await Alterar(new ModuloAlterado(Modulo.Coletor, false));

        Assert.Equal(HttpStatusCode.Forbidden, (await _admin.GetAsync("/api/pdv/leitor")).StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden, (await _admin.GetAsync("/api/sistema/celular")).StatusCode);
    }

    [Fact]
    public async Task Validade_desligada_fecha_o_relatorio_de_vencimento()
    {
        await Alterar(new ModuloAlterado(Modulo.ValidadeLote, false));

        Assert.Equal(HttpStatusCode.Forbidden, (await _admin.GetAsync("/api/relatorios/validade")).StatusCode);
    }

    [Fact]
    public async Task Modulo_com_impedimento_nao_desliga_e_nada_muda()
    {
        _balanca.Motivo = "há uma etiqueta de balança na venda em andamento.";

        var lista = await Listar();
        Assert.Equal(_balanca.Motivo, lista.Modulos.Single(m => m.Codigo == Modulo.Balanca).Impedimento);

        var r = await Alterar(new ModuloAlterado(Modulo.ValidadeLote, false), new ModuloAlterado(Modulo.Balanca, false));
        Assert.Equal(HttpStatusCode.BadRequest, r.StatusCode);
        Assert.Equal("Balança não pode ser desligado: há uma etiqueta de balança na venda em andamento.",
            await Detalhe(r));
        Assert.Empty(_modulos.Linhas);   // nem a validade mudou
    }

    [Fact]
    public async Task Fiado_aparece_liga_e_desligado_fecha_as_contas_a_receber()
    {
        _lojas.Loja = new Loja("Mercearia do Zé");

        Assert.Contains((await Listar()).Modulos, m => m.Codigo == Modulo.Fiado && m.Ativo);

        Assert.Equal(HttpStatusCode.OK, (await Alterar(new ModuloAlterado(Modulo.Fiado, false))).StatusCode);
        var fechada = await _admin.GetAsync("/api/contas-a-receber/resumo");
        Assert.Equal(HttpStatusCode.Forbidden, fechada.StatusCode);
        Assert.Equal("O módulo Fiado e contas a receber está desligado nas configurações da empresa.", await Detalhe(fechada));

        Assert.Equal(HttpStatusCode.OK, (await Alterar(new ModuloAlterado(Modulo.Fiado, true))).StatusCode);
        Assert.NotEqual(HttpStatusCode.Forbidden, (await _admin.GetAsync("/api/contas-a-receber/resumo")).StatusCode);
    }

    [Fact]
    public async Task Pedido_sem_modulo_ou_repetido_e_recusado()
    {
        Assert.Equal(HttpStatusCode.BadRequest, (await Alterar()).StatusCode);
        var repetido = await Alterar(new ModuloAlterado(Modulo.Pdv, false), new ModuloAlterado(Modulo.Pdv, true));
        Assert.Equal("Cada módulo só pode aparecer uma vez.", await Detalhe(repetido));
        var invalido = await _admin.PutAsJsonAsync("/api/modulos", new { modulos = new[] { new { codigo = "Mesas", ativo = true } } });
        Assert.Equal(HttpStatusCode.BadRequest, invalido.StatusCode);
    }

    [Fact]
    public async Task So_o_admin_muda_modulos_e_ramo()
    {
        Assert.Equal(HttpStatusCode.OK, (await _gerente.GetAsync("/api/modulos")).StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden, (await _gerente.PutAsJsonAsync("/api/modulos",
            new AlterarModulosRequest([new(Modulo.Pdv, false)]))).StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden, (await _gerente.PutAsJsonAsync("/api/modulos/ramo",
            new AlterarRamoRequest(RamoDoNegocio.Varejo, true))).StatusCode);
        Assert.Equal(HttpStatusCode.Unauthorized, (await _app.CreateClient().GetAsync("/api/modulos")).StatusCode);
    }

    [Fact]
    public async Task Ramo_precisa_da_empresa_cadastrada()
    {
        var r = await _admin.PutAsJsonAsync("/api/modulos/ramo", new AlterarRamoRequest(RamoDoNegocio.Varejo, false));

        Assert.Equal(HttpStatusCode.BadRequest, r.StatusCode);
        Assert.Equal("Cadastre os dados da empresa antes de escolher o ramo.", await Detalhe(r));
    }

    [Fact]
    public async Task Trocar_de_ramo_nao_mexe_nos_modulos_sem_aplicar_os_padroes()
    {
        _lojas.Loja = new Loja("Bela Moda");

        var previa = (await _admin.GetFromJsonAsync<PreviaDoRamoDto>("/api/modulos/ramo/Varejo/previa"))!;
        Assert.Empty(previa.Ligar);
        Assert.Equal([Modulo.ValidadeLote, Modulo.Balanca], previa.Desligar.Select(m => m.Codigo));
        Assert.Equal(RamoDoNegocio.Mercado, _lojas.Loja.Ramo);   // a prévia não muda nada

        var semAplicar = (await (await _admin.PutAsJsonAsync("/api/modulos/ramo",
            new AlterarRamoRequest(RamoDoNegocio.Varejo, false))).Content.ReadFromJsonAsync<ModulosDto>())!;
        Assert.Equal(RamoDoNegocio.Varejo, semAplicar.Ramo);
        Assert.Equal("Loja de varejo", semAplicar.NomeDoRamo);
        Assert.All(semAplicar.Modulos, m => Assert.Equal(m.Codigo is not (Modulo.Servicos or Modulo.Nfce), m.Ativo));

        var aplicando = (await (await _admin.PutAsJsonAsync("/api/modulos/ramo",
            new AlterarRamoRequest(RamoDoNegocio.Servicos, true))).Content.ReadFromJsonAsync<ModulosDto>())!;
        Assert.All(aplicando.Modulos, m => Assert.Equal(m.LigadoNoRamo, m.Ativo));
        Assert.True(aplicando.Modulos.Single(m => m.Codigo == Modulo.Servicos).Ativo);
        Assert.False(aplicando.Modulos.Single(m => m.Codigo == Modulo.ValidadeLote).Ativo);
    }

    [Fact]
    public async Task Ramo_com_padrao_impedido_nao_troca_nada()
    {
        _lojas.Loja = new Loja("Farmácia Central");
        _balanca.Motivo = "há produtos pesados em uso.";

        var r = await _admin.PutAsJsonAsync("/api/modulos/ramo", new AlterarRamoRequest(RamoDoNegocio.Farmacia, true));

        Assert.Equal(HttpStatusCode.BadRequest, r.StatusCode);
        Assert.Empty(_modulos.Linhas);
        Assert.Equal(HttpStatusCode.BadRequest, (await _admin.GetAsync("/api/modulos/ramo/Padaria/previa")).StatusCode);
    }
}
