using System.Net;
using System.Net.Http.Json;
using Mercadinho.Api.Tests.Categorias;
using Mercadinho.Api.Tests.Fornecedores;
using Mercadinho.Application.Categorias;
using Mercadinho.Application.Fornecedores;
using Mercadinho.Application.Lojas;
using Mercadinho.Application.Produtos;
using Mercadinho.Domain.Enums;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.AspNetCore.TestHost;
using Microsoft.Extensions.DependencyInjection;

namespace Mercadinho.Api.Tests.Produtos;

/// <summary>Dados fiscais do produto (NCM, CEST, tributação) e da loja (IE, endereço, NFC-e).</summary>
public class DadosFiscaisApiTests : IDisposable
{
    private const string Rota = "/api/produtos";
    private const string Csc = "ABCDEF1234567890ABCDEF";

    private readonly ApiFactory _factory = new();
    private readonly WebApplicationFactory<Program> _app;
    private readonly HttpClient _client;
    private readonly LojaRepositorioEmMemoria _loja = new();

    public DadosFiscaisApiTests()
    {
        var app = _app = _factory.WithWebHostBuilder(b => b.ConfigureTestServices(s =>
        {
            s.AddSingleton<IProdutoRepositorio>(new ProdutoRepositorioEmMemoria());
            s.AddSingleton<ICategoriaRepositorio, CategoriaRepositorioEmMemoria>();
            s.AddSingleton<IFornecedorRepositorio, FornecedorRepositorioEmMemoria>();
            s.AddSingleton<ILojaRepositorio>(_loja);
        }));
        _client = app.CreateClient();
        _client.DefaultRequestHeaders.Authorization = ApiFactory.CabecalhoDeAdmin(app.Services);
    }

    public void Dispose()
    {
        _client.Dispose();
        _factory.Dispose();
    }

    private async Task<ProdutoDto> Criar(string nome, FiscalDoProdutoRequest? fiscal = null)
    {
        var r = await _client.PostAsJsonAsync(Rota, new SalvarProdutoRequest(nome, Unidade.UN, 9.99m, 5m, Fiscal: fiscal));
        Assert.True(r.IsSuccessStatusCode, await r.Content.ReadAsStringAsync());
        return (await r.Content.ReadFromJsonAsync<ProdutoDto>())!;
    }

    private Task<HttpResponseMessage> SalvarLoja(LojaDto dados) => _client.PutAsJsonAsync("/api/loja", dados);

    private static LojaDto LojaCompleta(RegimeTributario regime = RegimeTributario.SimplesNacional, string? csc = Csc) =>
        new("Mercadinho Bom Preço", "04252011000110", "MG", "Belo Horizonte", "3106200", regime,
            InscricaoEstadual: "062.307.904.0081", Cep: "30130-010", Logradouro: "Rua da Bahia", Numero: "100",
            Bairro: "Centro", AmbienteNfce: AmbienteDaNfce.Homologacao, SerieNfce: 1, CscId: "000001", Csc: csc);

    [Fact]
    public async Task Produto_com_st_no_simples_sai_com_cfop_5405_e_csosn_500()
    {
        await SalvarLoja(LojaCompleta());

        var refri = await Criar("Refrigerante 2L",
            new FiscalDoProdutoRequest("2202.10.00", "03.007.00", Icms: TributacaoIcms.SubstituicaoTributaria,
                PisCofins: TributacaoPisCofins.Monofasico));

        var f = refri.Fiscal!;
        Assert.Equal("22021000", f.Ncm);
        Assert.Equal("0300700", f.Cest);
        Assert.Equal("5405", f.Cfop);
        Assert.Equal("CSOSN 500", f.SituacaoIcms);
        Assert.Equal("04", f.SituacaoPisCofins);
        Assert.Empty(f.Pendencias);
    }

    [Fact]
    public async Task Produto_sem_dados_fiscais_aparece_no_filtro_de_pendencia()
    {
        await SalvarLoja(LojaCompleta(RegimeTributario.LucroPresumido));
        var semNada = await Criar("Pão francês");
        var semAliquota = await Criar("Arroz 5kg", new FiscalDoProdutoRequest("10063021"));
        var completo = await Criar("Feijão 1kg", new FiscalDoProdutoRequest("07133399", AliquotaIcms: 18m));

        Assert.Contains("Falta o NCM.", semNada.Fiscal!.Pendencias);
        Assert.Equal("CST 00", completo.Fiscal!.SituacaoIcms);
        Assert.Contains(semAliquota.Fiscal!.Pendencias, p => p.Contains("alíquota"));

        var pendentes = await _client.GetFromJsonAsync<List<ProdutoDto>>($"{Rota}?soComPendenciaFiscal=true");
        Assert.Equal(["Arroz 5kg", "Pão francês"], pendentes!.Select(p => p.Nome).Order());
        Assert.Equal(3, (await _client.GetFromJsonAsync<List<ProdutoDto>>(Rota))!.Count);
    }

