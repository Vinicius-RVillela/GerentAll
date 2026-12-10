using System.Net;
using System.Net.Http.Json;
using Mercadinho.Application.Financeiro;
using Mercadinho.Application.Notas;
using Mercadinho.Domain.Estoque;
using Mercadinho.Domain.Financeiro;
using Mercadinho.Domain.Notas;

namespace Mercadinho.Api.Tests.Notas;

/// <summary>Contas a pagar criadas pela nota, recebimento com contagem e devolução do que faltou.</summary>
public partial class NotasApiTests
{
    /// <summary>A nota de exemplo com duas duplicatas (cobr) e pagamento por boleto (tPag 15).</summary>
    internal static string XmlComParcelas() => LeitorDeNfeTests.Xml().Replace("</total>", """
        </total>
        <transp><modFrete>9</modFrete></transp>
        <cobr>
          <fat><nFat>4321</nFat><vOrig>438.15</vOrig><vLiq>438.15</vLiq></fat>
          <dup><nDup>001</nDup><dVenc>2026-12-10</dVenc><vDup>219.07</vDup></dup>
          <dup><nDup>002</nDup><dVenc>2026-12-25</dVenc><vDup>219.08</vDup></dup>
        </cobr>
        <pag><detPag><tPag>15</tPag><vPag>438.15</vPag></detPag></pag>
        """);

    private async Task<NotaDto> Importada(bool comParcelas = false, bool darEntrada = false)
    {
        var arroz = await Produto("Arroz", "7891000100103");
        var leite = await Produto("Leite", "7890000002028");
        var pedido = Pedido(arroz.Id, leite.Id, darEntrada);
        if (comParcelas)
            pedido = pedido with { Xml = XmlComParcelas() };
        var r = await _client.PostAsJsonAsync("/api/notas/importar", pedido);
        Assert.True(r.IsSuccessStatusCode, await r.Content.ReadAsStringAsync());
        return (await r.Content.ReadFromJsonAsync<NotaDto>())!;
    }

    private async Task<List<ContaAPagarDto>> ContasDaNota(Guid notaId) =>
        (await _client.GetFromJsonAsync<List<ContaAPagarDto>>($"/api/contas-a-pagar?situacao=Todas&notaId={notaId}"))!;

    private async Task<NotaDto> Receber(Guid notaId, ReceberNotaRequest pedido)
    {
        var r = await _client.PostAsJsonAsync($"/api/notas/{notaId}/receber", pedido);
        Assert.True(r.IsSuccessStatusCode, await r.Content.ReadAsStringAsync());
        return (await r.Content.ReadFromJsonAsync<NotaDto>())!;
    }

    [Fact]
    public void Leitor_pega_as_duplicatas_e_a_forma_de_pagamento()
    {
        var nfe = LeitorDeNfe.Ler(XmlComParcelas());

        Assert.Equal(FormaDePagamento.Boleto, nfe.Forma);
        Assert.Equal(2, nfe.Parcelas.Count);
        Assert.Equal(new DuplicataLida("001", new DateOnly(2026, 12, 10), 219.07m), nfe.Parcelas[0]);

        var semCobranca = LeitorDeNfe.Ler(LeitorDeNfeTests.Xml());
        Assert.Empty(semCobranca.Parcelas);
        Assert.Null(semCobranca.Forma);
    }

    [Fact]
    public async Task Nota_sem_parcelas_vira_uma_conta_do_total_vencendo_na_emissao()
    {
        var nota = await Importada();

        var conta = Assert.Single(await ContasDaNota(nota.Id));

        Assert.Equal(438.15m, conta.Valor);
        Assert.Equal(new DateOnly(2026, 11, 25), conta.Vencimento);
        Assert.Equal(4321, conta.NotaNumero);
        Assert.Equal("DISTRIBUIDORA EXEMPLO", conta.FornecedorNome);
        Assert.Null(conta.Forma);
        Assert.Null(conta.Parcela);
    }

