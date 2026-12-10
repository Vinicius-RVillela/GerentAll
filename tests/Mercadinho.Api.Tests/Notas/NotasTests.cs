using System.Net;
using System.Net.Http.Json;
using Mercadinho.Api.Tests.Categorias;
using Mercadinho.Api.Tests.Compras;
using Mercadinho.Api.Tests.Estoque;
using Mercadinho.Api.Tests.Financeiro;
using Mercadinho.Api.Tests.Fornecedores;
using Mercadinho.Api.Tests.Produtos;
using Mercadinho.Application.Categorias;
using Mercadinho.Application.Compras;
using Mercadinho.Application.Estoque;
using Mercadinho.Application.Financeiro;
using Mercadinho.Application.Fornecedores;
using Mercadinho.Application.Lojas;
using Mercadinho.Application.Notas;
using Mercadinho.Application.Produtos;
using Mercadinho.Domain.Enums;
using Mercadinho.Domain.Estoque;
using Mercadinho.Domain.Notas;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.TestHost;
using Microsoft.Extensions.DependencyInjection;

namespace Mercadinho.Api.Tests.Notas;

public class LeitorDeNfeTests
{
    internal static string Xml() => File.ReadAllText(Path.Combine(AppContext.BaseDirectory, "Notas", "nfe_exemplo.xml"));

    [Fact]
    public void Le_cabecalho_emitente_e_itens()
    {
        var nfe = LeitorDeNfe.Ler(Xml());

        Assert.Equal("31261111222333000181550010000043211000043218", nfe.Chave.Valor);
        Assert.Equal(4321, nfe.Numero);
        Assert.Equal(438.15m, nfe.ValorTotal);
        Assert.True(nfe.Autorizada);
        Assert.Equal("11222333000181", nfe.Emitente.Cnpj);
        Assert.Equal(1, nfe.Emitente.Crt);
        Assert.Equal("04252011000110", nfe.DocumentoDoDestinatario);
        Assert.Equal(4, nfe.Itens.Count);
    }

    [Fact]
    public void Custo_do_item_soma_frete_e_ipi_e_tira_desconto()
    {
        var itens = LeitorDeNfe.Ler(Xml()).Itens;

        Assert.Equal(246m, itens[0].CustoTotal);    // 240 + 12 de frete − 6 de desconto
        Assert.Equal(3m, itens[0].CreditoIcmsSimples);
        Assert.Equal(78.75m, itens[2].CustoTotal);  // 75 + 3,75 de IPI
        Assert.Null(itens[3].Gtin);                 // "SEM GTIN"
        Assert.Equal(2, itens[1].Rastros.Count);
        Assert.Equal(new DateOnly(2026, 12, 15), itens[1].Rastros[0].Validade);
    }

    [Theory]
    [InlineData("<nada/>", "não é uma NF-e")]
    [InlineData("isto não é xml", "não é um XML válido")]
    public void Arquivo_errado_e_recusado(string xml, string trecho)
    {
        Assert.Contains(trecho, Assert.Throws<ArgumentException>(() => LeitorDeNfe.Ler(xml)).Message);
    }

    [Fact]
    public void Chave_com_digito_errado_e_nfce_sao_recusadas()
    {
        var digitoErrado = Xml().Replace("NFe31261111222333000181550010000043211000043218", "NFe31261111222333000181550010000043211000043219");
        Assert.Contains("chave de acesso", Assert.Throws<ArgumentException>(() => LeitorDeNfe.Ler(digitoErrado)).Message);

        var nfce = Xml().Replace("<mod>55</mod>", "<mod>65</mod>");
        Assert.Contains("NFC-e", Assert.Throws<ArgumentException>(() => LeitorDeNfe.Ler(nfce)).Message);
    }

    [Fact]
    public void Xml_com_DTD_e_recusado()
    {
        const string ataque = """<?xml version="1.0"?><!DOCTYPE x [<!ENTITY e SYSTEM "file:///etc/passwd">]><x>&e;</x>""";
        Assert.Throws<ArgumentException>(() => LeitorDeNfe.Ler(ataque));
    }
}

public partial class NotasApiTests : IDisposable
{
    private readonly ApiFactory _factory = new();
    private readonly HttpClient _client;
    private readonly EstoqueRepositorioEmMemoria _estoque = new();
    private readonly NotaRepositorioEmMemoria _notas = new();
    private readonly FornecedorRepositorioEmMemoria _fornecedores = new();
    private readonly ContaAPagarRepositorioEmMemoria _contas;
    private readonly DevolucaoRepositorioEmMemoria _devolucoes;
    private readonly ProdutoRepositorioEmMemoria _produtos = new();
    private readonly PedidoDeCompraRepositorioEmMemoria _pedidos;

    public HttpClient Cliente => _client;

