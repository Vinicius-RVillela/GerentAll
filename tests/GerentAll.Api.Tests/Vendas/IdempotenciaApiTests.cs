using System.Net;
using System.Net.Http.Json;
using GerentAll.Api.Tests.Categorias;
using GerentAll.Api.Tests.Clientes;
using GerentAll.Api.Tests.Estoque;
using GerentAll.Api.Tests.Fornecedores;
using GerentAll.Api.Tests.Produtos;
using GerentAll.Application.Categorias;
using GerentAll.Application.Clientes;
using GerentAll.Application.Estoque;
using GerentAll.Application.Fornecedores;
using GerentAll.Application.Lojas;
using GerentAll.Application.Produtos;
using GerentAll.Application.Vendas;
using GerentAll.Domain.Entities;
using GerentAll.Domain.Enums;
using GerentAll.Domain.Estoque;
using GerentAll.Domain.Vendas;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.AspNetCore.TestHost;
using Microsoft.Extensions.DependencyInjection;

namespace GerentAll.Api.Tests.Vendas;

/// <summary>RN-6.6: reenviar a mesma venda (a API caiu no meio) nunca a duplica.</summary>
public class IdempotenciaApiTests : IDisposable
{
    private readonly ApiFactory _factory = new();
    private readonly WebApplicationFactory<Program> _app;
    private readonly HttpClient _gestao;
    private readonly HttpClient _caixa;
    private readonly EstoqueRepositorioEmMemoria _estoque = new();
    private readonly PdvRepositorioEmMemoria _pdv;

    public IdempotenciaApiTests()
    {
        _pdv = new PdvRepositorioEmMemoria(_estoque);
        _app = _factory.WithWebHostBuilder(b => b.ConfigureTestServices(s =>
        {
            s.AddSingleton<IProdutoRepositorio, ProdutoRepositorioEmMemoria>();
            s.AddSingleton<ICategoriaRepositorio, CategoriaRepositorioEmMemoria>();
            s.AddSingleton<IFornecedorRepositorio, FornecedorRepositorioEmMemoria>();
            s.AddSingleton<ILojaRepositorio, LojaRepositorioEmMemoria>();
            s.AddSingleton<IClienteRepositorio, ClienteRepositorioEmMemoria>();
            s.AddSingleton<IEstoqueRepositorio>(_estoque);
            s.AddSingleton<IPdvRepositorio>(_pdv);
        }));
        _gestao = _app.CreateClient();
        _gestao.DefaultRequestHeaders.Authorization = ApiFactory.CabecalhoDeAdmin(_app.Services);
        _caixa = _app.CreateClient();
        _caixa.DefaultRequestHeaders.Authorization = ApiFactory.Cabecalho(_app.Services,
            new Usuario("Operadora do caixa", "caixa@teste.local", "hash-qualquer", Perfil.Operador));
    }

    public void Dispose()
    {
        _gestao.Dispose();
        _caixa.Dispose();
        _factory.Dispose();
    }

    private static async Task<T> Ok<T>(Task<HttpResponseMessage> chamada)
    {
        var r = await chamada;
        Assert.True(r.IsSuccessStatusCode, await r.Content.ReadAsStringAsync());
        return (await r.Content.ReadFromJsonAsync<T>())!;
    }

    private async Task<ProdutoDto> Cafe(decimal estoque = 10)
    {
        var p = await Ok<ProdutoDto>(_gestao.PostAsJsonAsync("/api/produtos",
            new SalvarProdutoRequest("Café 500g", Unidade.UN, 20m, 10m)));
        await Ok<MovimentacaoDto>(_gestao.PostAsJsonAsync($"/api/estoque/{p.Id}/entrada", new EntradaRequest(estoque)));
        return p;
    }

    private Task<SessaoDeCaixaDto> Abrir() =>
        Ok<SessaoDeCaixaDto>(_caixa.PostAsJsonAsync("/api/pdv/caixa/abrir", new AbrirCaixaRequest(100m)));

    private static NovaVendaRequest Venda(Guid produto, decimal quantidade, decimal pago, Guid? chave,
        string? autorizacao = null, decimal desconto = 0m) =>
        new(null, [new ItemDaVendaRequest(produto, quantidade)], [new PagamentoRequest(FormaDePagamento.Pix, pago)],
            autorizacao, desconto, chave);

    private async Task<decimal> Saldo(ProdutoDto produto) =>
        (await Ok<ProdutoDoPdvDto>(_caixa.GetAsync($"/api/pdv/produtos/{produto.Codigo}"))).Saldo;

