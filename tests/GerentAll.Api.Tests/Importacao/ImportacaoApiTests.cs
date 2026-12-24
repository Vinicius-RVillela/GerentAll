using System.Net;
using System.Net.Http.Json;
using GerentAll.Api.Tests.Auditoria;
using GerentAll.Api.Tests.Categorias;
using GerentAll.Api.Tests.Clientes;
using GerentAll.Api.Tests.Estoque;
using GerentAll.Api.Tests.Fornecedores;
using GerentAll.Api.Tests.Produtos;
using GerentAll.Application.Auditoria;
using GerentAll.Application.Categorias;
using GerentAll.Application.Clientes;
using GerentAll.Application.Estoque;
using GerentAll.Application.Fornecedores;
using GerentAll.Application.Importacao;
using GerentAll.Application.Lojas;
using GerentAll.Application.Produtos;
using GerentAll.Domain.Auditoria;
using GerentAll.Domain.Entities;
using GerentAll.Domain.Enums;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.AspNetCore.TestHost;
using Microsoft.Extensions.DependencyInjection;

namespace GerentAll.Api.Tests.Importacao;

/// <summary>Importação de produtos e clientes por planilha CSV: prévia sem gravar, importação, erros por linha.</summary>
public class ImportacaoApiTests : IDisposable
{
    private readonly ApiFactory _factory = new();
    private readonly WebApplicationFactory<Program> _app;
    private readonly HttpClient _gestao;
    private readonly HttpClient _operador;
    private readonly ClienteRepositorioEmMemoria _clientes = new();

    // EAN-13 válidos (dígito verificador conferido).
    private const string Arroz = "7891000100103";
    private const string Feijao = "7891000053508";
    private const string Cafe = "7891910000197";

    public ImportacaoApiTests()
    {
        _app = _factory.WithWebHostBuilder(b => b.ConfigureTestServices(s =>
        {
            s.AddSingleton<IProdutoRepositorio, ProdutoRepositorioEmMemoria>();
            s.AddSingleton<ICategoriaRepositorio, CategoriaRepositorioEmMemoria>();
            s.AddSingleton<IFornecedorRepositorio, FornecedorRepositorioEmMemoria>();
            s.AddSingleton<ILojaRepositorio, LojaRepositorioEmMemoria>();
            s.AddSingleton<IEstoqueRepositorio, EstoqueRepositorioEmMemoria>();
            s.AddSingleton<IClienteRepositorio>(_clientes);
        }));
        _gestao = _app.CreateClient();
        _gestao.DefaultRequestHeaders.Authorization = ApiFactory.CabecalhoDeAdmin(_app.Services);
        _operador = _app.CreateClient();
        _operador.DefaultRequestHeaders.Authorization = ApiFactory.Cabecalho(_app.Services,
            new Usuario("Caixa de teste", "caixa@teste.local", "hash-qualquer", Perfil.Operador));
    }

    public void Dispose()
    {
        _gestao.Dispose();
        _operador.Dispose();
        _factory.Dispose();
    }

    private static string Csv(params string[] linhas) => string.Join("\n", linhas);

    private async Task<PreviaDaImportacaoDto> PreviaDeProdutos(string csv, Dictionary<string, string?>? mapa = null,
        bool criarCategorias = true)
    {
        var r = await _gestao.PostAsJsonAsync("/api/importacao/produtos/previa",
            new ImportarProdutosRequest(csv, mapa, criarCategorias));
        Assert.Equal(HttpStatusCode.OK, r.StatusCode);
        return (await r.Content.ReadFromJsonAsync<PreviaDaImportacaoDto>())!;
    }

    private async Task<ResultadoDaImportacaoDto> ImportarProdutos(string csv, Dictionary<string, string?>? mapa = null,
        bool criarCategorias = true, bool lancarEstoque = true)
    {
        var r = await _gestao.PostAsJsonAsync("/api/importacao/produtos",
            new ImportarProdutosRequest(csv, mapa, criarCategorias, lancarEstoque));
        Assert.Equal(HttpStatusCode.OK, r.StatusCode);
        return (await r.Content.ReadFromJsonAsync<ResultadoDaImportacaoDto>())!;
    }

