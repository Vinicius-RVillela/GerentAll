using System.Net;
using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Text.Json;
using Mercadinho.Api.Tests.Categorias;
using Mercadinho.Api.Tests.Fornecedores;
using Mercadinho.Api.Tests.Produtos;
using Mercadinho.Application.Autenticacao;
using Mercadinho.Application.Categorias;
using Mercadinho.Application.Estoque;
using Mercadinho.Application.Fornecedores;
using Mercadinho.Application.Lojas;
using Mercadinho.Application.Produtos;
using Mercadinho.Domain.Entities;
using Mercadinho.Domain.Enums;
using Mercadinho.Domain.Estoque;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.AspNetCore.TestHost;
using Microsoft.Extensions.DependencyInjection;

namespace Mercadinho.Api.Tests.Estoque;

public class EstoqueApiTests : IDisposable
{
    private readonly ApiFactory _factory = new();
    private readonly WebApplicationFactory<Program> _app;
    private readonly HttpClient _client;
    private readonly EstoqueRepositorioEmMemoria _estoque = new();

    public EstoqueApiTests()
    {
        _app = _factory.WithWebHostBuilder(b => b.ConfigureTestServices(s =>
        {
            s.AddSingleton<IProdutoRepositorio, ProdutoRepositorioEmMemoria>();
            s.AddSingleton<ICategoriaRepositorio, CategoriaRepositorioEmMemoria>();
            s.AddSingleton<IFornecedorRepositorio, FornecedorRepositorioEmMemoria>();
            s.AddSingleton<ILojaRepositorio, LojaRepositorioEmMemoria>();
            s.AddSingleton<IEstoqueRepositorio>(_estoque);
        }));
        _client = _app.CreateClient();
        _client.DefaultRequestHeaders.Authorization = ApiFactory.CabecalhoDeAdmin(_app.Services);
    }

    public void Dispose()
    {
        _client.Dispose();
        _factory.Dispose();
    }

    private async Task<ProdutoDto> Produto(string nome = "Leite integral 1L", Unidade unidade = Unidade.UN, decimal minimo = 10)
    {
        var r = await _client.PostAsJsonAsync("/api/produtos",
            new SalvarProdutoRequest(nome, unidade, 5.99m, 4.10m, EstoqueMinimo: minimo));
        return (await r.Content.ReadFromJsonAsync<ProdutoDto>())!;
    }

    private async Task<MovimentacaoDto> Post(string rota, object dados)
    {
        var r = await _client.PostAsJsonAsync(rota, dados);
        Assert.True(r.IsSuccessStatusCode, await r.Content.ReadAsStringAsync());
        return (await r.Content.ReadFromJsonAsync<MovimentacaoDto>())!;
    }

    private static async Task<string?> Detalhe(HttpResponseMessage r) =>
        (await r.Content.ReadFromJsonAsync<ProblemDetails>())?.Detail;

    [Fact]
    public async Task Entrada_avaria_e_ajuste_mudam_o_saldo()
    {
        var leite = await Produto();
        var rota = $"/api/estoque/{leite.Id}";

        var entrada = await Post($"{rota}/entrada", new EntradaRequest(30, 4.25m, AtualizarCusto: true));
        Assert.Equal(30, entrada.SaldoDepois);
        var avaria = await Post($"{rota}/avaria", new AvariaRequest(2, "Embalagem estufada"));
        Assert.Equal(-2, avaria.Quantidade);
        Assert.Equal(28, avaria.SaldoDepois);
        var ajuste = await Post($"{rota}/ajuste", new AjusteRequest(25, "Inventário"));
        Assert.Equal(-3, ajuste.Quantidade);
        Assert.Equal(25, ajuste.SaldoDepois);

        var produto = await _client.GetFromJsonAsync<ProdutoDto>($"/api/produtos/{leite.Id}");
        Assert.Equal(4.25m, produto!.PrecoCusto);   // atualizarCusto

        var extrato = await _client.GetFromJsonAsync<List<MovimentacaoDto>>($"{rota}/movimentacoes");
        Assert.Equal([TipoDeMovimentacao.Ajuste, TipoDeMovimentacao.Avaria, TipoDeMovimentacao.Entrada],
            extrato!.Select(m => m.Tipo));
        Assert.Equal([25m, 28m, 30m], extrato!.Select(m => m.SaldoDepois));
    }

