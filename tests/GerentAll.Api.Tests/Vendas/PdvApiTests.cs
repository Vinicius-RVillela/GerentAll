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

public class PdvApiTests : IDisposable
{
    private const string EanLeite = "7891000100103";

    private readonly ApiFactory _factory = new();
    private readonly WebApplicationFactory<Program> _app;
    private readonly HttpClient _gestao;
    private readonly HttpClient _caixa;
    private readonly EstoqueRepositorioEmMemoria _estoque = new();
    private readonly PdvRepositorioEmMemoria _pdv;

    public PdvApiTests()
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
        // O caixa é um Operador: o perfil que só consulta no resto do programa.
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

    private async Task<T> Ok<T>(Task<HttpResponseMessage> chamada)
    {
        var r = await chamada;
        Assert.True(r.IsSuccessStatusCode, await r.Content.ReadAsStringAsync());
        return (await r.Content.ReadFromJsonAsync<T>())!;
    }

    private static async Task<string?> Detalhe(HttpResponseMessage r) =>
        (await r.Content.ReadFromJsonAsync<ProblemDetails>())?.Detail;

    private async Task<ProdutoDto> Produto(string nome, Unidade unidade, decimal preco, decimal estoque,
        string? ean = null)
    {
        var p = await Ok<ProdutoDto>(_gestao.PostAsJsonAsync("/api/produtos",
            new SalvarProdutoRequest(nome, unidade, preco, preco / 2, ean)));
        if (estoque > 0)
            await Ok<MovimentacaoDto>(_gestao.PostAsJsonAsync($"/api/estoque/{p.Id}/entrada", new EntradaRequest(estoque)));
        return p;
    }

    private Task<ClienteDto> Cliente(string nome, string? cpf, decimal desconto, bool bloqueado = false) =>
        Ok<ClienteDto>(_gestao.PostAsJsonAsync("/api/clientes", new SalvarClienteRequest(nome, cpf,
            new EnderecoDto("01001000", "Praça da Sé", "100", null, "Sé", "São Paulo", "SP"),
            bloqueado, bloqueado ? "Conta em aberto" : null, desconto)));