    private async Task<List<ProdutoDto>> Produtos() =>
        (await _gestao.GetFromJsonAsync<List<ProdutoDto>>("/api/produtos?incluirInativos=true"))!;

    private static readonly string ArquivoDeProdutos = Csv(
        "Código de Barras;Produto;UN;Preço;Custo;Estoque;Grupo",
        $"{Arroz};Arroz 5kg;UN;\"R$ 24,90\";18,50;12;Mercearia",
        $"{Feijao};Feijão carioca 1kg;UN;8,99;6,20;30;Mercearia",
        $"{Cafe};Café torrado 500g;un;1.234,50;;;Bebidas");

    // ------------------------------------------------------------------ produtos: prévia

    [Fact]
    public async Task Previa_descobre_as_colunas_pelos_nomes_e_nao_grava_nada()
    {
        var previa = await PreviaDeProdutos(ArquivoDeProdutos);

        Assert.Equal(";", previa.Delimitador);
        Assert.Empty(previa.CamposQueFaltam);
        Assert.Equal("Produto", previa.Mapeamento[CamposDeProduto.Nome]);
        Assert.Equal("Preço", previa.Mapeamento[CamposDeProduto.PrecoDeVenda]);
        Assert.Equal("Código de Barras", previa.Mapeamento[CamposDeProduto.CodigoDeBarras]);
        Assert.Equal("Grupo", previa.Mapeamento[CamposDeProduto.Categoria]);
        Assert.Equal(3, previa.TotalDeLinhas);
        Assert.Equal(3, previa.Novas);
        Assert.Equal(0, previa.ComErro);
        Assert.Equal(2, previa.CategoriasNovas);
        Assert.Equal(24.90m, previa.Amostra[0].PrecoDeVenda);
        Assert.Equal(1234.50m, previa.Amostra[2].PrecoDeVenda);

        Assert.Empty(await Produtos());
        var categorias = await _gestao.GetFromJsonAsync<List<CategoriaDto>>("/api/categorias");
        Assert.Empty(categorias!);
    }

    [Fact]
    public async Task Erro_de_NCM_aparece_sem_o_sufixo_tecnico_do_dotnet()
    {
        var previa = await PreviaDeProdutos(Csv("nome;preco;ncm", "Arroz;24,90;123"));

        Assert.Equal(1, previa.ComErro);
        Assert.Contains("NCM", previa.Erros[0].Mensagem);
        Assert.DoesNotContain("Parameter", previa.Erros[0].Mensagem);
    }

    [Fact]
    public async Task Previa_mostra_o_erro_de_cada_linha_com_o_numero_dela()
    {
        var csv = Csv(
            "nome;preco;unidade;ean",
            $"Arroz 5kg;24,90;UN;{Arroz}",
            ";5,00;UN;",                         // linha 3: sem nome
            "Sabão;abc;UN;",                     // linha 4: preço inválido
            "Fita;3,50;XYZ;",                    // linha 5: unidade desconhecida
            $"Arroz repetido;9,90;UN;{Arroz}",   // linha 6: mesmo EAN da linha 2
            "Água;2,00;UN;123");                 // linha 7: EAN inválido: só aviso

        var previa = await PreviaDeProdutos(csv);

        Assert.Equal(2, previa.Novas);   // Arroz e Água
        Assert.Equal(4, previa.ComErro);
        Assert.Equal([3, 4, 5, 6], previa.Erros.Select(e => e.Linha).ToArray());
        Assert.Contains("nome", previa.Erros[0].Mensagem);
        Assert.Contains("abc", previa.Erros[1].Mensagem);
        Assert.Contains("XYZ", previa.Erros[2].Mensagem);
        Assert.Contains("linha 2", previa.Erros[3].Mensagem);
        Assert.Equal(1, previa.ComAviso);   // o EAN inválido da Água
    }

    [Fact]
    public async Task Previa_sem_coluna_de_nome_ou_de_preco_diz_o_que_falta()
    {
        var previa = await PreviaDeProdutos(Csv("codigo;custo", "1;2"));

        Assert.Contains(CamposDeProduto.Nome, previa.CamposQueFaltam);
        Assert.Contains(CamposDeProduto.PrecoDeVenda, previa.CamposQueFaltam);
        Assert.Equal(0, previa.Novas);

        var r = await _gestao.PostAsJsonAsync("/api/importacao/produtos", new ImportarProdutosRequest(Csv("codigo;custo", "1;2")));
        Assert.Equal(HttpStatusCode.BadRequest, r.StatusCode);
    }

