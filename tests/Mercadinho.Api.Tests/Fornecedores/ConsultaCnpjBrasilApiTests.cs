using System.Net;
using Mercadinho.Application.Comum;
using Mercadinho.Domain.Enums;
using Mercadinho.Domain.ValueObjects;
using Mercadinho.Infrastructure.Receita;
using Microsoft.Extensions.Logging.Abstractions;

namespace Mercadinho.Api.Tests.Fornecedores;

public class ConsultaCnpjBrasilApiTests
{
    // Trecho de uma resposta real da BrasilAPI (CNPJ público do Banco do Brasil).
    private const string RespostaReal = """
        {"uf":"DF","cnpj":"00000000000191","email":null,"municipio":"BRASILIA","cnae_fiscal":6422100,
         "razao_social":"BANCO DO BRASIL SA","nome_fantasia":"DIRECAO GERAL","ddd_telefone_1":"6134939002",
         "opcao_pelo_mei":false,"opcao_pelo_simples":false,"situacao_cadastral":2,
         "data_situacao_cadastral":"2005-11-03","codigo_municipio_ibge":5300108,
         "cnae_fiscal_descricao":"Bancos múltiplos, com carteira comercial",
         "regime_tributario":[{"ano":2023,"forma_de_tributacao":"LUCRO REAL"},{"ano":2024,"forma_de_tributacao":"LUCRO REAL"}]}
        """;

    private sealed class Servidor(HttpStatusCode status, string corpo = "", bool cair = false) : HttpMessageHandler
    {
        public string? Caminho;

        protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage pedido, CancellationToken ct)
        {
            Caminho = pedido.RequestUri?.PathAndQuery;
            if (cair)
                throw new HttpRequestException("sem rede");
            return Task.FromResult(new HttpResponseMessage(status)
            {
                Content = new StringContent(corpo, System.Text.Encoding.UTF8, "application/json"),
            });
        }
    }

    private static (ConsultaCnpjBrasilApi, Servidor) Montar(Servidor servidor) =>
        (new ConsultaCnpjBrasilApi(
            new HttpClient(servidor) { BaseAddress = new Uri(ConsultaCnpjBrasilApi.Endereco) },
            TimeProvider.System, NullLogger<ConsultaCnpjBrasilApi>.Instance), servidor);

    [Fact]
    public async Task Converte_a_resposta_da_brasilapi()
    {
        var (consulta, servidor) = Montar(new Servidor(HttpStatusCode.OK, RespostaReal));

        var d = await consulta.ConsultarAsync(Cnpj.Criar("00000000000191"), default);

        Assert.Equal("/api/cnpj/v1/00000000000191", servidor.Caminho);
        Assert.NotNull(d);
        Assert.Equal("BANCO DO BRASIL SA", d.RazaoSocial);
        Assert.Equal(SituacaoCadastral.Ativa, d.Situacao);
        Assert.Equal(new DateOnly(2005, 11, 3), d.DataDaSituacao);
        Assert.Equal(RegimeTributario.LucroReal, d.Regime);
        Assert.Equal(TipoDeFornecedor.Empresa, d.Tipo);
        Assert.Equal("Brasilia", d.Municipio);
        Assert.Equal("5300108", d.CodigoMunicipio);
        Assert.Equal("(61) 3493-9002", d.Telefone);
    }

    [Theory]
    [InlineData("""{"razao_social":"JOAO","opcao_pelo_mei":true,"opcao_pelo_simples":true}""", TipoDeFornecedor.Mei, RegimeTributario.Mei)]
    [InlineData("""{"razao_social":"X","opcao_pelo_mei":false,"opcao_pelo_simples":true}""", TipoDeFornecedor.Empresa, RegimeTributario.SimplesNacional)]
    public async Task Mei_e_simples_vem_das_opcoes(string json, TipoDeFornecedor tipo, RegimeTributario regime)
    {
        var (consulta, _) = Montar(new Servidor(HttpStatusCode.OK, json));

        var d = await consulta.ConsultarAsync(Cnpj.Criar("11222333000181"), default);

        Assert.Equal(tipo, d!.Tipo);
        Assert.Equal(regime, d.Regime);
    }

    [Fact]
    public async Task Nao_encontrado_devolve_null()
    {
        var (consulta, _) = Montar(new Servidor(HttpStatusCode.NotFound, """{"message":"CNPJ não encontrado"}"""));

        Assert.Null(await consulta.ConsultarAsync(Cnpj.Criar("11222333000181"), default));
    }

    [Theory]
    [InlineData(HttpStatusCode.InternalServerError, false)]
    [InlineData(HttpStatusCode.TooManyRequests, false)]
    [InlineData(HttpStatusCode.OK, true)]
    public async Task Fora_do_ar_vira_servico_indisponivel(HttpStatusCode status, bool cair)
    {
        var (consulta, _) = Montar(new Servidor(status, "", cair));

        await Assert.ThrowsAsync<ServicoIndisponivelException>(
            () => consulta.ConsultarAsync(Cnpj.Criar("11222333000181"), default));
    }
}