    [Fact]
    public async Task Venda_manual_baixa_o_saldo_e_do_lote()
    {
        var leite = await Produto();
        var rota = $"/api/estoque/{leite.Id}";
        await Post($"{rota}/entrada", new EntradaRequest(10, LoteCodigo: "L1"));
        await Post($"{rota}/entrada", new EntradaRequest(5));
        var lote = Assert.Single((await _client.GetFromJsonAsync<List<LoteDto>>($"{rota}/lotes"))!);

        var venda = await Post($"{rota}/venda", new VendaRequest(4, "Venda no fiado", lote.Id));

        Assert.Equal(TipoDeMovimentacao.Venda, venda.Tipo);
        Assert.Equal(-4, venda.Quantidade);
        Assert.Equal(11, venda.SaldoDepois);
        var lotes = await _client.GetFromJsonAsync<List<LoteDto>>($"{rota}/lotes");
        Assert.Equal(6, Assert.Single(lotes!).Saldo);
        Assert.Equal("Só há 6 neste lote.",
            await Detalhe(await _client.PostAsJsonAsync($"{rota}/venda", new VendaRequest(7, LoteId: lote.Id))));
        Assert.Equal("Só há 11 em estoque.",
            await Detalhe(await _client.PostAsJsonAsync($"{rota}/venda", new VendaRequest(12))));
    }

    private async Task<DevolucaoDeClienteDto> Devolver(NovaDevolucaoRequest dados)
    {
        var r = await _client.PostAsJsonAsync("/api/estoque/devolucoes", dados);
        Assert.True(r.IsSuccessStatusCode, await r.Content.ReadAsStringAsync());
        return (await r.Content.ReadFromJsonAsync<DevolucaoDeClienteDto>())!;
    }

    private Task<HttpResponseMessage> TentarDevolver(Guid vendaId, params ItemDevolvidoRequest[] itens) =>
        _client.PostAsJsonAsync("/api/estoque/devolucoes",
            new NovaDevolucaoRequest(vendaId, FormaDeRessarcimento.Dinheiro, "Cliente devolveu", itens));

