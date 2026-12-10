using System.Net;
using System.Net.Http.Json;
using Mercadinho.Application.Fornecedores;
using Mercadinho.Application.Lojas;
using Mercadinho.Domain.Entities;
using Mercadinho.Domain.Enums;
using Mercadinho.Domain.Fiscal;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.TestHost;
using Microsoft.Extensions.DependencyInjection;

namespace Mercadinho.Api.Tests.Fornecedores;

public class FornecedoresApiTests : IDisposable
{
    private const string Rota = "/api/fornecedores";
    private const string CnpjValido = "11222333000181";

    private readonly ApiFactory _factory = new();
    private readonly HttpClient _client;
    private readonly LojaRepositorioEmMemoria _loja = new();
    private readonly ConsultaCnpjFalsa _receita = new();
    private readonly FornecedorRepositorioEmMemoria _fornecedores = new();

    public FornecedoresApiTests()
    {
        // Cada teste ganha uma API nova com o repositório em memória vazio.
        var app = _factory.WithWebHostBuilder(b => b.ConfigureTestServices(s =>
        {
            s.AddSingleton<IFornecedorRepositorio>(_fornecedores);
            s.AddSingleton<ILojaRepositorio>(_loja);
            s.AddSingleton<IConsultaCnpj>(_receita);
        }));
        _client = app.CreateClient();
        _client.DefaultRequestHeaders.Authorization = ApiFactory.CabecalhoDeAdmin(app.Services);
    }

    public void Dispose()
    {
        _client.Dispose();
        _factory.Dispose();
    }

    private static SalvarFornecedorRequest Novo(
        string cnpj = CnpjValido, string razao = "Distribuidora Exemplo LTDA") =>
        new(TipoDeFornecedor.Empresa, cnpj, razao, NomeFantasia: " Distribuidora ", Telefone: null, Email: "");

    private async Task<FornecedorDto> Criar(SalvarFornecedorRequest dados)
    {
        var resposta = await _client.PostAsJsonAsync(Rota, dados);
        resposta.EnsureSuccessStatusCode();
        return (await resposta.Content.ReadFromJsonAsync<FornecedorDto>())!;
    }

    [Fact]
    public async Task Criar_devolve_201_com_cnpj_formatado_e_campos_limpos()
    {
        var resposta = await _client.PostAsJsonAsync(Rota, Novo("11.222.333/0001-81"));

        Assert.Equal(HttpStatusCode.Created, resposta.StatusCode);
        var criado = await resposta.Content.ReadFromJsonAsync<FornecedorDto>();
        Assert.NotNull(criado);
        Assert.Equal(CnpjValido, criado.Documento);
        Assert.Equal("11.222.333/0001-81", criado.DocumentoFormatado);
        Assert.Equal("Distribuidora", criado.NomeFantasia);   // sem espaços
        Assert.Null(criado.Email);                             // "" vira null
        Assert.True(criado.Ativo);
        Assert.Equal($"/api/fornecedores/{criado.Id}", resposta.Headers.Location?.AbsolutePath);
    }

    [Fact]
    public async Task Buscar_por_id_devolve_o_fornecedor()
    {
        var criado = await Criar(Novo());

        var lido = await _client.GetFromJsonAsync<FornecedorDto>($"{Rota}/{criado.Id}");

        Assert.Equal(criado with { Fiscal = null! }, lido! with { Fiscal = null! });
        Assert.Equal(criado.Fiscal, lido.Fiscal);
    }

    [Fact]
    public async Task Buscar_id_inexistente_devolve_404()
    {
        var resposta = await _client.GetAsync($"{Rota}/{Guid.NewGuid()}");

        Assert.Equal(HttpStatusCode.NotFound, resposta.StatusCode);
    }

    [Theory]
    [InlineData("11222333000182")]   // dígito errado
    [InlineData("99999999000199")]   // o CNPJ antigo dos dados de exemplo
    [InlineData("123")]
    public async Task Cnpj_invalido_devolve_400_com_mensagem(string cnpj)
    {
        var resposta = await _client.PostAsJsonAsync(Rota, Novo(cnpj));

        Assert.Equal(HttpStatusCode.BadRequest, resposta.StatusCode);
        var problema = await resposta.Content.ReadFromJsonAsync<ProblemDetails>();
        Assert.Equal("CNPJ inválido.", problema?.Detail);
    }

    [Fact]
    public async Task Razao_social_vazia_devolve_400()
    {
        var resposta = await _client.PostAsJsonAsync(Rota, Novo(razao: "   "));

        Assert.Equal(HttpStatusCode.BadRequest, resposta.StatusCode);
        var problema = await resposta.Content.ReadFromJsonAsync<ProblemDetails>();
        Assert.Equal("A razão social não pode ficar vazia.", problema?.Detail);
    }

