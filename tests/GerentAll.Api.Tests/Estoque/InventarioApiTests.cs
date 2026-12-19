using System.Net;
using System.Net.Http.Json;
using GerentAll.Api.Tests.Categorias;
using GerentAll.Api.Tests.Fornecedores;
using GerentAll.Api.Tests.Produtos;
using GerentAll.Application.Categorias;
using GerentAll.Application.Estoque;
using GerentAll.Application.Fornecedores;
using GerentAll.Application.Lojas;
using GerentAll.Application.Produtos;
using GerentAll.Domain.Entities;
using GerentAll.Domain.Enums;
using GerentAll.Domain.Estoque;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.AspNetCore.TestHost;
using Microsoft.Extensions.DependencyInjection;

namespace GerentAll.Api.Tests.Estoque;

/// <summary>Inventário: abrir, contar, conferir e aplicar como ajustes, sem desfazer as vendas feitas no meio.</summary>
public class InventarioApiTests : IDisposable
{
    private readonly ApiFactory _factory = new();
    private readonly WebApplicationFactory<Program> _app;
    private readonly HttpClient _client;
    private readonly HttpClient _operador;
    private readonly EstoqueRepositorioEmMemoria _estoque = new();

    public InventarioApiTests()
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
        _operador = _app.CreateClient();
        _operador.DefaultRequestHeaders.Authorization = ApiFactory.Cabecalho(_app.Services,
            new Usuario("Caixa de teste", "caixa@teste.local", "hash-qualquer", Perfil.Operador));
    }

    public void Dispose()
    {
        _client.Dispose();
        _operador.Dispose();
        _factory.Dispose();
    }

    private async Task<ProdutoDto> Produto(string nome, Unidade? unidade = null, decimal entrada = 30)
    {
        var r = await _client.PostAsJsonAsync("/api/produtos",
            new SalvarProdutoRequest(nome, unidade ?? Unidade.UN, 5.99m, 4.10m));
        var p = (await r.Content.ReadFromJsonAsync<ProdutoDto>())!;
        if (entrada > 0)
            await _client.PostAsJsonAsync($"/api/estoque/{p.Id}/entrada", new EntradaRequest(entrada, 4.10m));
        return p;
    }

    private async Task<InventarioDto> Abrir(string? observacao = null)
    {
        var r = await _client.PostAsJsonAsync("/api/estoque/inventarios", new AbrirInventarioRequest(observacao));
        Assert.Equal(HttpStatusCode.Created, r.StatusCode);
        return (await r.Content.ReadFromJsonAsync<InventarioDto>())!;
    }

    private async Task<HttpResponseMessage> Contar(Guid inventario, Guid produto, decimal contado) =>
        await _client.PutAsJsonAsync($"/api/estoque/inventarios/{inventario}/itens/{produto}", new ContarRequest(contado));

    private async Task<decimal> Saldo(Guid produto) =>
        (await _client.GetFromJsonAsync<List<SaldoDto>>("/api/estoque"))!.Single(s => s.ProdutoId == produto).Saldo;

    private static async Task<string?> Detalhe(HttpResponseMessage r) =>
        (await r.Content.ReadFromJsonAsync<ProblemDetails>())?.Detail;

    [Fact]
    public async Task Aplicar_soma_a_diferenca_ao_saldo_de_agora_sem_desfazer_as_vendas_do_meio()
    {
        var leite = await Produto("Leite integral 1L");              // saldo 30
        var queijo = await Produto("Queijo muçarela", Unidade.KG, 10); // saldo 10: vai bater

        var inv = await Abrir("Contagem de dezembro");
        Assert.Equal((1, SituacaoDoInventario.Aberto), (inv.Numero, inv.Situacao));
        await Contar(inv.Id, leite.Id, 25);                           // faltam 5
        var depois = (await (await Contar(inv.Id, queijo.Id, 10)).Content.ReadFromJsonAsync<InventarioDto>())!;
        Assert.Equal((2, 1), (depois.ItensContados, depois.ItensComDiferenca));
        Assert.Equal(-20.50m, depois.ValorDaDiferenca);               // −5 × custo 4,10

        // Antes de aplicar nada mudou; uma venda no meio tira 2.
        Assert.Equal(30, await Saldo(leite.Id));
        await _client.PostAsJsonAsync($"/api/estoque/{leite.Id}/venda", new VendaRequest(2));

        var r = await _client.PostAsync($"/api/estoque/inventarios/{inv.Id}/aplicar", null);
        Assert.True(r.IsSuccessStatusCode, await r.Content.ReadAsStringAsync());
        var aplicado = (await r.Content.ReadFromJsonAsync<InventarioDto>())!;

        Assert.Equal(SituacaoDoInventario.Aplicado, aplicado.Situacao);
        Assert.NotNull(aplicado.EncerradoEm);
        Assert.Equal(23, await Saldo(leite.Id));                      // 30 − 2 (venda) − 5 (diferença)
        Assert.Equal(10, await Saldo(queijo.Id));                     // sem diferença: sem ajuste
        var ajustes = _estoque.Movimentacoes.Where(m => m.Tipo == TipoDeMovimentacao.Ajuste).ToList();
        var ajuste = Assert.Single(ajustes);
        Assert.Equal((-5m, "Inventário nº 1"), (ajuste.Quantidade, ajuste.Motivo));
    }

    [Fact]
    public async Task So_um_inventario_aberto_por_vez()
    {
        var primeiro = await Abrir();

        var segundo = await _client.PostAsJsonAsync("/api/estoque/inventarios", new AbrirInventarioRequest());
        Assert.Equal(HttpStatusCode.Conflict, segundo.StatusCode);
        Assert.Contains("nº 1", await Detalhe(segundo));

        await _client.PostAsync($"/api/estoque/inventarios/{primeiro.Id}/cancelar", null);
        Assert.Equal(HttpStatusCode.Created,
            (await _client.PostAsJsonAsync("/api/estoque/inventarios", new AbrirInventarioRequest())).StatusCode);
    }

    [Fact]
    public async Task Recontar_remover_e_cancelar_nao_mexem_no_estoque()
    {
        var leite = await Produto("Leite integral 1L");
        var inv = await Abrir();

        await Contar(inv.Id, leite.Id, 10);
        var recontado = (await (await Contar(inv.Id, leite.Id, 28)).Content.ReadFromJsonAsync<InventarioDto>())!;
        Assert.Equal((1, -2m), (recontado.ItensContados, recontado.Itens[0].Diferenca));

        var removido = await _client.DeleteAsync($"/api/estoque/inventarios/{inv.Id}/itens/{leite.Id}");
        Assert.Empty((await removido.Content.ReadFromJsonAsync<InventarioDto>())!.Itens);
        Assert.Equal(HttpStatusCode.NotFound,
            (await _client.DeleteAsync($"/api/estoque/inventarios/{inv.Id}/itens/{leite.Id}")).StatusCode);

        await Contar(inv.Id, leite.Id, 1);
        var cancelado = (await (await _client.PostAsync($"/api/estoque/inventarios/{inv.Id}/cancelar", null))
            .Content.ReadFromJsonAsync<InventarioDto>())!;
        Assert.Equal(SituacaoDoInventario.Cancelado, cancelado.Situacao);
        Assert.Equal(30, await Saldo(leite.Id));
        Assert.DoesNotContain(_estoque.Movimentacoes, m => m.Tipo == TipoDeMovimentacao.Ajuste);
    }

    [Fact]
    public async Task Inventario_encerrado_nao_aceita_contagem_nem_aplicar_de_novo()
    {
        var leite = await Produto("Leite integral 1L");
        var inv = await Abrir();
        await Contar(inv.Id, leite.Id, 20);
        await _client.PostAsync($"/api/estoque/inventarios/{inv.Id}/aplicar", null);

        Assert.Equal(HttpStatusCode.Conflict, (await Contar(inv.Id, leite.Id, 5)).StatusCode);
        Assert.Equal(HttpStatusCode.Conflict, (await _client.PostAsync($"/api/estoque/inventarios/{inv.Id}/aplicar", null)).StatusCode);
        Assert.Equal(HttpStatusCode.Conflict, (await _client.PostAsync($"/api/estoque/inventarios/{inv.Id}/cancelar", null)).StatusCode);
        Assert.Equal(20, await Saldo(leite.Id));
        Assert.Single(_estoque.Movimentacoes, m => m.Tipo == TipoDeMovimentacao.Ajuste);
    }

    [Fact]
    public async Task Aplicar_sem_nada_contado_e_contagem_invalida_sao_recusados()
    {
        var leite = await Produto("Leite integral 1L");
        var inv = await Abrir();

        var vazio = await _client.PostAsync($"/api/estoque/inventarios/{inv.Id}/aplicar", null);
        Assert.Equal(HttpStatusCode.BadRequest, vazio.StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await Contar(inv.Id, leite.Id, -1)).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await Contar(inv.Id, leite.Id, 2.5m)).StatusCode);
        Assert.Equal(HttpStatusCode.NotFound, (await Contar(inv.Id, Guid.NewGuid(), 1)).StatusCode);
        Assert.Equal(HttpStatusCode.NotFound, (await _client.GetAsync($"/api/estoque/inventarios/{Guid.NewGuid()}")).StatusCode);
    }

    [Fact]
    public async Task Vendas_depois_da_contagem_que_passam_do_contado_pedem_para_contar_de_novo()
    {
        var leite = await Produto("Leite integral 1L");            // saldo 30
        var inv = await Abrir();
        await Contar(inv.Id, leite.Id, 4);                          // diferença −26
        await _client.PostAsJsonAsync($"/api/estoque/{leite.Id}/venda", new VendaRequest(10));   // saldo 20: −26 deixaria −6

        var r = await _client.PostAsync($"/api/estoque/inventarios/{inv.Id}/aplicar", null);

        Assert.Equal(HttpStatusCode.Conflict, r.StatusCode);
        Assert.Contains("Conte de novo", await Detalhe(r));
        Assert.Equal(20, await Saldo(leite.Id));
        Assert.DoesNotContain(_estoque.Movimentacoes, m => m.Tipo == TipoDeMovimentacao.Ajuste);
        var ainda = (await _client.GetFromJsonAsync<InventarioDto>($"/api/estoque/inventarios/{inv.Id}"))!;
        Assert.Equal(SituacaoDoInventario.Aberto, ainda.Situacao);
    }

    [Fact]
    public async Task Lista_traz_os_inventarios_do_mais_novo_para_o_mais_antigo_e_so_a_gestao_acessa()
    {
        var primeiro = await Abrir();
        await _client.PostAsync($"/api/estoque/inventarios/{primeiro.Id}/cancelar", null);
        await Abrir("Segunda contagem");

        var lista = (await _client.GetFromJsonAsync<List<InventarioDto>>("/api/estoque/inventarios"))!;
        Assert.Equal([2, 1], lista.Select(i => i.Numero));
        Assert.Equal("Segunda contagem", lista[0].Observacao);

        Assert.Equal(HttpStatusCode.Forbidden, (await _operador.GetAsync("/api/estoque/inventarios")).StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden,
            (await _operador.PostAsJsonAsync("/api/estoque/inventarios", new AbrirInventarioRequest())).StatusCode);
    }

    [Fact]
    public async Task Ajuste_solto_de_produto_na_contagem_aberta_e_recusado_para_nao_entrar_em_dobro()
    {
        var leite = await Produto("Leite integral 1L");
        var queijo = await Produto("Queijo muçarela", Unidade.KG, 10);
        var inv = await Abrir();
        await Contar(inv.Id, leite.Id, 25);

        var noInventario = await _client.PostAsJsonAsync($"/api/estoque/{leite.Id}/ajuste", new AjusteRequest(20, "Contagem"));
        Assert.Equal(HttpStatusCode.Conflict, noInventario.StatusCode);
        Assert.Contains("inventário nº 1", await Detalhe(noInventario));

        // Outro produto, ou o mesmo depois de encerrar a contagem, ajusta normalmente.
        Assert.Equal(HttpStatusCode.OK,
            (await _client.PostAsJsonAsync($"/api/estoque/{queijo.Id}/ajuste", new AjusteRequest(8, "Contagem"))).StatusCode);
        await _client.PostAsync($"/api/estoque/inventarios/{inv.Id}/cancelar", null);
        Assert.Equal(HttpStatusCode.OK,
            (await _client.PostAsJsonAsync($"/api/estoque/{leite.Id}/ajuste", new AjusteRequest(20, "Contagem"))).StatusCode);
    }
}
