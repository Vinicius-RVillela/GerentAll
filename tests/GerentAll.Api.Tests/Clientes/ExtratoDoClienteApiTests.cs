using System.Net;
using System.Net.Http.Json;
using GerentAll.Api.Tests.Financeiro;
using GerentAll.Api.Tests.Fornecedores;
using GerentAll.Application.Clientes;
using GerentAll.Application.Financeiro;
using GerentAll.Application.Lojas;
using GerentAll.Domain.Clientes;
using GerentAll.Domain.Entities;
using GerentAll.Domain.Enums;
using GerentAll.Domain.Financeiro;
using GerentAll.Domain.ValueObjects;
using GerentAll.Domain.Vendas;
using Microsoft.AspNetCore.TestHost;
using Microsoft.Extensions.DependencyInjection;

namespace GerentAll.Api.Tests.Clientes;

public class ExtratoRepositorioEmMemoria : IExtratoRepositorio
{
    public readonly List<(Guid ClienteId, VendaDoExtrato Venda)> Vendas = [];
    public readonly List<(Guid ClienteId, AbatimentoDoExtrato Abatimento)> Abatimentos = [];

    public Task<List<AbatimentoDoExtrato>> AbatimentosDoClienteAsync(Guid clienteId, CancellationToken ct) =>
        Task.FromResult(Abatimentos.Where(a => a.ClienteId == clienteId).Select(a => a.Abatimento).ToList());

    public Task<List<VendaDoExtrato>> VendasDoClienteAsync(Guid clienteId, CancellationToken ct) =>
        Task.FromResult(Vendas.Where(v => v.ClienteId == clienteId).Select(v => v.Venda).ToList());
}

/// <summary>Extrato do cliente: compras, fiado, recebimentos e estornos com o saldo devedor correndo.</summary>
public class ExtratoDoClienteApiTests : IDisposable
{
    private static readonly DateTime Hoje = DateTime.UtcNow;
    private readonly ApiFactory _factory = new();
    private readonly HttpClient _gestao;
    private readonly HttpClient _caixa;
    private readonly ContaAReceberRepositorioEmMemoria _contas = new();
    private readonly ClienteRepositorioEmMemoria _clientes = new();
    private readonly ExtratoRepositorioEmMemoria _vendas = new();
    private readonly Cliente _maria;

    public ExtratoDoClienteApiTests()
    {
        _maria = new Cliente(CodigoDeCliente.Sortear(), "Maria",
            Endereco.Criar("01001-000", "Praça da Sé", "s/n", null, "Sé", "São Paulo", "SP"), DateTime.UtcNow);
        _clientes.Dados.Add(_maria);
        var app = _factory.WithWebHostBuilder(b => b.ConfigureTestServices(s =>
        {
            s.AddSingleton<IContaAReceberRepositorio>(_contas);
            s.AddSingleton<IClienteRepositorio>(_clientes);
            s.AddSingleton<IExtratoRepositorio>(_vendas);
            s.AddSingleton<ILojaRepositorio, LojaRepositorioEmMemoria>();
        }));
        _gestao = app.CreateClient();
        _gestao.DefaultRequestHeaders.Authorization = ApiFactory.CabecalhoDeAdmin(app.Services);
        _caixa = app.CreateClient();
        _caixa.DefaultRequestHeaders.Authorization = ApiFactory.Cabecalho(app.Services,
            new Usuario("Caixa de teste", "caixa@teste.local", "hash-qualquer", Perfil.Operador));
    }

    public void Dispose()
    {
        _gestao.Dispose();
        _caixa.Dispose();
        _factory.Dispose();
    }

    private static DateOnly Dia(DateTime utc) => DateOnly.FromDateTime(utc.ToLocalTime());

    [Fact]
    public async Task Extrato_junta_compra_fiado_recebimento_e_estorno_com_o_saldo_correndo()
    {
        var venda = Guid.NewGuid();
        _vendas.Vendas.Add((_maria.Id, new VendaDoExtrato(venda, 42, Hoje.AddDays(-5), 120m,
            [new PagamentoDoExtrato(GerentAll.Domain.Vendas.FormaDePagamento.Dinheiro, 20m), new PagamentoDoExtrato(GerentAll.Domain.Vendas.FormaDePagamento.Fiado, 100m)])));
        // Fiado da venda: 100, vence em 25 dias. A conta manual: 50.
        var fiado = ContaAReceber.DeVendaFiado(_maria.Id, venda, 42, 100m, Dia(Hoje.AddDays(-5)), 30,
            Guid.NewGuid(), Hoje.AddDays(-5), null);
        var manual = ContaAReceber.Manual(_maria.Id, "Entrega a prazo", 50m, Dia(Hoje).AddDays(10), Guid.NewGuid(),
            Hoje.AddDays(-4));
        _contas.Dados.AddRange([fiado, manual]);
        fiado.Receber(40m, new Encargos(0, 0m, 0m), false, FormaDeRecebimento.Pix, null, Guid.NewGuid(), Hoje.AddDays(-3));
        var errado = fiado.Recebimentos.Single();
        fiado.Estornar(errado.Id, "Valor errado", Guid.NewGuid(), Hoje.AddDays(-3).AddHours(1), Dia(Hoje.AddDays(-3)), Dia(Hoje.AddDays(-3)));
        fiado.Receber(30m, new Encargos(0, 0m, 0m), false, FormaDeRecebimento.Debito, null, Guid.NewGuid(), Hoje.AddDays(-2));

        var e = (await _gestao.GetFromJsonAsync<ExtratoDoClienteDto>($"/api/clientes/{_maria.Id}/extrato"))!;

        Assert.Equal(("Maria", 0m), (e.Cliente, e.SaldoAnterior));
        Assert.Equal(
            [TipoDaLinhaDoExtrato.Compra, TipoDaLinhaDoExtrato.ContaLancada, TipoDaLinhaDoExtrato.Recebimento,
             TipoDaLinhaDoExtrato.Estorno, TipoDaLinhaDoExtrato.Recebimento],
            e.Linhas.Select(l => l.Tipo));
        // Saldo devedor: +100 (fiado da venda), +50 (conta manual), −40, +40 (estorno), −30.
        Assert.Equal([100m, 150m, 110m, 150m, 120m], e.Linhas.Select(l => l.SaldoDevedor));
        Assert.Contains("Venda nº 42", e.Linhas[0].Descricao);
        Assert.Contains("Fiado", e.Linhas[0].Descricao);
        Assert.Equal(120m, e.SaldoDevedor + 0m);          // o mesmo número da lista de Contas a receber
        Assert.Equal((120m, 30m), (e.TotalComprado, e.TotalRecebido));
    }