    public NotasApiTests()
    {
        _contas = new ContaAPagarRepositorioEmMemoria(_notas, _fornecedores);
        _devolucoes = new DevolucaoRepositorioEmMemoria(_notas);
        _pedidos = new PedidoDeCompraRepositorioEmMemoria(_notas, _fornecedores, _produtos);
        _contas.Pedidos = _pedidos;
        var app = _factory.WithWebHostBuilder(b => b.ConfigureTestServices(s =>
        {
            s.AddSingleton<IProdutoRepositorio>(_produtos);
            s.AddSingleton<ICategoriaRepositorio, CategoriaRepositorioEmMemoria>();
            s.AddSingleton<IFornecedorRepositorio>(_fornecedores);
            s.AddSingleton<ILojaRepositorio, LojaRepositorioEmMemoria>();
            s.AddSingleton<IEstoqueRepositorio>(_estoque);
            s.AddSingleton<INotaRepositorio>(_notas);
            s.AddSingleton<IContaAPagarRepositorio>(_contas);
            s.AddSingleton<IDevolucaoRepositorio>(_devolucoes);
            s.AddSingleton<IPedidoDeCompraRepositorio>(_pedidos);
        }));
        _client = app.CreateClient();
        _client.DefaultRequestHeaders.Authorization = ApiFactory.CabecalhoDeAdmin(app.Services);
    }

    public void Dispose()
    {
        _client.Dispose();
        _factory.Dispose();
    }

    private async Task<ProdutoDto> Produto(string nome, string ean)
    {
        var r = await _client.PostAsJsonAsync("/api/produtos", new SalvarProdutoRequest(nome, Unidade.UN, 9.99m, 5m, ean));
        return (await r.Content.ReadFromJsonAsync<ProdutoDto>())!;
    }

    private async Task<PreviaDaNotaDto> Previa()
    {
        var r = await _client.PostAsJsonAsync("/api/notas/previa", new XmlDaNotaRequest(LeitorDeNfeTests.Xml()));
        Assert.True(r.IsSuccessStatusCode, await r.Content.ReadAsStringAsync());
        return (await r.Content.ReadFromJsonAsync<PreviaDaNotaDto>())!;
    }

    private ImportarNotaRequest Pedido(Guid arroz, Guid leite, bool darEntrada = true) => new(LeitorDeNfeTests.Xml(), darEntrada,
    [
        new ItemParaImportar(1, arroz, Fator: 6),
        new ItemParaImportar(2, leite, Fator: 12),
        new ItemParaImportar(3, NovoProduto: new NovoProdutoDaNota("Biscoito maizena 400g", Unidade.UN, 4.49m)),
        new ItemParaImportar(4, Ignorar: true),
    ]);

    [Fact]
    public async Task Previa_acha_os_produtos_pelo_codigo_de_barras_e_sugere_o_fator()
    {
        await Produto("Arroz tipo 1 5kg", "7891000100103");
        await Produto("Leite integral 1L", "7890000002028");

        var p = await Previa();

        Assert.True(p.Fornecedor.Novo);
        Assert.Equal(RegimeTributario.SimplesNacional, p.Fornecedor.Regime);   // CRT 1
        Assert.Contains(p.Avisos, a => a.Titulo == "Fornecedor novo");
        Assert.Equal("Código de barras", p.Itens[0].ProdutoSugerido?.ComoAchou);
        Assert.Equal(6, p.Itens[0].FatorSugerido);    // FD de 2 = 12 UN
        Assert.Equal(12, p.Itens[1].FatorSugerido);   // CX de 2 = 24 UN
        Assert.Null(p.Itens[2].ProdutoSugerido);
        Assert.Equal("L7001", p.Itens[1].Lote);
        Assert.Empty(_notas.Notas);                   // prévia não grava
    }

