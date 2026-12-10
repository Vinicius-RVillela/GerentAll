using System.Net;
using System.Net.Http.Json;
using Mercadinho.Application.Compras;
using Mercadinho.Application.Financeiro;
using Mercadinho.Application.Fornecedores;
using Mercadinho.Application.Notas;
using Mercadinho.Application.Produtos;
using Mercadinho.Domain.Compras;
using Mercadinho.Domain.Enums;
using Mercadinho.Domain.Financeiro;

namespace Mercadinho.Api.Tests.Notas;

/// <summary>Pedido de compra pela tabela do fornecedor, conta do pedido indo para a nota, conta ligada à nota à mão.</summary>
public partial class NotasApiTests
{
    private const string RotaDePedidos = "/api/pedidos-de-compra";
    private static readonly DateOnly HojeDeVerdade = DateOnly.FromDateTime(TimeProvider.System.GetLocalNow().DateTime);

    /// <summary>O emitente da nota de exemplo, já cadastrado, com arroz e leite na tabela dele.</summary>
    private async Task<(FornecedorDto Fornecedor, ProdutoDto Arroz, ProdutoDto Leite)> FornecedorComProdutos()
    {
        var f = (await (await _client.PostAsJsonAsync("/api/fornecedores",
                new SalvarFornecedorRequest(TipoDeFornecedor.Empresa, "11.222.333/0001-81", "DISTRIBUIDORA EXEMPLO LTDA",
                    "DISTRIBUIDORA EXEMPLO")))
            .Content.ReadFromJsonAsync<FornecedorDto>())!;
        async Task<ProdutoDto> Novo(string nome, string ean) =>
            (await (await _client.PostAsJsonAsync("/api/produtos",
                new SalvarProdutoRequest(nome, Unidade.UN, 9.99m, 4.50m, ean, FornecedorId: f.Id, EstoqueMinimo: 10)))
                .Content.ReadFromJsonAsync<ProdutoDto>())!;
        return (f, await Novo("Arroz", "7891000100103"), await Novo("Leite", "7890000002028"));
    }

    private async Task<PedidoDto> NovoPedido(SalvarPedidoRequest dados)
    {
        var r = await _client.PostAsJsonAsync(RotaDePedidos, dados);
        Assert.True(r.StatusCode == HttpStatusCode.Created, await r.Content.ReadAsStringAsync());
        return (await r.Content.ReadFromJsonAsync<PedidoDto>())!;
    }

    private async Task<ContaAPagarDto> NovaConta(SalvarContaRequest dados)
    {
        var r = await _client.PostAsJsonAsync("/api/contas-a-pagar", dados);
        Assert.True(r.StatusCode == HttpStatusCode.Created, await r.Content.ReadAsStringAsync());
        return (await r.Content.ReadFromJsonAsync<ContaAPagarDto>())!;
    }

    [Fact]
    public async Task Tabela_do_fornecedor_tem_a_unidade_e_o_preco_da_ultima_nota()
    {
        var (f, arroz, leite) = await FornecedorComProdutos();

        // Antes de comprar dele: o custo do cadastro e a sugestão para chegar no mínimo (estoque zero, mínimo 10).
        var antes = (await _client.GetFromJsonAsync<List<ItemDoCatalogoDto>>($"{RotaDePedidos}/catalogo/{f.Id}"))!;
        var arrozAntes = antes.Single(i => i.ProdutoId == arroz.Id);
        Assert.Null(arrozAntes.UltimoPreco);
        Assert.Equal(4.50m, arrozAntes.PrecoReferencia);
        Assert.Equal(10m, arrozAntes.Sugestao);

        var nota = (await (await _client.PostAsJsonAsync("/api/notas/importar", Pedido(arroz.Id, leite.Id, darEntrada: false)))
            .Content.ReadFromJsonAsync<NotaDto>())!;
        var depois = (await _client.GetFromJsonAsync<List<ItemDoCatalogoDto>>($"{RotaDePedidos}/catalogo/{f.Id}"))!;

        var item = depois.Single(i => i.ProdutoId == arroz.Id);
        Assert.Equal(nota.Itens![0].ValorUnitario, item.UltimoPreco);
        Assert.Equal(item.UltimoPreco, item.PrecoReferencia);
        Assert.Equal(6m, item.Fator);
        Assert.Equal(nota.Itens[0].UnidadeComercial, item.Unidade);
        Assert.Equal(nota.Itens[0].CodigoFornecedor, item.CodigoFornecedor);
        Assert.Equal(2m, item.Sugestao);              // faltam 10 UN = 2 caixas de 6
        Assert.Contains(depois, i => i.ProdutoNome == "Biscoito maizena 400g");   // criado pela nota, já é dele
    }

