using Mercadinho.Domain.Entities;
using Mercadinho.Domain.Enums;
using Mercadinho.Domain.Fiscal;
using Mercadinho.Domain.ValueObjects;

namespace Mercadinho.Domain.Tests;

public class FiscalDoProdutoTests
{
    [Fact]
    public void Ncm_e_cest_aceitam_pontos_e_ficam_so_com_os_numeros()
    {
        var f = FiscalDoProduto.Criar(" 1006.30.21 ", "03.007.00", icms: TributacaoIcms.SubstituicaoTributaria);

        Assert.Equal("10063021", f.Ncm);
        Assert.Equal("0300700", f.Cest);
    }

    [Theory]
    [InlineData("1006302", null, "8 números")]
    [InlineData("1006.30.2A", null, "8 números")]
    [InlineData("00000000", null, "serviço")]
    [InlineData("10063021", "123", "7 números")]
    public void Ncm_e_cest_errados_sao_recusados(string ncm, string? cest, string trecho)
    {
        var erro = Assert.Throws<ArgumentException>(() => FiscalDoProduto.Criar(ncm, cest));
        Assert.Contains(trecho, erro.Message);
    }

    [Theory]
    [InlineData(0)]
    [InlineData(-1)]
    [InlineData(40.01)]
    public void Aliquota_de_icms_fora_da_faixa_e_recusada(double aliquota)
    {
        Assert.Throws<ArgumentException>(() => FiscalDoProduto.Criar("10063021", null, aliquotaIcms: (decimal)aliquota));
    }

    [Fact]
    public void Aliquota_so_fica_no_icms_tributado()
    {
        Assert.Equal(18m, FiscalDoProduto.Criar("10063021", null, aliquotaIcms: 18m).AliquotaIcms);
        Assert.Null(FiscalDoProduto.Criar("10063021", "0300700", icms: TributacaoIcms.SubstituicaoTributaria,
            aliquotaIcms: 18m).AliquotaIcms);
    }

    [Fact]
    public void Enum_invalido_e_recusado()
    {
        Assert.Throws<ArgumentException>(() => FiscalDoProduto.Criar("10063021", null, origem: (OrigemDaMercadoria)9));
        Assert.Throws<ArgumentException>(() => FiscalDoProduto.Criar("10063021", null, icms: (TributacaoIcms)99));
        Assert.Throws<ArgumentException>(() => FiscalDoProduto.Criar("10063021", null, pisCofins: (TributacaoPisCofins)99));
    }

    [Fact]
    public void Pendencias_dizem_o_que_falta_para_a_nota()
    {
        Assert.Equal(["Falta o NCM."], FiscalDoProduto.Vazio.Pendencias(RegimeTributario.SimplesNacional));

        var stSemCest = FiscalDoProduto.Criar("22021000", null, icms: TributacaoIcms.SubstituicaoTributaria);
        Assert.Contains("CEST", Assert.Single(stSemCest.Pendencias(RegimeTributario.SimplesNacional)));

        // Fora do Simples, o produto tributado precisa da alíquota; no Simples, não.
        var tributado = FiscalDoProduto.Criar("10063021", null);
        Assert.Empty(tributado.Pendencias(RegimeTributario.SimplesNacional));
        Assert.Empty(tributado.Pendencias(null));
        Assert.Contains("alíquota", Assert.Single(tributado.Pendencias(RegimeTributario.LucroPresumido)));
        Assert.Empty(FiscalDoProduto.Criar("10063021", null, aliquotaIcms: 18m).Pendencias(RegimeTributario.LucroReal));
    }