    [Fact]
    public async Task Venda_completa_do_operador_com_cliente_desconto_e_troco()
    {
        var leite = await Produto("Leite integral 1L", Unidade.UN, 5.99m, 24, EanLeite);
        var queijo = await Produto("Queijo minas", Unidade.KG, 49.90m, 3);
        var maria = await Cliente("Maria da Silva", "529.982.247-25", 10);

        // Caixa fechado: não vende.
        Assert.Equal(HttpStatusCode.NoContent, (await _caixa.GetAsync("/api/pdv/caixa")).StatusCode);
        var fechado = await _caixa.PostAsJsonAsync("/api/pdv/vendas", new NovaVendaRequest(null,
            [new ItemDaVendaRequest(leite.Id, 1)], [new PagamentoRequest(FormaDePagamento.Pix, 5.99m)]));
        Assert.Equal(HttpStatusCode.Conflict, fechado.StatusCode);

        var sessao = await Ok<SessaoDeCaixaDto>(_caixa.PostAsJsonAsync("/api/pdv/caixa/abrir", new AbrirCaixaRequest(100)));
        Assert.Equal(("Caixa 1", 100m, 0), (sessao.Caixa, sessao.ValorAbertura, sessao.Vendas));

        // Produto pelo código de barras e pelo código interno.
        var lido = await Ok<ProdutoDoPdvDto>(_caixa.GetAsync($"/api/pdv/produtos/{EanLeite}"));
        Assert.Equal((leite.Id, 5.99m, 24m), (lido.Id, lido.Preco, lido.Saldo));
        Assert.Equal(queijo.Id, (await Ok<ProdutoDoPdvDto>(_caixa.GetAsync($"/api/pdv/produtos/{queijo.Codigo}"))).Id);
        Assert.Equal(leite.Id, Assert.Single(await Ok<List<ProdutoDoPdvDto>>(_caixa.GetAsync("/api/pdv/produtos?busca=leite"))).Id);

        // Cliente pelo código e pelo CPF: o caixa vê o CPF mascarado.
        var peloCodigo = await Ok<ClienteDoPdvDto>(_caixa.PostAsJsonAsync("/api/pdv/cliente",
            new ClienteDoPdvRequest(maria.Codigo.ToLowerInvariant(), null)));
        var peloCpf = await Ok<ClienteDoPdvDto>(_caixa.PostAsJsonAsync("/api/pdv/cliente",
            new ClienteDoPdvRequest(null, "52998224725")));
        Assert.Equal(maria.Id, peloCodigo.Id);
        Assert.Equal(maria.Id, peloCpf.Id);
        Assert.Equal("***.982.247-**", peloCpf.Cpf);
        Assert.Equal(10, peloCpf.DescontoPercentual);

        // 2 leites (passados em duas vezes) + 0,355 kg de queijo; paga 20 no Pix e 50 em dinheiro.
        var venda = await Ok<VendaFinalizadaDto>(_caixa.PostAsJsonAsync("/api/pdv/vendas", new NovaVendaRequest(maria.Id,
            [new ItemDaVendaRequest(leite.Id, 1), new ItemDaVendaRequest(queijo.Id, 0.355m), new ItemDaVendaRequest(leite.Id, 1)],
            [new PagamentoRequest(FormaDePagamento.Pix, 20m), new PagamentoRequest(FormaDePagamento.Dinheiro, 50m)])));

        // 11,98 + 17,71 = 29,69; 10% = 2,97; total 26,72; o Pix paga 20 e o dinheiro, 6,72.
        Assert.Equal((1L, 29.69m, 2.97m, 26.72m, 43.28m, "Maria da Silva"),
            (venda.Numero, venda.Subtotal, venda.Desconto, venda.Total, venda.Troco, venda.Cliente));
        Assert.Equal(22m, await _estoque.SaldoAsync(leite.Id, default));
        Assert.Equal(2.645m, await _estoque.SaldoAsync(queijo.Id, default));
        Assert.All(_estoque.Movimentacoes.Where(m => m.Tipo == TipoDeMovimentacao.Venda), m => Assert.Equal(venda.Id, m.VendaId));

        var aberto = await Ok<SessaoDeCaixaDto>(_caixa.GetAsync("/api/pdv/caixa"));
        Assert.Equal((1, 26.72m), (aberto.Vendas, aberto.TotalVendido));

        // Relatório do turno ao sair do caixa (o caixa continua aberto).
        _pdv.NomeDoCliente = id => id == maria.Id ? maria.Nome : null;
        var relatorio = await Ok<RelatorioDoTurnoDto>(_caixa.GetAsync("/api/pdv/caixa/relatorio"));
        Assert.Equal((1, 26.72m, 2.97m, 106.72m), (relatorio.Vendas, relatorio.TotalVendido,
            relatorio.TotalDeDescontos, relatorio.DinheiroEsperado));
        var linha = Assert.Single(relatorio.Lista);
        Assert.Equal((1L, "Maria da Silva", 2, 26.72m, "Dinheiro, Pix"),
            (linha.Numero, linha.Cliente, linha.Produtos, linha.Total, linha.Formas));

        // Fecha contando R$ 2,00 a menos que o esperado (100 de troco + 6,72 das vendas).
        var fechamento = await Ok<FechamentoDeCaixaDto>(_caixa.PostAsJsonAsync("/api/pdv/caixa/fechar",
            new FecharCaixaRequest(104.72m)));
        Assert.Equal((106.72m, -2m, 1, 26.72m), (fechamento.DinheiroEsperado, fechamento.Diferenca,
            fechamento.Vendas, fechamento.TotalVendido));
        Assert.Equal([new TotalPorFormaDto(FormaDePagamento.Dinheiro, 6.72m), new TotalPorFormaDto(FormaDePagamento.Pix, 20m)],
            fechamento.PorForma);
        Assert.Equal(HttpStatusCode.NoContent, (await _caixa.GetAsync("/api/pdv/caixa")).StatusCode);
        Assert.Equal(HttpStatusCode.Conflict, (await _caixa.GetAsync("/api/pdv/caixa/relatorio")).StatusCode);
    }