    [Fact]
    public async Task Mapeamento_da_pessoa_vale_mais_que_o_palpite_e_coluna_inexistente_e_recusada()
    {
        var csv = Csv("A;B;C", "Arroz;24,90;x");
        var mapa = new Dictionary<string, string?>
        {
            [CamposDeProduto.Nome] = "A", [CamposDeProduto.PrecoDeVenda] = "B",
        };
        var previa = await PreviaDeProdutos(csv, mapa);
        Assert.Equal(1, previa.Novas);
        Assert.Null(previa.Mapeamento[CamposDeProduto.Unidade]);

        var ruim = new Dictionary<string, string?> { [CamposDeProduto.Nome] = "Z", [CamposDeProduto.PrecoDeVenda] = "B" };
        var r = await _gestao.PostAsJsonAsync("/api/importacao/produtos/previa", new ImportarProdutosRequest(csv, ruim));
        Assert.Equal(HttpStatusCode.BadRequest, r.StatusCode);
    }

    [Fact]
    public async Task Categoria_inexistente_e_recusada_quando_nao_e_para_criar()
    {
        var previa = await PreviaDeProdutos(ArquivoDeProdutos, criarCategorias: false);

        Assert.Equal(0, previa.Novas);
        Assert.Equal(3, previa.ComErro);
        Assert.Contains("Mercearia", previa.Erros[0].Mensagem);

        var resultado = await ImportarProdutos(ArquivoDeProdutos, criarCategorias: false);
        Assert.Equal(0, resultado.Criados);
        Assert.Empty(await Produtos());
    }

    // ------------------------------------------------------------------ produtos: importação

    [Fact]
    public async Task Importar_cria_produtos_categorias_e_o_estoque_de_abertura()
    {
        var resultado = await ImportarProdutos(ArquivoDeProdutos);

        Assert.Equal(3, resultado.Criados);
        Assert.Equal(2, resultado.CategoriasCriadas);
        Assert.Equal(2, resultado.EstoqueLancado);   // o café veio sem estoque
        Assert.False(resultado.Interrompida);
        Assert.Empty(resultado.Erros);

        var produtos = await Produtos();
        Assert.Equal(3, produtos.Count);
        var arroz = produtos.Single(p => p.CodigoBarras == Arroz);
        Assert.Equal("Arroz 5kg", arroz.Nome);
        Assert.Equal(24.90m, arroz.PrecoVenda);
        Assert.Equal(18.50m, arroz.PrecoCusto);
        Assert.Equal("Mercearia", arroz.CategoriaNome);
        Assert.Equal(1234.50m, produtos.Single(p => p.CodigoBarras == Cafe).PrecoVenda);

        var saldos = await _gestao.GetFromJsonAsync<List<SaldoDto>>("/api/estoque");
        Assert.Equal(12m, saldos!.Single(s => s.ProdutoId == arroz.Id).Saldo);
        Assert.Equal(30m, saldos!.Single(s => s.ProdutoId == produtos.Single(p => p.CodigoBarras == Feijao).Id).Saldo);

        var categorias = await _gestao.GetFromJsonAsync<List<CategoriaDto>>("/api/categorias");
        Assert.Equal(["Bebidas", "Mercearia"], categorias!.Select(c => c.Nome).Order().ToArray());
    }

    [Fact]
    public async Task Importar_sem_lancar_estoque_deixa_o_saldo_zerado()
    {
        var resultado = await ImportarProdutos(ArquivoDeProdutos, lancarEstoque: false);

        Assert.Equal(3, resultado.Criados);
        Assert.Equal(0, resultado.EstoqueLancado);
        var saldos = await _gestao.GetFromJsonAsync<List<SaldoDto>>("/api/estoque");
        Assert.All(saldos!, s => Assert.Equal(0m, s.Saldo));
    }