    [Fact]
    public async Task Apagar_a_pedido_do_titular_so_sem_notas()
    {
        var semNotas = await Criar(Novo());
        var comNotas = await Criar(Novo("04.252.011/0001-10", "Atacado com notas"));
        _fornecedores.ComNotas.Add(comNotas.Id);

        var recusado = await _client.DeleteAsync($"{Rota}/{comNotas.Id}");
        Assert.Equal(HttpStatusCode.Conflict, recusado.StatusCode);
        Assert.Contains("Desative", (await recusado.Content.ReadFromJsonAsync<ProblemDetails>())!.Detail);

        // Conta lançada à mão, sem nota, também segura o cadastro.
        var comConta = await Criar(Novo("60.746.948/0001-12", "Fornecedor com conta"));
        _fornecedores.ComContas.Add(comConta.Id);
        var comContaRecusado = await _client.DeleteAsync($"{Rota}/{comConta.Id}");
        Assert.Equal(HttpStatusCode.Conflict, comContaRecusado.StatusCode);
        Assert.Contains("contas a pagar", (await comContaRecusado.Content.ReadFromJsonAsync<ProblemDetails>())!.Detail);

        Assert.Equal(HttpStatusCode.NoContent, (await _client.DeleteAsync($"{Rota}/{semNotas.Id}")).StatusCode);
        Assert.Equal(HttpStatusCode.NotFound, (await _client.GetAsync($"{Rota}/{semNotas.Id}")).StatusCode);
    }

    [Fact]
    public async Task Cnpj_repetido_devolve_409()
    {
        await Criar(Novo());

        var resposta = await _client.PostAsJsonAsync(Rota, Novo("11.222.333/0001-81", "Outra"));

        Assert.Equal(HttpStatusCode.Conflict, resposta.StatusCode);
    }

    [Fact]
    public async Task Atualizar_pode_manter_o_proprio_cnpj()
    {
        var criado = await Criar(Novo());
        var dados = Novo(razao: "Distribuidora Exemplo S.A.") with { Telefone = "(31) 0000-0001" };

        var resposta = await _client.PutAsJsonAsync($"{Rota}/{criado.Id}", dados);

        Assert.Equal(HttpStatusCode.OK, resposta.StatusCode);
        var atualizado = await resposta.Content.ReadFromJsonAsync<FornecedorDto>();
        Assert.Equal("Distribuidora Exemplo S.A.", atualizado?.RazaoSocial);
        Assert.Equal("(31) 0000-0001", atualizado?.Telefone);
    }

    [Fact]
    public async Task Atualizar_para_cnpj_de_outro_fornecedor_devolve_409()
    {
        await Criar(Novo());
        var outro = await Criar(Novo("04252011000110", "Atacado Dois"));

        var resposta = await _client.PutAsJsonAsync($"{Rota}/{outro.Id}", Novo(CnpjValido, "Atacado Dois"));

        Assert.Equal(HttpStatusCode.Conflict, resposta.StatusCode);
    }

    [Fact]
    public async Task Desativado_some_da_lista_padrao_mas_aparece_com_inativos()
    {
        var criado = await Criar(Novo());

        var desativar = await _client.PostAsync($"{Rota}/{criado.Id}/desativar", null);
        Assert.Equal(HttpStatusCode.NoContent, desativar.StatusCode);

        var ativos = await _client.GetFromJsonAsync<List<FornecedorDto>>(Rota);
        var todos = await _client.GetFromJsonAsync<List<FornecedorDto>>($"{Rota}?incluirInativos=true");
        Assert.Empty(ativos!);
        Assert.False(Assert.Single(todos!).Ativo);
    }

    [Fact]
    public async Task Listar_busca_por_parte_do_nome()
    {
        await Criar(Novo(CnpjValido, "Distribuidora Exemplo LTDA"));
        await Criar(Novo("04252011000110", "Atacado Dois"));

        var achados = await _client.GetFromJsonAsync<List<FornecedorDto>>($"{Rota}?busca=atacado");

        Assert.Equal("Atacado Dois", Assert.Single(achados!).RazaoSocial);
    }

    [Fact]
    public async Task Cadastro_fiscal_completo_ida_e_volta()
    {
        var dados = Novo() with
        {
            Situacao = SituacaoCadastral.Ativa,
            SituacaoConsultadaEm = new DateOnly(2026, 11, 28),
            Fiscal = new DadosFiscais
            {
                Regime = RegimeTributario.LucroPresumido,
                ContribuinteIcms = ContribuinteIcms.Contribuinte,
                InscricaoEstadual = "062.307.904/0081",
                Uf = "mg", Municipio = "Belo Horizonte", CodigoMunicipio = "3106200",
                Fornecimento = Fornecimento.Ambos,
                CodigoServico = "07.10", AliquotaIss = 5m, RetemIr = true, RetemCsrf = true,
            },
        };

        var criado = await Criar(dados);

        Assert.Equal(SituacaoCadastral.Ativa, criado.Situacao);
        Assert.Equal("0623079040081", criado.Fiscal!.InscricaoEstadual);
        Assert.Equal("MG", criado.Fiscal.Uf);
        Assert.Equal("7.10", criado.Fiscal.CodigoServico);
        Assert.True(criado.Fiscal.RetemCsrf);
    }

