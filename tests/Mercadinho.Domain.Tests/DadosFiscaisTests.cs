using Mercadinho.Domain.Entities;
using Mercadinho.Domain.Enums;
using Mercadinho.Domain.Fiscal;
using Mercadinho.Domain.ValueObjects;

namespace Mercadinho.Domain.Tests;

public class DadosFiscaisTests
{
    private static DadosFiscais Servico(RegimeTributario? regime = RegimeTributario.LucroPresumido) => new()
    {
        Regime = regime,
        Fornecimento = Fornecimento.Servicos,
        CodigoServico = "7.10",
        AliquotaIss = 3m,
    };

    [Fact]
    public void Mei_ganha_regime_mei_sozinho()
    {
        var limpo = new DadosFiscais().Normalizar(TipoDeFornecedor.Mei);

        Assert.Equal(RegimeTributario.Mei, limpo.Regime);
    }

    [Theory]
    [InlineData(TipoDeFornecedor.Mei, RegimeTributario.SimplesNacional)]
    [InlineData(TipoDeFornecedor.Empresa, RegimeTributario.Mei)]
    [InlineData(TipoDeFornecedor.PessoaFisica, RegimeTributario.LucroReal)]
    public void Regime_precisa_combinar_com_o_tipo(TipoDeFornecedor tipo, RegimeTributario regime)
    {
        Assert.Throws<ArgumentException>(() => new DadosFiscais { Regime = regime }.Normalizar(tipo));
    }

    [Fact]
    public void Contribuinte_sem_inscricao_estadual_e_recusado()
    {
        var erro = Assert.Throws<ArgumentException>(() =>
            new DadosFiscais { ContribuinteIcms = ContribuinteIcms.Contribuinte }.Normalizar(TipoDeFornecedor.Empresa));
        Assert.Contains("inscrição estadual", erro.Message);
    }

    [Fact]
    public void Inscricao_estadual_perde_a_pontuacao_e_isento_fica_sem()
    {
        var com = new DadosFiscais { ContribuinteIcms = ContribuinteIcms.Contribuinte, InscricaoEstadual = "062.307.904/0081" }
            .Normalizar(TipoDeFornecedor.Empresa);
        var isento = new DadosFiscais { ContribuinteIcms = ContribuinteIcms.Isento, InscricaoEstadual = "123" }
            .Normalizar(TipoDeFornecedor.Empresa);

        Assert.Equal("0623079040081", com.InscricaoEstadual);
        Assert.Null(isento.InscricaoEstadual);
    }

    [Theory]
    [InlineData("mg", null, "MG")]
    [InlineData("SP", "3550308", "SP")]
    public void Local_valido(string uf, string? codigo, string esperado)
    {
        var limpo = new DadosFiscais { Uf = uf, CodigoMunicipio = codigo }.Normalizar(TipoDeFornecedor.Empresa);
        Assert.Equal(esperado, limpo.Uf);
    }

    [Theory]
    [InlineData("XX", null)]          // UF que não existe
    [InlineData("MG", "3550308")]     // código de São Paulo com UF de Minas
    [InlineData("SP", "355030")]      // 6 números
    [InlineData(null, "3550308")]     // código sem UF
    public void Local_invalido(string? uf, string? codigo)
    {
        Assert.Throws<ArgumentException>(() =>
            new DadosFiscais { Uf = uf, CodigoMunicipio = codigo }.Normalizar(TipoDeFornecedor.Empresa));
    }

    [Fact]
    public void Quem_so_vende_mercadoria_perde_os_campos_de_servico()
    {
        var limpo = (Servico() with { Fornecimento = Fornecimento.Mercadorias, RetemIr = true })
            .Normalizar(TipoDeFornecedor.Empresa);

        Assert.Null(limpo.CodigoServico);
        Assert.Null(limpo.AliquotaIss);
        Assert.False(limpo.RetemIr);
    }

    [Theory]
    [InlineData("07.10", "7.10")]
    [InlineData("14,01", "14.01")]
    [InlineData(" 1.05 ", "1.05")]
    public void Codigo_de_servico_fica_no_formato_da_lista(string texto, string esperado)
    {
        var limpo = (Servico() with { CodigoServico = texto }).Normalizar(TipoDeFornecedor.Empresa);
        Assert.Equal(esperado, limpo.CodigoServico);
    }

