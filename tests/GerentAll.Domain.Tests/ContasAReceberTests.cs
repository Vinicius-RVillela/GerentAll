using GerentAll.Domain.Clientes;
using GerentAll.Domain.Entities;
using GerentAll.Domain.Financeiro;
using GerentAll.Domain.ValueObjects;
using GerentAll.Domain.Enums;
using GerentAll.Domain.Estoque;
using GerentAll.Domain.Vendas;
using FormaDePagamento = GerentAll.Domain.Vendas.FormaDePagamento;

namespace GerentAll.Domain.Tests;

public class ContasAReceberTests
{
    private static readonly Guid Usuario = Guid.NewGuid();
    private static readonly Guid Gerente = Guid.NewGuid();
    private static readonly DateTime Agora = new(2026, 12, 5, 15, 0, 0, DateTimeKind.Utc);
    private static readonly DateOnly Hoje = new(2026, 12, 5);

    private static ContaAReceber Conta(decimal valor = 200m, int prazo = 30) =>
        ContaAReceber.DeVendaFiado(Guid.NewGuid(), Guid.NewGuid(), 42, valor, Hoje, prazo, Usuario, Agora, null);

    [Fact]
    public void Exemplo_do_plano_200_reais_com_15_dias_de_atraso_da_multa_4_e_juros_1()
    {
        var e = ContaAReceber.CalcularEncargos(200m, Hoje, Hoje.AddDays(15), 2m, 1m);

        Assert.Equal(15, e.DiasDeAtraso);
        Assert.Equal(4.00m, e.Multa);
        Assert.Equal(1.00m, e.Juros);
        Assert.Equal(5.00m, e.Total);
    }

    [Fact]
    public void Em_dia_ou_no_proprio_vencimento_nao_tem_encargos()
    {
        Assert.Equal(0m, ContaAReceber.CalcularEncargos(200m, Hoje, Hoje, 2m, 1m).Total);
        Assert.Equal(0m, ContaAReceber.CalcularEncargos(200m, Hoje, Hoje.AddDays(-3), 2m, 1m).Total);
    }

    [Fact]
    public void Vencimento_e_a_data_da_venda_mais_o_prazo_do_cliente()
    {
        var conta = Conta(prazo: 45);

        Assert.Equal(Hoje.AddDays(45), conta.Vencimento);
        Assert.Equal("Venda nº 42 no fiado", conta.Descricao);
        Assert.False(conta.Vencida(Hoje.AddDays(45)));
        Assert.True(conta.Vencida(Hoje.AddDays(46)));
    }

    [Fact]
    public void Recebimento_parcial_abate_o_saldo_e_o_resto_quita()
    {
        var conta = Conta();

        conta.Receber(80m, default, false, FormaDeRecebimento.Dinheiro, Guid.NewGuid(), Usuario, Agora);
        Assert.Equal(120m, conta.Saldo);
        Assert.Equal(SituacaoDaContaAReceber.Parcial, conta.Situacao);

        conta.Receber(120m, default, false, FormaDeRecebimento.Pix, null, Usuario, Agora);
        Assert.Equal(0m, conta.Saldo);
        Assert.Equal(SituacaoDaContaAReceber.Paga, conta.Situacao);
        Assert.False(conta.Vencida(Hoje.AddDays(400)));
    }

    [Fact]
    public void Nao_recebe_mais_que_o_saldo_nem_valor_quebrado()
    {
        var conta = Conta();

        Assert.Throws<ArgumentException>(() =>
            conta.Receber(200.01m, default, false, FormaDeRecebimento.Pix, null, Usuario, Agora));
        Assert.Throws<ArgumentException>(() =>
            conta.Receber(0m, default, false, FormaDeRecebimento.Pix, null, Usuario, Agora));
        Assert.Throws<ArgumentException>(() =>
            conta.Receber(10.005m, default, false, FormaDeRecebimento.Pix, null, Usuario, Agora));
    }

    [Fact]
    public void Gerente_pode_dispensar_os_encargos_e_eles_viram_desconto()
    {
        var conta = Conta();
        var encargos = ContaAReceber.CalcularEncargos(200m, conta.Vencimento, conta.Vencimento.AddDays(15), 2m, 1m);

        var cobrado = conta.Receber(200m, encargos, dispensarEncargos: false, FormaDeRecebimento.Dinheiro, null, Usuario, Agora);
        Assert.Equal(205m, cobrado.TotalCobrado);

        var outra = Conta();
        var dispensado = outra.Receber(200m, encargos, dispensarEncargos: true, FormaDeRecebimento.Dinheiro, null, Usuario, Agora);
        Assert.Equal(5m, dispensado.Desconto);
        Assert.Equal(200m, dispensado.TotalCobrado);
        // Encargos não entram no saldo: a dívida é só o principal.
        Assert.Equal(0m, outra.Saldo);
    }

