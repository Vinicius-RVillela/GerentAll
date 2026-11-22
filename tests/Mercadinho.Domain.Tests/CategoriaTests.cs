using Mercadinho.Domain.Entities;

namespace Mercadinho.Domain.Tests;

public class CategoriaTests
{
    [Fact]
    public void Cria_categoria_valida_e_ativa()
    {
        var c = new Categoria("  Bebidas  ");

        Assert.Equal("Bebidas", c.Nome);    // espaços das pontas removidos
        Assert.True(c.Ativo);               // nasce ativa
        Assert.NotEqual(Guid.Empty, c.Id);  // ganhou um Id
    }

    [Theory]
    [InlineData("")]
    [InlineData("   ")]
    public void Construtor_rejeita_nome_vazio(string nome)
    {
        Assert.Throws<ArgumentException>(() => new Categoria(nome));
    }

    [Fact]
    public void Aceita_nome_com_exatamente_o_limite()
    {
        var c = new Categoria(new string('A', Categoria.TamanhoMaximoNome));
        Assert.Equal(Categoria.TamanhoMaximoNome, c.Nome.Length);
    }

    [Fact]
    public void Rejeita_nome_maior_que_o_limite()
    {
        Assert.Throws<ArgumentException>(
            () => new Categoria(new string('A', Categoria.TamanhoMaximoNome + 1)));
    }

    [Fact]
    public void Nome_invalido_nao_altera_o_nome_atual()
    {
        var c = new Categoria("Frios");

        Assert.Throws<ArgumentException>(() => c.Renomear("   "));
        Assert.Equal("Frios", c.Nome);      // continua o mesmo
    }

    [Fact]
    public void Desativar_e_ativar_mudam_o_estado()
    {
        var c = new Categoria("Limpeza");

        c.Desativar();
        Assert.False(c.Ativo);

        c.Ativar();
        Assert.True(c.Ativo);
    }

    [Fact]
    public void Cada_categoria_ganha_um_id_diferente()
    {
        var a = new Categoria("Padaria");
        var b = new Categoria("Padaria");
        Assert.NotEqual(a.Id, b.Id);
    }
}