    [Fact]
    public async Task Devolucao_de_cliente_devolve_saldo_calcula_o_valor_e_respeita_o_limite()
    {
        var leite = await Produto();
        var rota = $"/api/estoque/{leite.Id}";
        await Post($"{rota}/entrada", new EntradaRequest(10, LoteCodigo: "L1"));
        var lote = Assert.Single((await _client.GetFromJsonAsync<List<LoteDto>>($"{rota}/lotes"))!);

        // 5 leites por R$ 29,95 (R$ 5,99 cada).
        var vendaId = Guid.NewGuid();
        _estoque.VendasParaDevolucao[(vendaId, leite.Id)] = new DadosVendaParaDevolucao(
            Finalizada: true, ProdutoEstaNaVenda: true, QuantidadeVendida: 5, QuantidadeJaDevolvida: 0,
            LotesDaVenda: [lote.Id], ValorPago: 29.95m, VendaNumero: 1532);

        // 1ª devolução parcial (3 de 5): volta para o saldo e para o lote, e o cliente recebe 3 × 5,99.
        var dev1 = await Devolver(new NovaDevolucaoRequest(vendaId, FormaDeRessarcimento.Pix, "Cliente comprou errado",
            [new ItemDevolvidoRequest(leite.Id, 3, lote.Id)]));
        Assert.Equal(17.97m, dev1.Valor);
        Assert.Equal(FormaDeRessarcimento.Pix, dev1.Ressarcimento);
        Assert.Equal(1532, dev1.VendaNumero);
        Assert.Equal(3, Assert.Single(dev1.Itens).Quantidade);
        Assert.Equal(13, Assert.Single((await _client.GetFromJsonAsync<List<LoteDto>>($"{rota}/lotes"))!).Saldo);
        var mov = Assert.Single(_estoque.Movimentacoes, m => m.Tipo == TipoDeMovimentacao.DevolucaoCliente);
        Assert.Equal(dev1.Id, mov.DevolucaoDeClienteId);

        // Acima do que sobrou (2 de 5): recusa e não grava nada.
        var excedente = await TentarDevolver(vendaId, new ItemDevolvidoRequest(leite.Id, 3));
        Assert.Equal(HttpStatusCode.BadRequest, excedente.StatusCode);
        Assert.Contains("só dá para devolver 2", await Detalhe(excedente));

        var dev2 = await Devolver(new NovaDevolucaoRequest(vendaId, FormaDeRessarcimento.Credito, "Restante",
            [new ItemDevolvidoRequest(leite.Id, 2)]));
        Assert.Equal(11.98m, dev2.Valor);
        Assert.Equal(15, _estoque.Movimentacoes.Where(m => m.ProdutoId == leite.Id).Sum(m => m.Quantidade));

        // Venda que saiu de outro lote: não volta para o L1.
        var deOutroLote = Guid.NewGuid();
        _estoque.VendasParaDevolucao[(deOutroLote, leite.Id)] = new DadosVendaParaDevolucao(
            true, true, 5, 0, LotesDaVenda: [Guid.NewGuid()], ValorPago: 29.95m);
        var loteErrado = await TentarDevolver(deOutroLote, new ItemDevolvidoRequest(leite.Id, 1, lote.Id));
        Assert.Equal(HttpStatusCode.BadRequest, loteErrado.StatusCode);
        Assert.Equal("Leite integral 1L não saiu deste lote nesta venda.", await Detalhe(loteErrado));
    }

    [Fact]
    public async Task Devolucao_com_varios_produtos_e_tudo_ou_nada()
    {
        var leite = await Produto();
        var queijo = await Produto("Queijo muçarela", Unidade.KG);
        var vendaId = Guid.NewGuid();
        _estoque.VendasParaDevolucao[(vendaId, leite.Id)] = new DadosVendaParaDevolucao(true, true, 2, 0, ValorPago: 11.98m);
        _estoque.VendasParaDevolucao[(vendaId, queijo.Id)] = new DadosVendaParaDevolucao(true, true, 0.5m, 0, ValorPago: 31.50m);

        // O queijo passa do limite: o leite, que vinha antes, também não volta.
        var recusada = await TentarDevolver(vendaId,
            new ItemDevolvidoRequest(leite.Id, 1), new ItemDevolvidoRequest(queijo.Id, 0.6m));
        Assert.Equal(HttpStatusCode.BadRequest, recusada.StatusCode);
        Assert.Empty(_estoque.Movimentacoes.Where(m => m.Tipo == TipoDeMovimentacao.DevolucaoCliente));
        Assert.Empty(_estoque.Devolucoes);

        var dev = await Devolver(new NovaDevolucaoRequest(vendaId, FormaDeRessarcimento.Troca, "Veio errado",
            [new ItemDevolvidoRequest(leite.Id, 1), new ItemDevolvidoRequest(queijo.Id, 0.25m)]));
        Assert.Equal(5.99m + 15.75m, dev.Valor);
        Assert.Equal(2, dev.Itens.Count);

        var repetido = await TentarDevolver(vendaId, new ItemDevolvidoRequest(leite.Id, 1), new ItemDevolvidoRequest(leite.Id, 1));
        Assert.Equal(HttpStatusCode.BadRequest, repetido.StatusCode);

        var hoje = DateOnly.FromDateTime(DateTime.Now);
        var historico = await _client.GetFromJsonAsync<List<DevolucaoDeClienteDto>>(
            $"/api/estoque/devolucoes?de={hoje.AddDays(-1):yyyy-MM-dd}&ate={hoje.AddDays(1):yyyy-MM-dd}");
        Assert.Equal(dev.Id, Assert.Single(historico!).Id);

        var semItens = await _client.PostAsJsonAsync("/api/estoque/devolucoes",
            new NovaDevolucaoRequest(vendaId, FormaDeRessarcimento.Dinheiro, "x", []));
        Assert.Equal("Diga quanto voltou de pelo menos um produto.", await Detalhe(semItens));
        var periodoInvertido = await _client.GetAsync("/api/estoque/devolucoes?de=2026-12-09&ate=2026-12-01");
        Assert.Equal(HttpStatusCode.BadRequest, periodoInvertido.StatusCode);
    }

