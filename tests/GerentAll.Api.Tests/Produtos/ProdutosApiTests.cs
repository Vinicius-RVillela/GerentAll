using System.Net;
using System.Net.Http.Json;
using GerentAll.Api.Tests.Categorias;
using GerentAll.Api.Tests.Fornecedores;
using GerentAll.Application.Categorias;
using GerentAll.Application.Fornecedores;
using GerentAll.Application.Lojas;
using GerentAll.Domain.Entities;
using GerentAll.Domain.Precos;
using GerentAll.Application.Produtos;
using GerentAll.Domain.Enums;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.TestHost;
using Microsoft.Extensions.DependencyInjection;

namespace GerentAll.Api.Tests.Produtos;

public class ProdutosApiTests : IDisposable
{
    private const string Rota = "/api/produtos";
    private const string Ean = "7891000100103";

    private readonly ApiFactory _factory = new();
    private readonly HttpClient _client;
    private readonly LojaRepositorioEmMemoria _loja = new();
    private readonly ProdutoRepositorioEmMemoria _produtos = new();

    public ProdutosApiTests()
    {
        var app = _factory.WithWebHostBuilder(b => b.ConfigureTestServices(s =>
        {
            s.AddSingleton<IProdutoRepositorio>(_produtos);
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

    private static SalvarProdutoRequest Arroz(Guid? categoria = null, Guid? fornecedor = null) =>
        new(" Arroz tipo 1 5kg ", Unidade.UN, PrecoVenda: 27.90m, PrecoCusto: 20m, CodigoBarras: Ean,
            CategoriaId: categoria, FornecedorId: fornecedor, EstoqueMinimo: 10);

    private async Task<T> Post<T>(string rota, object dados)
    {
        var resposta = await _client.PostAsJsonAsync(rota, dados);
        resposta.EnsureSuccessStatusCode();
        return (await resposta.Content.ReadFromJsonAsync<T>())!;
    }

    private Task<ProdutoDto> Criar(SalvarProdutoRequest dados) => Post<ProdutoDto>(Rota, dados);

    private async Task<(CategoriaDto Categoria, FornecedorDto Fornecedor)> Vinculos() =>
        (await Post<CategoriaDto>("/api/categorias", new SalvarCategoriaRequest("Mercearia")),
         await Post<FornecedorDto>("/api/fornecedores",
             new SalvarFornecedorRequest(TipoDeFornecedor.Empresa, "11222333000181", "Distribuidora Exemplo LTDA")));

    private static async Task<string?> Detalhe(HttpResponseMessage r) =>
        (await r.Content.ReadFromJsonAsync<ProblemDetails>())?.Detail;

    [Fact]
    public async Task Criar_devolve_201_com_codigo_interno_categoria_e_fornecedor()
    {
        var (categoria, fornecedor) = await Vinculos();

        var resposta = await _client.PostAsJsonAsync(Rota, Arroz(categoria.Id, fornecedor.Id));

        Assert.Equal(HttpStatusCode.Created, resposta.StatusCode);
        var p = (await resposta.Content.ReadFromJsonAsync<ProdutoDto>())!;
        Assert.Equal(1, p.Codigo);
        Assert.Equal("Arroz tipo 1 5kg", p.Nome);
        Assert.Equal("Mercearia", p.CategoriaNome);
        Assert.Equal(1, p.FornecedorCodigo);
        Assert.Equal("Distribuidora Exemplo LTDA", p.FornecedorNome);
        Assert.Equal(28.32m, p.MargemPercentual);   // sobre a venda
        Assert.Equal(39.5m, p.MarkupPercentual);    // sobre o custo
        Assert.Equal(1, fornecedor.Codigo);
    }

    [Fact]
    public async Task Cada_produto_ganha_o_proximo_codigo()
    {
        var a = await Criar(Arroz());
        var b = await Criar(new SalvarProdutoRequest("Queijo muçarela", Unidade.KG, 49.90m));

        Assert.Equal([1, 2], new[] { a.Codigo, b.Codigo });
        Assert.Null(b.CodigoBarras);
    }

    [Fact]
    public async Task Unidade_vai_como_texto_no_json()
    {
        var resposta = await _client.PostAsJsonAsync(Rota, Arroz());

        Assert.Contains("\"unidade\":\"UN\"", await resposta.Content.ReadAsStringAsync());
    }

    [Theory]
    [InlineData("7891000100104", "Código de barras inválido")]
    [InlineData("123", "Código de barras inválido")]
    public async Task Codigo_de_barras_invalido_devolve_400(string ean, string mensagem)
    {
        var resposta = await _client.PostAsJsonAsync(Rota, Arroz() with { CodigoBarras = ean });

        Assert.Equal(HttpStatusCode.BadRequest, resposta.StatusCode);
        Assert.StartsWith(mensagem, await Detalhe(resposta));
    }

    [Fact]
    public async Task Codigo_de_barras_repetido_devolve_409()
    {
        await Criar(Arroz());

        var resposta = await _client.PostAsJsonAsync(Rota, Arroz() with { Nome = "Outro" });

        Assert.Equal(HttpStatusCode.Conflict, resposta.StatusCode);
    }

    [Fact]
    public async Task Precos_e_unidade_seguem_as_regras_do_dominio()
    {
        var venda = await _client.PostAsJsonAsync(Rota, Arroz() with { PrecoVenda = 0 });
        Assert.Equal("O preço de venda precisa ser maior que zero.", await Detalhe(venda));

        foreach (var sigla in new[] { "XYZ", "" })
        {
            var corpo = System.Text.Json.JsonSerializer.SerializeToNode(Arroz(), System.Text.Json.JsonSerializerOptions.Web)!;
            corpo["unidade"] = sigla;
            var unidade = await _client.PostAsJsonAsync(Rota, corpo);
            Assert.Equal(HttpStatusCode.BadRequest, unidade.StatusCode);
        }
    }

    [Fact]
    public async Task Fornecedor_ou_categoria_que_nao_existe_devolve_400()
    {
        var forn = await _client.PostAsJsonAsync(Rota, Arroz(fornecedor: Guid.NewGuid()));
        var cat = await _client.PostAsJsonAsync(Rota, Arroz(categoria: Guid.NewGuid()));

        Assert.Equal("Fornecedor não encontrado.", await Detalhe(forn));
        Assert.Equal("Categoria não encontrada.", await Detalhe(cat));
    }

    [Fact]
    public async Task Fornecedor_desativado_nao_entra_em_produto_novo_mas_o_antigo_salva()
    {
        var (_, fornecedor) = await Vinculos();
        var produto = await Criar(Arroz(fornecedor: fornecedor.Id));
        await _client.PostAsync($"/api/fornecedores/{fornecedor.Id}/desativar", null);

        var novo = await _client.PostAsJsonAsync(Rota, Arroz(fornecedor: fornecedor.Id) with { CodigoBarras = null });
        Assert.Contains("está desativado", await Detalhe(novo));

        var antigo = await _client.PutAsJsonAsync($"{Rota}/{produto.Id}",
            Arroz(fornecedor: fornecedor.Id) with { PrecoVenda = 29.90m });
        Assert.Equal(HttpStatusCode.OK, antigo.StatusCode);
    }

    [Fact]
    public async Task Atualizar_troca_precos_e_tira_o_fornecedor()
    {
        var (_, fornecedor) = await Vinculos();
        var criado = await Criar(Arroz(fornecedor: fornecedor.Id));

        var resposta = await _client.PutAsJsonAsync($"{Rota}/{criado.Id}", Arroz() with { PrecoVenda = 29.90m });
        var atualizado = (await resposta.Content.ReadFromJsonAsync<ProdutoDto>())!;

        Assert.Equal(29.90m, atualizado.PrecoVenda);
        Assert.Null(atualizado.FornecedorId);
        Assert.Equal(criado.Codigo, atualizado.Codigo);
    }

    [Fact]
    public async Task Tabela_filtra_por_fornecedor_busca_por_codigo_e_esconde_inativos()
    {
        var (categoria, fornecedor) = await Vinculos();
        var arroz = await Criar(Arroz(categoria.Id, fornecedor.Id));
        var queijo = await Criar(new SalvarProdutoRequest("Queijo muçarela", Unidade.KG, 49.90m));

        var doFornecedor = await _client.GetFromJsonAsync<List<ProdutoDto>>($"{Rota}?fornecedorId={fornecedor.Id}");
        Assert.Equal(arroz.Id, Assert.Single(doFornecedor!).Id);

        var porCodigo = await _client.GetFromJsonAsync<List<ProdutoDto>>($"{Rota}?busca={queijo.Codigo}");
        Assert.Equal(queijo.Id, Assert.Single(porCodigo!).Id);

        await _client.PostAsync($"{Rota}/{queijo.Id}/desativar", null);
        var ativos = await _client.GetFromJsonAsync<List<ProdutoDto>>(Rota);
        var todos = await _client.GetFromJsonAsync<List<ProdutoDto>>($"{Rota}?incluirInativos=true");
        Assert.Single(ativos!);
        Assert.Equal(2, todos!.Count);
    }

    [Fact]
    public async Task Buscar_inexistente_devolve_404()
    {
        Assert.Equal(HttpStatusCode.NotFound, (await _client.GetAsync($"{Rota}/{Guid.NewGuid()}")).StatusCode);
    }

    [Fact]
    public async Task Conta_do_preco_usa_as_despesas_da_loja_e_a_perda_do_produto()
    {
        var loja = new Loja("Mercadinho");
        loja.AlterarDespesas(new ParametrosDeVenda(6m, 2m, 7m));
        _loja.Loja = loja;

        var p = await Criar(new SalvarProdutoRequest("Café", Unidade.UN, PrecoVenda: 15m, PrecoCusto: 10m, PerdaPercentual: 5m));

        Assert.Equal(5m, p.PerdaPercentual);
        Assert.Equal(10.53m, p.Preco!.CustoComPerda);
        Assert.Equal(2.22m, p.Preco.LucroLiquido);
        Assert.Equal(12.38m, p.Preco.PrecoMinimo);
        Assert.Equal(SituacaoDoPreco.Lucro, p.Preco.Situacao);
    }

    [Fact]
    public async Task Litro_e_fardo()
    {
        var oleo = await Criar(new SalvarProdutoRequest("Óleo a granel", Unidade.L, 8m));
        var fardo = await Criar(new SalvarProdutoRequest("Refrigerante fardo 6x2L", Unidade.FD, 55m));

        Assert.Equal(Unidade.L, oleo.Unidade);
        Assert.Equal(Unidade.FD, fardo.Unidade);
    }

    [Fact]
    public async Task Busca_pelo_codigo_interno_e_poe_na_tabela_do_fornecedor()
    {
        var (_, fornecedor) = await Vinculos();
        await Criar(Arroz());
        var queijo = await Criar(new SalvarProdutoRequest("Queijo muçarela", Unidade.KG, 49.90m));

        var achado = await _client.GetFromJsonAsync<ProdutoDto>($"{Rota}/codigo/{queijo.Codigo}");
        Assert.Equal("Queijo muçarela", achado?.Nome);
        Assert.Equal(HttpStatusCode.NotFound, (await _client.GetAsync($"{Rota}/codigo/999")).StatusCode);

        var resposta = await _client.PutAsJsonAsync($"{Rota}/{queijo.Id}/fornecedor", new TrocarFornecedorRequest(fornecedor.Id));
        var naTabela = (await resposta.Content.ReadFromJsonAsync<ProdutoDto>())!;
        Assert.Equal(fornecedor.Id, naTabela.FornecedorId);
        Assert.Equal(49.90m, naTabela.PrecoVenda);   // o resto do produto não muda

        var tabela = await _client.GetFromJsonAsync<List<ProdutoDto>>($"{Rota}?fornecedorId={fornecedor.Id}");
        Assert.Equal(queijo.Id, Assert.Single(tabela!).Id);

        var tirar = await _client.PutAsJsonAsync($"{Rota}/{queijo.Id}/fornecedor", new TrocarFornecedorRequest(null));
        Assert.Null((await tirar.Content.ReadFromJsonAsync<ProdutoDto>())!.FornecedorId);
    }

    [Fact]
    public async Task Loja_guarda_as_despesas_e_recusa_soma_de_100_por_cento()
    {
        var ok = await _client.PutAsJsonAsync("/api/loja", new LojaDto("Mercadinho", null, "MG", null, null, null, 6m, 2.5m, 7m));
        Assert.Equal(2.5m, (await ok.Content.ReadFromJsonAsync<LojaDto>())!.TaxaCartaoPercentual);

        var demais = await _client.PutAsJsonAsync("/api/loja", new LojaDto("Mercadinho", null, null, null, null, null, 60m, 20m, 20m));
        Assert.Equal(HttpStatusCode.BadRequest, demais.StatusCode);
    }

    [Fact]
    public async Task Historico_traduz_ids_e_valores_para_gente()
    {
        var (categoria, fornecedor) = await Vinculos();
        var p = await Criar(Arroz());
        var quando = new DateTime(2026, 11, 28, 15, 0, 0, DateTimeKind.Utc);
        _produtos.Historico.AddRange([
            (p.Id, new AlteracaoLida("cadastro", null, "Arroz tipo 1 5kg | venda 27.90", "Gerente", quando)),
            (p.Id, new AlteracaoLida("preco_venda", "27.90", "29.90", "Villela", quando.AddMinutes(1))),
            (p.Id, new AlteracaoLida("categoria_id", null, categoria.Id.ToString(), "Villela", quando.AddMinutes(2))),
            (p.Id, new AlteracaoLida("fornecedor_id", null, fornecedor.Id.ToString(), "Villela", quando.AddMinutes(3))),
            (p.Id, new AlteracaoLida("unidade_id", "1", "5", "Villela", quando.AddMinutes(4))),
            (p.Id, new AlteracaoLida("estoque_minimo", "10.000", "12.500", null, quando.AddMinutes(5))),
            (p.Id, new AlteracaoLida("ativo", "1", "0", "Villela", quando.AddMinutes(6))),
        ]);

        var h = (await _client.GetFromJsonAsync<List<AlteracaoDoProdutoDto>>($"{Rota}/{p.Id}/historico"))!;

        Assert.Equal(7, h.Count);
        Assert.Equal(("Situação", "Ativo", "Inativo"), (h[0].Campo, h[0].De, h[0].Para));
        Assert.Equal(("Estoque mínimo", "10", "12,5"), (h[1].Campo, h[1].De, h[1].Para));
        Assert.Null(h[1].Usuario);
        Assert.Equal(("Unidade", "UN", "FD"), (h[2].Campo, h[2].De, h[2].Para));
        Assert.Equal("#1 · Distribuidora Exemplo LTDA", h[3].Para);
        Assert.Equal("Mercearia", h[4].Para);
        Assert.Equal(("Preço de venda", "R$ 27,90", "R$ 29,90"), (h[5].Campo, h[5].De, h[5].Para));
        Assert.Equal("Arroz tipo 1 5kg · venda R$ 27,90", h[6].Para);
        Assert.Equal(DateTimeKind.Utc, h[6].AlteradoEm.Kind);
    }

    [Fact]
    public async Task Historico_de_produto_que_nao_existe_da_404()
    {
        Assert.Equal(HttpStatusCode.NotFound, (await _client.GetAsync($"{Rota}/{Guid.NewGuid()}/historico")).StatusCode);
    }
}
