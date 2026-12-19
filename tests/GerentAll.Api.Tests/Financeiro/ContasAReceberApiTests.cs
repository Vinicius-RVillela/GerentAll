using System.Net;
using System.Net.Http.Json;
using GerentAll.Api.Tests.Clientes;
using GerentAll.Api.Tests.Fornecedores;
using GerentAll.Application.Clientes;
using GerentAll.Application.Financeiro;
using GerentAll.Application.Lojas;
using GerentAll.Domain.Clientes;
using GerentAll.Domain.Enums;
using GerentAll.Domain.Entities;
using GerentAll.Domain.Financeiro;
using GerentAll.Domain.ValueObjects;
using Microsoft.AspNetCore.TestHost;
using Microsoft.Extensions.DependencyInjection;

namespace GerentAll.Api.Tests.Financeiro;

/// <summary>Fiado: crédito do cliente, simulação, recebimento com multa e juros, estorno e lançamento manual.</summary>
public class ContasAReceberApiTests : IDisposable
{
    private static readonly DateOnly Hoje = DateOnly.FromDateTime(TimeProvider.System.GetLocalNow().DateTime);
    private readonly ApiFactory _factory = new();
    private readonly HttpClient _gestao;
    private readonly HttpClient _caixa;
    private readonly ContaAReceberRepositorioEmMemoria _contas = new();
    private readonly ClienteRepositorioEmMemoria _clientes = new();
    private readonly Cliente _maria;