    [Fact]
    public async Task Atualizar_sem_os_dados_fiscais_mantem_os_que_ja_estavam()
    {
        var arroz = await Criar("Arroz 5kg", new FiscalDoProdutoRequest("10063021"));

        var semFiscal = await _client.PutAsJsonAsync($"{Rota}/{arroz.Id}",
            new SalvarProdutoRequest("Arroz tipo 1 5kg", Unidade.UN, 10.99m, 5m));
        Assert.Equal("10063021", (await semFiscal.Content.ReadFromJsonAsync<ProdutoDto>())!.Fiscal!.Ncm);

        var trocado = await _client.PutAsJsonAsync($"{Rota}/{arroz.Id}",
            new SalvarProdutoRequest("Arroz tipo 1 5kg", Unidade.UN, 10.99m, 5m,
                Fiscal: new FiscalDoProdutoRequest("10063029", Icms: TributacaoIcms.Isento)));
        var depois = (await trocado.Content.ReadFromJsonAsync<ProdutoDto>())!.Fiscal!;
        Assert.Equal("10063029", depois.Ncm);
        Assert.Equal(TributacaoIcms.Isento, depois.Icms);
    }

    [Fact]
    public async Task Ncm_errado_da_400_com_a_explicacao()
    {
        var r = await _client.PostAsJsonAsync(Rota,
            new SalvarProdutoRequest("Arroz", Unidade.UN, 9.99m, Fiscal: new FiscalDoProdutoRequest("1234")));

        Assert.Equal(HttpStatusCode.BadRequest, r.StatusCode);
        Assert.Contains("8 números", await r.Content.ReadAsStringAsync());
    }

    [Fact]
    public async Task Sem_regime_da_loja_nao_ha_codigos_da_nfce()
    {
        var arroz = await Criar("Arroz 5kg", new FiscalDoProdutoRequest("10063021"));

        Assert.Null(arroz.Fiscal!.Cfop);
        Assert.Null(arroz.Fiscal.SituacaoIcms);
        Assert.Empty(arroz.Fiscal.Pendencias);
    }

    [Fact]
    public async Task Csc_e_guardado_mas_nunca_volta_pela_api()
    {
        var r = await SalvarLoja(LojaCompleta());
        Assert.True(r.IsSuccessStatusCode, await r.Content.ReadAsStringAsync());
        Assert.DoesNotContain(Csc, await r.Content.ReadAsStringAsync());

        var resposta = await _client.GetAsync("/api/loja");
        var json = await resposta.Content.ReadAsStringAsync();
        Assert.DoesNotContain(Csc, json);
        var loja = (await resposta.Content.ReadFromJsonAsync<LojaDto>())!;
        Assert.True(loja.CscConfigurado);
        Assert.Null(loja.Csc);
        Assert.Empty(loja.PendenciasNfce!);
        Assert.Equal("0623079040081", loja.InscricaoEstadual);
        Assert.Equal("30130010", loja.Cep);

        // Salvar de novo sem o CSC (a tela não tem como mandar) mantém o guardado.
        var deNovo = (await (await SalvarLoja(LojaCompleta(csc: null))).Content.ReadFromJsonAsync<LojaDto>())!;
        Assert.True(deNovo.CscConfigurado);
        Assert.Equal(Csc, _loja.Loja!.Csc);
    }

    [Fact]
    public async Task Loja_sem_dados_lista_o_que_falta_e_recusa_dado_errado()
    {
        var r = await SalvarLoja(new LojaDto("Mercadinho", null, null, null, null, null));
        var loja = (await r.Content.ReadFromJsonAsync<LojaDto>())!;
        Assert.False(loja.CscConfigurado);
        Assert.Equal(6, loja.PendenciasNfce!.Count);
        Assert.Equal(7, loja.DiasAlertaValidade);

        Assert.Equal(HttpStatusCode.BadRequest, (await SalvarLoja(LojaCompleta() with { Cep = "123" })).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await SalvarLoja(LojaCompleta() with { SerieNfce = 900 })).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await SalvarLoja(LojaCompleta() with { Csc = "curto" })).StatusCode);
    }

    [Fact]
    public async Task Operador_ve_a_loja_sem_o_csc_e_nao_altera()
    {
        await SalvarLoja(LojaCompleta());
        using var operador = _app.CreateClient();
        operador.DefaultRequestHeaders.Authorization = ApiFactory.Cabecalho(_app.Services,
            new Domain.Entities.Usuario("Operador", "op@teste.local", "hash", Perfil.Operador));

        var json = await operador.GetStringAsync("/api/loja");
        Assert.DoesNotContain(Csc, json);
        Assert.Equal(HttpStatusCode.Forbidden, (await operador.PutAsJsonAsync("/api/loja", LojaCompleta())).StatusCode);
    }
}
