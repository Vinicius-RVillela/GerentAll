using System.Net.Http.Json;
using GerentAll.Api.Tests.Categorias;
using GerentAll.Api.Tests.Financeiro;
using GerentAll.Api.Tests.Fornecedores;
using GerentAll.Api.Tests.Produtos;
using GerentAll.Application.Categorias;
using GerentAll.Application.Estoque;
using GerentAll.Application.Financeiro;
using GerentAll.Application.Fornecedores;
using GerentAll.Application.Lojas;
using GerentAll.Application.Produtos;
using GerentAll.Domain.Entities;
using GerentAll.Domain.Enums;
using GerentAll.Domain.Estoque;
using GerentAll.Domain.Financeiro;
using Microsoft.AspNetCore.TestHost;
using Microsoft.Extensions.DependencyInjection;
using GerentAll.Api.Tests.Vendas;
using GerentAll.Application.Vendas;
using GerentAll.Domain.Vendas;
using System.Net;

namespace GerentAll.Api.Tests.Estoque;

/// <summary>RN-3.16: devolver item vendido no fiado abate a dívida; só o resto volta para o cliente.</summary>
public class DevolucaoNoFiadoApiTests : IDisposable
{
    private static readonly DateOnly Hoje = DateOnly.FromDateTime(TimeProvider.System.GetLocalNow().DateTime);
    private readonly ApiFactory _factory = new();
    private readonly HttpClient _gestao;
    private readonly EstoqueRepositorioEmMemoria _estoque = new();
    private readonly ContaAReceberRepositorioEmMemoria _contas = new();
    private readonly PdvRepositorioEmMemoria _pdv;
    private readonly Guid _venda = Guid.NewGuid();

    public DevolucaoNoFiadoApiTests()
    {
        _pdv = new PdvRepositorioEmMemoria(_estoque);
        var app = _factory.WithWebHostBuilder(b => b.ConfigureTestServices(s =>
        {
            s.AddSingleton<IProdutoRepositorio, ProdutoRepositorioEmMemoria>();
            s.AddSingleton<ICategoriaRepositorio, CategoriaRepositorioEmMemoria>();
            s.AddSingleton<IFornecedorRepositorio, FornecedorRepositorioEmMemoria>();
            s.AddSingleton<ILojaRepositorio, LojaRepositorioEmMemoria>();
            s.AddSingleton<IEstoqueRepositorio>(_estoque);
            s.AddSingleton<IContaAReceberRepositorio>(_contas);
            s.AddSingleton<IPdvRepositorio>(_pdv);
        }));
        _gestao = app.CreateClient();
        _gestao.DefaultRequestHeaders.Authorization = ApiFactory.CabecalhoDeAdmin(app.Services);
    }

    public void Dispose()
    {
        _gestao.Dispose();
        _factory.Dispose();
    }

    private SessaoDeCaixa AbrirCaixa(byte caixaId = 1, decimal troco = 200m)
    {
        var sessao = new SessaoDeCaixa(caixaId, troco, Guid.NewGuid(), DateTime.UtcNow);
        _pdv.Sessoes.Add(sessao);
        _contas.Abertos.Add(new CaixaAbertoDto(caixaId, $"Caixa {caixaId}", sessao.Id));
        return sessao;
    }

    private Task<HttpResponseMessage> Tentar(Guid produto, decimal quantidade,
        FormaDeRessarcimento ressarcimento = FormaDeRessarcimento.Dinheiro, byte? caixaId = null) =>
        _gestao.PostAsJsonAsync("/api/estoque/devolucoes", new NovaDevolucaoRequest(_venda, ressarcimento,
            "Cliente devolveu", [new ItemDevolvidoRequest(produto, quantidade)], caixaId));