    [Fact]
    public async Task Sem_estoque_pagamento_curto_e_caixa_aberto_duas_vezes_dao_erro_claro()
    {
        var cafe = await Produto("Café 500g", Unidade.UN, 15m, 2);
        await Ok<SessaoDeCaixaDto>(_caixa.PostAsJsonAsync("/api/pdv/caixa/abrir", new AbrirCaixaRequest(0)));

        var deNovo = await _gestao.PostAsJsonAsync("/api/pdv/caixa/abrir", new AbrirCaixaRequest(50));
        Assert.Equal(HttpStatusCode.Conflict, deNovo.StatusCode);
        Assert.Equal("O Caixa 1 já está aberto.", await Detalhe(deNovo));

        var semEstoque = await _caixa.PostAsJsonAsync("/api/pdv/vendas", new NovaVendaRequest(null,
            [new ItemDaVendaRequest(cafe.Id, 3)], [new PagamentoRequest(FormaDePagamento.Dinheiro, 50m)]));
        Assert.Equal(HttpStatusCode.BadRequest, semEstoque.StatusCode);
        Assert.StartsWith("Café 500g: só tem 2 UN no estoque.", await Detalhe(semEstoque));

        var curto = await _caixa.PostAsJsonAsync("/api/pdv/vendas", new NovaVendaRequest(null,
            [new ItemDaVendaRequest(cafe.Id, 2)], [new PagamentoRequest(FormaDePagamento.Dinheiro, 20m)]));
        Assert.Equal("Falta receber R$ 10,00.", await Detalhe(curto));

        // Nada saiu do estoque nas tentativas que falharam.
        Assert.Equal(2m, await _estoque.SaldoAsync(cafe.Id, default));
        Assert.Empty(_pdv.Vendas);
    }

    [Fact]
    public async Task Codigos_errados_dizem_o_que_digitar()
    {
        var invalido = await _caixa.GetAsync("/api/pdv/produtos/7891000100104");
        Assert.Equal(HttpStatusCode.BadRequest, invalido.StatusCode);
        Assert.Equal("Código de barras inválido: confira os números.", await Detalhe(invalido));
        Assert.Equal(HttpStatusCode.NotFound, (await _caixa.GetAsync("/api/pdv/produtos/999")).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await _caixa.GetAsync("/api/pdv/produtos/abc")).StatusCode);