    [Fact]
    public async Task Nota_sem_pagamento_tPag_90_nao_vira_conta()
    {
        var arroz = await Produto("Arroz", "7891000100103");
        var leite = await Produto("Leite", "7890000002028");
        var bonificacao = LeitorDeNfeTests.Xml().Replace("</total>",
            "</total><pag><detPag><tPag>90</tPag><vPag>0.00</vPag></detPag></pag>");
        Assert.True(LeitorDeNfe.Ler(bonificacao).SemPagamento);

        var r = await _client.PostAsJsonAsync("/api/notas/importar", Pedido(arroz.Id, leite.Id) with { Xml = bonificacao });

        Assert.True(r.IsSuccessStatusCode, await r.Content.ReadAsStringAsync());
        Assert.Empty(_contas.Contas);
    }

    [Fact]
    public async Task Nota_com_duplicatas_vira_uma_conta_por_parcela_com_a_forma_da_nota()
    {
        var previa = (await (await _client.PostAsJsonAsync("/api/notas/previa", new XmlDaNotaRequest(XmlComParcelas())))
            .Content.ReadFromJsonAsync<PreviaDaNotaDto>())!;
        Assert.Equal(FormaDePagamento.Boleto, previa.Forma);
        Assert.Equal(2, previa.Parcelas!.Count);
        Assert.Empty(_contas.Contas);   // prévia não grava

        var nota = await Importada(comParcelas: true);
        var contas = await ContasDaNota(nota.Id);

        Assert.Equal(["001", "002"], contas.Select(c => c.Parcela!).ToArray());
        Assert.Equal([219.07m, 219.08m], contas.Select(c => c.Valor).ToArray());
        Assert.All(contas, c => Assert.Equal(FormaDePagamento.Boleto, c.Forma));
    }

    [Fact]
    public async Task Recebimento_com_contagem_so_da_entrada_no_que_chegou_e_devolve_o_resto()
    {
        var nota = await Importada(comParcelas: true);

        // Arroz: 10 de 12 UN; leite: tudo; biscoito: 28 de 30. A sacola (ignorada) não conta.
        var recebida = await Receber(nota.Id, new ReceberNotaRequest(
            [new ItemRecebido(1, 10), new ItemRecebido(2, 24), new ItemRecebido(3, 28)]));

        Assert.Equal(StatusDaNota.Recebida, recebida.Status);
        var entradas = _estoque.Movimentacoes.Where(m => m.Tipo == TipoDeMovimentacao.Entrada).ToList();
        Assert.Equal(10 + 24 + 28, entradas.Sum(m => m.Quantidade));

        var devolucao = Assert.Single(recebida.Devolucoes!);
        Assert.Equal(StatusDaDevolucao.AEmitir, devolucao.Status);
        Assert.Equal(2, devolucao.Itens!.Count);
        Assert.Equal(2m, devolucao.Itens[0].QuantidadeNaLoja);
        Assert.Equal(41m, devolucao.Itens[0].ValorTotal);     // 2 × 20,50 (custo do arroz com frete e desconto)
        Assert.Equal(5.25m, devolucao.Itens[1].ValorTotal);   // 2 × 2,625 (biscoito com IPI)
        Assert.Equal(46.25m, devolucao.ValorTotal);
        Assert.Equal(46.25m, devolucao.ValorAbatido);
        Assert.Equal(0m, devolucao.CreditoComFornecedor);

        // Abate a parcela que vence primeiro.
        var contas = await ContasDaNota(nota.Id);
        Assert.Equal(172.82m, contas[0].Saldo);
        Assert.Equal(219.08m, contas[1].Saldo);

        // A nota e a lista de devoluções mostram a devolução.
        var deNovo = await _client.GetFromJsonAsync<NotaDto>($"/api/notas/{nota.Id}");
        Assert.Equal(devolucao.Id, Assert.Single(deNovo!.Devolucoes!).Id);
        Assert.Single((await _client.GetFromJsonAsync<List<DevolucaoDto>>("/api/devolucoes?status=AEmitir"))!);

        // Cancelar devolve o abatimento; cancelar de novo não pode.
        var cancelada = await (await _client.PostAsync($"/api/devolucoes/{devolucao.Id}/cancelar", null))
            .Content.ReadFromJsonAsync<DevolucaoDto>();
        Assert.Equal(StatusDaDevolucao.Cancelada, cancelada!.Status);
        Assert.Equal(219.07m, (await ContasDaNota(nota.Id))[0].Saldo);
        Assert.Equal(HttpStatusCode.BadRequest,
            (await _client.PostAsync($"/api/devolucoes/{devolucao.Id}/cancelar", null)).StatusCode);
    }

