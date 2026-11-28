using Mercadinho.Domain.Entities;
using Mercadinho.Domain.Notas;
using Mercadinho.Domain.ValueObjects;

namespace Mercadinho.Domain.Tests;

public class ChaveDeAcessoTests
{
    private const string Valida = "31261111222333000181550010000043211000043218";

    [Fact]
    public void Le_as_partes_da_chave()
    {
        var c = ChaveDeAcesso.Criar(Valida);

        Assert.Equal("11222333000181", c.CnpjDoEmitente);
        Assert.Equal(55, c.Modelo);
        Assert.Equal(1, c.Serie);
        Assert.Equal(4321, c.Numero);
        Assert.Equal("3126 1111 2223 3300 0181 5500 1000 0043 2110 0004 3218", c.Formatada);
    }

    [Theory]
    [InlineData("31261111222333000181550010000043211000043219")]   // dígito errado
    [InlineData("3126111122233300018155001000004321100004321")]    // 43 caracteres
    [InlineData("3126111122233300018155001000004321100004321A")]   // letra fora do CNPJ
    [InlineData("")]
    [InlineData(null)]
    public void Rejeita_chave_invalida(string? texto)
    {
        Assert.False(ChaveDeAcesso.TentarCriar(texto, out _));
    }

    [Fact]
    public void Aceita_cnpj_alfanumerico_dentro_da_chave()
    {
        // Mesma conta do CNPJ: letra vale o código ASCII − 48.
        var semDigito = "35" + "2607" + "12ABC34501DE35" + "55" + "001" + "000000001" + "1" + "00000001";
        var soma = 0;
        for (var i = 0; i < 43; i++)
            soma += (semDigito[42 - i] - '0') * (2 + i % 8);
        var digito = soma % 11 < 2 ? 0 : 11 - soma % 11;

        var chave = ChaveDeAcesso.Criar(semDigito + digito);

        Assert.Equal("12ABC34501DE35", chave.CnpjDoEmitente);
    }

    [Fact]
    public void Nota_so_e_recebida_uma_vez()
    {
        var fornecedor = new Fornecedor(Cnpj.Criar("11222333000181"), "Distribuidora");
        var nota = new NotaDeEntrada(ChaveDeAcesso.Criar(Valida), fornecedor, 4321, 1,
            new DateTime(2026, 11, 25), 438.15m, Guid.NewGuid(), DateTime.UtcNow);

        nota.Receber(Guid.NewGuid(), DateTime.UtcNow);

        Assert.Equal(StatusDaNota.Recebida, nota.Status);
        Assert.Throws<ArgumentException>(() => nota.Receber(Guid.NewGuid(), DateTime.UtcNow));
    }

    [Fact]
    public void Item_calcula_quantidade_e_custo_na_unidade_da_loja()
    {
        var item = new ItemDaNota(1, "ARZ5", "ARROZ FARDO C/6", "SEM GTIN", "FD", 2, 120);
        var arroz = new Produto("Arroz 5kg", Domain.Enums.Unidade.UN, 20, 27.90m);

        item.Vincular(arroz, fator: 6, custoTotalDoItem: 246);

        Assert.Null(item.Gtin);
        Assert.Equal(12, item.QuantidadeNaLoja);
        Assert.Equal(20.5m, item.CustoUnitarioLoja);
        Assert.Throws<ArgumentException>(() => item.Vincular(arroz, 0, 246));
    }
}
