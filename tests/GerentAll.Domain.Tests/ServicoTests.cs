using GerentAll.Domain.Entities;
using GerentAll.Domain.Enums;
using GerentAll.Domain.Estoque;
using GerentAll.Domain.Vendas;

namespace GerentAll.Domain.Tests;

public class ServicoTests
{
    private static readonly DateTime Agora = new(2026, 12, 16, 15, 0, 0, DateTimeKind.Utc);
    private static readonly (Lote, decimal)[] SemLotes = [];

    private static Produto MaoDeObra()
    {
        var p = new Produto("Troca de óleo (mão de obra)", Unidade.H, 0, 80m);
        p.DefinirTipo(TipoDeItem.Servico, temMovimentacao: false);
        return p;
    }

    [Fact]
    public void Servico_e_produto_no_mesmo_cupom_e_so_o_produto_baixa_estoque()
    {
        var oleo = new Produto("Óleo 5W30 1L", Unidade.UN, 25m, 39.90m);
        var venda = new Venda(Guid.NewGuid(), Guid.NewGuid(), Agora);

        venda.Vender(MaoDeObra(), 1.5m, saldo: 0, SemLotes);
        venda.Vender(oleo, 4, saldo: 10, SemLotes);
        venda.Finalizar([(FormaDePagamento.Pix, 279.60m)], Agora);

        Assert.Equal(120m + 159.60m, venda.Subtotal);
        Assert.Equal(2, venda.Itens.Count);
        Assert.Equal(oleo.Id, Assert.Single(venda.Saidas).ProdutoId);
    }

    [Fact]
    public void Servico_respeita_as_casas_da_unidade()
    {
        var venda = new Venda(Guid.NewGuid(), Guid.NewGuid(), Agora);

        var erro = Assert.Throws<ArgumentException>(() => venda.Vender(MaoDeObra(), 1.505m, 0, SemLotes));
        Assert.Contains("no máximo 2 casas", erro.Message);
    }

    [Fact]
    public void Servico_nao_tem_estoque()
    {
        var servico = MaoDeObra();

        Assert.Throws<ArgumentException>(() => MovimentacaoDeEstoque.Entrada(servico, 1, 10m, Guid.NewGuid(), Agora));
        Assert.Throws<ArgumentException>(() => servico.DefinirEstoqueMinimo(2));
    }

    [Fact]
    public void Tipo_so_muda_sem_movimentacao_e_sem_estoque_minimo()
    {
        var parafuso = new Produto("Parafuso", Unidade.UN, 0.10m, 0.50m, estoqueMinimo: 100);

        Assert.Contains("estoque mínimo", Assert.Throws<ArgumentException>(
            () => parafuso.DefinirTipo(TipoDeItem.Servico, temMovimentacao: false)).Message);
        parafuso.DefinirEstoqueMinimo(0);
        Assert.Contains("já tem movimentação", Assert.Throws<ArgumentException>(
            () => parafuso.DefinirTipo(TipoDeItem.Servico, temMovimentacao: true)).Message);
        parafuso.DefinirTipo(TipoDeItem.Servico, temMovimentacao: false);
        Assert.True(parafuso.EhServico);
        Assert.Throws<ArgumentException>(() => parafuso.DefinirTipo((TipoDeItem)9, false));
    }

    [Fact]
    public void Item_de_nota_nao_vai_para_servico()
    {
        var item = new GerentAll.Domain.Notas.ItemDaNota(1, "MO1", "MAO DE OBRA", null, "H", 2, 160m);

        Assert.Contains("é serviço", Assert.Throws<ArgumentException>(() => item.Vincular(MaoDeObra(), 1, 160m)).Message);
    }

    [Theory]
    [InlineData("UN", 1.5, false)]
    [InlineData("M", 2.5, true)]
    [InlineData("M", 2.505, false)]
    [InlineData("KG", 0.355, true)]
    public void Cada_unidade_tem_as_suas_casas(string sigla, decimal quantidade, bool cabe) =>
        Assert.Equal(cabe, CatalogoDeUnidades.PorSigla(sigla).Cabe(quantidade));
}
