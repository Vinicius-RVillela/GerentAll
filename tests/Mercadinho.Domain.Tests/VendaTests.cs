using Mercadinho.Domain.Entities;
using Mercadinho.Domain.Enums;
using Mercadinho.Domain.Estoque;
using Mercadinho.Domain.Vendas;

namespace Mercadinho.Domain.Tests;

public class VendaTests
{
    private static readonly DateTime Agora = new(2026, 12, 12, 15, 0, 0, DateTimeKind.Utc);
    private static readonly Guid Operador = Guid.NewGuid();

    private static Venda NovaVenda() => new(Guid.NewGuid(), Operador, Agora);

    private static readonly (Lote, decimal)[] SemLotes = [];

    [Fact]
    public void Soma_os_itens_aplica_o_desconto_do_cliente_e_da_troco_no_dinheiro()
    {
        var leite = new Produto("Leite 1L", Unidade.UN, 4m, 5.99m);
        var queijo = new Produto("Queijo", Unidade.KG, 30m, 49.90m);
        var venda = NovaVenda();
        venda.IdentificarCliente(Guid.NewGuid(), 10);

        venda.Vender(leite, 3, 10, SemLotes);
        venda.Vender(queijo, 0.355m, 2, SemLotes);
        venda.Finalizar([(FormaDePagamento.Dinheiro, 50m)], Agora);

        // 3 × 5,99 = 17,97; 0,355 × 49,90 = 17,7145 → 17,71
        Assert.Equal(35.68m, venda.Subtotal);
        Assert.Equal(3.57m, venda.Desconto);   // 10% de 35,68 = 3,568 → 3,57
        Assert.Equal(32.11m, venda.Total);
        Assert.Equal(17.89m, venda.Troco);
        Assert.Equal(StatusDaVenda.Finalizada, venda.Status);
        Assert.Equal(Agora, venda.FinalizadaEm);
        var pagamento = Assert.Single(venda.Pagamentos);
        Assert.Equal((FormaDePagamento.Dinheiro, 50m, 17.89m), (pagamento.Forma, pagamento.Valor, pagamento.Troco));
        Assert.All(venda.Saidas, m => Assert.Equal(venda.Id, m.VendaId));
        Assert.Equal([-3m, -0.355m], venda.Saidas.Select(m => m.Quantidade));
    }

    [Fact]
    public void Tira_primeiro_do_lote_que_vence_antes_e_depois_do_saldo_sem_lote()
    {
        var iogurte = new Produto("Iogurte", Unidade.UN, 2m, 3.50m);
        var longe = new Lote(iogurte.Id, "B", new DateOnly(2027, 1, 30));
        var perto = new Lote(iogurte.Id, "A", new DateOnly(2026, 12, 20));
        var venda = NovaVenda();

        // Saldo 10: 2 no lote que vence perto, 3 no de longe e 5 sem lote.
        venda.Vender(iogurte, 7, 10, [(longe, 3m), (perto, 2m)]);

        Assert.Equal([(perto.Id, -2m), (longe.Id, -3m), ((Guid?)null, -2m)],
            venda.Saidas.Select(m => (m.LoteId, m.Quantidade)).Select(x => ((Guid?)x.LoteId, x.Quantidade)));
        Assert.Equal([(perto.Id, 2m), (longe.Id, 3m), ((Guid?)null, 2m)],
            venda.Itens.Select(i => (i.LoteId, i.Quantidade)));
    }

    [Fact]
    public void Fracao_em_mais_de_um_lote_vira_um_item_so_para_o_total_bater_com_o_caixa()
    {
        var queijo = new Produto("Queijo", Unidade.KG, 30m, 10.99m);
        var a = new Lote(queijo.Id, "A", new DateOnly(2026, 12, 20));
        var venda = NovaVenda();

        venda.Vender(queijo, 0.8m, 2, [(a, 0.5m)]);
        venda.Finalizar([(FormaDePagamento.Pix, 8.79m)], Agora);

        // 0,8 × 10,99 = 8,792 → 8,79 (em dois pedaços daria 5,50 + 3,30 = 8,80).
        var item = Assert.Single(venda.Itens);
        Assert.Null(item.LoteId);
        Assert.Equal(8.79m, venda.Total);
        Assert.Equal(2, venda.Saidas.Count);
    }