    [Fact]
    public async Task Importar_cadastra_fornecedor_e_produto_novo_e_da_entrada_no_estoque()
    {
        var arroz = await Produto("Arroz tipo 1 5kg", "7891000100103");
        var leite = await Produto("Leite integral 1L", "7890000002028");

        var r = await _client.PostAsJsonAsync("/api/notas/importar", Pedido(arroz.Id, leite.Id));

        Assert.Equal(HttpStatusCode.Created, r.StatusCode);
        var nota = (await r.Content.ReadFromJsonAsync<NotaDto>())!;
        Assert.Equal(StatusDaNota.Recebida, nota.Status);
        Assert.Equal(20.5m, nota.Itens![0].CustoUnitarioLoja);
        Assert.Equal("Biscoito maizena 400g", nota.Itens[2].ProdutoNome);
        Assert.Null(nota.Itens[3].ProdutoId);

        // Leite: dois lotes, uma entrada para cada (12 + 12).
        var leiteMovs = _estoque.Movimentacoes.Where(m => m.ProdutoId == leite.Id).ToList();
        Assert.Equal([12m, 12m], leiteMovs.Select(m => m.Quantidade));
        Assert.Equal(2, _estoque.Lotes.Count(l => l.ProdutoId == leite.Id));
        Assert.Equal(12, _estoque.Movimentacoes.Single(m => m.ProdutoId == arroz.Id).Quantidade);
        Assert.Equal(4, _estoque.Movimentacoes.Count);   // a sacola foi ignorada

        var custoArroz = await _client.GetFromJsonAsync<ProdutoDto>($"/api/produtos/{arroz.Id}");
        Assert.Equal(20.5m, custoArroz!.PrecoCusto);
        var biscoito = await _client.GetFromJsonAsync<List<ProdutoDto>>("/api/produtos?busca=7896004000015");
        Assert.Equal(2.63m, Assert.Single(biscoito!).PrecoCusto);   // 78,75 ÷ 30, arredondado
        Assert.NotNull(biscoito![0].FornecedorId);
    }

    [Fact]
    public async Task Mesma_nota_duas_vezes_da_409_e_item_sem_decisao_da_400()
    {
        var arroz = await Produto("Arroz", "7891000100103");
        var leite = await Produto("Leite", "7890000002028");

        var faltando = Pedido(arroz.Id, leite.Id) with { Itens = [new ItemParaImportar(1, arroz.Id)] };
        var semDecisao = await _client.PostAsJsonAsync("/api/notas/importar", faltando);
        Assert.Equal(HttpStatusCode.BadRequest, semDecisao.StatusCode);
        Assert.StartsWith("Falta dizer o que fazer com o item 2",
            (await semDecisao.Content.ReadFromJsonAsync<ProblemDetails>())!.Detail);

        (await _client.PostAsJsonAsync("/api/notas/importar", Pedido(arroz.Id, leite.Id))).EnsureSuccessStatusCode();
        var repetida = await _client.PostAsJsonAsync("/api/notas/importar", Pedido(arroz.Id, leite.Id));
        Assert.Equal(HttpStatusCode.Conflict, repetida.StatusCode);
        Assert.Equal(HttpStatusCode.Conflict, (await _client.PostAsJsonAsync("/api/notas/previa",
            new XmlDaNotaRequest(LeitorDeNfeTests.Xml()))).StatusCode);
    }

    [Fact]
    public async Task Importar_sem_entrada_e_receber_depois()
    {
        var arroz = await Produto("Arroz", "7891000100103");
        var leite = await Produto("Leite", "7890000002028");

        var r = await _client.PostAsJsonAsync("/api/notas/importar", Pedido(arroz.Id, leite.Id, darEntrada: false));
        var nota = (await r.Content.ReadFromJsonAsync<NotaDto>())!;
        Assert.Equal(StatusDaNota.Importada, nota.Status);
        Assert.Empty(_estoque.Movimentacoes);

        var pendentes = await _client.GetFromJsonAsync<List<NotaDto>>("/api/notas?status=Importada");
        Assert.Single(pendentes!);

        var recebida = await (await _client.PostAsync($"/api/notas/{nota.Id}/receber", null)).Content.ReadFromJsonAsync<NotaDto>();
        Assert.Equal(StatusDaNota.Recebida, recebida!.Status);
        // Os dois lotes do leite ficaram gravados no item: entram separados, como na importação com entrada.
        Assert.Equal(4, _estoque.Movimentacoes.Count);
        Assert.Equal(["L7001", "L7002"], _estoque.Movimentacoes.Where(m => m.ProdutoId == leite.Id)
            .Select(m => m.Lote!.Codigo).Order().ToArray());
        Assert.All(_estoque.Movimentacoes, m => Assert.Equal(TipoDeMovimentacao.Entrada, m.Tipo));

        var deNovo = await _client.PostAsync($"/api/notas/{nota.Id}/receber", null);
        Assert.Equal(HttpStatusCode.BadRequest, deNovo.StatusCode);
    }

    [Fact]
    public async Task Segunda_nota_do_fornecedor_ja_vem_ligada()
    {
        var arroz = await Produto("Arroz", "7891000100103");
        var leite = await Produto("Leite", "7890000002028");
        (await _client.PostAsJsonAsync("/api/notas/importar", Pedido(arroz.Id, leite.Id))).EnsureSuccessStatusCode();

        var vinculo = await _notas.UltimoVinculoAsync(_notas.Notas[0].FornecedorId, "ARZ5", default);

        Assert.Equal(arroz.Id, vinculo!.ProdutoId);
        Assert.Equal(6, vinculo.Fator);
        Assert.Equal("FD", vinculo.UnidadeComercial);
    }
}
