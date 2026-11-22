using Mercadinho.Domain.Entities;
using Mercadinho.Domain.ValueObjects;

namespace Mercadinho.Domain.Tests;

public class FornecedorTests
{
    [Fact]
    public void Razao_social_vazia_lanca_excecao()
    {
        var cnpj = Cnpj.Criar("11222333000181");

        Assert.Throws<ArgumentException>(() => new Fornecedor(cnpj, string.Empty));
    }

    [Fact]
    public void Email_com_254_caracteres_e_aceito()
    {
        var f = new Fornecedor(Cnpj.Criar("11222333000181"), "Teste");
        var email = new string('a', 247) + "@ex.com";  // 247 + 7 = 254

        f.AlterarEmail(email);

        Assert.Equal(email, f.Email);
    }

    [Fact]
    public void Email_com_255_caracteres_lanca_excecao()
    {
        var f = new Fornecedor(Cnpj.Criar("11222333000181"), "Teste");
        var email = new string('a', 248) + "@ex.com";  // 248 + 7 = 255

        Assert.Throws<ArgumentException>(() => f.AlterarEmail(email));
    }

    [Fact]
    public void Email_nulo_limpa_o_campo()
    {
        var f = new Fornecedor(Cnpj.Criar("11222333000181"), "Teste");
        f.AlterarEmail("a@ex.com");

        f.AlterarEmail(null);

        Assert.Null(f.Email);
    }
}