    [Fact]
    public async Task Reenviar_a_mesma_venda_devolve_a_gravada_e_o_estoque_sai_uma_vez()
    {
        var cafe = await Cafe();
        await Abrir();
        var chave = Guid.NewGuid();

        var primeira = await Ok<VendaFinalizadaDto>(_caixa.PostAsJsonAsync("/api/pdv/vendas", Venda(cafe.Id, 2, 40m, chave)));
        var reenvio = await Ok<VendaFinalizadaDto>(_caixa.PostAsJsonAsync("/api/pdv/vendas", Venda(cafe.Id, 2, 40m, chave)));

        Assert.Equal(primeira, reenvio);
        Assert.Single(_pdv.Vendas);
        Assert.Equal(8m, await Saldo(cafe));
    }

    [Fact]
    public async Task Reenvio_chega_mesmo_com_o_caixa_ja_fechado_e_a_autorizacao_vencida()
    {
        var cafe = await Cafe();
        await Abrir();
        var chave = Guid.NewGuid();
        var primeira = await Ok<VendaFinalizadaDto>(_caixa.PostAsJsonAsync("/api/pdv/vendas", Venda(cafe.Id, 1, 20m, chave)));
        await Ok<FechamentoDeCaixaDto>(_caixa.PostAsJsonAsync("/api/pdv/caixa/fechar", new FecharCaixaRequest(100m)));

        // Sem turno aberto e com um token que não vale: é a venda que já existe, não 409 nem 400.
        var reenvio = await Ok<VendaFinalizadaDto>(_caixa.PostAsJsonAsync("/api/pdv/vendas",
            Venda(cafe.Id, 1, 20m, chave, "TOKEN-QUE-VENCEU")));

        Assert.Equal(primeira, reenvio);
        Assert.Single(_pdv.Vendas);
    }

    [Fact]
    public async Task Mesma_chave_com_outro_conteudo_e_recusada()
    {
        var cafe = await Cafe();
        await Abrir();
        var chave = Guid.NewGuid();
        await Ok<VendaFinalizadaDto>(_caixa.PostAsJsonAsync("/api/pdv/vendas", Venda(cafe.Id, 1, 20m, chave)));

        var outraQuantidade = await _caixa.PostAsJsonAsync("/api/pdv/vendas", Venda(cafe.Id, 2, 40m, chave));
        var outroPagamento = await _caixa.PostAsJsonAsync("/api/pdv/vendas", new NovaVendaRequest(null,
            [new ItemDaVendaRequest(cafe.Id, 1)], [new PagamentoRequest(FormaDePagamento.Dinheiro, 20m)], null, 0m, chave));

        Assert.Equal(HttpStatusCode.Conflict, outraQuantidade.StatusCode);
        Assert.Equal(HttpStatusCode.Conflict, outroPagamento.StatusCode);
        Assert.Contains("outra venda", (await outraQuantidade.Content.ReadFromJsonAsync<ProblemDetails>())!.Detail);
        Assert.Single(_pdv.Vendas);
    }

    [Fact]
    public async Task Chave_de_outro_operador_nao_devolve_a_venda_dele()
    {
        var cafe = await Cafe();
        await Abrir();
        var chave = Guid.NewGuid();
        await Ok<VendaFinalizadaDto>(_caixa.PostAsJsonAsync("/api/pdv/vendas", Venda(cafe.Id, 1, 20m, chave)));
        using var outro = _app.CreateClient();
        outro.DefaultRequestHeaders.Authorization = ApiFactory.Cabecalho(_app.Services,
            new Usuario("Outro operador", "outro@teste.local", "hash-qualquer", Perfil.Operador));

        var resposta = await outro.PostAsJsonAsync("/api/pdv/vendas", Venda(cafe.Id, 1, 20m, chave));

        Assert.Equal(HttpStatusCode.Conflict, resposta.StatusCode);
    }

    [Fact]
    public async Task Venda_sem_chave_continua_como_antes_e_duas_iguais_sao_duas_vendas()
    {
        var cafe = await Cafe();
        await Abrir();

        await Ok<VendaFinalizadaDto>(_caixa.PostAsJsonAsync("/api/pdv/vendas", Venda(cafe.Id, 1, 20m, null)));
        await Ok<VendaFinalizadaDto>(_caixa.PostAsJsonAsync("/api/pdv/vendas", Venda(cafe.Id, 1, 20m, null)));

        Assert.Equal(2, _pdv.Vendas.Count);
    }

    [Fact]
    public async Task Venda_recusada_nao_consome_a_chave()
    {
        var cafe = await Cafe(estoque: 1);
        await Abrir();
        var chave = Guid.NewGuid();

        var semEstoque = await _caixa.PostAsJsonAsync("/api/pdv/vendas", Venda(cafe.Id, 5, 100m, chave));
        Assert.False(semEstoque.IsSuccessStatusCode);

        // A mesma chave, agora com o que o estoque aguenta: é uma venda nova (o conteúdo é outro, mas a primeira não gravou).
        var certa = await Ok<VendaFinalizadaDto>(_caixa.PostAsJsonAsync("/api/pdv/vendas", Venda(cafe.Id, 1, 20m, chave)));
        Assert.Equal(20m, certa.Total);
    }

