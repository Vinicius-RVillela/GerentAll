using GerentAll.Domain.Entities;
using GerentAll.Domain.Enums;
using GerentAll.Domain.Fiscal;

namespace GerentAll.Domain.Tests;

public class AnaliseFiscalTests
{
    private static readonly DateOnly Hoje = new(2026, 11, 28);

    // Loja em Belo Horizonte, no regime normal.
    private static Loja LojaEmBh(RegimeTributario regime = RegimeTributario.LucroPresumido)
    {
        var loja = new Loja("Mercadinho");
        loja.AlterarLocal("MG", "Belo Horizonte", "3106200");
        loja.AlterarRegime(regime);
        return loja;
    }

    private static IReadOnlyList<AvisoFiscal> Avaliar(
        DadosFiscais dados, TipoDeFornecedor tipo = TipoDeFornecedor.Empresa, Loja? loja = null,
        SituacaoCadastral? situacao = SituacaoCadastral.Ativa, DateOnly? consultadaEm = null) =>
        AnaliseFiscal.Avaliar(
            new PerfilDoFornecedor(tipo, situacao, consultadaEm ?? Hoje, dados.Normalizar(tipo)),
            loja ?? LojaEmBh(), Hoje);

    private static DadosFiscais Servico(string codigo, string uf, string municipio, string ibge,
        RegimeTributario regime = RegimeTributario.LucroPresumido) => new()
    {
        Regime = regime, Fornecimento = Fornecimento.Servicos, CodigoServico = codigo,
        AliquotaIss = 3m, Uf = uf, Municipio = municipio, CodigoMunicipio = ibge,
    };

    private static AvisoFiscal Aviso(IEnumerable<AvisoFiscal> avisos, string comecoDoTitulo) =>
        Assert.Single(avisos, a => a.Titulo.StartsWith(comecoDoTitulo));

    // Regra geral: ISS no município do prestador. Prestador na mesma cidade
    // da loja = serviço no município do tomador = quem recebe (a loja) retém.
    [Fact]
    public void Prestador_na_cidade_da_loja_a_loja_retem()
    {
        var avisos = Avaliar(Servico("14.01", "MG", "Belo Horizonte", "3106200"));

        Aviso(avisos, "Quem paga o ISS: a sua empresa");
        Assert.Contains("regra geral", Aviso(avisos, "Onde o ISS").Texto);
    }

    // Fora do município do tomador: quem presta recolhe.
    [Fact]
    public void Prestador_de_outra_cidade_ele_mesmo_paga()
    {
        var avisos = Avaliar(Servico("14.01", "MG", "Contagem", "3118601"));

        Assert.Contains("CPOM", Aviso(avisos, "Quem paga o ISS: o prestador").Texto);
    }

    // Exceção do art. 3º: limpeza é tributada onde é feita, então mesmo
    // prestador de fora deixa o ISS na cidade da loja, e a LC 116 já
    // obriga o tomador a reter (art. 6º, § 2º, II).
    [Fact]
    public void Limpeza_feita_na_loja_fica_na_cidade_da_loja_mesmo_com_prestador_de_fora()
    {
        var avisos = Avaliar(Servico("7.10", "SP", "São Paulo", "3550308"));

        Assert.Contains("inciso VII", Aviso(avisos, "Onde o ISS").Texto);
        Assert.Contains("art. 6º, § 2º, II", Aviso(avisos, "Quem paga o ISS: a sua empresa").Texto);
    }

    [Fact]
    public void Exclusao_do_12_13_segue_a_regra_geral()
    {
        Assert.NotNull(ServicosLc116.LocalDiferenteDoPrestador("12.01"));
        Assert.Null(ServicosLc116.LocalDiferenteDoPrestador("12.13"));
        Assert.NotNull(ServicosLc116.LocalDiferenteDoPrestador("16.02"));
        Assert.True(ServicosLc116.LocalDiferenteDoPrestador("17.05")!.SempreNoTomador);
    }

    [Fact]
    public void Simples_retem_pelo_percentual_da_nota_e_mei_nao_retem()
    {
        var simples = Avaliar(Servico("14.01", "MG", "Belo Horizonte", "3106200", RegimeTributario.SimplesNacional));
        Assert.Contains("LC 123, art. 21", Aviso(simples, "Quem paga o ISS: a sua empresa").Texto);
        Aviso(simples, "Simples: sem IR e sem CSRF");

        var mei = Avaliar(Servico("14.01", "MG", "Belo Horizonte", "3106200", RegimeTributario.Mei) with { AliquotaIss = null },
            TipoDeFornecedor.Mei);
        Aviso(mei, "Quem paga o ISS: o próprio MEI");
        Aviso(mei, "Sem retenções");
    }