    [Theory]
    [InlineData(RegimeTributario.SimplesNacional, TributacaoIcms.Tributado, TributacaoPisCofins.Normal, "5102", true, "102", "49")]
    [InlineData(RegimeTributario.Mei, TributacaoIcms.SubstituicaoTributaria, TributacaoPisCofins.Monofasico, "5405", true, "500", "04")]
    [InlineData(RegimeTributario.SimplesNacional, TributacaoIcms.Isento, TributacaoPisCofins.AliquotaZero, "5102", true, "400", "06")]
    [InlineData(RegimeTributario.LucroPresumido, TributacaoIcms.Tributado, TributacaoPisCofins.Normal, "5102", false, "00", "01")]
    [InlineData(RegimeTributario.LucroReal, TributacaoIcms.SubstituicaoTributaria, TributacaoPisCofins.Normal, "5405", false, "60", "01")]
    [InlineData(RegimeTributario.LucroReal, TributacaoIcms.Isento, TributacaoPisCofins.Normal, "5102", false, "40", "01")]
    public void Codigos_da_nfce_saem_da_tributacao_e_do_regime(RegimeTributario regime, TributacaoIcms icms,
        TributacaoPisCofins pis, string cfop, bool csosn, string situacao, string situacaoPis)
    {
        var codigos = FiscalDoProduto.Criar("10063021", "0300700", icms: icms, pisCofins: pis).Codigos(regime)!;

        Assert.Equal(cfop, codigos.Cfop);
        Assert.Equal(csosn, codigos.Csosn);
        Assert.Equal(situacao, codigos.SituacaoIcms);
        Assert.Equal(situacaoPis, codigos.SituacaoPisCofins);
    }

    [Fact]
    public void Sem_o_regime_da_loja_nao_ha_codigos()
    {
        Assert.Null(FiscalDoProduto.Criar("10063021", null).Codigos(null));
    }

    [Theory]
    [InlineData("500", "5405", TributacaoIcms.SubstituicaoTributaria)]   // CSOSN de ST
    [InlineData("60", "5405", TributacaoIcms.SubstituicaoTributaria)]    // CST de ST
    [InlineData("102", "5405", TributacaoIcms.SubstituicaoTributaria)]   // CFOP de ST
    [InlineData("101", "5102", TributacaoIcms.Tributado)]
    [InlineData("00", "5102", TributacaoIcms.Tributado)]
    [InlineData("40", "5102", TributacaoIcms.Isento)]
    [InlineData("400", "6102", TributacaoIcms.Isento)]
    [InlineData(null, null, TributacaoIcms.Tributado)]
    public void Nota_de_compra_sugere_a_tributacao(string? situacao, string? cfop, TributacaoIcms esperado)
    {
        Assert.Equal(esperado, FiscalDoProduto.DaNotaDeCompra("10063021", null, "0", situacao, cfop, null).Icms);
    }

    [Theory]
    [InlineData("04", TributacaoPisCofins.Monofasico)]
    [InlineData("02", TributacaoPisCofins.Monofasico)]
    [InlineData("06", TributacaoPisCofins.AliquotaZero)]
    [InlineData("07", TributacaoPisCofins.AliquotaZero)]
    [InlineData("01", TributacaoPisCofins.Normal)]
    [InlineData("99", TributacaoPisCofins.Normal)]
    public void Nota_de_compra_sugere_o_pis_cofins(string situacaoPis, TributacaoPisCofins esperado)
    {
        Assert.Equal(esperado, FiscalDoProduto.DaNotaDeCompra("10063021", null, "0", "102", "5102", situacaoPis).PisCofins);
    }

    [Fact]
    public void Importado_comprado_de_quem_importou_vira_estrangeira_do_mercado_interno()
    {
        Assert.Equal(OrigemDaMercadoria.EstrangeiraMercadoInterno,
            FiscalDoProduto.DaNotaDeCompra("10063021", null, "1", null, null, null).Origem);
        Assert.Equal(OrigemDaMercadoria.EstrangeiraMercadoInternoSemSimilar,
            FiscalDoProduto.DaNotaDeCompra("10063021", null, "6", null, null, null).Origem);
        Assert.Equal(OrigemDaMercadoria.NacionalConteudoImportadoAcima40,
            FiscalDoProduto.DaNotaDeCompra("10063021", null, "3", null, null, null).Origem);
    }

    [Fact]
    public void Dado_estranho_da_nota_fica_de_fora_sem_erro()
    {
        var f = FiscalDoProduto.DaNotaDeCompra("00000000", "12AB", "x", "??", "abc", "zz");

        Assert.Null(f.Ncm);
        Assert.Null(f.Cest);
        Assert.Equal(OrigemDaMercadoria.Nacional, f.Origem);
        Assert.Equal(TributacaoIcms.Tributado, f.Icms);
    }