        var cpf = await _caixa.PostAsJsonAsync("/api/pdv/cliente", new ClienteDoPdvRequest(null, "111.111.111-11"));
        Assert.Equal("CPF inválido: confira os números.", await Detalhe(cpf));
        var codigo = await _caixa.PostAsJsonAsync("/api/pdv/cliente", new ClienteDoPdvRequest("ZZZZ", null));
        Assert.Equal(HttpStatusCode.NotFound, codigo.StatusCode);
        Assert.Equal("Nenhum cliente com o código ZZZZ.", await Detalhe(codigo));
    }

    [Fact]
    public async Task Celular_como_pistola_manda_o_codigo_para_o_caixa_aberto()
    {
        await Produto("Leite integral 1L", Unidade.UN, 5.99m, 24, EanLeite);

        // Caixa fechado: o celular fica sabendo, e nada vai para a fila.
        var fechado = await _caixa.PostAsJsonAsync("/api/pdv/leitor", new LeituraDoCelularRequest(EanLeite));
        Assert.Equal(HttpStatusCode.Conflict, fechado.StatusCode);
        Assert.Equal("Abra o Caixa 1 no computador antes de ler pelo celular.", await Detalhe(fechado));

        await Ok<SessaoDeCaixaDto>(_caixa.PostAsJsonAsync("/api/pdv/caixa/abrir", new AbrirCaixaRequest(50)));
        // O PDV abre e pega o número da última leitura (não repete as antigas).
        var inicio = await Ok<LeiturasDoCelularDto>(_caixa.GetAsync("/api/pdv/leitor?depois=-1"));
        Assert.Empty(inicio.Codigos);

        // Código errado volta para o celular.
        var errado = await _caixa.PostAsJsonAsync("/api/pdv/leitor", new LeituraDoCelularRequest("999"));
        Assert.Equal(HttpStatusCode.NotFound, errado.StatusCode);

        // O PDV já está esperando quando o celular lê.
        var esperando = _caixa.GetAsync($"/api/pdv/leitor?depois={inicio.Ultima}");
        var enviada = await Ok<LeituraEnviadaDto>(_caixa.PostAsJsonAsync("/api/pdv/leitor",
            new LeituraDoCelularRequest($" {EanLeite} ")));
        Assert.Equal(("Caixa 1", "Leite integral 1L", 5.99m), (enviada.Caixa, enviada.Produto, enviada.Preco));
        var recebidas = await Ok<LeiturasDoCelularDto>(esperando);
        Assert.Equal([EanLeite], recebidas.Codigos);

        // Duas leituras seguidas chegam juntas e na ordem; depois disso, nada repetido.
        await Ok<LeituraEnviadaDto>(_caixa.PostAsJsonAsync("/api/pdv/leitor", new LeituraDoCelularRequest(EanLeite)));
        await Ok<LeituraEnviadaDto>(_caixa.PostAsJsonAsync("/api/pdv/leitor", new LeituraDoCelularRequest("1")));
        var duas = await Ok<LeiturasDoCelularDto>(_caixa.GetAsync($"/api/pdv/leitor?depois={recebidas.Ultima}"));
        Assert.Equal([EanLeite, "1"], duas.Codigos);
    }

    [Fact]
    public async Task Leitor_do_celular_descarta_codigo_velho_e_espera_novo()
    {
        var relogio = new RelogioDeTeste(new DateTimeOffset(2026, 12, 12, 15, 0, 0, TimeSpan.Zero));
        var leitor = new LeitorDoCelular(relogio);
        leitor.Enviar("7891000100103");
        relogio.Avancar(LeitorDoCelular.Validade + TimeSpan.FromSeconds(1));
        var velha = leitor.EsperarAsync(0, TimeSpan.FromSeconds(10), CancellationToken.None);
        Assert.False(velha.IsCompleted);     // o código velho não conta: fica esperando
        leitor.Enviar("1");
        Assert.Equal(["1"], (await velha).Codigos);

        // Sem leitura nenhuma, desiste no fim da espera e devolve vazio.
        var vazia = leitor.EsperarAsync(2, TimeSpan.FromSeconds(10), CancellationToken.None);
        relogio.Avancar(TimeSpan.FromSeconds(11));
        Assert.Empty((await vazia).Codigos);

        for (var i = 0; i < LeitorDoCelular.Maximo + 10; i++)
            leitor.Enviar("1");
        Assert.Equal(LeitorDoCelular.Maximo, (await leitor.EsperarAsync(0, TimeSpan.Zero, CancellationToken.None)).Codigos.Count);
    }

    /// <summary>
    /// Relógio que só anda quando o teste manda (inclusive os timers da espera).
    /// O WaitAsync descarta o timer na thread que completou a espera, que pode ser
    /// outra (a continuação roda assíncrona): por isso a lista tem trava, e os
    /// timers vencidos rodam fora dela.
    /// </summary>
    private sealed class RelogioDeTeste(DateTimeOffset agora) : TimeProvider
    {
        private readonly object _trava = new();
        private readonly List<(DateTimeOffset Quando, TimerCallback Acao, object? Estado)> _timers = [];
        private DateTimeOffset _agora = agora;

        public override DateTimeOffset GetUtcNow()
        {
            lock (_trava)
                return _agora;
        }

        public void Avancar(TimeSpan quanto)
        {
            List<(DateTimeOffset Quando, TimerCallback Acao, object? Estado)> vencidos;
            lock (_trava)
            {
                _agora += quanto;
                vencidos = _timers.Where(t => t.Quando <= _agora).ToList();
                foreach (var t in vencidos)
                    _timers.Remove(t);
            }
            foreach (var t in vencidos)
                t.Acao(t.Estado);
        }

        public override ITimer CreateTimer(TimerCallback callback, object? state, TimeSpan dueTime, TimeSpan period)
        {
            (DateTimeOffset, TimerCallback, object?) item;
            lock (_trava)
            {
                item = (_agora + dueTime, callback, state);
                _timers.Add(item);
            }
            return new Timer(() =>
            {
                lock (_trava)
                    _timers.Remove(item);
            });
        }

        private sealed class Timer(Action parar) : ITimer
        {
            public bool Change(TimeSpan dueTime, TimeSpan period) => true;
            public void Dispose() => parar();
            public ValueTask DisposeAsync()
            {
                parar();
                return ValueTask.CompletedTask;
            }
        }
    }

    [Fact]
    public async Task Sem_login_nao_entra_no_caixa()
    {
        using var anonimo = _app.CreateClient();
        Assert.Equal(HttpStatusCode.Unauthorized, (await anonimo.GetAsync("/api/pdv/caixa")).StatusCode);
        Assert.Equal(HttpStatusCode.Unauthorized,
            (await anonimo.PostAsJsonAsync("/api/pdv/caixa/sangrias", new RegistrarSangriaRequest(10m, "Teste"))).StatusCode);
        Assert.Equal(HttpStatusCode.Unauthorized,
            (await anonimo.PostAsJsonAsync("/api/pdv/cliente", new ClienteDoPdvRequest("K7QM", null))).StatusCode);
        Assert.Equal(HttpStatusCode.Unauthorized,
            (await anonimo.PostAsJsonAsync("/api/pdv/leitor", new LeituraDoCelularRequest("1"))).StatusCode);
        Assert.Equal(HttpStatusCode.Unauthorized, (await anonimo.GetAsync("/api/pdv/leitor?depois=0")).StatusCode);
    }

    [Fact]
    public async Task Sangria_desconta_do_dinheiro_da_gaveta_e_bloqueia_acima_do_disponivel()
    {
        var cafe = await Produto("Café 500g", Unidade.UN, 20m, 10);

        // Caixa fechado: não faz sangria.
        var fechada = await _caixa.PostAsJsonAsync("/api/pdv/caixa/sangrias",
            new RegistrarSangriaRequest(10m, "Depósito"));
        Assert.Equal(HttpStatusCode.Conflict, fechada.StatusCode);

        var aberta = await Ok<SessaoDeCaixaDto>(_caixa.PostAsJsonAsync("/api/pdv/caixa/abrir", new AbrirCaixaRequest(100m)));
        Assert.Equal((0m, 100m), (aberta.TotalSangrias, aberta.DinheiroDisponivel));

        // Vende 1 café no Pix (20) e 1 café no Dinheiro (20) -> dinheiro na gaveta = 120.
        await Ok<VendaFinalizadaDto>(_caixa.PostAsJsonAsync("/api/pdv/vendas", new NovaVendaRequest(null,
            [new ItemDaVendaRequest(cafe.Id, 1)], [new PagamentoRequest(FormaDePagamento.Pix, 20m)])));
        await Ok<VendaFinalizadaDto>(_caixa.PostAsJsonAsync("/api/pdv/vendas", new NovaVendaRequest(null,
            [new ItemDaVendaRequest(cafe.Id, 1)], [new PagamentoRequest(FormaDePagamento.Dinheiro, 20m)])));

        // Tenta sangrar 125 (acima dos 120 disponíveis em dinheiro; os 20 do Pix não contam).
        var excesso = await _caixa.PostAsJsonAsync("/api/pdv/caixa/sangrias",
            new RegistrarSangriaRequest(125m, "Depósito bancário"));
        Assert.Equal(HttpStatusCode.BadRequest, excesso.StatusCode);
        Assert.Equal("Só há R$ 120,00 em dinheiro na gaveta.", await Detalhe(excesso));

        // Sangra R$ 50,00 -> sobra R$ 70,00 na gaveta.
        var sangria = await Ok<SangriaDto>(_caixa.PostAsJsonAsync("/api/pdv/caixa/sangrias",
            new RegistrarSangriaRequest(50m, "Depósito bancário")));
        Assert.Equal((50m, "Depósito bancário", "Operadora do caixa"),
            (sangria.Valor, sangria.Motivo, sangria.Usuario));

        var sessaoAtual = await Ok<SessaoDeCaixaDto>(_caixa.GetAsync("/api/pdv/caixa"));
        Assert.Equal((50m, 70m), (sessaoAtual.TotalSangrias, sessaoAtual.DinheiroDisponivel));

        var listaSangrias = await Ok<List<SangriaDto>>(_caixa.GetAsync("/api/pdv/caixa/sangrias"));
        Assert.Single(listaSangrias);

        var relatorio = await Ok<RelatorioDoTurnoDto>(_caixa.GetAsync("/api/pdv/caixa/relatorio"));
        Assert.Equal((50m, 70m), (relatorio.TotalSangrias, relatorio.DinheiroEsperado));
        Assert.Single(relatorio.Sangrias!);

        // Fecha contando R$ 70,00 exatos -> diferença zero.
        var fechamento = await Ok<FechamentoDeCaixaDto>(_caixa.PostAsJsonAsync("/api/pdv/caixa/fechar",
            new FecharCaixaRequest(70m)));
        Assert.Equal((70m, 0m, 50m), (fechamento.DinheiroEsperado, fechamento.Diferenca, fechamento.TotalSangrias));
    }

    [Fact]
    public async Task Suprimento_entra_na_gaveta_e_libera_sangria_maior()
    {
        var fechado = await _caixa.PostAsJsonAsync("/api/pdv/caixa/suprimentos",
            new RegistrarSuprimentoRequest(50m, "Reforço de troco"));
        Assert.Equal(HttpStatusCode.Conflict, fechado.StatusCode);

        await Ok<SessaoDeCaixaDto>(_caixa.PostAsJsonAsync("/api/pdv/caixa/abrir", new AbrirCaixaRequest(20m)));

        var semMotivo = await _caixa.PostAsJsonAsync("/api/pdv/caixa/suprimentos", new RegistrarSuprimentoRequest(50m, " "));
        Assert.Equal(HttpStatusCode.BadRequest, semMotivo.StatusCode);

        var suprimento = await Ok<SuprimentoDto>(_caixa.PostAsJsonAsync("/api/pdv/caixa/suprimentos",
            new RegistrarSuprimentoRequest(100m, "Reforço de troco")));
        Assert.Equal((100m, "Reforço de troco", "Operadora do caixa"), (suprimento.Valor, suprimento.Motivo, suprimento.Usuario));

        var sessao = await Ok<SessaoDeCaixaDto>(_caixa.GetAsync("/api/pdv/caixa"));
        Assert.Equal((100m, 120m), (sessao.TotalSuprimentos, sessao.DinheiroDisponivel));
        Assert.Single(await Ok<List<SuprimentoDto>>(_caixa.GetAsync("/api/pdv/caixa/suprimentos")));

        // Sem o suprimento só haveria 20 na gaveta.
        await Ok<SangriaDto>(_caixa.PostAsJsonAsync("/api/pdv/caixa/sangrias", new RegistrarSangriaRequest(90m, "Depósito")));

        var relatorio = await Ok<RelatorioDoTurnoDto>(_caixa.GetAsync("/api/pdv/caixa/relatorio"));
        Assert.Equal((100m, 90m, 30m), (relatorio.TotalSuprimentos, relatorio.TotalSangrias, relatorio.DinheiroEsperado));
        Assert.Single(relatorio.Suprimentos!);

        var fechamento = await Ok<FechamentoDeCaixaDto>(_caixa.PostAsJsonAsync("/api/pdv/caixa/fechar", new FecharCaixaRequest(30m)));
        Assert.Equal((30m, 0m, 100m), (fechamento.DinheiroEsperado, fechamento.Diferenca, fechamento.TotalSuprimentos));
    }

    private void CadastrarUsuario(string nome, string email, string senha, Perfil perfil)
    {
        var hash = _app.Services.GetRequiredService<GerentAll.Application.Autenticacao.IHasherDeSenha>().Gerar(senha);
        var repositorio = (GerentAll.Api.Tests.Autenticacao.UsuarioRepositorioEmMemoria)
            _app.Services.GetRequiredService<GerentAll.Application.Autenticacao.IUsuarioRepositorio>();
        repositorio.Adicionar(new Usuario(nome, email, hash, perfil));
    }

    [Fact]
    public async Task Desconto_no_item_so_com_a_senha_do_gerente()
    {
        CadastrarUsuario("Gerente Paulo", "paulo@teste.local", "senha-do-gerente", Perfil.Gerente);
        CadastrarUsuario("Outro Operador", "outro@teste.local", "senha-do-operador", Perfil.Operador);
        var cafe = await Produto("Café 500g", Unidade.UN, 20m, 10);
        var leite = await Produto("Leite 1L", Unidade.UN, 5m, 10);
        var maria = await Cliente("Maria da Silva", null, 10);
        await Ok<SessaoDeCaixaDto>(_caixa.PostAsJsonAsync("/api/pdv/caixa/abrir", new AbrirCaixaRequest(0m)));

        // Senha errada e operador não autorizam (400, não 401: o caixa continua logado).
        var errada = await _caixa.PostAsJsonAsync("/api/pdv/autorizacao-de-desconto",
            new AutorizarDescontoRequest("paulo@teste.local", "errada-errada"));
        Assert.Equal(HttpStatusCode.BadRequest, errada.StatusCode);
        var operador = await _caixa.PostAsJsonAsync("/api/pdv/autorizacao-de-desconto",
            new AutorizarDescontoRequest("outro@teste.local", "senha-do-operador"));
        Assert.Equal(HttpStatusCode.BadRequest, operador.StatusCode);
        Assert.Contains("não é gerente", await Detalhe(operador));

        // Desconto sem autorização (ou com token inventado) não fecha a venda.
        foreach (var token in new string?[] { null, "TOKEN-INVENTADO" })
        {
            var sem = await _caixa.PostAsJsonAsync("/api/pdv/vendas", new NovaVendaRequest(null,
                [new ItemDaVendaRequest(cafe.Id, 2, 5m)], [new PagamentoRequest(FormaDePagamento.Pix, 35m)], token));
            Assert.Equal(HttpStatusCode.BadRequest, sem.StatusCode);
            Assert.Contains("autorização do gerente", await Detalhe(sem));
        }

        var autorizacao = await Ok<AutorizacaoDeDescontoDto>(_caixa.PostAsJsonAsync("/api/pdv/autorizacao-de-desconto",
            new AutorizarDescontoRequest("paulo@teste.local", "senha-do-gerente")));
        Assert.Equal("Gerente Paulo", autorizacao.Gerente);

        // 2 cafés (40) com 5 de desconto = 35; 1 leite = 5; subtotal 40, 10% da Maria = 4; total 36.
        var venda = await Ok<VendaFinalizadaDto>(_caixa.PostAsJsonAsync("/api/pdv/vendas", new NovaVendaRequest(maria.Id,
            [new ItemDaVendaRequest(cafe.Id, 2, 5m), new ItemDaVendaRequest(leite.Id, 1)],
            [new PagamentoRequest(FormaDePagamento.Pix, 36m)], autorizacao.Token)));
        Assert.Equal((45m, 9m, 36m), (venda.Subtotal, venda.Desconto, venda.Total));

        var gravada = Assert.Single(_pdv.Vendas);
        var itemDoCafe = Assert.Single(gravada.Itens, i => i.ProdutoId == cafe.Id);
        Assert.Equal(5m, itemDoCafe.Desconto);
        Assert.NotNull(itemDoCafe.DescontoAutorizadoPor);

        var relatorio = await Ok<RelatorioDoTurnoDto>(_caixa.GetAsync("/api/pdv/caixa/relatorio"));
        Assert.Equal((36m, 9m), (relatorio.TotalVendido, relatorio.TotalDeDescontos));
        var linha = Assert.Single(relatorio.Lista);
        Assert.Equal((45m, 9m, 36m), (linha.Subtotal, linha.Desconto, linha.Total));
    }

    [Fact]
    public async Task Desconto_na_venda_toda_e_cupom_para_reimprimir()
    {
        CadastrarUsuario("Gerente Paulo", "paulo@teste.local", "senha-do-gerente", Perfil.Gerente);
        var cafe = await Produto("Café 500g", Unidade.UN, 20m, 10);
        var queijo = await Produto("Queijo minas", Unidade.KG, 50m, 5);
        await Ok<SessaoDeCaixaDto>(_caixa.PostAsJsonAsync("/api/pdv/caixa/abrir", new AbrirCaixaRequest(0m)));

        var sem = await _caixa.PostAsJsonAsync("/api/pdv/vendas", new NovaVendaRequest(null,
            [new ItemDaVendaRequest(cafe.Id, 1)], [new PagamentoRequest(FormaDePagamento.Pix, 17m)], null, 3m));
        Assert.Equal(HttpStatusCode.BadRequest, sem.StatusCode);

        var autorizacao = await Ok<AutorizacaoDeDescontoDto>(_caixa.PostAsJsonAsync("/api/pdv/autorizacao-de-desconto",
            new AutorizarDescontoRequest("paulo@teste.local", "senha-do-gerente")));

        // 2 cafés com 2,00 no item (38,00) + 0,5 kg de queijo (25,00) = 63,00; 3,00 na venda toda = 60,00.
        var venda = await Ok<VendaFinalizadaDto>(_caixa.PostAsJsonAsync("/api/pdv/vendas", new NovaVendaRequest(null,
            [new ItemDaVendaRequest(cafe.Id, 2, 2m), new ItemDaVendaRequest(queijo.Id, 0.5m)],
            [new PagamentoRequest(FormaDePagamento.Pix, 10m), new PagamentoRequest(FormaDePagamento.Dinheiro, 100m)],
            autorizacao.Token, 3m)));
        Assert.Equal((65m, 5m, 60m, 50m), (venda.Subtotal, venda.Desconto, venda.Total, venda.Troco));
        var gravada = Assert.Single(_pdv.Vendas);
        Assert.Equal((3m, 3m), (gravada.DescontoNaVenda, gravada.Desconto));
        Assert.NotNull(gravada.DescontoAutorizadoPor);

        var cupom = await Ok<CupomDaVendaDto>(_caixa.GetAsync($"/api/pdv/vendas/{venda.Numero}/cupom"));
        Assert.Equal((venda.Numero, "Operadora do caixa", 65m, 5m, 60m, 50m),
            (cupom.Numero, cupom.Operador, cupom.Subtotal, cupom.Desconto, cupom.Total, cupom.Troco));
        Assert.Equal([("Café 500g", 2m, 40m, 2m), ("Queijo minas", 0.5m, 25m, 0m)],
            cupom.Itens.Select(i => (i.Nome, i.Quantidade, i.Bruto, i.Desconto)));
        Assert.Equal([new PagamentoDoCupomDto(FormaDePagamento.Dinheiro, 100m), new PagamentoDoCupomDto(FormaDePagamento.Pix, 10m)],
            cupom.Pagamentos);

        Assert.Equal(HttpStatusCode.NotFound, (await _caixa.GetAsync("/api/pdv/vendas/999/cupom")).StatusCode);
    }
}
