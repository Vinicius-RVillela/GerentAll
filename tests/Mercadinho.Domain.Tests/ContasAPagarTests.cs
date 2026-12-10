using Mercadinho.Domain.Entities;
using Mercadinho.Domain.Enums;
using Mercadinho.Domain.Financeiro;
using Mercadinho.Domain.Notas;
using Mercadinho.Domain.ValueObjects;

namespace Mercadinho.Domain.Tests;

public class ContasAPagarTests
{
    private static readonly Guid Usuario = Guid.NewGuid();
    private static readonly DateTime Agora = new(2026, 12, 5, 15, 0, 0, DateTimeKind.Utc);
    private static readonly DateOnly Hoje = new(2026, 12, 5);

    private static ContaAPagar Conta(decimal valor = 300m, DateOnly? vencimento = null) =>
        new("NF-e 4321 – Distribuidora", vencimento ?? Hoje.AddDays(10), valor, Usuario, Agora, forma: FormaDePagamento.Boleto);

    [Fact]
    public void Pagamento_parcial_baixa_o_saldo_e_juros_nao_abatem()
    {
        var conta = Conta();

        conta.Pagar(Hoje, 100m, 2.50m, FormaDePagamento.Pix, null, Usuario, Agora);

        Assert.Equal(100m, conta.TotalPago);
        Assert.Equal(200m, conta.Saldo);
        Assert.Equal(SituacaoDaConta.Parcial, conta.Situacao(Hoje));

        conta.Pagar(Hoje, 200m, 0, FormaDePagamento.Dinheiro, null, Usuario, Agora);
        Assert.True(conta.Quitada);
        Assert.Equal(SituacaoDaConta.Paga, conta.Situacao(Hoje.AddDays(30)));
    }

    [Fact]
    public void Nao_paga_mais_que_o_saldo_nem_conta_quitada()
    {
        var conta = Conta(100m);

        Assert.Contains("Falta pagar", Assert.Throws<ArgumentException>(() =>
            conta.Pagar(Hoje, 100.01m, 0, FormaDePagamento.Pix, null, Usuario, Agora)).Message);

        conta.Pagar(Hoje, 100m, 0, FormaDePagamento.Pix, null, Usuario, Agora);
        Assert.Contains("já está paga", Assert.Throws<ArgumentException>(() =>
            conta.Pagar(Hoje, 1m, 0, FormaDePagamento.Pix, null, Usuario, Agora)).Message);
    }

    [Theory]
    [InlineData(0)]
    [InlineData(-5)]
    [InlineData(10.005)]
    public void Valor_pago_invalido_e_recusado(decimal valor)
    {
        Assert.Throws<ArgumentException>(() => Conta().Pagar(Hoje, valor, 0, FormaDePagamento.Pix, null, Usuario, Agora));
    }

    [Fact]
    public void Situacao_vencida_e_aberta()
    {
        Assert.Equal(SituacaoDaConta.Aberta, Conta(vencimento: Hoje).Situacao(Hoje));
        Assert.Equal(SituacaoDaConta.Vencida, Conta(vencimento: Hoje.AddDays(-1)).Situacao(Hoje));
    }

    [Fact]
    public void Devolucao_nao_e_forma_de_pagamento_a_mao()
    {
        var conta = Conta();

        Assert.Throws<ArgumentException>(() =>
            conta.Pagar(Hoje, 10m, 0, FormaDePagamento.Devolucao, null, Usuario, Agora));
        Assert.Throws<ArgumentException>(() =>
            conta.Alterar("x", Hoje, 10m, null, FormaDePagamento.Devolucao, null, null));
    }

    [Fact]
    public void Valor_nao_fica_menor_que_o_ja_pago()
    {
        var conta = Conta();
        conta.Pagar(Hoje, 150m, 0, FormaDePagamento.Pix, null, Usuario, Agora);

        Assert.Throws<ArgumentException>(() => conta.Alterar("x", Hoje, 149.99m, null, null, null, null));
        conta.Alterar("Aluguel", Hoje, 150m, "1/1", FormaDePagamento.Boleto, " 34191.79001 ", null);
        Assert.True(conta.Quitada);
        Assert.Equal("34191.79001", conta.CodigoPagamento);
    }

    [Fact]
    public void Abatimento_vai_ate_o_saldo_e_so_sai_pela_devolucao()
    {
        var conta = Conta(100m);
        var devolucao = Guid.NewGuid();

        var abatimento = conta.Abater(devolucao, 30m, Hoje, Usuario, Agora);
        Assert.Equal(FormaDePagamento.Devolucao, abatimento!.Forma);
        Assert.Throws<ArgumentException>(() => conta.DesfazerPagamento(abatimento.Id));

        conta.Pagar(Hoje, 60m, 0, FormaDePagamento.Pix, null, Usuario, Agora);
        Assert.Equal(10m, conta.Abater(devolucao, 50m, Hoje, Usuario, Agora)!.Valor);   // só o que faltava
        Assert.Null(conta.Abater(devolucao, 10m, Hoje, Usuario, Agora));                // já quitada

        Assert.Equal(2, conta.RemoverAbatimentos(devolucao).Count);
        Assert.Equal(40m, conta.Saldo);
    }