    [Fact]
    public void Nota_so_completa_produto_que_ainda_nao_tem_ncm()
    {
        var produto = new Produto("Arroz 5kg", Unidade.UN, 20m, 27.90m);
        var daNota = FiscalDoProduto.DaNotaDeCompra("10063021", null, "0", "102", "5102", null);

        Assert.True(produto.CompletarFiscalPelaNota(daNota));
        Assert.Equal("10063021", produto.Fiscal.Ncm);

        // Já tem NCM: o que alguém preencheu não é trocado.
        var outra = FiscalDoProduto.DaNotaDeCompra("10063029", null, "0", "500", "5405", null);
        Assert.False(produto.CompletarFiscalPelaNota(outra));
        Assert.Equal("10063021", produto.Fiscal.Ncm);
        Assert.Equal(TributacaoIcms.Tributado, produto.Fiscal.Icms);

        // Nota sem NCM não muda nada.
        var semNcm = new Produto("Sacola", Unidade.UN, 0m, 0.10m);
        Assert.False(semNcm.CompletarFiscalPelaNota(FiscalDoProduto.DaNotaDeCompra(null, null, null, null, null, null)));
        Assert.Same(FiscalDoProduto.Vazio, semNcm.Fiscal);
    }
}

public class LojaNfceTests
{
    private static Loja Completa()
    {
        var loja = new Loja("Mercadinho Bom Preço");
        loja.DefinirCnpj(Cnpj.Criar("04252011000110"));
        loja.AlterarInscricaoEstadual("062.307.904.0081");
        loja.AlterarRegime(RegimeTributario.SimplesNacional);
        loja.AlterarLocal("MG", "Belo Horizonte", "3106200");
        loja.AlterarEndereco("30130-010", "Rua da Bahia", "100", null, "Centro");
        loja.AlterarNfce(AmbienteDaNfce.Homologacao, 1, "000001", "ABCDEF1234567890ABCDEF");
        return loja;
    }

    [Fact]
    public void Loja_completa_nao_tem_pendencia()
    {
        var loja = Completa();

        Assert.Empty(loja.PendenciasDaNfce());
        Assert.Equal("0623079040081", loja.InscricaoEstadual);
        Assert.Equal("30130010", loja.Cep);
    }

    [Fact]
    public void Loja_nova_lista_tudo_o_que_falta()
    {
        Assert.Equal(6, new Loja("Mercadinho").PendenciasDaNfce().Count);
    }

    [Fact]
    public void Csc_vazio_mantem_o_guardado_e_sem_identificador_ele_sai()
    {
        var loja = Completa();

        loja.AlterarNfce(AmbienteDaNfce.Producao, 2, "000001", null);
        Assert.Equal("ABCDEF1234567890ABCDEF", loja.Csc);
        Assert.Equal(AmbienteDaNfce.Producao, loja.AmbienteNfce);
        Assert.Equal(2, loja.SerieNfce);

        loja.AlterarNfce(AmbienteDaNfce.Producao, 2, null, null);
        Assert.Null(loja.Csc);
        Assert.Contains(loja.PendenciasDaNfce(), p => p.Contains("CSC"));
    }

    [Theory]
    [InlineData(-1, "1", "ABCDEF1234567890", "série")]
    [InlineData(890, "1", "ABCDEF1234567890", "série")]
    [InlineData(1, "1234567", "ABCDEF1234567890", "identificador")]
    [InlineData(1, "1", "curto", "CSC")]
    [InlineData(1, "1", "ABCDEF1234567890-+", "CSC")]
    public void Nfce_errada_e_recusada(int serie, string cscId, string csc, string trecho)
    {
        var erro = Assert.Throws<ArgumentException>(() =>
            new Loja("Mercadinho").AlterarNfce(AmbienteDaNfce.Homologacao, serie, cscId, csc));
        Assert.Contains(trecho, erro.Message);
    }

    [Theory]
    [InlineData("1")]
    [InlineData("123456789012345")]
    [InlineData("12A45")]
    public void Inscricao_estadual_errada_e_recusada(string ie)
    {
        Assert.Throws<ArgumentException>(() => new Loja("Mercadinho").AlterarInscricaoEstadual(ie));
    }

    [Fact]
    public void Cep_errado_e_campo_grande_demais_sao_recusados()
    {
        var loja = new Loja("Mercadinho");
        Assert.Throws<ArgumentException>(() => loja.AlterarEndereco("3013", null, null, null, null));
        Assert.Throws<ArgumentException>(() => loja.AlterarEndereco(null, new string('x', 151), null, null, null));

        loja.AlterarEndereco(null, " Rua A ", "s/n", "", null);
        Assert.Equal("Rua A", loja.Logradouro);
        Assert.Equal("S/N", loja.Numero);
        Assert.Null(loja.Complemento);
    }
}
