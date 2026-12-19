using GerentAll.Domain.Entities;
using GerentAll.Domain.Enums;
using GerentAll.Domain.Estoque;

namespace GerentAll.Domain.Tests;

public class InventarioTests
{
    private static readonly Guid Usuario = Guid.NewGuid();
    private static readonly DateTime Agora = new(2026, 12, 19, 15, 0, 0, DateTimeKind.Utc);
    private static Produto Leite() => new("Leite integral 1L", Unidade.UN, 4.10m, 5.99m);
    private static Produto Queijo() => new("Queijo muçarela", Unidade.KG, 32m, 49.90m);

    [Fact]
    public void Contar_guarda_o_saldo_da_hora_e_calcula_a_diferenca()
    {
        var inv = Inventario.Abrir(Usuario, Agora, "  Contagem da manhã  ");
        var leite = Leite();

        var item = inv.Contar(leite, 25, 30, Usuario, Agora);

        Assert.Equal("Contagem da manhã", inv.Observacao);
        Assert.Equal((25m, 30m, -5m), (item.Contado, item.SaldoNaContagem, item.Diferenca));
        Assert.Equal(SituacaoDoInventario.Aberto, inv.Situacao);
    }

    [Fact]
    public void Recontar_troca_o_numero_e_o_saldo_em_vez_de_duplicar()
    {
        var inv = Inventario.Abrir(Usuario, Agora);
        var leite = Leite();
        inv.Contar(leite, 25, 30, Usuario, Agora);

        inv.Contar(leite, 29, 28, Usuario, Agora.AddMinutes(10));

        var item = Assert.Single(inv.Itens);
        Assert.Equal((29m, 28m, 1m), (item.Contado, item.SaldoNaContagem, item.Diferenca));
        Assert.Equal(Agora.AddMinutes(10), item.ContadoEm);
    }

    [Fact]
    public void Quilo_aceita_fracao_e_unidade_inteira_nao()
    {
        var inv = Inventario.Abrir(Usuario, Agora);

        Assert.Equal(1.250m, inv.Contar(Queijo(), 1.250m, 0, Usuario, Agora).Contado);
        Assert.Throws<ArgumentException>(() => inv.Contar(Leite(), 2.5m, 0, Usuario, Agora));
        Assert.Throws<ArgumentException>(() => inv.Contar(Queijo(), 1.2345m, 0, Usuario, Agora));
    }

    [Fact]
    public void Contagem_negativa_e_servico_nao_entram()
    {
        var inv = Inventario.Abrir(Usuario, Agora);

        Assert.Throws<ArgumentException>(() => inv.Contar(Leite(), -1, 0, Usuario, Agora));
        var corte = new Produto("Corte de chave", Unidade.UN, 0m, 10m);
        corte.DefinirTipo(TipoDeItem.Servico, temMovimentacao: false);
        Assert.Throws<ArgumentException>(() => inv.Contar(corte, 1, 0, Usuario, Agora));
    }

    [Fact]
    public void Remover_tira_o_produto_e_avisa_quando_ele_nao_estava()
    {
        var inv = Inventario.Abrir(Usuario, Agora);
        var leite = Leite();
        inv.Contar(leite, 1, 1, Usuario, Agora);

        Assert.True(inv.Remover(leite.Id));
        Assert.False(inv.Remover(leite.Id));
        Assert.Empty(inv.Itens);
    }

    [Fact]
    public void Inventario_encerrado_nao_aceita_mais_nada()
    {
        var inv = Inventario.Abrir(Usuario, Agora);
        inv.Aplicar(Usuario, Agora.AddHours(1));

        Assert.Equal(SituacaoDoInventario.Aplicado, inv.Situacao);
        Assert.Equal(Agora.AddHours(1), inv.EncerradoEm);
        Assert.Throws<InvalidOperationException>(() => inv.Contar(Leite(), 1, 1, Usuario, Agora));
        Assert.Throws<InvalidOperationException>(() => inv.Cancelar(Usuario, Agora));
        Assert.Throws<InvalidOperationException>(() => inv.Aplicar(Usuario, Agora));
    }

    [Fact]
    public void Observacao_longa_demais_e_recusada()
    {
        Assert.Throws<ArgumentException>(() => Inventario.Abrir(Usuario, Agora, new string('x', 201)));
    }
}
