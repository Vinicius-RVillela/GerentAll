using System.Net;
using System.Net.Http.Json;
using Mercadinho.Api.Tests.Fornecedores;
using Mercadinho.Application.Financeiro;
using Mercadinho.Application.Fornecedores;
using Mercadinho.Domain.Enums;
using Mercadinho.Domain.Financeiro;
using Microsoft.AspNetCore.TestHost;
using Microsoft.Extensions.DependencyInjection;

namespace Mercadinho.Api.Tests.Financeiro;

/// <summary>Contas lançadas à mão: pagamento parcial, desfazer, excluir e o resumo do painel.</summary>
public class ContasAPagarApiTests : IDisposable
{
    // O token é conferido no relógio de verdade: o dia também é o de verdade.
    private static readonly DateOnly Hoje = DateOnly.FromDateTime(TimeProvider.System.GetLocalNow().DateTime);
    private readonly ApiFactory _factory = new();
    private readonly HttpClient _client;
    private readonly FornecedorRepositorioEmMemoria _fornecedores = new();
    private readonly ContaAPagarRepositorioEmMemoria _contas;

    public ContasAPagarApiTests()
    {
        _contas = new ContaAPagarRepositorioEmMemoria(fornecedores: _fornecedores);
        var app = _factory.WithWebHostBuilder(b => b.ConfigureTestServices(s =>
        {
            s.AddSingleton<IFornecedorRepositorio>(_fornecedores);
            s.AddSingleton<IContaAPagarRepositorio>(_contas);
        }));
        _client = app.CreateClient();
        _client.DefaultRequestHeaders.Authorization = ApiFactory.CabecalhoDeAdmin(app.Services);
    }

    public void Dispose()
    {
        _client.Dispose();
        _factory.Dispose();
    }

    private async Task<ContaAPagarDto> Lancar(SalvarContaRequest dados)
    {
        var r = await _client.PostAsJsonAsync("/api/contas-a-pagar", dados);
        Assert.Equal(HttpStatusCode.Created, r.StatusCode);
        return (await r.Content.ReadFromJsonAsync<ContaAPagarDto>())!;
    }

    private async Task<HttpResponseMessage> Pagar(Guid id, decimal valor, DateOnly? dia = null, decimal juros = 0) =>
        await _client.PostAsJsonAsync($"/api/contas-a-pagar/{id}/pagamentos",
            new PagarContaRequest(dia ?? Hoje, valor, FormaDePagamento.Pix, juros));

    private static async Task<ContaAPagarDto> Conta(HttpResponseMessage r)
    {
        Assert.True(r.IsSuccessStatusCode, await r.Content.ReadAsStringAsync());
        return (await r.Content.ReadFromJsonAsync<ContaAPagarDto>())!;
    }

    private Task<List<ContaAPagarDto>?> Lista(string filtro = "") =>
        _client.GetFromJsonAsync<List<ContaAPagarDto>>($"/api/contas-a-pagar{filtro}");

    [Fact]
    public async Task Conta_a_mao_paga_em_partes_desfaz_e_so_exclui_sem_pagamento()
    {
        var conta = await Lancar(new SalvarContaRequest("Aluguel de dezembro", Hoje.AddDays(5), 1500m,
            Forma: FormaDePagamento.Pix, CodigoPagamento: "00020126580014br.gov.bcb.pix"));
        Assert.Equal(SituacaoDaConta.Aberta, conta.Situacao);
        Assert.Equal(5, conta.DiasParaVencer);
        Assert.Equal("00020126580014br.gov.bcb.pix", conta.CodigoPagamento);

        var parcial = await Conta(await Pagar(conta.Id, 500m, juros: 0));
        Assert.Equal(1000m, parcial.Saldo);
        Assert.Equal(SituacaoDaConta.Parcial, parcial.Situacao);
        var primeiro = Assert.Single(parcial.Pagamentos!);
        Assert.True(primeiro.Id > 0);
        Assert.Equal(FormaDePagamento.Pix, primeiro.Forma);

        var paga = await Conta(await Pagar(conta.Id, 1000m, juros: 12.30m));
        Assert.Equal(SituacaoDaConta.Paga, paga.Situacao);
        Assert.Equal(12.30m, paga.JurosPagos);
        Assert.Empty((await Lista())!);                 // em aberto
        Assert.Single((await Lista("?situacao=Pagas"))!);

        Assert.Equal(HttpStatusCode.Conflict, (await _client.DeleteAsync($"/api/contas-a-pagar/{conta.Id}")).StatusCode);

        foreach (var p in paga.Pagamentos!)
            await Conta(await _client.DeleteAsync($"/api/contas-a-pagar/{conta.Id}/pagamentos/{p.Id}"));
        Assert.Equal(HttpStatusCode.NoContent, (await _client.DeleteAsync($"/api/contas-a-pagar/{conta.Id}")).StatusCode);
        Assert.Empty(_contas.Contas);
    }