    [Fact]
    public async Task Extrato_do_periodo_traz_o_saldo_anterior_e_so_as_linhas_do_periodo()
    {
        var venda = Guid.NewGuid();
        _vendas.Vendas.Add((_maria.Id, new VendaDoExtrato(venda, 1, Hoje.AddDays(-60), 80m,
            [new PagamentoDoExtrato(GerentAll.Domain.Vendas.FormaDePagamento.Fiado, 80m)])));
        _vendas.Vendas.Add((_maria.Id, new VendaDoExtrato(Guid.NewGuid(), 2, Hoje.AddDays(-1), 15m,
            [new PagamentoDoExtrato(GerentAll.Domain.Vendas.FormaDePagamento.Pix, 15m)])));
        _contas.Dados.Add(ContaAReceber.DeVendaFiado(_maria.Id, venda, 1, 80m, Dia(Hoje.AddDays(-60)), 30,
            Guid.NewGuid(), Hoje.AddDays(-60), null));

        var de = Dia(Hoje).AddDays(-10);
        var e = (await _gestao.GetFromJsonAsync<ExtratoDoClienteDto>(
            $"/api/clientes/{_maria.Id}/extrato?de={de:yyyy-MM-dd}"))!;

        Assert.Equal(80m, e.SaldoAnterior);
        var linha = Assert.Single(e.Linhas);
        Assert.Equal((TipoDaLinhaDoExtrato.Compra, 15m, 80m), (linha.Tipo, linha.Valor, linha.SaldoDevedor));
        Assert.Equal(80m, e.Vencido);            // o fiado de 80 já venceu
    }

    [Fact]
    public async Task Devolucao_que_abateu_o_fiado_aparece_e_o_saldo_fecha_com_contas_a_receber()
    {
        var venda = Guid.NewGuid();
        _vendas.Vendas.Add((_maria.Id, new VendaDoExtrato(venda, 7, Hoje.AddDays(-3), 100m,
            [new PagamentoDoExtrato(GerentAll.Domain.Vendas.FormaDePagamento.Fiado, 100m)])));
        var fiado = ContaAReceber.DeVendaFiado(_maria.Id, venda, 7, 100m, Dia(Hoje.AddDays(-3)), 30,
            Guid.NewGuid(), Hoje.AddDays(-3), null);
        _contas.Dados.Add(fiado);
        fiado.AbaterDevolucao(30m);
        _vendas.Abatimentos.Add((_maria.Id, new AbatimentoDoExtrato(5, 7, Hoje.AddDays(-1), 30m)));

        var e = (await _gestao.GetFromJsonAsync<ExtratoDoClienteDto>($"/api/clientes/{_maria.Id}/extrato"))!;

        var linha = e.Linhas[^1];
        Assert.Equal((TipoDaLinhaDoExtrato.Devolucao, 30m, -30m, 70m),
            (linha.Tipo, linha.Valor, linha.VariacaoDoFiado, linha.SaldoDevedor));
        Assert.Contains("Devolução nº 5 da venda nº 7", linha.Descricao);
        Assert.Equal((70m, 0m), (e.SaldoDevedor, e.TotalRecebido));   // abatimento não é dinheiro recebido
    }

    [Fact]
    public async Task Extrato_so_para_a_gestao_e_cliente_inexistente_da_404()
    {
        Assert.Equal(HttpStatusCode.Forbidden, (await _caixa.GetAsync($"/api/clientes/{_maria.Id}/extrato")).StatusCode);
        Assert.Equal(HttpStatusCode.NotFound, (await _gestao.GetAsync($"/api/clientes/{Guid.NewGuid()}/extrato")).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest,
            (await _gestao.GetAsync($"/api/clientes/{_maria.Id}/extrato?de=2026-12-10&ate=2026-12-01")).StatusCode);
    }
}