    [Fact]
    public async Task Importar_de_novo_o_mesmo_arquivo_nao_duplica_nada()
    {
        await ImportarProdutos(ArquivoDeProdutos);

        var previa = await PreviaDeProdutos(ArquivoDeProdutos);
        Assert.Equal(0, previa.Novas);
        Assert.Equal(3, previa.JaExistem);

        var segunda = await ImportarProdutos(ArquivoDeProdutos);
        Assert.Equal(0, segunda.Criados);
        Assert.Equal(3, segunda.JaExistiam);
        Assert.Equal(3, (await Produtos()).Count);
        var saldos = await _gestao.GetFromJsonAsync<List<SaldoDto>>("/api/estoque");
        Assert.Equal(12m, saldos!.Single(s => s.Saldo == 12m).Saldo);   // o estoque não dobrou
        Assert.DoesNotContain(saldos!, s => s.Saldo == 24m);
    }

    [Fact]
    public async Task Sem_codigo_de_barras_o_nome_evita_duplicar()
    {
        var csv = Csv("nome;preco", "Pão francês;0,80", "Bolo de fubá;12,00");
        Assert.Equal(2, (await ImportarProdutos(csv)).Criados);

        var de_novo = await ImportarProdutos(csv);
        Assert.Equal(0, de_novo.Criados);
        Assert.Equal(2, de_novo.JaExistiam);
        Assert.Equal(2, (await Produtos()).Count);

        var repetido = await PreviaDeProdutos(Csv("nome;preco", "Suco;5,00", "suco;5,50"));
        Assert.Equal(1, repetido.Novas);
        Assert.Equal(1, repetido.ComErro);
    }

    [Fact]
    public async Task Produto_que_ja_existe_nao_e_alterado_pela_importacao()
    {
        await _gestao.PostAsJsonAsync("/api/produtos", new SalvarProdutoRequest("Arroz da casa", Unidade.UN, 20m, 15m, Arroz));

        var csv = Csv("ean;nome;preco", $"{Arroz};Arroz da planilha;99,00");
        var resultado = await ImportarProdutos(csv);

        Assert.Equal(0, resultado.Criados);
        Assert.Equal(1, resultado.JaExistiam);
        var produto = Assert.Single(await Produtos());
        Assert.Equal("Arroz da casa", produto.Nome);
        Assert.Equal(20m, produto.PrecoVenda);
    }

    [Fact]
    public async Task Linha_com_codigo_pula_quando_ja_existe_produto_sem_codigo_com_o_mesmo_nome()
    {
        var r1 = await _gestao.PostAsJsonAsync("/api/produtos",
            new SalvarProdutoRequest("Café Cola 2L", Unidade.UN, 9.50m, 6m, null));
        r1.EnsureSuccessStatusCode();
        var r2 = await _gestao.PostAsJsonAsync("/api/produtos",
            new SalvarProdutoRequest("Outro produto", Unidade.UN, 5m, 3m, Feijao));
        r2.EnsureSuccessStatusCode();

        var csv = Csv(
            "ean;nome;preco",
            $"{Arroz};cafe cola 2l;9,50",    // mesmo nome (sem acento/caixa) do produto sem código
            $"{Feijao};Café Cola 2L;9,50",   // EAN de outro produto: continua pulando pelo código
            ";cafe cola 2l;9,50");           // sem código e sem acento: bate por NomeParaComparar

        var previa = await PreviaDeProdutos(csv);

        Assert.Equal(0, previa.Novas);
        Assert.Equal(0, previa.ComErro);
        Assert.Equal(3, previa.JaExistem);
        Assert.Contains("mas sem código de barras", previa.Amostra[0].Avisos.Single());
        Assert.Contains("com este código de barras", previa.Amostra[1].Avisos.Single());
        Assert.Contains("sem código de barras para conferir", previa.Amostra[2].Avisos.Single());

        var resultado = await ImportarProdutos(csv);
        Assert.Equal(0, resultado.Criados);
        Assert.Equal(3, resultado.JaExistiam);
        Assert.Equal(2, (await Produtos()).Count);
    }