    [Fact]
    public async Task Pagamento_no_futuro_ou_maior_que_o_saldo_e_recusado()
    {
        var conta = await Lancar(new SalvarContaRequest("Luz", Hoje, 200m));

        Assert.Equal(HttpStatusCode.BadRequest, (await Pagar(conta.Id, 50m, Hoje.AddDays(1))).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await Pagar(conta.Id, 50m, new DateOnly(1, 1, 1))).StatusCode);
        var demais = await Pagar(conta.Id, 200.01m);
        Assert.Equal(HttpStatusCode.BadRequest, demais.StatusCode);
        Assert.Contains("Falta pagar", await demais.Content.ReadAsStringAsync());
        Assert.Equal(HttpStatusCode.NotFound, (await Pagar(Guid.NewGuid(), 1m)).StatusCode);
    }

    [Fact]
    public async Task Conta_de_fornecedor_e_validacao()
    {
        var f = await (await _client.PostAsJsonAsync("/api/fornecedores",
                new SalvarFornecedorRequest(TipoDeFornecedor.PessoaFisica, "52998224725", "João da Horta")))
            .Content.ReadFromJsonAsync<FornecedorDto>();

        var conta = await Lancar(new SalvarContaRequest("Hortaliças da semana", Hoje, 80m, f!.Id));
        Assert.Equal("João da Horta", conta.FornecedorNome);
        Assert.Single((await Lista("?busca=horta"))!);
        Assert.Single((await Lista($"?fornecedorId={f.Id}"))!);

        // O fornecedor não muda depois de lançada.
        var trocar = await _client.PutAsJsonAsync($"/api/contas-a-pagar/{conta.Id}",
            new SalvarContaRequest("Hortaliças", Hoje, 80m));
        Assert.Equal(HttpStatusCode.BadRequest, trocar.StatusCode);

        foreach (var invalida in new[]
                 {
                     new SalvarContaRequest("", Hoje, 10m),
                     new SalvarContaRequest("x", Hoje, 0m),
                     new SalvarContaRequest("x", Hoje, 10m, Guid.NewGuid()),
                     new SalvarContaRequest("x", Hoje, 10m, Forma: FormaDePagamento.Devolucao),
                 })
            Assert.Equal(HttpStatusCode.BadRequest, (await _client.PostAsJsonAsync("/api/contas-a-pagar", invalida)).StatusCode);
    }

    [Fact]
    public async Task Resumo_separa_vencidas_de_hoje_e_da_semana()
    {
        await Lancar(new SalvarContaRequest("Vencida", Hoje.AddDays(-3), 100m));
        await Lancar(new SalvarContaRequest("Hoje", Hoje, 50m));
        await Lancar(new SalvarContaRequest("Em 3 dias", Hoje.AddDays(3), 30m));
        await Lancar(new SalvarContaRequest("Mês que vem", Hoje.AddDays(30), 900m));
        var paga = await Lancar(new SalvarContaRequest("Paga", Hoje.AddDays(-1), 10m));
        await Conta(await Pagar(paga.Id, 10m));

        var resumo = (await _client.GetFromJsonAsync<ResumoDeContasDto>("/api/contas-a-pagar/resumo"))!;

        Assert.Equal(new TotalDeContasDto(1, 100m), resumo.Vencidas);
        Assert.Equal(new TotalDeContasDto(1, 50m), resumo.VencemHoje);
        Assert.Equal(new TotalDeContasDto(1, 30m), resumo.ProximosSeteDias);
        Assert.Equal(new TotalDeContasDto(4, 1080m), resumo.EmAberto);
        Assert.Equal("Vencida", resumo.Proximas[0].Descricao);
        Assert.Single((await Lista("?situacao=Vencidas"))!);
    }
}
