using Mercadinho.Domain.ValueObjects;

namespace Mercadinho.Domain.Tests;

public class CpfTests
{
    [Theory]
    [InlineData("529.982.247-25")]
    [InlineData("52998224725")]
    [InlineData(" 11144477735 ")]
    public void Aceita_cpf_valido(string texto)
    {
        Assert.True(Cpf.TentarCriar(texto, out _));
    }

    [Theory]
    [InlineData("52998224724")]    // 2º dígito errado
    [InlineData("52998224715")]    // 1º dígito errado
    [InlineData("5299822472")]     // 10 números
    [InlineData("11111111111")]
    [InlineData("5299822472A")]
    [InlineData("")]
    [InlineData(null)]
    public void Rejeita_cpf_invalido(string? texto)
    {
        Assert.False(Cpf.TentarCriar(texto, out _));
    }

    [Fact]
    public void Formatado_e_valor()
    {
        var cpf = Cpf.Criar("529.982.247-25");

        Assert.Equal("52998224725", cpf.Valor);
        Assert.Equal("529.982.247-25", cpf.Formatado);
    }
}