    [Fact]
    public async Task Linha_com_outro_codigo_de_barras_entra_mesmo_com_nome_igual_ao_de_produto_com_codigo()
    {
        var r = await _gestao.PostAsJsonAsync("/api/produtos",
            new SalvarProdutoRequest("Arroz 5kg", Unidade.UN, 20m, 15m, Arroz));
        r.EnsureSuccessStatusCode();

        var csv = Csv("ean;nome;preco", $"{Feijao};Arroz 5kg;25,00");

        var previa = await PreviaDeProdutos(csv);
        Assert.Equal(1, previa.Novas);
        Assert.Equal(0, previa.JaExistem);

        var resultado = await ImportarProdutos(csv);
        Assert.Equal(1, resultado.Criados);
        Assert.Equal(2, (await Produtos()).Count);
    }

    [Fact]
    public async Task Na_mesma_planilha_nome_igual_sem_e_com_codigo_ou_so_com_acento_diferente_da_erro()
    {
        var csv = Csv(
            "ean;nome;preco",
            ";Café 500g;15,00",          // linha 2: válida (sem código)
            ";cafe 500g;16,00",          // linha 3: mesmo nome só sem acento
            $"{Arroz};Cafe 500g;17,00",  // linha 4: conflita com a linha 2 (sem código)
            $"{Feijao};Suco 1L;8,00",    // linha 5: válida (com código)
            ";suco 1l;8,50",             // linha 6: conflita com a linha 5 (com código)
            $"{Cafe};Suco 1L;9,00");     // linha 7: outro EAN válido — entra junto

        var previa = await PreviaDeProdutos(csv);

        Assert.Equal(3, previa.Novas);
        Assert.Equal(3, previa.ComErro);
        Assert.Equal([3, 4, 6], previa.Erros.Select(e => e.Linha).ToArray());
        Assert.Contains("linha 2", previa.Erros[0].Mensagem);
        Assert.Contains("linha 2", previa.Erros[1].Mensagem);
        Assert.Contains("linha 5", previa.Erros[2].Mensagem);
    }

    [Fact]
    public async Task Linha_com_erro_nao_impede_as_outras()
    {
        var csv = Csv("nome;preco;estoque;unidade",
            "Arroz;24,90;5;UN",
            "Banana;4,50;2,5;UN",   // UN não aceita fração
            "Leite;5,00;10;UN");

        var resultado = await ImportarProdutos(csv);

        Assert.Equal(2, resultado.Criados);
        Assert.Equal(1, resultado.ComErro);
        Assert.Equal(3, resultado.Erros.Single().Linha);
        Assert.Equal(["Arroz", "Leite"], (await Produtos()).Select(p => p.Nome).Order().ToArray());
    }

    [Fact]
    public async Task Le_aspas_quebra_de_linha_dentro_do_texto_virgula_e_BOM()
    {
        var csv = "﻿nome,preço,unidade\r\n" +
                  "\"Arroz, tipo 1\",\"24,90\",UN\r\n" +
                  "\"Molho \"\"da casa\"\"\",7.50,UN\r\n" +
                  "\"Linha\ncom quebra\",3,UN\r\n";

        var resultado = await ImportarProdutos(csv);

        Assert.Equal(3, resultado.Criados);
        var nomes = (await Produtos()).Select(p => p.Nome).Order().ToArray();
        Assert.Contains("Arroz, tipo 1", nomes);
        Assert.Contains("Molho \"da casa\"", nomes);
        Assert.Contains("Linha\ncom quebra", nomes);
    }

    [Fact]
    public async Task Codigo_de_barras_em_notacao_cientifica_vira_aviso_e_o_produto_entra_sem_ele()
    {
        var previa = await PreviaDeProdutos(Csv("ean;nome;preco", "7,89E+12;Arroz;24,90"));

        Assert.Equal(1, previa.Novas);
        Assert.Equal(1, previa.ComAviso);
        Assert.Contains("notação científica", previa.Amostra[0].Avisos.Single());
    }