    [Fact]
    public async Task Enums_vao_como_texto_no_json()
    {
        var resposta = await _client.PostAsJsonAsync(Rota, Novo() with
        {
            Fiscal = new DadosFiscais { Regime = RegimeTributario.SimplesNacional },
        });

        var json = await resposta.Content.ReadAsStringAsync();
        Assert.Contains("\"tipo\":\"Empresa\"", json);
        Assert.Contains("\"regime\":\"SimplesNacional\"", json);
        Assert.DoesNotContain("vendeMercadorias", json);
    }

    [Fact]
    public async Task Pessoa_fisica_com_cpf()
    {
        var criado = await Criar(new SalvarFornecedorRequest(
            TipoDeFornecedor.PessoaFisica, "529.982.247-25", "João da Horta"));

        Assert.Equal("52998224725", criado.Documento);
        Assert.Equal("529.982.247-25", criado.DocumentoFormatado);

        var repetido = await _client.PostAsJsonAsync(Rota,
            new SalvarFornecedorRequest(TipoDeFornecedor.PessoaFisica, "52998224725", "Outro"));
        Assert.Equal(HttpStatusCode.Conflict, repetido.StatusCode);
    }

    [Fact]
    public async Task Cpf_invalido_e_cnpj_alfanumerico()
    {
        var cpf = await _client.PostAsJsonAsync(Rota,
            new SalvarFornecedorRequest(TipoDeFornecedor.PessoaFisica, CnpjValido, "X"));
        Assert.Equal("CPF inválido.", (await cpf.Content.ReadFromJsonAsync<ProblemDetails>())?.Detail);

        var alfanumerico = await Criar(Novo("12.ABC.345/01DE-35"));
        Assert.Equal("12ABC34501DE35", alfanumerico.Documento);
    }

    [Fact]
    public async Task Regra_fiscal_violada_devolve_400_com_a_mensagem_do_dominio()
    {
        var resposta = await _client.PostAsJsonAsync(Rota, Novo() with
        {
            Fiscal = new DadosFiscais { ContribuinteIcms = ContribuinteIcms.Contribuinte },
        });

        Assert.Equal(HttpStatusCode.BadRequest, resposta.StatusCode);
        Assert.Equal("Contribuinte de ICMS precisa da inscrição estadual.",
            (await resposta.Content.ReadFromJsonAsync<ProblemDetails>())?.Detail);
    }

    [Fact]
    public async Task Resumo_fiscal_usa_a_loja_e_aceita_cadastro_pela_metade()
    {
        var loja = new Loja("Mercadinho");
        loja.AlterarLocal("MG", "Belo Horizonte", "3106200");
        _loja.Loja = loja;
        var rascunho = new SalvarFornecedorRequest(TipoDeFornecedor.Empresa, "", "", Fiscal: new DadosFiscais
        {
            Regime = RegimeTributario.LucroReal, Fornecimento = Fornecimento.Servicos,
            CodigoServico = "14.01", Uf = "MG", CodigoMunicipio = "3106200",
        });

        var avisos = await (await _client.PostAsJsonAsync($"{Rota}/resumo-fiscal", rascunho))
            .Content.ReadFromJsonAsync<List<AvisoFiscal>>();

        Assert.Contains(avisos!, a => a.Titulo == "Quem paga o ISS: a sua loja (tomador)");
    }

    [Fact]
    public async Task Consulta_cnpj_devolve_os_dados_ou_404_ou_503()
    {
        var achado = await _client.GetFromJsonAsync<DadosDaReceita>($"{Rota}/consulta-cnpj/{CnpjValido}");
        Assert.Equal(RegimeTributario.SimplesNacional, achado?.Regime);

        var naoExiste = await _client.GetAsync($"{Rota}/consulta-cnpj/04252011000110");
        Assert.Equal(HttpStatusCode.NotFound, naoExiste.StatusCode);

        var invalido = await _client.GetAsync($"{Rota}/consulta-cnpj/123");
        Assert.Equal(HttpStatusCode.BadRequest, invalido.StatusCode);

        _receita.ForaDoAr = true;
        var fora = await _client.GetAsync($"{Rota}/consulta-cnpj/{CnpjValido}");
        Assert.Equal(HttpStatusCode.ServiceUnavailable, fora.StatusCode);
    }

    [Fact]
    public async Task Loja_comeca_vazia_e_salva()
    {
        Assert.Equal(HttpStatusCode.NoContent, (await _client.GetAsync("/api/loja")).StatusCode);

        var salva = await _client.PutAsJsonAsync("/api/loja",
            new LojaDto("Mercadinho", null, "mg", "Belo Horizonte", "3106200", RegimeTributario.SimplesNacional));
        Assert.Equal(HttpStatusCode.OK, salva.StatusCode);

        var lida = await _client.GetFromJsonAsync<LojaDto>("/api/loja");
        Assert.Equal("MG", lida?.Uf);

        var errada = await _client.PutAsJsonAsync("/api/loja", new LojaDto("Mercadinho", null, "SP", null, "3106200", null));
        Assert.Equal(HttpStatusCode.BadRequest, errada.StatusCode);
    }
}