    [Fact]
    public async Task Venda_pelo_numero_traz_o_que_ainda_da_para_devolver()
    {
        var leite = await Produto();
        var loteId = Guid.NewGuid();
        _estoque.VendasPorNumero[1532] = new VendaParaDevolucaoDto(
            Guid.NewGuid(), 1532, SituacaoDaVenda.Finalizada, new DateTime(2026, 12, 8, 15, 0, 0, DateTimeKind.Utc), 29.95m,
            [new ItemParaDevolucaoDto(leite.Id, leite.Codigo, leite.Nome, Unidade.UN, 5, 2, 29.95m, loteId, "L1", null)]);

        var venda = await _client.GetFromJsonAsync<JsonElement>("/api/estoque/vendas/1532");
        Assert.Equal("Finalizada", venda.GetProperty("situacao").GetString());
        Assert.True(venda.GetProperty("podeDevolver").GetBoolean());
        var item = Assert.Single(venda.GetProperty("itens").EnumerateArray().ToList());
        Assert.Equal(3m, item.GetProperty("disponivel").GetDecimal());
        Assert.Equal(loteId, item.GetProperty("loteId").GetGuid());
        Assert.Equal("UN", item.GetProperty("unidade").GetString());

        var outra = await _client.GetAsync("/api/estoque/vendas/9999");
        Assert.Equal(HttpStatusCode.NotFound, outra.StatusCode);
        Assert.Equal("Venda nº 9999 não encontrada.", await Detalhe(outra));
    }

    [Fact]
    public async Task Devolucao_recusa_venda_inexistente_nao_finalizada_ou_sem_o_produto()
    {
        var leite = await Produto();

        var respInexistente = await TentarDevolver(Guid.NewGuid(), new ItemDevolvidoRequest(leite.Id, 1));
        Assert.Equal(HttpStatusCode.NotFound, respInexistente.StatusCode);

        var vendaAberta = Guid.NewGuid();
        _estoque.VendasParaDevolucao[(vendaAberta, leite.Id)] = new DadosVendaParaDevolucao(
            Finalizada: false, ProdutoEstaNaVenda: true, QuantidadeVendida: 5, QuantidadeJaDevolvida: 0);
        var respAberta = await TentarDevolver(vendaAberta, new ItemDevolvidoRequest(leite.Id, 1));
        Assert.Equal(HttpStatusCode.BadRequest, respAberta.StatusCode);
        Assert.Equal("Só é possível devolver itens de uma venda finalizada.", await Detalhe(respAberta));

        var vendaOutroProduto = Guid.NewGuid();
        _estoque.VendasParaDevolucao[(vendaOutroProduto, leite.Id)] = new DadosVendaParaDevolucao(
            Finalizada: true, ProdutoEstaNaVenda: false, QuantidadeVendida: 0, QuantidadeJaDevolvida: 0);
        var respOutroProduto = await TentarDevolver(vendaOutroProduto, new ItemDevolvidoRequest(leite.Id, 1));
        Assert.Equal(HttpStatusCode.BadRequest, respOutroProduto.StatusCode);
        Assert.Equal("Leite integral 1L não consta na venda informada.", await Detalhe(respOutroProduto));
    }

