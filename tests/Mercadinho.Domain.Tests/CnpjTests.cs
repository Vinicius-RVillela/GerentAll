using Mercadinho.Domain.ValueObjects;

namespace Mercadinho.Domain.Tests;

public class CnpjTests
{
    [Theory]
    [InlineData("11222333000181")]
    [InlineData("11.222.333/0001-81")]
    [InlineData(" 11222333000181 ")]
    public void Aceita_cnpj_valido(string texto)
    {
        Assert.True(Cnpj.TentarCriar(texto, out _));
    }

    [Fact]
    public void Valor_fica_so_com_numeros()
    {
        var cnpj = Cnpj.Criar("11.222.333/0001-81");
        Assert.Equal("11222333000181", cnpj.Valor);
    }

    [Theory]
    [InlineData("11222333000182")]   // 2º dígito errado
    [InlineData("11222333000171")]   // 1º dígito errado
    [InlineData("1122233300018")]    // só 13 números
    [InlineData("1122233300018A")]   // letra no dígito verificador
    [InlineData("12ABC34501DE36")]   // alfanumérico com dígito errado
    [InlineData("12AB#34501DE35")]   // símbolo
    [InlineData("00000000000000")]   // todos iguais
    [InlineData("11111111111111")]   // todos iguais
    [InlineData("")]
    [InlineData(null)]
    public void Rejeita_cnpj_invalido(string? texto)
    {
        Assert.False(Cnpj.TentarCriar(texto, out _));
    }

    [Fact]
    public void Criar_lanca_excecao_quando_invalido()
    {
        Assert.Throws<ArgumentException>(() => Cnpj.Criar("123"));
    }

    [Fact]
    public void Formatado_mostra_com_pontuacao()
    {
        Assert.Equal("11.222.333/0001-81", Cnpj.Criar("11222333000181").Formatado);
    }

    [Fact]
    public void Dois_cnpjs_com_mesmo_numero_sao_iguais()
    {
        Assert.Equal(Cnpj.Criar("11222333000181"), Cnpj.Criar("11.222.333/0001-81"));
    }



[Fact]
public void Default_do_struct_nao_quebra_e_fica_vazio()
{
    Cnpj vazio = default;

    Assert.False(vazio.EstaPreenchido);
    Assert.Equal(string.Empty, vazio.Formatado);
    Assert.Equal(string.Empty, vazio.ToString());
}

    // Exemplo oficial da Receita/Serpro para o CNPJ alfanumérico.
    [Theory]
    [InlineData("12.ABC.345/01DE-35")]
    [InlineData("12ABC34501DE35")]
    [InlineData("12abc34501de35")]   // minúsculas viram maiúsculas
    public void Aceita_cnpj_alfanumerico(string texto)
    {
        var cnpj = Cnpj.Criar(texto);

        Assert.Equal("12ABC34501DE35", cnpj.Valor);
        Assert.Equal("12.ABC.345/01DE-35", cnpj.Formatado);
        Assert.True(cnpj.EhAlfanumerico);
    }

    [Fact]
    public void Cnpj_so_de_numeros_nao_e_alfanumerico()
    {
        Assert.False(Cnpj.Criar("11222333000181").EhAlfanumerico);
    }
}