    [Fact]
    public async Task Ponto_que_pode_ser_decimal_vira_aviso_com_o_valor_lido()
    {
        var csv = Csv("nome;preco;estoque;unidade", "Queijo;42.00;8.500;KG", "Arroz;24,90;1.250;UN");

        var previa = await PreviaDeProdutos(csv);

        Assert.Equal(2, previa.Novas);
        Assert.DoesNotContain(previa.Amostra[1].Avisos, a => a.Contains("preço"));
        Assert.Contains("estoque \"8.500\" foi lido com o ponto como milhar (8500)", previa.Amostra[0].Avisos.Single());
        Assert.Contains("estoque \"1.250\"", previa.Amostra[1].Avisos.Single());
        // KG aceita 3 casas: 8500 kg é o valor lido, e o aviso é o que impede o susto.
        Assert.Equal(8500m, previa.Amostra[0].Estoque);
    }

    [Theory]
    [InlineData("7133319")]
    [InlineData("713.33.19")]
    [InlineData("713-33-19")]
    public async Task Ncm_com_7_digitos_completa_zero_a_esquerda_com_aviso(string ncm)
    {
        var csv = Csv("nome;preco;unidade;ncm", $"Feijão;8,99;UN;{ncm}");

        var previa = await PreviaDeProdutos(csv);

        Assert.Equal(1, previa.Novas);
        Assert.Equal(0, previa.ComErro);
        Assert.Equal(1, previa.ComAviso);
        Assert.Contains("07133319", previa.Amostra[0].Avisos.Single());

        var resultado = await ImportarProdutos(csv);
        Assert.Equal(1, resultado.Criados);
        Assert.Equal("07133319", (await Produtos()).Single().Fiscal!.Ncm);
    }

    [Theory]
    [InlineData("7133319x")]
    [InlineData("0000000")]
    public async Task Ncm_sujo_ou_sete_zeros_e_recusado_sem_aviso(string ncm)
    {
        var previa = await PreviaDeProdutos(Csv("nome;preco;unidade;ncm", $"Feijão;8,99;UN;{ncm}"));

        Assert.Equal(0, previa.Novas);
        Assert.Equal(1, previa.ComErro);
        Assert.Equal(0, previa.ComAviso);
        Assert.DoesNotContain("Parameter", previa.Erros.Single().Mensagem);
    }

    [Fact]
    public async Task Categoria_com_nome_invalido_recusa_a_linha_ja_na_previa()
    {
        var nomeGrande = new string('x', 200);
        var previa = await PreviaDeProdutos(Csv("nome;preco;categoria", $"Arroz;24,90;{nomeGrande}", "Feijão;8,99;Mercearia"));

        Assert.Equal(1, previa.Novas);
        Assert.Equal(1, previa.ComErro);
        Assert.Contains("inválida", previa.Erros.Single().Mensagem);
    }

    [Fact]
    public async Task Planilha_vazia_ou_sem_cabecalho_e_recusada()
    {
        foreach (var csv in new[] { "", "   \n  ", ";;;\n1;2;3" })
        {
            var r = await _gestao.PostAsJsonAsync("/api/importacao/produtos/previa", new ImportarProdutosRequest(csv));
            Assert.Equal(HttpStatusCode.BadRequest, r.StatusCode);
        }
    }

    [Fact]
    public async Task Importar_grava_na_auditoria_so_as_contagens()
    {
        await ImportarProdutos(ArquivoDeProdutos);

        var auditoria = (AuditoriaRepositorioEmMemoria)_app.Services.GetRequiredService<IAuditoriaRepositorio>();
        var linha = Assert.Single(auditoria.Linhas, l => l.Acao == AcaoDaAuditoria.ImportacaoDeProdutos);
        Assert.Contains("\"criados\":3", linha.Depois);
        Assert.DoesNotContain("Arroz", linha.Depois);
    }

    // ------------------------------------------------------------------ clientes

    private static readonly EnderecoPadraoDaImportacao Padrao =
        new("01001-000", "Praça da Sé", "S/N", "Sé", "São Paulo", "SP");

    private async Task<PreviaDeClientesDto> PreviaDeClientes(string csv, EnderecoPadraoDaImportacao? padrao = null)
    {
        var r = await _gestao.PostAsJsonAsync("/api/importacao/clientes/previa", new ImportarClientesRequest(csv, null, padrao));
        Assert.Equal(HttpStatusCode.OK, r.StatusCode);
        return (await r.Content.ReadFromJsonAsync<PreviaDeClientesDto>())!;
    }