    [Fact]
    public async Task Tabela_mostra_saldo_valor_situacao_e_filtra()
    {
        var leite = await Produto(minimo: 10);
        var cafe = await Produto("Café 500g", minimo: 5);
        await Produto("Açúcar 1kg", minimo: 5);
        await Post($"/api/estoque/{leite.Id}/entrada", new EntradaRequest(4));
        await Post($"/api/estoque/{cafe.Id}/entrada", new EntradaRequest(20));

        var todos = await _client.GetFromJsonAsync<List<SaldoDto>>("/api/estoque");
        var l = todos!.Single(s => s.ProdutoId == leite.Id);
        Assert.Equal(4, l.Saldo);
        Assert.Equal(SituacaoDoEstoque.AbaixoDoMinimo, l.Situacao);
        Assert.Equal(16.40m, l.ValorEmEstoque);   // 4 × 4,10

        var zerados = await _client.GetFromJsonAsync<List<SaldoDto>>("/api/estoque?situacao=Zerado");
        Assert.Equal("Açúcar 1kg", Assert.Single(zerados!).Nome);
        var abaixo = await _client.GetFromJsonAsync<List<SaldoDto>>("/api/estoque?situacao=AbaixoDoMinimo");
        Assert.Equal(2, abaixo!.Count);   // o leite e o zerado
    }

    [Fact]
    public async Task Lote_com_validade_entra_no_alerta()
    {
        var leite = await Produto();
        var amanha = DateOnly.FromDateTime(DateTime.Now).AddDays(2);
        await Post($"/api/estoque/{leite.Id}/entrada", new EntradaRequest(12, LoteCodigo: "L1", Validade: amanha));
        await Post($"/api/estoque/{leite.Id}/entrada", new EntradaRequest(6, LoteCodigo: "L1", Validade: amanha));

        var lotes = await _client.GetFromJsonAsync<List<LoteDto>>($"/api/estoque/{leite.Id}/lotes");
        Assert.Equal(18, Assert.Single(lotes!).Saldo);   // a segunda entrada usou o mesmo lote
        var vencendo = await _client.GetFromJsonAsync<List<SaldoDto>>("/api/estoque?situacao=Vencendo");
        Assert.Equal(2, Assert.Single(vencendo!).DiasParaVencer);
    }

    [Fact]
    public async Task Regras_do_dominio_viram_400()
    {
        var leite = await Produto();
        var rota = $"/api/estoque/{leite.Id}";

        Assert.Contains("inteira", await Detalhe(await _client.PostAsJsonAsync($"{rota}/entrada", new EntradaRequest(1.5m))));
        Assert.Equal("Só há 0 em estoque.", await Detalhe(await _client.PostAsJsonAsync($"{rota}/avaria", new AvariaRequest(1, "x"))));
        Assert.Equal("Informe o motivo.", await Detalhe(await _client.PostAsJsonAsync($"{rota}/ajuste", new AjusteRequest(3, ""))));
    }

    [Fact]
    public async Task Recusa_do_trigger_vira_409_com_a_mensagem()
    {
        var leite = await Produto();
        _estoque.RecusarComMensagem = "Estoque insuficiente para esta saída.";

        var r = await _client.PostAsJsonAsync($"/api/estoque/{leite.Id}/entrada", new EntradaRequest(1));

        Assert.Equal(HttpStatusCode.Conflict, r.StatusCode);
        Assert.Equal("Estoque insuficiente para esta saída.", await Detalhe(r));
    }

    [Fact]
    public async Task Operador_nao_faz_ajuste()
    {
        var leite = await Produto();
        var operador = new Usuario("Operador", "op@teste.local", "hash", Perfil.Operador);
        using var cliente = _app.CreateClient();
        cliente.DefaultRequestHeaders.Authorization = ApiFactory.Cabecalho(_app.Services, operador);

        var r = await cliente.PostAsJsonAsync($"/api/estoque/{leite.Id}/ajuste", new AjusteRequest(3, "x"));
        Assert.Equal(HttpStatusCode.Forbidden, r.StatusCode);

        // Entrada sem nota também é do gerente; e o Operador nem consulta o estoque (só usa o PDV).
        var entrada = await cliente.PostAsJsonAsync($"/api/estoque/{leite.Id}/entrada", new EntradaRequest(5));
        Assert.Equal(HttpStatusCode.Forbidden, entrada.StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden, (await cliente.GetAsync("/api/estoque")).StatusCode);
    }
}