    /// <summary>Uma venda de 10 unidades por R$ 100, com <paramref name="noFiado"/> no fiado.</summary>
    private async Task<(Guid Produto, ContaAReceber Conta)> Venda(decimal noFiado)
    {
        var r = await _gestao.PostAsJsonAsync("/api/produtos", new SalvarProdutoRequest("Arroz 5kg", Unidade.UN, 10m, 6m));
        r.EnsureSuccessStatusCode();
        var produto = (await r.Content.ReadFromJsonAsync<ProdutoDto>())!.Id;
        _estoque.VendasParaDevolucao[(_venda, produto)] = new DadosVendaParaDevolucao(
            Finalizada: true, ProdutoEstaNaVenda: true, QuantidadeVendida: 10, QuantidadeJaDevolvida: 0,
            ValorPago: 100m, VendaNumero: 41);
        var conta = ContaAReceber.DeVendaFiado(Guid.NewGuid(), _venda, 41, noFiado, Hoje, 30, Guid.NewGuid(),
            DateTime.UtcNow, null);
        _contas.Dados.Add(conta);
        return (produto, conta);
    }

    private async Task<DevolucaoDeClienteDto> Devolver(Guid produto, decimal quantidade,
        FormaDeRessarcimento ressarcimento = FormaDeRessarcimento.Dinheiro)
    {
        var r = await _gestao.PostAsJsonAsync("/api/estoque/devolucoes",
            new NovaDevolucaoRequest(_venda, ressarcimento, "Cliente devolveu", [new ItemDevolvidoRequest(produto, quantidade)]));
        Assert.True(r.IsSuccessStatusCode, await r.Content.ReadAsStringAsync());
        return (await r.Content.ReadFromJsonAsync<DevolucaoDeClienteDto>())!;
    }

    [Fact]
    public async Task Tudo_no_fiado_abate_a_divida_e_nao_volta_nada_para_o_cliente()
    {
        var (produto, conta) = await Venda(noFiado: 100m);

        var devolucao = await Devolver(produto, 3);

        Assert.Equal(30m, devolucao.Valor);
        Assert.Equal(30m, devolucao.AbatidoNoFiado);
        Assert.Equal(70m, conta.Saldo);
        Assert.Equal(30m, conta.ValorDevolvido);
        Assert.Equal(SituacaoDaContaAReceber.Parcial, conta.Situacao);
    }

    [Fact]
    public async Task Venda_dividida_abate_o_fiado_primeiro_e_devolve_o_resto()
    {
        AbrirCaixa();
        var (produto, conta) = await Venda(noFiado: 25m);

        var primeira = await Devolver(produto, 3);
        Assert.Equal(25m, primeira.AbatidoNoFiado);   // o cliente recebe os outros 5
        Assert.Equal(0m, conta.Saldo);
        Assert.Equal(SituacaoDaContaAReceber.Paga, conta.Situacao);

        var segunda = await Devolver(produto, 2);
        Assert.Equal(20m, segunda.Valor);
        Assert.Equal(0m, segunda.AbatidoNoFiado);
    }

    [Fact]
    public async Task O_que_ja_foi_pago_volta_para_o_cliente()
    {
        AbrirCaixa();
        var (produto, conta) = await Venda(noFiado: 100m);
        conta.Receber(80m, default, false, FormaDeRecebimento.Pix, null, Guid.NewGuid(), DateTime.UtcNow);

        var devolucao = await Devolver(produto, 5);

        Assert.Equal(50m, devolucao.Valor);
        Assert.Equal(20m, devolucao.AbatidoNoFiado);
        Assert.Equal(0m, conta.Saldo);
        Assert.Equal(SituacaoDaContaAReceber.Paga, conta.Situacao);
    }

    [Fact]
    public async Task Venda_sem_fiado_continua_como_antes()
    {
        AbrirCaixa();
        var (produto, conta) = await Venda(noFiado: 100m);
        _contas.Dados.Remove(conta);

        var devolucao = await Devolver(produto, 3);

        Assert.Equal(30m, devolucao.Valor);
        Assert.Equal(0m, devolucao.AbatidoNoFiado);
    }

    [Fact]
    public async Task Dinheiro_devolvido_sai_do_caixa_como_sangria_so_no_que_passa_do_fiado()
    {
        var sessao = AbrirCaixa();
        var (produto, _) = await Venda(noFiado: 25m);

        var devolucao = await Devolver(produto, 3);

        var saida = Assert.Single(_pdv.Sangrias);
        Assert.Equal(5m, saida.Valor);   // 30 devolvidos, 25 ficaram na dívida
        Assert.Equal(sessao.Id, saida.SessaoDeCaixaId);
        Assert.Equal(devolucao.Id, saida.DevolucaoDeClienteId);
        Assert.Equal("Devolução da venda nº 41", saida.Motivo);
        Assert.Equal("Caixa 1", devolucao.SaiuDoCaixa);
    }