    [Fact]
    public void Nao_vende_sem_estoque_desativado_nem_quantidade_quebrada_em_unidade()
    {
        var arroz = new Produto("Arroz 5kg", Unidade.UN, 20m, 27.90m);
        var venda = NovaVenda();

        Assert.Contains("só tem 2", Assert.Throws<ArgumentException>(() => venda.Vender(arroz, 3, 2, SemLotes)).Message);
        Assert.Contains("inteira", Assert.Throws<ArgumentException>(() => venda.Vender(arroz, 1.5m, 10, SemLotes)).Message);
        Assert.Throws<ArgumentException>(() => venda.Vender(arroz, 0, 10, SemLotes));

        arroz.Desativar();
        Assert.Contains("desativado", Assert.Throws<ArgumentException>(() => venda.Vender(arroz, 1, 10, SemLotes)).Message);
    }

    [Fact]
    public void Pagamento_que_falta_ou_cartao_a_mais_nao_fecha()
    {
        var cafe = new Produto("Café", Unidade.UN, 10m, 15m);

        Venda Com2Cafes()
        {
            var v = NovaVenda();
            v.Vender(cafe, 2, 10, SemLotes);
            return v;
        }

        Assert.Contains("Falta receber R$ 5,00",
            Assert.Throws<ArgumentException>(() => Com2Cafes().Finalizar([(FormaDePagamento.Dinheiro, 25m)], Agora)).Message);
        Assert.Contains("não há troco",
            Assert.Throws<ArgumentException>(() => Com2Cafes().Finalizar([(FormaDePagamento.Debito, 31m)], Agora)).Message);
        Assert.Contains("tire o dinheiro",
            Assert.Throws<ArgumentException>(() => Com2Cafes().Finalizar(
                [(FormaDePagamento.Pix, 30m), (FormaDePagamento.Dinheiro, 5m)], Agora)).Message);
        Assert.Throws<ArgumentException>(() => Com2Cafes().Finalizar([], Agora));
        Assert.Throws<ArgumentException>(() => Com2Cafes().Finalizar([(FormaDePagamento.Pix, 30.001m)], Agora));
        Assert.Throws<ArgumentException>(() => NovaVenda().Finalizar([(FormaDePagamento.Pix, 1m)], Agora));
    }

    [Fact]
    public void Divide_entre_formas_e_o_troco_sai_so_do_dinheiro()
    {
        var cafe = new Produto("Café", Unidade.UN, 10m, 15m);
        var venda = NovaVenda();
        venda.Vender(cafe, 3, 10, SemLotes);

        venda.Finalizar([(FormaDePagamento.Pix, 20m), (FormaDePagamento.Dinheiro, 10m),
            (FormaDePagamento.Dinheiro, 20m)], Agora);

        Assert.Equal(45m, venda.Total);
        Assert.Equal(5m, venda.Troco);
        Assert.Equal(2, venda.Pagamentos.Count);
        Assert.Equal(30m, venda.Pagamentos.Single(p => p.Forma == FormaDePagamento.Dinheiro).Valor);
        Assert.Throws<InvalidOperationException>(() => venda.Vender(cafe, 1, 10, SemLotes));
    }

