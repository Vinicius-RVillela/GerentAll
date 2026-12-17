using GerentAll.Domain.Entities;
using GerentAll.Domain.Vendas;

namespace GerentAll.Domain.Tests;

public class FechamentoTests
{
    private static readonly DateTime Agora = new(2026, 12, 16, 17, 0, 0, DateTimeKind.Utc);
    private static readonly Guid Operador = Guid.NewGuid();

    [Fact]
    public void Diferenca_ate_a_tolerancia_fecha_sem_justificativa()
    {
        var sessao = new SessaoDeCaixa(1, 150m, Operador, Agora.AddHours(-6));

        sessao.Fechar(421.90m, Operador, Agora, esperado: 422.40m, tolerancia: 2m);

        Assert.False(sessao.Aberta);
        Assert.Null(sessao.JustificativaDaDiferenca);
    }

    [Theory]
    [InlineData(419.40, "R$ 3,00 a menos")]
    [InlineData(425.41, "R$ 3,01 a mais")]
    public void Diferenca_acima_da_tolerancia_pede_justificativa(decimal contado, string trecho)
    {
        var sessao = new SessaoDeCaixa(1, 150m, Operador, Agora.AddHours(-6));

        var erro = Assert.Throws<ArgumentException>(() =>
            sessao.Fechar(contado, Operador, Agora, esperado: 422.40m, tolerancia: 2m, justificativa: "   "));

        Assert.Contains(trecho, erro.Message);
        Assert.Contains("R$ 2,00", erro.Message);
        Assert.Equal("justificativa", erro.ParamName);
        Assert.True(sessao.Aberta);   // nada mudou

        sessao.Fechar(contado, Operador, Agora, esperado: 422.40m, tolerancia: 2m,
            justificativa: "  Troco dado a mais para um cliente  ");
        Assert.Equal("Troco dado a mais para um cliente", sessao.JustificativaDaDiferenca);
    }

    [Fact]
    public void Justificativa_tem_tamanho_maximo_e_tolerancia_zero_cobra_qualquer_centavo()
    {
        var sessao = new SessaoDeCaixa(1, 0m, Operador, Agora.AddHours(-1));

        Assert.Throws<ArgumentException>(() => sessao.Fechar(10m, Operador, Agora, 10m, 0m, new string('a', 301)));
        Assert.Throws<ArgumentException>(() => sessao.Fechar(10.01m, Operador, Agora, 10m, 0m));
        sessao.Fechar(10m, Operador, Agora, 10m, 0m);
        Assert.False(sessao.Aberta);
    }

    [Fact]
    public void Tolerancia_da_empresa_tem_padrao_de_dois_reais_e_limites()
    {
        var loja = new Loja("Empresa");

        Assert.Equal(2m, loja.ToleranciaDiferencaCaixa);
        loja.AlterarToleranciaDiferencaCaixa(0m);
        Assert.Equal(0m, loja.ToleranciaDiferencaCaixa);
        Assert.Throws<ArgumentException>(() => loja.AlterarToleranciaDiferencaCaixa(-0.01m));
        Assert.Throws<ArgumentException>(() => loja.AlterarToleranciaDiferencaCaixa(1000.01m));
        Assert.Throws<ArgumentException>(() => loja.AlterarToleranciaDiferencaCaixa(1.005m));
    }

    [Fact]
    public void Condicao_da_forma_tem_padrao_e_calcula_a_taxa_no_centavo()
    {
        Assert.Equal((0m, 0), Par(CondicaoDaForma.Padrao(FormaDePagamento.Pix, 3.1m)));
        Assert.Equal((0m, 0), Par(CondicaoDaForma.Padrao(FormaDePagamento.Dinheiro, 3.1m)));
        Assert.Equal((3.1m, 1), Par(CondicaoDaForma.Padrao(FormaDePagamento.Debito, 3.1m)));
        Assert.Equal((3.1m, 30), Par(CondicaoDaForma.Padrao(FormaDePagamento.Credito, 3.1m)));

        var credito = new CondicaoDaForma(FormaDePagamento.Credito, 3.1m, 30);
        Assert.Equal(17.21m, credito.Taxa(555m));   // 17,205 → 17,21 (meio para cima)

        Assert.Throws<ArgumentException>(() => new CondicaoDaForma(FormaDePagamento.Credito, 20.01m, 30));
        Assert.Throws<ArgumentException>(() => new CondicaoDaForma(FormaDePagamento.Credito, 1.234m, 30));
        Assert.Throws<ArgumentException>(() => new CondicaoDaForma(FormaDePagamento.Credito, 1m, 121));
        Assert.Throws<ArgumentException>(() => new CondicaoDaForma(FormaDePagamento.Credito, 1m, -1));
        Assert.Throws<ArgumentException>(() => new CondicaoDaForma((FormaDePagamento)99, 1m, 1));

        static (decimal, int) Par(CondicaoDaForma c) => (c.TaxaPercentual, c.PrazoDias);
    }

    [Fact]
    public void Fotografia_guarda_o_sha256_e_percebe_alteracao()
    {
        var sessao = Guid.NewGuid();
        var foto = new RelatorioDeFechamento(sessao, """{"vendas":112}""", Agora);

        Assert.Equal(64, foto.Hash.Length);
        Assert.Equal(RelatorioDeFechamento.Calcular("""{"vendas":112}"""), foto.Hash);
        Assert.True(foto.Integro);

        // Alguém mexeu no conteúdo direto no banco.
        typeof(RelatorioDeFechamento).GetProperty(nameof(RelatorioDeFechamento.Conteudo))!
            .SetValue(foto, """{"vendas":111}""");
        Assert.False(foto.Integro);

        // O mesmo valor que o SHA2(conteudo, 256) do MariaDB devolve (o gatilho confere): texto em UTF-8.
        Assert.Equal("b1c31b658b949ce4e318b5383dd346f9c6365cf641024354f2cd6fac08a20bff",
            RelatorioDeFechamento.Calcular("""{"caixa":"Caixa 1","operador":"João Conceição","diferenca":-5.00}"""));

        Assert.Throws<ArgumentException>(() => new RelatorioDeFechamento(Guid.Empty, "{}", Agora));
        Assert.Throws<ArgumentException>(() => new RelatorioDeFechamento(sessao, " ", Agora));
    }
}