    [Fact]
    public async Task Pedido_so_com_itens_da_tabela_e_ciclo_de_rascunho_enviado_cancelado()
    {
        var (f, arroz, leite) = await FornecedorComProdutos();
        var outro = await Produto("Feijão", "7896005800027");   // sem este fornecedor

        var foraDaTabela = await _client.PostAsJsonAsync(RotaDePedidos,
            new SalvarPedidoRequest(f.Id, [new ItemPedidoRequest(outro.Id, 1)]));
        Assert.Equal(HttpStatusCode.BadRequest, foraDaTabela.StatusCode);
        Assert.Contains("tabela deste fornecedor", await foraDaTabela.Content.ReadAsStringAsync());

        var pedido = await NovoPedido(new SalvarPedidoRequest(f.Id,
            [new ItemPedidoRequest(arroz.Id, 3), new ItemPedidoRequest(leite.Id, 2, 5.10m)], Observacao: "Entregar de manhã"));
        Assert.Equal(1, pedido.Numero);
        Assert.Equal(StatusDoPedido.Rascunho, pedido.Status);
        Assert.Equal(3 * 4.50m + 2 * 5.10m, pedido.ValorEstimado);
        Assert.Equal("Arroz", pedido.Itens![0].ProdutoNome);

        var enviado = await (await _client.PostAsync($"{RotaDePedidos}/{pedido.Id}/enviar", null))
            .Content.ReadFromJsonAsync<PedidoDto>();
        Assert.Equal(StatusDoPedido.Enviado, enviado!.Status);
        Assert.NotNull(enviado.EnviadoEm);

        // Enviado não se exclui; com conta pendente não se cancela.
        Assert.Equal(HttpStatusCode.Conflict, (await _client.DeleteAsync($"{RotaDePedidos}/{pedido.Id}")).StatusCode);
        var conta = await NovaConta(new SalvarContaRequest("Pedido 1", HojeDeVerdade.AddDays(10), 23.70m,
            PedidoCompraId: pedido.Id));
        Assert.Equal(f.Id, conta.FornecedorId);
        Assert.Equal(1, conta.PedidoNumero);
        Assert.Equal(HttpStatusCode.Conflict, (await _client.PostAsync($"{RotaDePedidos}/{pedido.Id}/cancelar", null)).StatusCode);

        Assert.Single((await _client.GetFromJsonAsync<PedidoDto>($"{RotaDePedidos}/{pedido.Id}"))!.Contas!);
        await _client.DeleteAsync($"/api/contas-a-pagar/{conta.Id}");
        var cancelado = await (await _client.PostAsync($"{RotaDePedidos}/{pedido.Id}/cancelar", null))
            .Content.ReadFromJsonAsync<PedidoDto>();
        Assert.Equal(StatusDoPedido.Cancelado, cancelado!.Status);

        // Pedido cancelado não muda nem recebe conta.
        Assert.Equal(HttpStatusCode.BadRequest, (await _client.PutAsJsonAsync($"{RotaDePedidos}/{pedido.Id}",
            new SalvarPedidoRequest(f.Id, [new ItemPedidoRequest(arroz.Id, 1)]))).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await _client.PostAsJsonAsync("/api/contas-a-pagar",
            new SalvarContaRequest("x", HojeDeVerdade, 1m, PedidoCompraId: pedido.Id))).StatusCode);