    [Fact]
    public void Caixa_abre_com_troco_e_fecha_com_o_dinheiro_contado()
    {
        var sessao = new SessaoDeCaixa(1, 100m, Operador, Agora);
        Assert.True(sessao.Aberta);

        sessao.Fechar(250.50m, Operador, Agora.AddHours(-1));   // relógio que voltou

        Assert.False(sessao.Aberta);
        Assert.Equal(Agora, sessao.FechadaEm);
        Assert.Equal(250.50m, sessao.ValorFechamentoInformado);
        Assert.Throws<InvalidOperationException>(() => sessao.Fechar(1, Operador, Agora));
        Assert.Throws<ArgumentException>(() => new SessaoDeCaixa(1, -1, Operador, Agora));
        Assert.Throws<ArgumentException>(() => new SessaoDeCaixa(1, 0.001m, Operador, Agora));
    }
    [Fact]
    public void Sangria_confere_valor_motivo_caixa_aberto_e_saldo_da_gaveta()
    {
        var sessao = new SessaoDeCaixa(1, 100m, Operador, Agora);
        var sangria = new SangriaDeCaixa(sessao, 40m, "  Pagamento entrega  ", 100m, Operador, Agora.AddMinutes(-5));

        Assert.Equal((sessao.Id, Operador, 40m, "Pagamento entrega", Agora),
            (sangria.SessaoDeCaixaId, sangria.UsuarioId, sangria.Valor, sangria.Motivo, sangria.OcorridaEm));

        Assert.Contains("maior que zero",
            Assert.Throws<ArgumentException>(() => new SangriaDeCaixa(sessao, 0, "Motivo", 100m, Operador, Agora)).Message);
        Assert.Throws<ArgumentException>(() => new SangriaDeCaixa(sessao, -10m, "Motivo", 100m, Operador, Agora));
        Assert.Throws<ArgumentException>(() => new SangriaDeCaixa(sessao, 10.001m, "Motivo", 100m, Operador, Agora));
        Assert.Contains("motivo",
            Assert.Throws<ArgumentException>(() => new SangriaDeCaixa(sessao, 10m, "   ", 100m, Operador, Agora)).Message);
        Assert.Contains("200",
            Assert.Throws<ArgumentException>(() => new SangriaDeCaixa(sessao, 10m, new string('a', 201), 100m, Operador, Agora)).Message);
        Assert.Contains("R$ 60,00",
            Assert.Throws<ArgumentException>(() => new SangriaDeCaixa(sessao, 60.01m, "Depósito", 60m, Operador, Agora)).Message);

        sessao.Fechar(60m, Operador, Agora);
        Assert.Throws<InvalidOperationException>(() => new SangriaDeCaixa(sessao, 10m, "Depósito", 60m, Operador, Agora));
    }

    [Fact]
    public void Suprimento_confere_valor_motivo_e_caixa_aberto()
    {
        var sessao = new SessaoDeCaixa(1, 50m, Operador, Agora);
        var suprimento = new SuprimentoDeCaixa(sessao, 100m, "  Reforço de troco  ", Operador, Agora.AddMinutes(-5));

        Assert.Equal((sessao.Id, Operador, 100m, "Reforço de troco", Agora),
            (suprimento.SessaoDeCaixaId, suprimento.UsuarioId, suprimento.Valor, suprimento.Motivo, suprimento.OcorridaEm));
        Assert.Contains("maior que zero",
            Assert.Throws<ArgumentException>(() => new SuprimentoDeCaixa(sessao, 0, "Troco", Operador, Agora)).Message);
        Assert.Throws<ArgumentException>(() => new SuprimentoDeCaixa(sessao, 10.001m, "Troco", Operador, Agora));
        Assert.Contains("motivo",
            Assert.Throws<ArgumentException>(() => new SuprimentoDeCaixa(sessao, 10m, " ", Operador, Agora)).Message);
        Assert.Throws<ArgumentException>(() => new SuprimentoDeCaixa(sessao, 10m, new string('a', 201), Operador, Agora));

        sessao.Fechar(150m, Operador, Agora);
        Assert.Throws<InvalidOperationException>(() => new SuprimentoDeCaixa(sessao, 10m, "Troco", Operador, Agora));
    }

    [Fact]
    public void Desconto_no_item_precisa_do_gerente_entra_no_subtotal_e_o_do_cliente_vem_depois()
    {
        var gerente = Guid.NewGuid();
        var leite = new Produto("Leite 1L", Unidade.UN, 4m, 5.99m);
        var arroz = new Produto("Arroz 5kg", Unidade.UN, 20m, 30m);
        var venda = NovaVenda();
        venda.IdentificarCliente(Guid.NewGuid(), 10);

        venda.Vender(leite, 3, 10, SemLotes, 2m, gerente);     // 17,97 - 2,00 = 15,97
        venda.Vender(arroz, 1, 10, SemLotes);                  // 30,00
        venda.Finalizar([(FormaDePagamento.Dinheiro, 50m)], Agora);

        var itemDoLeite = Assert.Single(venda.Itens, i => i.ProdutoId == leite.Id);
        Assert.Equal((2m, (Guid?)gerente, 15.97m), (itemDoLeite.Desconto, itemDoLeite.DescontoAutorizadoPor, itemDoLeite.Total));
        Assert.Equal(45.97m, venda.Subtotal);       // a soma dos itens já com o desconto do item
        Assert.Equal(4.60m, venda.Desconto);        // 10% de 45,97 = 4,597 → 4,60
        Assert.Equal(41.37m, venda.Total);
        Assert.Equal(2m, venda.DescontoNosItens);
    }