    [Fact]
    public async Task Nota_de_devolucao_emitida_fica_registrada_e_nao_cancela_mais()
    {
        var nota = await Importada();
        var devolucao = (await Receber(nota.Id, new ReceberNotaRequest([new ItemRecebido(1, 11)], "Fardo rasgado")))
            .Devolucoes!.Single();
        Assert.Equal("Fardo rasgado", devolucao.Motivo);

        var chaveErrada = await _client.PostAsJsonAsync($"/api/devolucoes/{devolucao.Id}/emissao",
            new RegistrarEmissaoRequest(55, "31261111222333000181550010000043211000043219"));
        Assert.Equal(HttpStatusCode.BadRequest, chaveErrada.StatusCode);

        var r = await _client.PostAsJsonAsync($"/api/devolucoes/{devolucao.Id}/emissao", new RegistrarEmissaoRequest(55));
        var emitida = (await r.Content.ReadFromJsonAsync<DevolucaoDto>())!;
        Assert.Equal(StatusDaDevolucao.Emitida, emitida.Status);
        Assert.Equal(55, emitida.NumeroNota);

        Assert.Equal(HttpStatusCode.BadRequest,
            (await _client.PostAsync($"/api/devolucoes/{devolucao.Id}/cancelar", null)).StatusCode);
    }

    [Fact]
    public async Task Conta_ja_paga_deixa_a_devolucao_como_credito_com_o_fornecedor()
    {
        var nota = await Importada();
        var conta = Assert.Single(await ContasDaNota(nota.Id));
        var paga = await _client.PostAsJsonAsync($"/api/contas-a-pagar/{conta.Id}/pagamentos",
            new PagarContaRequest(new DateOnly(2026, 11, 30), 438.15m, FormaDePagamento.Boleto));
        Assert.True(paga.IsSuccessStatusCode, await paga.Content.ReadAsStringAsync());

        var devolucao = (await Receber(nota.Id, new ReceberNotaRequest([new ItemRecebido(1, 10)]))).Devolucoes!.Single();

        Assert.Equal(41m, devolucao.ValorTotal);
        Assert.Equal(0m, devolucao.ValorAbatido);
        Assert.Equal(41m, devolucao.CreditoComFornecedor);
    }

    [Fact]
    public async Task Recebimento_sem_falta_nao_gera_devolucao_e_sobra_nao_entra()
    {
        var nota = await Importada();

        // Contou 15 de arroz (a nota tem 12): entra o da nota; a sobra se acerta no inventário.
        var recebida = await Receber(nota.Id, new ReceberNotaRequest([new ItemRecebido(1, 15)]));

        Assert.Empty(recebida.Devolucoes!);
        Assert.Empty(_devolucoes.Devolucoes);
        Assert.Equal(12 + 24 + 30, _estoque.Movimentacoes.Sum(m => m.Quantidade));
    }

    [Theory]
    [InlineData(9, 1)]     // item que a nota não tem
    [InlineData(1, -1)]    // quantidade negativa
    public async Task Contagem_invalida_e_recusada(int item, decimal quantidade)
    {
        var nota = await Importada();

        var r = await _client.PostAsJsonAsync($"/api/notas/{nota.Id}/receber",
            new ReceberNotaRequest([new ItemRecebido(item, quantidade)]));

        Assert.Equal(HttpStatusCode.BadRequest, r.StatusCode);
        Assert.Empty(_estoque.Movimentacoes);
    }
}