    [Fact]
    public async Task Sangria_e_suprimento_reenviados_nao_duplicam()
    {
        await Abrir();
        var chaveSangria = Guid.NewGuid();
        var chaveSuprimento = Guid.NewGuid();

        var s1 = await Ok<SangriaDto>(_caixa.PostAsJsonAsync("/api/pdv/caixa/sangrias",
            new RegistrarSangriaRequest(30m, "Depósito no banco", chaveSangria)));
        var s2 = await Ok<SangriaDto>(_caixa.PostAsJsonAsync("/api/pdv/caixa/sangrias",
            new RegistrarSangriaRequest(30m, " Depósito no banco ", chaveSangria)));
        var u1 = await Ok<SuprimentoDto>(_caixa.PostAsJsonAsync("/api/pdv/caixa/suprimentos",
            new RegistrarSuprimentoRequest(50m, "Troco", chaveSuprimento)));
        var u2 = await Ok<SuprimentoDto>(_caixa.PostAsJsonAsync("/api/pdv/caixa/suprimentos",
            new RegistrarSuprimentoRequest(50m, "Troco", chaveSuprimento)));

        Assert.Equal(s1, s2);
        Assert.Equal(u1, u2);
        Assert.Single(_pdv.Sangrias);
        Assert.Single(_pdv.Suprimentos);

        // Mesma chave, outro valor: 409.
        Assert.Equal(HttpStatusCode.Conflict, (await _caixa.PostAsJsonAsync("/api/pdv/caixa/sangrias",
            new RegistrarSangriaRequest(31m, "Depósito no banco", chaveSangria))).StatusCode);
        Assert.Equal(HttpStatusCode.Conflict, (await _caixa.PostAsJsonAsync("/api/pdv/caixa/suprimentos",
            new RegistrarSuprimentoRequest(51m, "Troco", chaveSuprimento))).StatusCode);
    }
}

public class AutorizacoesDeDescontoTests
{
    private sealed class Relogio(DateTimeOffset agora) : TimeProvider
    {
        public DateTimeOffset Agora { get; set; } = agora;
        public override DateTimeOffset GetUtcNow() => Agora;
    }

    private static readonly byte[] Chave = System.Text.Encoding.UTF8.GetBytes("chave-so-para-os-testes-0123456789-abcdef");
    private static readonly DateTimeOffset Inicio = new(2026, 12, 3, 15, 0, 0, TimeSpan.Zero);

    [Fact]
    public void Vale_em_outra_instancia_com_a_mesma_chave_e_nao_com_outra_chave()
    {
        var gerente = Guid.NewGuid();
        var principal = new AutorizacoesDeDesconto(new Relogio(Inicio), Chave);
        var reserva = new AutorizacoesDeDesconto(new Relogio(Inicio), Chave);
        var estranha = new AutorizacoesDeDesconto(new Relogio(Inicio), System.Text.Encoding.UTF8.GetBytes("outra-chave-0123456789-0123456789"));

        var (token, expira) = principal.Emitir(gerente);

        Assert.Equal(gerente, reserva.Conferir(token));
        Assert.Equal(Inicio + AutorizacoesDeDesconto.Validade, expira);
        Assert.Null(estranha.Conferir(token));
    }

    [Fact]
    public void Vence_na_hora_certa_e_nao_aceita_texto_adulterado()
    {
        var relogio = new Relogio(Inicio);
        var autorizacoes = new AutorizacoesDeDesconto(relogio, Chave);
        var gerente = Guid.NewGuid();
        var (token, _) = autorizacoes.Emitir(gerente);

        relogio.Agora = Inicio + AutorizacoesDeDesconto.Validade - TimeSpan.FromSeconds(1);
        Assert.Equal(gerente, autorizacoes.Conferir(token));
        relogio.Agora = Inicio + AutorizacoesDeDesconto.Validade;
        Assert.Null(autorizacoes.Conferir(token));

        relogio.Agora = Inicio;
        var partes = token.Split('.');
        var outroGerente = $"{Guid.NewGuid():N}.{partes[1]}.{partes[2]}";                       // troca o gerente
        var maisTempo = $"{partes[0]}.{long.Parse(partes[1]) + 86_400}.{partes[2]}";              // estica a validade
        var semAssinatura = $"{partes[0]}.{partes[1]}.";
        foreach (var ruim in new string?[] { null, "", "   ", "TOKEN-INVENTADO", outroGerente, maisTempo, semAssinatura, token + "x", "a.b.c" })
            Assert.Null(autorizacoes.Conferir(ruim));
        Assert.Equal(gerente, autorizacoes.Conferir($"  {token}  "));
    }
}