    private async Task<ResultadoDeClientesDto> ImportarClientes(string csv, EnderecoPadraoDaImportacao? padrao = null)
    {
        var r = await _gestao.PostAsJsonAsync("/api/importacao/clientes", new ImportarClientesRequest(csv, null, padrao));
        Assert.Equal(HttpStatusCode.OK, r.StatusCode);
        return (await r.Content.ReadFromJsonAsync<ResultadoDeClientesDto>())!;
    }

    private static readonly string ArquivoDeClientes = Csv(
        "Nome;CPF;CEP;Rua;Número;Bairro;Cidade;UF;Limite",
        "Maria Souza;529.982.247-25;1001000;Praça da Sé;100;Sé;São Paulo;SP;\"500,00\"",
        "João Lima;;;;;;;;",
        "Ana Costa;11144477735;30140071;Av. Afonso Pena;1500;Centro;Belo Horizonte;MG;0");

    [Fact]
    public async Task Clientes_previa_sem_endereco_padrao_recusa_quem_nao_tem_endereco()
    {
        var previa = await PreviaDeClientes(ArquivoDeClientes);

        Assert.Equal(2, previa.Novas);
        Assert.Equal(1, previa.ComErro);
        Assert.Equal(3, previa.Erros.Single().Linha);
        Assert.Contains("endereço", previa.Erros.Single().Mensagem);
        Assert.Empty(_clientes.Dados);
    }

    [Fact]
    public async Task Clientes_previa_mostra_o_cpf_so_mascarado()
    {
        var r = await _gestao.PostAsJsonAsync("/api/importacao/clientes/previa", new ImportarClientesRequest(ArquivoDeClientes, null, Padrao));
        var texto = await r.Content.ReadAsStringAsync();

        Assert.DoesNotContain("52998224725", texto);
        Assert.DoesNotContain("529.982.247-25", texto);
        Assert.Contains("***.982.247-**", texto);
    }

    [Fact]
    public async Task Clientes_importa_com_endereco_padrao_cep_sem_zero_e_limite_de_fiado()
    {
        var resultado = await ImportarClientes(ArquivoDeClientes, Padrao);

        Assert.Equal(3, resultado.Criados);
        Assert.Empty(resultado.Erros);
        var maria = _clientes.Dados.Single(c => c.Nome == "Maria Souza");
        Assert.Equal("52998224725", maria.Cpf!.Value.Valor);
        Assert.Equal("01001000", maria.Endereco.Cep);   // o zero da frente que a planilha perdeu
        Assert.True(maria.FiadoLiberado);
        Assert.Equal(500m, maria.LimiteDeCredito);
        var joao = _clientes.Dados.Single(c => c.Nome == "João Lima");
        Assert.Equal("Praça da Sé", joao.Endereco.Logradouro);   // o padrão
        Assert.False(joao.FiadoLiberado);
        Assert.False(_clientes.Dados.Single(c => c.Nome == "Ana Costa").FiadoLiberado);
    }

    [Fact]
    public async Task Clientes_importar_de_novo_nao_duplica_por_cpf_nem_por_nome()
    {
        await ImportarClientes(ArquivoDeClientes, Padrao);

        var segunda = await ImportarClientes(ArquivoDeClientes, Padrao);

        Assert.Equal(0, segunda.Criados);
        Assert.Equal(3, segunda.JaExistiam);
        Assert.Equal(3, _clientes.Dados.Count);
    }

    [Fact]
    public async Task Clientes_cpf_invalido_e_cpf_repetido_na_planilha_sao_erros_da_linha()
    {
        var csv = Csv("nome;cpf", "A;529.982.247-25", "B;123.456.789-00", "C;52998224725");

        var resultado = await ImportarClientes(csv, Padrao);

        Assert.Equal(1, resultado.Criados);
        Assert.Equal([3, 4], resultado.Erros.Select(e => e.Linha).ToArray());
    }

    [Fact]
    public async Task Clientes_endereco_padrao_invalido_e_recusado()
    {
        var ruim = Padrao with { Cep = "123" };
        var r = await _gestao.PostAsJsonAsync("/api/importacao/clientes/previa",
            new ImportarClientesRequest(ArquivoDeClientes, null, ruim));
        Assert.Equal(HttpStatusCode.BadRequest, r.StatusCode);
    }

