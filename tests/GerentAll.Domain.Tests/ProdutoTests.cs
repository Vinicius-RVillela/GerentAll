using GerentAll.Domain.Entities;
using GerentAll.Domain.Enums;
using GerentAll.Domain.ValueObjects;

namespace GerentAll.Domain.Tests;

public class ProdutoTests
{
    private static Produto NovoProduto() =>
        new("Arroz 5kg", Unidade.UN, precoCusto: 20m, precoVenda: 27.90m);

    [Fact]
    public void Cria_produto_valido_e_ativo()
    {
        var p = new Produto("  Leite integral  ", Unidade.CX, 30m, 42m,
            CodigoBarras.Criar("7891000100103"), "Caixa com 12", estoqueMinimo: 2);

        Assert.Equal("Leite integral", p.Nome);   // espaços removidos
        Assert.Equal(Unidade.CX, p.Unidade);
        Assert.Equal("7891000100103", p.CodigoBarras?.Valor);
        Assert.True(p.Ativo);
        Assert.NotEqual(Guid.Empty, p.Id);
    }

    [Theory]
    [InlineData("")]
    [InlineData("   ")]
    public void Construtor_rejeita_nome_vazio(string nome)
    {
        Assert.Throws<ArgumentException>(() => new Produto(nome, Unidade.UN, 1m, 2m));
    }

    [Fact]
    public void Rejeita_nome_maior_que_o_limite()
    {
        var p = NovoProduto();
        Assert.Throws<ArgumentException>(() => p.Renomear(new string('A', Produto.TamanhoMaximoNome + 1)));
    }

    [Theory]
    [InlineData(-1, 10)]   // custo negativo
    [InlineData(5, 0)]     // venda zero
    [InlineData(5, -3)]    // venda negativa
    public void Rejeita_precos_invalidos(decimal custo, decimal venda)
    {
        Assert.Throws<ArgumentException>(() => new Produto("Feijão", Unidade.UN, custo, venda));
    }

    [Fact]
    public void Preco_invalido_nao_altera_os_precos_atuais()
    {
        var p = NovoProduto();
        Assert.Throws<ArgumentException>(() => p.DefinirPrecos(10m, 0m));
        Assert.Equal(20m, p.PrecoCusto);
        Assert.Equal(27.90m, p.PrecoVenda);
    }

    [Fact]
    public void Margem_e_sobre_a_venda_e_markup_sobre_o_custo()
    {
        var p = new Produto("Café", Unidade.UN, 10m, 15m);
        Assert.Equal(33.33m, p.MargemPercentual);
        Assert.Equal(50m, p.MarkupPercentual);
        Assert.Null(new Produto("Brinde", Unidade.UN, 0m, 1m).MarkupPercentual);
    }

    [Theory]
    [InlineData(-1)]
    [InlineData(100)]
    public void Perda_fica_entre_0_e_menos_de_100(double perda)
    {
        Assert.Throws<ArgumentException>(() => NovoProduto().DefinirPerda((decimal)perda));
    }

    [Theory]
    [InlineData("L")]
    [InlineData("FD")]
    [InlineData("M2")]
    public void Aceita_litro_fardo_e_metro_quadrado(string sigla)
    {
        var unidade = CatalogoDeUnidades.PorSigla(sigla);
        Assert.Equal(unidade, new Produto("Óleo", unidade, 5m, 8m).Unidade);
    }

    [Fact]
    public void Rejeita_produto_sem_unidade()
    {
        Assert.Throws<ArgumentException>(() => new Produto("Sal", null!, 1m, 2m));
    }

    [Fact]
    public void Desativar_e_ativar()
    {
        var p = NovoProduto();
        p.Desativar();
        Assert.False(p.Ativo);
        p.Ativar();
        Assert.True(p.Ativo);
    }

    [Fact]
    public void Descricao_em_branco_vira_null()
    {
        var p = NovoProduto();
        p.AlterarDescricao("   ");
        Assert.Null(p.Descricao);
    }
}