    [Fact]
    public void Sem_municipio_nao_da_para_saber_quem_paga()
    {
        var avisos = Avaliar(new DadosFiscais
        {
            Regime = RegimeTributario.LucroReal, Fornecimento = Fornecimento.Servicos, CodigoServico = "14.01",
        });

        Assert.Equal(NivelDoAviso.Atencao, Aviso(avisos, "Não deu para saber quem paga").Nivel);
    }

    [Fact]
    public void Mesmo_municipio_pelo_nome_quando_falta_o_codigo_ibge()
    {
        var dados = Servico("14.01", "MG", "BELO HORIZONTE", "3106200") with { CodigoMunicipio = null };

        Aviso(Avaliar(dados), "Quem paga o ISS: a sua empresa");
    }

    [Theory]
    [InlineData("MG", "Operação interna", "1.102")]
    [InlineData("SP", "Operação interestadual", "12%")]   // Sudeste para Sudeste
    public void Compra_interna_ou_interestadual(string uf, string titulo, string trecho)
    {
        var avisos = Avaliar(new DadosFiscais { Regime = RegimeTributario.LucroReal, Uf = uf });

        Assert.Contains(trecho, Aviso(avisos, titulo).Texto);
    }

    [Fact]
    public void Sul_sudeste_vendendo_para_o_nordeste_e_7_por_cento()
    {
        Assert.Equal(7, Ufs.AliquotaInterestadual("SP", "BA"));
        Assert.Equal(7, Ufs.AliquotaInterestadual("MG", "ES"));
        Assert.Equal(12, Ufs.AliquotaInterestadual("BA", "SP"));
        Assert.Equal(12, Ufs.AliquotaInterestadual("ES", "BA"));
    }

    [Fact]
    public void Credito_de_icms_depende_do_regime_do_fornecedor_e_da_loja()
    {
        var simples = new DadosFiscais { Regime = RegimeTributario.SimplesNacional, AliquotaCreditoIcms = 1.25m, Uf = "MG" };
        Aviso(Avaliar(simples), "Crédito de ICMS de 1,25%");
        Aviso(Avaliar(simples with { AliquotaCreditoIcms = null }), "Percentual de crédito não informado");
        Aviso(Avaliar(new DadosFiscais(), TipoDeFornecedor.Mei), "Sem crédito de ICMS");
        Aviso(Avaliar(simples, loja: LojaEmBh(RegimeTributario.SimplesNacional)), "Sua empresa é do Simples");
    }

    [Theory]
    [InlineData(SituacaoCadastral.Inapta, NivelDoAviso.Alerta)]
    [InlineData(SituacaoCadastral.Baixada, NivelDoAviso.Alerta)]
    [InlineData(null, NivelDoAviso.Atencao)]
    public void Situacao_irregular_ou_nao_conferida(SituacaoCadastral? situacao, NivelDoAviso nivel)
    {
        var avisos = Avaliar(new DadosFiscais(), situacao: situacao);

        Assert.Contains(avisos, a => a.Tema == "Cadastro" && a.Nivel == nivel);
    }

    [Fact]
    public void Consulta_com_mais_de_30_dias_pede_para_consultar_de_novo()
    {
        var avisos = Avaliar(new DadosFiscais(), consultadaEm: Hoje.AddDays(-45));

        Aviso(avisos, "Consulta antiga");
    }

    [Fact]
    public void Reforma_2026_e_teste_para_o_regime_normal()
    {
        var avisos = Avaliar(new DadosFiscais { Regime = RegimeTributario.LucroReal });

        Assert.Contains("0,9%", Aviso(avisos, "IBS e CBS em teste").Texto);
    }

    [Fact]
    public void Loja_sem_uf_pede_para_configurar()
    {
        var avisos = AnaliseFiscal.Avaliar(
            new PerfilDoFornecedor(TipoDeFornecedor.Empresa, SituacaoCadastral.Ativa, Hoje, new DadosFiscais { Uf = "MG" }),
            loja: null, Hoje);

        Aviso(avisos, "Informe a UF da empresa");
    }
}