    [Fact]
    public void Desfaz_pagamento_lancado_errado()
    {
        var conta = Conta();
        var pagamento = conta.Pagar(Hoje, 100m, 0, FormaDePagamento.Pix, null, Usuario, Agora);

        conta.DesfazerPagamento(pagamento.Id);

        Assert.Empty(conta.Pagamentos);
        Assert.Throws<ArgumentException>(() => conta.DesfazerPagamento(999));
    }

    [Theory]
    [InlineData("15", FormaDePagamento.Boleto)]
    [InlineData("17", FormaDePagamento.Pix)]
    [InlineData("20", FormaDePagamento.Pix)]
    [InlineData("01", FormaDePagamento.Dinheiro)]
    [InlineData("18", FormaDePagamento.Transferencia)]
    [InlineData("99", FormaDePagamento.Outro)]
    [InlineData("90", null)]
    [InlineData(null, null)]
    public void Forma_de_pagamento_pelo_tPag_da_nota(string? tPag, FormaDePagamento? esperada)
    {
        Assert.Equal(esperada, FormasDePagamento.DoTPag(tPag));
    }
}

public class DevolucaoTests
{
    private static readonly Guid Usuario = Guid.NewGuid();
    private static readonly DateTime Agora = new(2026, 12, 5, 15, 0, 0, DateTimeKind.Utc);

    /// <summary>Nota com 2 fardos de arroz (6 UN cada, R$ 246 com frete) ligados ao produto.</summary>
    private static (NotaDeEntrada Nota, ItemDaNota Arroz) Nota()
    {
        var fornecedor = new Fornecedor(Cnpj.Criar("11222333000181"), "Distribuidora");
        var nota = new NotaDeEntrada(ChaveDeAcesso.Criar("31261111222333000181550010000043211000043218"), fornecedor,
            4321, 1, Agora, 246m, Usuario, Agora);
        var arroz = nota.AdicionarItem(new ItemDaNota(1, "ARZ5", "ARROZ 5KG FD C/6", null, "FD", 2, 120m));
        arroz.Vincular(new Produto("Arroz 5kg", Unidade.UN, 20m, 25m), 6, 246m);
        return (nota, arroz);
    }

    [Fact]
    public void Item_devolvido_vale_o_custo_da_unidade_da_loja()
    {
        var (nota, arroz) = Nota();
        var devolucao = new Devolucao(nota, null, Usuario, Agora);

        var item = devolucao.AdicionarItem(arroz, 2);   // 2 UN de 12

        Assert.Equal(2m, item.QuantidadeNaLoja);
        Assert.Equal(0.3333m, item.Quantidade);         // fardos
        Assert.Equal(123m, item.ValorUnitario);         // 20,50 × 6
        Assert.Equal(41m, item.ValorTotal);             // 2 × 20,50, sem o arredondamento do fardo
        Assert.Equal(41m, devolucao.ValorTotal);
        Assert.Equal(Devolucao.MotivoPadrao, devolucao.Motivo);
    }

    [Fact]
    public void Faltou_o_item_inteiro_devolve_a_quantidade_da_nota()
    {
        var (nota, arroz) = Nota();
        var devolucao = new Devolucao(nota, "Avariado", Usuario, Agora);

        var item = devolucao.AdicionarItem(arroz, 12);

        Assert.Equal(2m, item.Quantidade);
        Assert.Equal(246m, item.ValorTotal);
        Assert.Throws<ArgumentException>(() => devolucao.AdicionarItem(arroz, 1));   // repetido
    }

    [Fact]
    public void Quantidade_fora_da_nota_e_recusada()
    {
        var (nota, arroz) = Nota();
        var devolucao = new Devolucao(nota, null, Usuario, Agora);

        Assert.Throws<ArgumentException>(() => devolucao.AdicionarItem(arroz, 0));
        Assert.Throws<ArgumentException>(() => devolucao.AdicionarItem(arroz, 13));
    }

    [Fact]
    public void Emissao_e_cancelamento()
    {
        var (nota, arroz) = Nota();
        var emitida = new Devolucao(nota, null, Usuario, Agora);
        emitida.AdicionarItem(arroz, 1);

        emitida.RegistrarEmissao(88, null, Usuario, Agora);

        Assert.Equal(StatusDaDevolucao.Emitida, emitida.Status);
        Assert.Equal(88, emitida.NumeroNota);
        Assert.Throws<ArgumentException>(() => emitida.RegistrarEmissao(89, null, Usuario, Agora));
        Assert.Contains("emissor", Assert.Throws<ArgumentException>(() => emitida.Cancelar()).Message);

        var cancelada = new Devolucao(nota, null, Usuario, Agora);
        cancelada.Cancelar();
        Assert.Equal(StatusDaDevolucao.Cancelada, cancelada.Status);
        Assert.Throws<ArgumentException>(() => cancelada.RegistrarEmissao(1, null, Usuario, Agora));
        Assert.Throws<ArgumentException>(() => new Devolucao(nota, null, Usuario, Agora).RegistrarEmissao(0, null, Usuario, Agora));
    }
}