    [Theory]
    [InlineData("7")]
    [InlineData("41.01")]
    [InlineData("7.1")]
    [InlineData("abc")]
    public void Codigo_de_servico_invalido(string texto)
    {
        Assert.Throws<ArgumentException>(() =>
            (Servico() with { CodigoServico = texto }).Normalizar(TipoDeFornecedor.Empresa));
    }

    [Theory]
    [InlineData("7.10", 1.5)]   // abaixo do mínimo de 2%
    [InlineData("7.10", 5.5)]   // acima do máximo de 5%
    public void Aliquota_de_iss_fora_da_faixa(string codigo, double aliquota)
    {
        Assert.Throws<ArgumentException>(() =>
            (Servico() with { CodigoServico = codigo, AliquotaIss = (decimal)aliquota }).Normalizar(TipoDeFornecedor.Empresa));
    }

    [Fact]
    public void Construcao_civil_pode_ficar_abaixo_de_2_por_cento()
    {
        var limpo = (Servico() with { CodigoServico = "7.02", AliquotaIss = 1.5m }).Normalizar(TipoDeFornecedor.Empresa);
        Assert.Equal(1.5m, limpo.AliquotaIss);
    }

    [Fact]
    public void Mei_nao_tem_aliquota_de_iss_nem_retencao()
    {
        Assert.Throws<ArgumentException>(() => Servico(regime: null).Normalizar(TipoDeFornecedor.Mei));
        Assert.Throws<ArgumentException>(() =>
            (Servico(regime: null) with { AliquotaIss = null, RetemInss = true }).Normalizar(TipoDeFornecedor.Mei));
    }

    [Fact]
    public void Simples_nao_tem_retencao_de_ir_nem_csrf_mas_pode_ter_inss()
    {
        Assert.Throws<ArgumentException>(() =>
            (Servico(RegimeTributario.SimplesNacional) with { RetemCsrf = true }).Normalizar(TipoDeFornecedor.Empresa));

        var inss = (Servico(RegimeTributario.SimplesNacional) with { RetemInss = true }).Normalizar(TipoDeFornecedor.Empresa);
        Assert.True(inss.RetemInss);
    }

    [Fact]
    public void Credito_de_icms_so_para_o_simples()
    {
        Assert.Throws<ArgumentException>(() =>
            new DadosFiscais { Regime = RegimeTributario.LucroReal, AliquotaCreditoIcms = 2m }.Normalizar(TipoDeFornecedor.Empresa));

        var simples = new DadosFiscais { Regime = RegimeTributario.SimplesNacional, AliquotaCreditoIcms = 1.256m }
            .Normalizar(TipoDeFornecedor.Empresa);
        Assert.Equal(1.26m, simples.AliquotaCreditoIcms);
    }

    [Fact]
    public void Trocar_de_empresa_do_simples_para_mei_limpa_o_que_depende_do_tipo()
    {
        var f = new Fornecedor(Cnpj.Criar("11222333000181"), "Teste");
        f.AlterarDadosFiscais(Servico(RegimeTributario.SimplesNacional) with { Uf = "MG", RetemInss = true });

        f.DefinirCnpj(f.Cnpj!.Value, TipoDeFornecedor.Mei);

        Assert.Equal(RegimeTributario.Mei, f.Fiscal.Regime);
        Assert.False(f.Fiscal.RetemInss);
        Assert.Null(f.Fiscal.AliquotaIss);
        Assert.Equal("MG", f.Fiscal.Uf);   // o resto fica
    }

    [Fact]
    public void Pessoa_fisica_usa_cpf_e_perde_a_situacao_do_cnpj()
    {
        var f = new Fornecedor(Cnpj.Criar("11222333000181"), "Teste");
        f.RegistrarSituacao(SituacaoCadastral.Ativa, new DateOnly(2026, 11, 1));

        f.DefinirCpf(Cpf.Criar("52998224725"));

        Assert.Equal(TipoDeFornecedor.PessoaFisica, f.Tipo);
        Assert.Null(f.Cnpj);
        Assert.Equal("529.982.247-25", f.DocumentoFormatado);
        Assert.Null(f.Situacao);
        Assert.Throws<ArgumentException>(() => f.RegistrarSituacao(SituacaoCadastral.Ativa, null));
    }
}
