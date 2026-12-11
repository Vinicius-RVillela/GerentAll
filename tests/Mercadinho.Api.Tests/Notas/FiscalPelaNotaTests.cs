using System.Net;
using System.Net.Http.Json;
using Mercadinho.Application.Notas;
using Mercadinho.Application.Produtos;
using Mercadinho.Domain.Enums;

namespace Mercadinho.Api.Tests.Notas;

/// <summary>A importação preenche NCM, CEST, origem e tributação de quem ainda não tem NCM.</summary>
public partial class NotasApiTests
{
    // Item 2 (leite) vira substituição tributária, com CEST e PIS monofásico.
    private static string XmlComSt()
    {
        var xml = LeitorDeNfeTests.Xml();
        var inicio = xml.IndexOf("<det nItem=\"2\">", StringComparison.Ordinal);
        var fim = xml.IndexOf("</det>", inicio, StringComparison.Ordinal);
        var item = xml[inicio..fim]
            .Replace("<NCM>04012010</NCM>", "<NCM>04012010</NCM><CEST>1700100</CEST>")
            .Replace("<ICMSSN102><orig>0</orig><CSOSN>102</CSOSN></ICMSSN102>",
                "<ICMSSN500><orig>1</orig><CSOSN>500</CSOSN></ICMSSN500>")
            .Replace("</ICMS>", "</ICMS><PIS><PISNT><CST>04</CST></PISNT></PIS>");
        return xml[..inicio] + item + xml[fim..];
    }

    [Fact]
    public async Task Importar_preenche_os_dados_fiscais_de_quem_ainda_nao_tem_ncm()
    {
        // O arroz já tem NCM preenchido à mão; o leite não tem nada.
        var r = await _client.PostAsJsonAsync("/api/produtos", new SalvarProdutoRequest("Arroz tipo 1 5kg", Unidade.UN,
            9.99m, 5m, "7891000100103", Fiscal: new FiscalDoProdutoRequest("10063029", Icms: TributacaoIcms.Isento)));
        var arroz = (await r.Content.ReadFromJsonAsync<ProdutoDto>())!;
        var leite = await Produto("Leite integral 1L", "7890000002028");

        var pedido = Pedido(arroz.Id, leite.Id) with { Xml = XmlComSt() };
        var importada = await _client.PostAsJsonAsync("/api/notas/importar", pedido);
        Assert.Equal(HttpStatusCode.Created, importada.StatusCode);

        var arrozDepois = (await _client.GetFromJsonAsync<ProdutoDto>($"/api/produtos/{arroz.Id}"))!.Fiscal!;
        Assert.Equal("10063029", arrozDepois.Ncm);               // não troca o que alguém preencheu
        Assert.Equal(TributacaoIcms.Isento, arrozDepois.Icms);

        var leiteDepois = (await _client.GetFromJsonAsync<ProdutoDto>($"/api/produtos/{leite.Id}"))!.Fiscal!;
        Assert.Equal("04012010", leiteDepois.Ncm);
        Assert.Equal("1700100", leiteDepois.Cest);
        Assert.Equal(TributacaoIcms.SubstituicaoTributaria, leiteDepois.Icms);
        Assert.Equal(TributacaoPisCofins.Monofasico, leiteDepois.PisCofins);
        Assert.Equal(OrigemDaMercadoria.EstrangeiraMercadoInterno, leiteDepois.Origem);

        // Produto novo da nota nasce com o NCM dela.
        var biscoito = Assert.Single((await _client.GetFromJsonAsync<List<ProdutoDto>>("/api/produtos?busca=7896004000015"))!);
        Assert.Equal("19053100", biscoito.Fiscal!.Ncm);
        Assert.Equal(TributacaoIcms.Tributado, biscoito.Fiscal.Icms);
    }

    [Fact]
    public void Leitor_le_cest_origem_e_situacoes_do_item()
    {
        var itens = LeitorDeNfe.Ler(XmlComSt()).Itens;

        Assert.Equal("1700100", itens[1].Cest);
        Assert.Equal("1", itens[1].Origem);
        Assert.Equal("500", itens[1].SituacaoIcms);
        Assert.Equal("04", itens[1].SituacaoPis);
        Assert.Equal("101", itens[0].SituacaoIcms);
        Assert.Null(itens[0].Cest);
        Assert.Null(itens[0].SituacaoPis);
    }
}