        // Rascunho sem conta sai de vez.
        var rascunho = await NovoPedido(new SalvarPedidoRequest(f.Id, [new ItemPedidoRequest(leite.Id, 1)]));
        Assert.Equal(HttpStatusCode.NoContent, (await _client.DeleteAsync($"{RotaDePedidos}/{rascunho.Id}")).StatusCode);
    }

    [Fact]
    public async Task Nota_do_pedido_leva_as_contas_dele_e_nao_cria_as_parcelas()
    {
        var (f, arroz, leite) = await FornecedorComProdutos();
        var pedido = await NovoPedido(new SalvarPedidoRequest(f.Id, [new ItemPedidoRequest(arroz.Id, 2)]));
        await NovaConta(new SalvarContaRequest("Pedido 1 – boleto 1", HojeDeVerdade.AddDays(15), 200m, PedidoCompraId: pedido.Id));
        await NovaConta(new SalvarContaRequest("Pedido 1 – boleto 2", HojeDeVerdade.AddDays(30), 238.15m, PedidoCompraId: pedido.Id,
            Forma: FormaDePagamento.Boleto));

        var previa = (await (await _client.PostAsJsonAsync("/api/notas/previa", new XmlDaNotaRequest(XmlComParcelas())))
            .Content.ReadFromJsonAsync<PreviaDaNotaDto>())!;
        var aberto = Assert.Single(previa.Pedidos!);
        Assert.Equal(pedido.Id, aberto.Id);
        Assert.Equal(2, aberto.QuantidadeDeContas);
        Assert.Equal(438.15m, aberto.ValorDasContas);

        var r = await _client.PostAsJsonAsync("/api/notas/importar",
            Pedido(arroz.Id, leite.Id, darEntrada: false) with { Xml = XmlComParcelas(), PedidoCompraId = pedido.Id });
        Assert.True(r.IsSuccessStatusCode, await r.Content.ReadAsStringAsync());
        var nota = (await r.Content.ReadFromJsonAsync<NotaDto>())!;

        var contas = await ContasDaNota(nota.Id);
        Assert.Equal(["Pedido 1 – boleto 1", "Pedido 1 – boleto 2"], contas.Select(c => c.Descricao).ToArray());
        Assert.All(contas, c => Assert.Equal(4321, c.NotaNumero));
        Assert.All(contas, c => Assert.False(c.CriadaPelaNota));
        Assert.Equal(2, _contas.Contas.Count);     // as duas duplicatas do XML não viraram conta

        var recebido = (await _client.GetFromJsonAsync<PedidoDto>($"{RotaDePedidos}/{pedido.Id}"))!;
        Assert.Equal(StatusDoPedido.Recebido, recebido.Status);
        Assert.Equal(4321, recebido.NotaNumero);
    }

    [Fact]
    public async Task Nota_ligada_a_pedido_sem_conta_cria_as_parcelas_e_pedido_de_outro_fornecedor_e_recusado()
    {
        var (f, arroz, leite) = await FornecedorComProdutos();
        var outroFornecedor = (await (await _client.PostAsJsonAsync("/api/fornecedores",
                new SalvarFornecedorRequest(TipoDeFornecedor.PessoaFisica, "52998224725", "João da Horta")))
            .Content.ReadFromJsonAsync<FornecedorDto>())!;
        var horta = (await (await _client.PostAsJsonAsync("/api/produtos",
                new SalvarProdutoRequest("Alface", Unidade.UN, 3m, 1m, FornecedorId: outroFornecedor.Id)))
            .Content.ReadFromJsonAsync<ProdutoDto>())!;
        var doOutro = await NovoPedido(new SalvarPedidoRequest(outroFornecedor.Id, [new ItemPedidoRequest(horta.Id, 10)]));

        var errado = await _client.PostAsJsonAsync("/api/notas/importar",
            Pedido(arroz.Id, leite.Id, darEntrada: false) with { PedidoCompraId = doOutro.Id });
        Assert.Equal(HttpStatusCode.BadRequest, errado.StatusCode);
        Assert.Empty(_notas.Notas);

        var semConta = await NovoPedido(new SalvarPedidoRequest(f.Id, [new ItemPedidoRequest(leite.Id, 1)]));
        var r = await _client.PostAsJsonAsync("/api/notas/importar",
            Pedido(arroz.Id, leite.Id, darEntrada: false) with { Xml = XmlComParcelas(), PedidoCompraId = semConta.Id });
        var nota = (await r.Content.ReadFromJsonAsync<NotaDto>())!;

        var contas = await ContasDaNota(nota.Id);
        Assert.Equal(2, contas.Count);
        Assert.All(contas, c => Assert.True(c.CriadaPelaNota));
        Assert.Equal(StatusDoPedido.Recebido, _pedidos.Pedidos.Single(p => p.Id == semConta.Id).Status);
    }

    [Fact]
    public async Task Conta_a_mao_liga_e_desliga_de_uma_nota_importada()
    {
        var arroz = await Produto("Arroz", "7891000100103");
        var leite = await Produto("Leite", "7890000002028");
        var nota = (await (await _client.PostAsJsonAsync("/api/notas/importar", Pedido(arroz.Id, leite.Id, darEntrada: false)))
            .Content.ReadFromJsonAsync<NotaDto>())!;
        var daNota = Assert.Single(await ContasDaNota(nota.Id));

        // Frete pago à parte, lançado sem fornecedor e depois ligado à nota: fica com o fornecedor dela.
        var frete = await NovaConta(new SalvarContaRequest("Frete da NF-e 4321", HojeDeVerdade, 35m));
        var r = await _client.PutAsJsonAsync($"/api/contas-a-pagar/{frete.Id}",
            new SalvarContaRequest("Frete da NF-e 4321", HojeDeVerdade, 35m, NotaEntradaId: nota.Id));
        Assert.True(r.IsSuccessStatusCode, await r.Content.ReadAsStringAsync());
        var ligada = (await r.Content.ReadFromJsonAsync<ContaAPagarDto>())!;
        Assert.Equal(4321, ligada.NotaNumero);
        Assert.Equal(nota.FornecedorId, ligada.FornecedorId);
        Assert.Equal(2, (await ContasDaNota(nota.Id)).Count);
        Assert.Single((await _client.GetFromJsonAsync<List<NotaDto>>($"/api/notas?fornecedorId={nota.FornecedorId}"))!);

        var desligada = await (await _client.PutAsJsonAsync($"/api/contas-a-pagar/{frete.Id}",
                new SalvarContaRequest("Frete", HojeDeVerdade, 35m, nota.FornecedorId)))
            .Content.ReadFromJsonAsync<ContaAPagarDto>();
        Assert.Null(desligada!.NotaEntradaId);
        Assert.Equal(nota.FornecedorId, desligada.FornecedorId);

        // Conta de outro fornecedor não entra na nota; a parcela criada pela nota não sai dela.
        var outro = (await (await _client.PostAsJsonAsync("/api/fornecedores",
                new SalvarFornecedorRequest(TipoDeFornecedor.PessoaFisica, "52998224725", "João da Horta")))
            .Content.ReadFromJsonAsync<FornecedorDto>())!;
        var deOutro = await NovaConta(new SalvarContaRequest("Hortaliças", HojeDeVerdade, 80m, outro.Id));
        Assert.Equal(HttpStatusCode.BadRequest, (await _client.PutAsJsonAsync($"/api/contas-a-pagar/{deOutro.Id}",
            new SalvarContaRequest("Hortaliças", HojeDeVerdade, 80m, outro.Id, NotaEntradaId: nota.Id))).StatusCode);
        var parcela = await (await _client.PutAsJsonAsync($"/api/contas-a-pagar/{daNota.Id}",
                new SalvarContaRequest(daNota.Descricao, daNota.Vencimento, daNota.Valor)))
            .Content.ReadFromJsonAsync<ContaAPagarDto>();
        Assert.Equal(nota.Id, parcela!.NotaEntradaId);

        // Lançar já ligada a uma nota também vale.
        var nova = await NovaConta(new SalvarContaRequest("Descarga", HojeDeVerdade, 20m, NotaEntradaId: nota.Id));
        Assert.Equal(nota.FornecedorId, nova.FornecedorId);
    }
}