    [Fact]
    public void Desconto_no_item_sem_gerente_negativo_ou_do_tamanho_do_item_nao_entra()
    {
        var gerente = Guid.NewGuid();
        var leite = new Produto("Leite 1L", Unidade.UN, 4m, 5.99m);

        Assert.Contains("gerente",
            Assert.Throws<ArgumentException>(() => NovaVenda().Vender(leite, 1, 10, SemLotes, 1m)).Message);
        Assert.Throws<ArgumentException>(() => NovaVenda().Vender(leite, 1, 10, SemLotes, -1m, gerente));
        Assert.Throws<ArgumentException>(() => NovaVenda().Vender(leite, 1, 10, SemLotes, 0.001m, gerente));
        Assert.Contains("menor que o valor do item",
            Assert.Throws<ArgumentException>(() => NovaVenda().Vender(leite, 1, 10, SemLotes, 5.99m, gerente)).Message);

        // Sem desconto, o gerente não é exigido nem gravado.
        var venda = NovaVenda();
        venda.Vender(leite, 1, 10, SemLotes, 0m, gerente);
        Assert.Null(Assert.Single(venda.Itens).DescontoAutorizadoPor);
    }

    [Fact]
    public void Desconto_no_item_com_mais_de_um_lote_vai_enchendo_os_pedacos_na_ordem()
    {
        var gerente = Guid.NewGuid();
        var iogurte = new Produto("Iogurte", Unidade.UN, 2m, 3.50m);
        var perto = new Lote(iogurte.Id, "A", new DateOnly(2026, 12, 20));
        var venda = NovaVenda();

        // 1 do lote (3,50) e 2 sem lote (7,00): desconto de 5,00 → 3,50 + 1,50.
        venda.Vender(iogurte, 3, 10, [(perto, 1m)], 5m, gerente);

        Assert.Equal([3.50m, 1.50m], venda.Itens.Select(i => i.Desconto));
        Assert.Equal(5.50m, venda.Itens.Sum(i => i.Total));
    }

    [Fact]
    public void Desconto_na_venda_toda_entra_depois_do_cliente_e_nao_zera_a_venda()
    {
        var gerente = Guid.NewGuid();
        var arroz = new Produto("Arroz 5kg", Unidade.UN, 20m, 30m);
        var venda = NovaVenda();
        venda.IdentificarCliente(Guid.NewGuid(), 10);
        venda.Vender(arroz, 2, 10, SemLotes);            // 60,00
        venda.DarDescontoNaVenda(4m, gerente);
        venda.Finalizar([(FormaDePagamento.Pix, 50m)], Agora);

        Assert.Equal((60m, 10m, 4m, 50m), (venda.Subtotal, venda.Desconto, venda.DescontoNaVenda, venda.Total));
        Assert.Equal(gerente, venda.DescontoAutorizadoPor);

        var outra = NovaVenda();
        outra.Vender(arroz, 1, 10, SemLotes);
        Assert.Contains("gerente", Assert.Throws<ArgumentException>(() => outra.DarDescontoNaVenda(1m, Guid.Empty)).Message);
        Assert.Throws<ArgumentException>(() => outra.DarDescontoNaVenda(-1m, gerente));
        outra.DarDescontoNaVenda(30m, gerente);
        Assert.Contains("menor que o total",
            Assert.Throws<ArgumentException>(() => outra.Finalizar([(FormaDePagamento.Pix, 1m)], Agora)).Message);
    }
}