    public ContasAReceberApiTests()
    {
        _maria = new Cliente(CodigoDeCliente.Sortear(), "Maria",
            Endereco.Criar("01001-000", "Praça da Sé", "s/n", null, "Sé", "São Paulo", "SP"), DateTime.UtcNow);
        _maria.ConfigurarFiado(true, 500m, 30);
        _clientes.Dados.Add(_maria);
        var app = _factory.WithWebHostBuilder(b => b.ConfigureTestServices(s =>
        {
            s.AddSingleton<IContaAReceberRepositorio>(_contas);
            s.AddSingleton<IClienteRepositorio>(_clientes);
            // Sem isto a loja (multa, juros, tolerância) iria buscar no MariaDB, que o teste não tem.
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

    /// <summary>Uma venda de R$ 200 no fiado, <paramref name="diasDeAtraso"/> dias depois do vencimento.</summary>
    private ContaAReceber Fiado(int diasDeAtraso, decimal valor = 200m)
    {
        var conta = ContaAReceber.DeVendaFiado(_maria.Id, Guid.NewGuid(), 7, valor, Hoje.AddDays(-30 - diasDeAtraso), 30,
            Guid.NewGuid(), DateTime.UtcNow, null);
        _contas.Dados.Add(conta);
        return conta;
    }

    private static async Task<ContaAReceberDto> Conta(HttpResponseMessage r)
    {
        Assert.True(r.IsSuccessStatusCode, await r.Content.ReadAsStringAsync());
        return (await r.Content.ReadFromJsonAsync<ContaAReceberDto>())!;
    }

    [Fact]
    public async Task Cobranca_lista_so_quem_esta_vencido_com_o_total_de_hoje_e_a_mensagem()
    {
        Fiado(diasDeAtraso: 15);          // 200 + multa 4,00 + juros 1,00
        Fiado(diasDeAtraso: -5);          // ainda não venceu: fica de fora

        var cobranca = (await _gestao.GetFromJsonAsync<CobrancaDoFiadoDto>("/api/contas-a-receber/cobranca"))!;

        Assert.Equal((1, 205m), (cobranca.Clientes, cobranca.Total));
        var maria = Assert.Single(cobranca.Lista);
        Assert.Equal(("Maria", 1, 15, 200m, 5m), (maria.Cliente, maria.Contas, maria.MaiorAtraso, maria.Saldo, maria.Encargos));
        Assert.StartsWith("Olá, Maria!", maria.Mensagem);
        Assert.Contains("Conta nº", maria.Mensagem);
        Assert.Contains("R$", maria.Mensagem);
        Assert.Contains("205,00", maria.Mensagem);
    }

    [Fact]
    public async Task Cobranca_sem_ninguem_vencido_vem_vazia_e_o_caixa_nao_ve()
    {
        Fiado(diasDeAtraso: -5);

        var vazia = (await _gestao.GetFromJsonAsync<CobrancaDoFiadoDto>("/api/contas-a-receber/cobranca"))!;
        Assert.Equal((0, 0m), (vazia.Clientes, vazia.Total));
        Assert.Empty(vazia.Lista);

        Assert.Equal(HttpStatusCode.Forbidden, (await _caixa.GetAsync("/api/contas-a-receber/cobranca")).StatusCode);
    }

    [Fact]
    public async Task Credito_mostra_o_que_deve_e_o_que_ainda_cabe()
    {
        Fiado(diasDeAtraso: -10);   // ainda não venceu

        var credito = (await _gestao.GetFromJsonAsync<CreditoDoClienteDto>($"/api/contas-a-receber/credito/{_maria.Id}"))!;

        Assert.Equal((500m, 200m, 300m, 0m), (credito.Limite, credito.EmAberto, credito.Disponivel, credito.Vencido));
        Assert.True(credito.PodeComprar);
    }

    [Fact]
    public async Task Conta_vencida_alem_da_tolerancia_suspende_o_fiado_e_receber_reativa()
    {
        var conta = Fiado(diasDeAtraso: 15);

        var suspenso = (await _gestao.GetFromJsonAsync<CreditoDoClienteDto>($"/api/contas-a-receber/credito/{_maria.Id}"))!;
        Assert.False(suspenso.PodeComprar);
        Assert.Contains("suspenso", suspenso.Motivo);
        Assert.Equal(200m, suspenso.Vencido);

        await Conta(await _gestao.PostAsJsonAsync($"/api/contas-a-receber/{conta.Id}/recebimentos",
            new ReceberRequest(200m, FormaDeRecebimento.Pix)));
        var livre = (await _gestao.GetFromJsonAsync<CreditoDoClienteDto>($"/api/contas-a-receber/credito/{_maria.Id}"))!;
        Assert.True(livre.PodeComprar);
        Assert.Equal(0m, livre.EmAberto);
    }

    [Fact]
    public async Task Cliente_sem_fiado_liberado_ou_bloqueado_nao_compra()
    {
        _maria.ConfigurarFiado(false, 500m, 30);
        var sem = (await _gestao.GetFromJsonAsync<CreditoDoClienteDto>($"/api/contas-a-receber/credito/{_maria.Id}"))!;
        Assert.Equal("Este cliente não tem o fiado liberado.", sem.Motivo);

        _maria.ConfigurarFiado(true, 500m, 30);
        _maria.Bloquear("Calote");
        var bloqueado = (await _gestao.GetFromJsonAsync<CreditoDoClienteDto>($"/api/contas-a-receber/credito/{_maria.Id}"))!;
        Assert.Equal("Cliente bloqueado.", bloqueado.Motivo);
    }

    [Fact]
    public async Task Simulacao_e_recebimento_cobram_multa_e_juros_do_exemplo_do_plano()
    {
        var conta = Fiado(diasDeAtraso: 15);

        var simulacao = (await _gestao.GetFromJsonAsync<SimulacaoDeRecebimentoDto>(
            $"/api/contas-a-receber/{conta.Id}/simulacao?valor=200"))!;
        Assert.Equal((15, 4.00m, 1.00m, 205.00m), (simulacao.DiasDeAtraso, simulacao.Multa, simulacao.Juros, simulacao.Total));

        var paga = await Conta(await _gestao.PostAsJsonAsync($"/api/contas-a-receber/{conta.Id}/recebimentos",
            new ReceberRequest(200m, FormaDeRecebimento.Pix)));
        Assert.Equal(SituacaoDaContaAReceber.Paga, paga.Situacao);
        var recebimento = Assert.Single(paga.Recebimentos);
        Assert.Equal((4.00m, 1.00m, 0m, 205.00m), (recebimento.Multa, recebimento.Juros, recebimento.Desconto, recebimento.TotalCobrado));
    }

    [Fact]
    public async Task Gerente_dispensa_os_encargos_e_a_conta_em_dia_nao_tem_nenhum()
    {
        var atrasada = Fiado(diasDeAtraso: 15);
        var dispensada = await Conta(await _gestao.PostAsJsonAsync($"/api/contas-a-receber/{atrasada.Id}/recebimentos",
            new ReceberRequest(100m, FormaDeRecebimento.Pix, DispensarEncargos: true)));
        var r = Assert.Single(dispensada.Recebimentos);
        Assert.Equal(r.Multa + r.Juros, r.Desconto);
        Assert.Equal(100m, r.TotalCobrado);
        Assert.Equal(SituacaoDaContaAReceber.Parcial, dispensada.Situacao);

        var emDia = Fiado(diasDeAtraso: -5);
        var simulacao = (await _gestao.GetFromJsonAsync<SimulacaoDeRecebimentoDto>(
            $"/api/contas-a-receber/{emDia.Id}/simulacao?valor=200"))!;
        Assert.Equal(200m, simulacao.Total);
    }

    [Fact]
    public async Task Dinheiro_so_com_o_caixa_aberto_e_nao_passa_do_saldo()
    {
        var conta = Fiado(diasDeAtraso: -5);

        var fechado = await _gestao.PostAsJsonAsync($"/api/contas-a-receber/{conta.Id}/recebimentos",
            new ReceberRequest(50m, FormaDeRecebimento.Dinheiro));
        Assert.Equal(HttpStatusCode.Conflict, fechado.StatusCode);

        _contas.Sessao = Guid.NewGuid();
        await Conta(await _gestao.PostAsJsonAsync($"/api/contas-a-receber/{conta.Id}/recebimentos",
            new ReceberRequest(50m, FormaDeRecebimento.Dinheiro)));

        var demais = await _gestao.PostAsJsonAsync($"/api/contas-a-receber/{conta.Id}/recebimentos",
            new ReceberRequest(150.01m, FormaDeRecebimento.Pix));
        Assert.Equal(HttpStatusCode.BadRequest, demais.StatusCode);
    }

    [Fact]
    public async Task Com_dois_caixas_abertos_o_dinheiro_pede_em_qual_gaveta_entrou()
    {
        var conta = Fiado(diasDeAtraso: -5);
        var frente = Guid.NewGuid();
        var balcao = Guid.NewGuid();
        _contas.Abertos.AddRange([new CaixaAbertoDto(1, "Caixa 1", frente), new CaixaAbertoDto(2, "Balcão", balcao)]);
        var rota = $"/api/contas-a-receber/{conta.Id}/recebimentos";

        var sem = await _gestao.PostAsJsonAsync(rota, new ReceberRequest(50m, FormaDeRecebimento.Dinheiro));
        Assert.Equal(HttpStatusCode.BadRequest, sem.StatusCode);
        var detalhe = (await sem.Content.ReadFromJsonAsync<Microsoft.AspNetCore.Mvc.ProblemDetails>())!.Detail;
        Assert.Contains("Caixa 1, Balcão", detalhe);
        Assert.Empty(conta.Recebimentos);

        var errado = await _gestao.PostAsJsonAsync(rota, new ReceberRequest(50m, FormaDeRecebimento.Dinheiro, CaixaId: 3));
        Assert.Equal(HttpStatusCode.Conflict, errado.StatusCode);

        await Conta(await _gestao.PostAsJsonAsync(rota, new ReceberRequest(50m, FormaDeRecebimento.Dinheiro, CaixaId: 2)));
        Assert.Equal(balcao, conta.Recebimentos.Single().SessaoDeCaixaId);
    }

    [Fact]
    public async Task Com_um_caixa_aberto_o_dinheiro_entra_nele_e_pix_nao_usa_gaveta()
    {
        var conta = Fiado(diasDeAtraso: -5);
        var sessao = Guid.NewGuid();
        _contas.Sessao = sessao;
        var rota = $"/api/contas-a-receber/{conta.Id}/recebimentos";

        await Conta(await _gestao.PostAsJsonAsync(rota, new ReceberRequest(50m, FormaDeRecebimento.Dinheiro)));
        await Conta(await _gestao.PostAsJsonAsync(rota, new ReceberRequest(30m, FormaDeRecebimento.Pix)));

        Assert.Equal([sessao, null], conta.Recebimentos.Select(r => r.SessaoDeCaixaId));
    }

    [Fact]
    public async Task Caixas_abertos_lista_onde_o_dinheiro_pode_entrar()
    {
        Assert.Empty((await _gestao.GetFromJsonAsync<List<CaixaAbertoDto>>("/api/contas-a-receber/caixas-abertos"))!);

        _contas.Abertos.AddRange([new CaixaAbertoDto(2, "Balcão", Guid.NewGuid()), new CaixaAbertoDto(1, "Caixa 1", Guid.NewGuid())]);

        var lista = (await _gestao.GetFromJsonAsync<List<CaixaAbertoDto>>("/api/contas-a-receber/caixas-abertos"))!;
        Assert.Equal(["Balcão", "Caixa 1"], lista.Select(c => c.Caixa));
        Assert.Equal(HttpStatusCode.Forbidden, (await _caixa.GetAsync("/api/contas-a-receber/caixas-abertos")).StatusCode);
    }

    [Fact]
    public async Task Receber_e_estornar_travam_a_conta_antes_de_ler_o_saldo()
    {
        var conta = Fiado(diasDeAtraso: -5);

        var pago = await Conta(await _gestao.PostAsJsonAsync($"/api/contas-a-receber/{conta.Id}/recebimentos",
            new ReceberRequest(80m, FormaDeRecebimento.Pix)));
        Assert.Equal([conta.Id], _contas.Travadas);

        // O segundo recebimento enxerga o saldo que o primeiro deixou (120): 120,01 é recusado, 120 quita.
        var demais = await _gestao.PostAsJsonAsync($"/api/contas-a-receber/{conta.Id}/recebimentos",
            new ReceberRequest(120.01m, FormaDeRecebimento.Pix));
        Assert.Equal(HttpStatusCode.BadRequest, demais.StatusCode);
        await Conta(await _gestao.PostAsJsonAsync($"/api/contas-a-receber/{conta.Id}/recebimentos",
            new ReceberRequest(120m, FormaDeRecebimento.Pix)));
        Assert.Equal(0m, conta.Saldo);

        var recebimento = pago.Recebimentos.Single();
        await Conta(await _gestao.PostAsJsonAsync(
            $"/api/contas-a-receber/{conta.Id}/recebimentos/{recebimento.Id}/estorno",
            new EstornarRecebimentoRequest("Cliente pagou em duplicidade")));
        Assert.Equal(4, _contas.Travadas.Count);
        Assert.Equal(80m, conta.Saldo);
    }

    [Fact]
    public async Task Estorno_pede_motivo_e_devolve_o_saldo()
    {
        var conta = Fiado(diasDeAtraso: -5);
        var paga = await Conta(await _gestao.PostAsJsonAsync($"/api/contas-a-receber/{conta.Id}/recebimentos",
            new ReceberRequest(200m, FormaDeRecebimento.Pix)));
        var rota = $"/api/contas-a-receber/{conta.Id}/recebimentos/{paga.Recebimentos[0].Id}/estorno";

        Assert.Equal(HttpStatusCode.BadRequest,
            (await _gestao.PostAsJsonAsync(rota, new EstornarRecebimentoRequest(" "))).StatusCode);

        var estornada = await Conta(await _gestao.PostAsJsonAsync(rota, new EstornarRecebimentoRequest("Pix errado")));
        Assert.Equal(200m, estornada.Saldo);
        Assert.Equal(SituacaoDaContaAReceber.Aberta, estornada.Situacao);
        Assert.True(estornada.Recebimentos[0].Estornado);
        Assert.Equal(HttpStatusCode.Conflict,
            (await _gestao.PostAsJsonAsync(rota, new EstornarRecebimentoRequest("De novo"))).StatusCode);
    }

    [Fact]
    public async Task Lancamento_manual_tem_descricao_e_aparece_na_lista_e_no_resumo()
    {
        var sem = await _gestao.PostAsJsonAsync("/api/contas-a-receber",
            new LancarContaAReceberRequest(_maria.Id, " ", 35m, Hoje.AddDays(7)));
        Assert.Equal(HttpStatusCode.BadRequest, sem.StatusCode);

        var criada = await _gestao.PostAsJsonAsync("/api/contas-a-receber",
            new LancarContaAReceberRequest(_maria.Id, "Entrega a prazo", 35m, Hoje.AddDays(7)));
        Assert.Equal(HttpStatusCode.Created, criada.StatusCode);
        Fiado(diasDeAtraso: 3);

        var lista = (await _gestao.GetFromJsonAsync<List<ContaAReceberDto>>("/api/contas-a-receber?situacao=Vencidas"))!;
        Assert.Single(lista);
        var resumo = (await _gestao.GetFromJsonAsync<ResumoDeContasAReceberDto>("/api/contas-a-receber/resumo"))!;
        Assert.Equal((235m, 200m, 1, 1), (resumo.EmAberto, resumo.Vencido, resumo.ContasVencidas, resumo.ClientesComFiado));
    }

    [Fact]
    public async Task Operador_nao_mexe_nas_contas_a_receber()
    {
        Assert.Equal(HttpStatusCode.Forbidden, (await _caixa.GetAsync("/api/contas-a-receber")).StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden, (await _caixa.GetAsync($"/api/contas-a-receber/credito/{_maria.Id}")).StatusCode);
    }
}