    [Fact]
    public async Task Clientes_auditoria_sem_nome_nem_cpf()
    {
        await ImportarClientes(ArquivoDeClientes, Padrao);

        var auditoria = (AuditoriaRepositorioEmMemoria)_app.Services.GetRequiredService<IAuditoriaRepositorio>();
        var linha = Assert.Single(auditoria.Linhas, l => l.Acao == AcaoDaAuditoria.ImportacaoDeClientes);
        Assert.Contains("\"criados\":3", linha.Depois);
        Assert.DoesNotContain("Maria", linha.Depois);
        Assert.DoesNotContain("5299", linha.Depois);
    }

    // ------------------------------------------------------------------ os exemplos da documentação

    private static string Exemplo(string nome)
    {
        var pasta = new DirectoryInfo(AppContext.BaseDirectory);
        while (pasta is not null && !File.Exists(Path.Combine(pasta.FullName, "docs", "exemplos", nome)))
            pasta = pasta.Parent;
        Assert.NotNull(pasta);
        return File.ReadAllText(Path.Combine(pasta.FullName, "docs", "exemplos", nome));
    }

    [Fact]
    public async Task A_planilha_de_exemplo_de_produtos_da_documentacao_importa_inteira()
    {
        var previa = await PreviaDeProdutos(Exemplo("produtos.csv"));
        Assert.Empty(previa.CamposQueFaltam);
        Assert.Equal(0, previa.ComErro);
        Assert.Equal(8, previa.Novas);
        Assert.All(CamposDeProduto.Todos, c => Assert.NotNull(previa.Mapeamento[c]));

        var resultado = await ImportarProdutos(Exemplo("produtos.csv"));
        Assert.Equal(8, resultado.Criados);
        Assert.Equal(7, resultado.EstoqueLancado);   // o pão não tem estoque na planilha
        Assert.Equal(6, resultado.CategoriasCriadas);
        var queijo = (await Produtos()).Single(p => p.Nome.StartsWith("Queijo"));
        Assert.Equal(Unidade.KG, queijo.Unidade);
        Assert.Equal("04061010", queijo.Fiscal!.Ncm);
        var saldos = await _gestao.GetFromJsonAsync<List<SaldoDto>>("/api/estoque");
        Assert.Equal(8.5m, saldos!.Single(s => s.ProdutoId == queijo.Id).Saldo);
    }

    [Fact]
    public async Task A_planilha_de_exemplo_de_clientes_da_documentacao_importa_com_endereco_padrao()
    {
        var previa = await PreviaDeClientes(Exemplo("clientes.csv"), Padrao);
        Assert.Equal(0, previa.ComErro);
        Assert.Equal(3, previa.Novas);
        Assert.Equal("Limite do fiado", previa.Mapeamento[CamposDeCliente.LimiteDeCredito]);
        Assert.Equal("Prazo em dias", previa.Mapeamento[CamposDeCliente.PrazoDias]);

        Assert.Equal(3, (await ImportarClientes(Exemplo("clientes.csv"), Padrao)).Criados);
        var joao = _clientes.Dados.Single(c => c.Nome == "João Souza");
        Assert.Equal(200m, joao.LimiteDeCredito);
        Assert.Equal(15, joao.PrazoDias);
    }

    // ------------------------------------------------------------------ quem pode

    [Theory]
    [InlineData("/api/importacao/produtos/previa")]
    [InlineData("/api/importacao/produtos")]
    [InlineData("/api/importacao/clientes/previa")]
    [InlineData("/api/importacao/clientes")]
    public async Task Operador_nao_importa_e_sem_login_tambem_nao(string rota)
    {
        var corpo = new ImportarProdutosRequest(ArquivoDeProdutos);

        Assert.Equal(HttpStatusCode.Forbidden, (await _operador.PostAsJsonAsync(rota, corpo)).StatusCode);

        using var anonimo = _app.CreateClient();
        Assert.Equal(HttpStatusCode.Unauthorized, (await anonimo.PostAsJsonAsync(rota, corpo)).StatusCode);
        Assert.Empty(await Produtos());
    }
}