    [Fact]
    public void Estorno_exige_motivo_e_o_mesmo_dia_e_devolve_o_saldo()
    {
        var conta = Conta();
        var recebimento = conta.Receber(200m, default, false, FormaDeRecebimento.Dinheiro, null, Usuario, Agora);

        Assert.Throws<ArgumentException>(() => conta.Estornar(recebimento.Id, "  ", Gerente, Agora, Hoje, Hoje));
        Assert.Throws<InvalidOperationException>(() =>
            conta.Estornar(recebimento.Id, "Valor errado", Gerente, Agora, Hoje.AddDays(1), Hoje));

        conta.Estornar(recebimento.Id, "Valor errado", Gerente, Agora, Hoje, Hoje);
        Assert.Equal(200m, conta.Saldo);
        Assert.Equal(SituacaoDaContaAReceber.Aberta, conta.Situacao);
        Assert.Throws<InvalidOperationException>(() => conta.Estornar(recebimento.Id, "De novo", Gerente, Agora, Hoje, Hoje));
    }

    [Fact]
    public void Cancelar_a_venda_cancela_a_conta_so_sem_recebimento()
    {
        var conta = Conta();
        var recebimento = conta.Receber(50m, default, false, FormaDeRecebimento.Pix, null, Usuario, Agora);
        Assert.Throws<InvalidOperationException>(conta.Cancelar);

        conta.Estornar(recebimento.Id, "Engano", Gerente, Agora, Hoje, Hoje);
        conta.Cancelar();
        Assert.Equal(SituacaoDaContaAReceber.Cancelada, conta.Situacao);
        Assert.Equal(0m, conta.Saldo);
        Assert.Throws<InvalidOperationException>(() =>
            conta.Receber(10m, default, false, FormaDeRecebimento.Pix, null, Usuario, Agora));
    }

    [Fact]
    public void Lancamento_manual_pede_descricao_e_valor_positivo()
    {
        var cliente = Guid.NewGuid();
        Assert.Throws<ArgumentException>(() =>
            ContaAReceber.Manual(cliente, " ", 10m, Hoje, Usuario, Agora));
        Assert.Throws<ArgumentException>(() =>
            ContaAReceber.Manual(cliente, "Entrega", 0m, Hoje, Usuario, Agora));
        var conta = ContaAReceber.Manual(cliente, "Entrega a prazo", 35m, Hoje.AddDays(7), Usuario, Agora);
        Assert.Equal(OrigemDaContaAReceber.Manual, conta.Origem);
        Assert.Null(conta.VendaId);
    }

    [Fact]
    public void Cliente_configura_fiado_com_limite_e_prazo_validos()
    {
        var cliente = new Cliente(CodigoDeCliente.Sortear(), "Maria",
            Endereco.Criar("01001000", "Praça da Sé", "1", null, "Sé", "São Paulo", "SP"), Agora);

        Assert.Equal("Este cliente não tem o fiado liberado.", cliente.MotivoDoFiadoIndisponivel);
        cliente.ConfigurarFiado(true, 500m, 30);
        Assert.Null(cliente.MotivoDoFiadoIndisponivel);

        Assert.Throws<ArgumentException>(() => cliente.ConfigurarFiado(true, -1m, 30));
        Assert.Throws<ArgumentException>(() => cliente.ConfigurarFiado(true, 100m, 0));
        Assert.Throws<ArgumentException>(() => cliente.ConfigurarFiado(true, 100m, 121));

        cliente.Bloquear("Calote");
        Assert.Equal("Cliente bloqueado.", cliente.MotivoDoFiadoIndisponivel);
    }

    [Fact]
    public void Loja_limita_multa_a_2_e_juros_a_1_ao_mes()
    {
        var loja = new Loja("Mercado");
        loja.AlterarRegrasDoFiado(2m, 1m, 5);
        Assert.Throws<ArgumentException>(() => loja.AlterarRegrasDoFiado(2.01m, 1m, 5));
        Assert.Throws<ArgumentException>(() => loja.AlterarRegrasDoFiado(2m, 1.01m, 5));
        Assert.Throws<ArgumentException>(() => loja.AlterarRegrasDoFiado(2m, 1m, 61));
        Assert.Throws<ArgumentException>(() => loja.AlterarRegrasDoFiado(-1m, 1m, 5));
    }

    [Fact]
    public void Fiado_na_venda_exige_cliente_identificado()
    {
        var venda = new Venda(Guid.NewGuid(), Usuario, Agora);
        venda.Vender(new Produto("Leite 1L", Unidade.UN, 4m, 5.99m), 1, 10, new (Lote, decimal)[0]);

        var erro = Assert.Throws<ArgumentException>(() => venda.Finalizar([(FormaDePagamento.Fiado, 5.99m)], Agora));
        Assert.Contains("cliente identificado", erro.Message);
    }
}