    [Fact]
    public async Task Sem_caixa_aberto_nao_devolve_em_dinheiro_e_nada_fica_gravado()
    {
        var (produto, conta) = await Venda(noFiado: 25m);

        var r = await Tentar(produto, 3);

        Assert.Equal(HttpStatusCode.Conflict, r.StatusCode);
        Assert.Contains("Abra o caixa para devolver em dinheiro", await r.Content.ReadAsStringAsync());
        Assert.Empty(_estoque.Devolucoes);
        Assert.Empty(_pdv.Sangrias);
        Assert.Equal(25m, conta.Saldo);
    }

    [Theory]
    [InlineData(FormaDeRessarcimento.Pix)]
    [InlineData(FormaDeRessarcimento.Troca)]
    [InlineData(FormaDeRessarcimento.Credito)]
    public async Task Fora_o_dinheiro_nada_sai_do_caixa(FormaDeRessarcimento forma)
    {
        var (produto, conta) = await Venda(noFiado: 100m);
        _contas.Dados.Remove(conta);

        var devolucao = await Devolver(produto, 3, forma);   // sem nenhum caixa aberto

        Assert.Empty(_pdv.Sangrias);
        Assert.Null(devolucao.SaiuDoCaixa);
    }

    [Fact]
    public async Task Com_dois_caixas_abertos_o_gerente_diz_de_qual_saiu()
    {
        AbrirCaixa(1);
        var segundo = AbrirCaixa(2);
        var (produto, conta) = await Venda(noFiado: 100m);
        _contas.Dados.Remove(conta);

        var semDizer = await Tentar(produto, 3);
        Assert.Equal(HttpStatusCode.BadRequest, semDizer.StatusCode);
        Assert.Contains("diga de qual o dinheiro saiu", await semDizer.Content.ReadAsStringAsync());
        Assert.Equal(HttpStatusCode.Conflict, (await Tentar(produto, 3, caixaId: 9)).StatusCode);
        Assert.Empty(_estoque.Devolucoes);

        var r = await Tentar(produto, 3, caixaId: 2);

        Assert.True(r.IsSuccessStatusCode, await r.Content.ReadAsStringAsync());
        Assert.Equal(segundo.Id, Assert.Single(_pdv.Sangrias).SessaoDeCaixaId);
    }

    [Fact]
    public async Task Gaveta_sem_dinheiro_suficiente_recusa_e_nada_fica_gravado()
    {
        AbrirCaixa(troco: 10m);
        var (produto, conta) = await Venda(noFiado: 100m);
        _contas.Dados.Remove(conta);

        var r = await Tentar(produto, 3);

        Assert.Equal(HttpStatusCode.Conflict, r.StatusCode);
        Assert.Contains("Só há R$ 10,00 em dinheiro no Caixa 1", await r.Content.ReadAsStringAsync());
        Assert.Empty(_estoque.Devolucoes);
        Assert.Empty(_pdv.Sangrias);
    }

    [Fact]
    public async Task A_lista_de_caixas_da_devolucao_existe_para_a_gestao()
    {
        AbrirCaixa(2);

        var caixas = await _gestao.GetFromJsonAsync<List<CaixaAbertoDto>>("/api/estoque/devolucoes/caixas");

        Assert.Equal("Caixa 2", Assert.Single(caixas!).Caixa);
    }

    [Fact]
    public async Task A_tela_recebe_quanto_a_venda_ainda_deve_no_fiado()
    {
        var (_, conta) = await Venda(noFiado: 60m);
        _estoque.VendasPorNumero[41] = new VendaParaDevolucaoDto(_venda, 41, SituacaoDaVenda.Finalizada, DateTime.UtcNow,
            100m, []);
        conta.Receber(15m, default, false, FormaDeRecebimento.Pix, null, Guid.NewGuid(), DateTime.UtcNow);

        var venda = await _gestao.GetFromJsonAsync<VendaDaTela>("/api/estoque/vendas/41");

        Assert.Equal(45m, venda!.FiadoEmAberto);
    }

    private sealed record VendaDaTela(long Numero, decimal FiadoEmAberto);
}
