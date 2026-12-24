using GerentAll.Domain.Empresa;
using GerentAll.Api.Atualizacao;
using GerentAll.Api.Autenticacao;
using GerentAll.Application.Comum;
using GerentAll.Application.Contingencia;
using GerentAll.Application.Nfce;
using GerentAll.Application.Terminais;
using GerentAll.Application.Vendas;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.RateLimiting;

namespace GerentAll.Api.Controllers;

/// <summary>
/// Frente de caixa (PDV). Todo perfil logado usa: o Operador é quem fica no
/// caixa. Os preços e o desconto do cliente quem calcula é a API.
/// </summary>
[ApiController]
[Route("api/pdv")]
[ExigeModulo(Modulo.Pdv)]
public class PdvController(PdvService servico, TerminaisService terminais, ITerminalAtual terminal, IUsuarioAtual usuario,
    NfceService nfce, ILogger<PdvController> log, ServicoDeAtualizacao atualizacao, IModoDaApi modo)
    : ControllerBase
{
    /// <summary>Tem versão nova do PDV? "sistema" é o do computador do caixa: linux ou windows.</summary>
    [HttpGet("atualizacao")]
    [ExigeTerminal]
    [Authorize(Roles = Perfis.Gestao)]
    public Task<AtualizacaoDoPdvDto> ProcurarAtualizacao([FromQuery] string? versao, [FromQuery] string? sistema,
        CancellationToken ct) =>
        atualizacao.VerificarPdvAsync(versao, EhWindows(sistema), ct);

    /// <summary>Baixa e confere no servidor o pacote do PDV. Só com o caixa fechado (RN-6.3).</summary>
    [HttpPost("atualizacao/preparar")]
    [ExigeTerminal]
    [Authorize(Roles = Perfis.Gestao)]
    public async Task<PreparoDoPdvDto> PrepararAtualizacao([FromQuery] string? versao, [FromQuery] string? sistema,
        CancellationToken ct)
    {
        if (modo.BancoProprio)
            throw new ConflitoException("O servidor reserva não entrega atualização: volte para o principal.");
        if (await servico.SessaoAtualAsync(ct) is not null)
            throw new ConflitoException("Feche o caixa antes de atualizar o PDV.");
        return await atualizacao.PrepararPdvAsync(versao, EhWindows(sistema), ct);
    }

    [HttpGet("atualizacao/arquivos/{versao}/{sistema}/{nome}")]
    [ExigeTerminal]
    [Authorize(Roles = Perfis.Gestao)]
    public IActionResult ArquivoDaAtualizacao(string versao, string sistema, string nome) =>
        atualizacao.ArquivoDoPdv(versao, EhWindows(sistema), nome) is { } caminho
            ? PhysicalFile(caminho, "application/octet-stream", nome)
            : NotFound();

    private static bool EhWindows(string? sistema) => sistema switch
    {
        "windows" => true,
        "linux" => false,
        _ => throw new ArgumentException("Informe o sistema do caixa: linux ou windows.", "sistema"),
    };

    /// <summary>O turno aberto do caixa. Sem turno aberto: 204, sem corpo.</summary>
    [HttpGet("caixa")]
    public async Task<IActionResult> Caixa(CancellationToken ct) =>
        await servico.SessaoAtualAsync(ct) is { } sessao ? Ok(sessao) : NoContent();

    [HttpPost("caixa/abrir")]
    [ExigeTerminal(ConferirVersao = true)]
    public Task<SessaoDeCaixaDto> Abrir(AbrirCaixaRequest dados, CancellationToken ct) =>
        servico.AbrirCaixaAsync(dados, usuario.IdObrigatorio(), ct);

    [HttpPost("caixa/fechar")]
    [ExigeTerminal]
    public Task<FechamentoDeCaixaDto> Fechar(FecharCaixaRequest dados, CancellationToken ct) =>
        servico.FecharCaixaAsync(dados, usuario.IdObrigatorio(), ct);

    /// <summary>
    /// 2ª via do relatório de fechamento de um turno (a fotografia gravada ao fechar).
    /// Gerente e Admin veem todos; o operador, só os turnos que ele abriu ou fechou.
    /// </summary>
    [HttpGet("sessoes/{id:guid}/relatorio")]
    public Task<ReimpressaoDoFechamentoDto> SegundaVia(Guid id, CancellationToken ct) =>
        servico.SegundaViaAsync(id, usuario.IdObrigatorio(), User.EhGestao(), ct);

    /// <summary>Registra uma retirada de dinheiro da gaveta durante o turno aberto.</summary>
    [HttpPost("caixa/sangrias")]
    [ExigeTerminal]
    public Task<SangriaDto> RegistrarSangria(RegistrarSangriaRequest dados, CancellationToken ct) =>
        servico.RegistrarSangriaAsync(dados, usuario.IdObrigatorio(), ct);

    /// <summary>Sangrias registradas no turno aberto, da mais nova para a mais antiga.</summary>
    [HttpGet("caixa/sangrias")]
    public Task<List<SangriaDto>> Sangrias(CancellationToken ct) =>
        servico.SangriasDoTurnoAsync(ct);

    /// <summary>Reforço de troco: dinheiro que entra na gaveta durante o turno aberto.</summary>
    [HttpPost("caixa/suprimentos")]
    [ExigeTerminal]
    public Task<SuprimentoDto> RegistrarSuprimento(RegistrarSuprimentoRequest dados, CancellationToken ct) =>
        servico.RegistrarSuprimentoAsync(dados, usuario.IdObrigatorio(), ct);

    /// <summary>Suprimentos registrados no turno aberto, do mais novo para o mais antigo.</summary>
    [HttpGet("caixa/suprimentos")]
    public Task<List<SuprimentoDto>> Suprimentos(CancellationToken ct) =>
        servico.SuprimentosDoTurnoAsync(ct);

    /// <summary>
    /// Senha do gerente para o desconto no item (F7). Com o mesmo limite de
    /// tentativas do login: o caixa não vira um jeito de chutar senhas.
    /// </summary>
    [HttpPost("autorizacao-de-desconto")]
    [EnableRateLimiting(LimiteDeTentativas.Politica)]
    public Task<AutorizacaoDeDescontoDto> AutorizarDesconto(AutorizarDescontoRequest dados, CancellationToken ct) =>
        servico.AutorizarDescontoAsync(dados, HttpContext.Connection.RemoteIpAddress?.ToString(), ct);

    /// <summary>Senha do gerente para o fiado passar do limite do cliente (RN-3.5). Mesmo limite de tentativas do login.</summary>
    [HttpPost("autorizacao-de-fiado")]
    [EnableRateLimiting(LimiteDeTentativas.Politica)]
    [ExigeModulo(Modulo.Fiado)]
    public Task<AutorizacaoDeDescontoDto> AutorizarFiado(AutorizarDescontoRequest dados, CancellationToken ct) =>
        servico.AutorizarFiadoAsync(dados, HttpContext.Connection.RemoteIpAddress?.ToString(), ct);

    /// <summary>Relatório de vendas, sangrias e suprimentos do turno aberto, ao sair do caixa.</summary>
    [HttpGet("caixa/relatorio")]
    public Task<RelatorioDoTurnoDto> Relatorio(CancellationToken ct) => servico.RelatorioDoTurnoAsync(ct);

    /// <summary>O celular como pistola: manda o código lido pela câmera para o caixa.</summary>
    [HttpPost("leitor")]
    [ExigeModulo(Modulo.Coletor)]
    public Task<LeituraEnviadaDto> EnviarDoCelular(LeituraDoCelularRequest dados, CancellationToken ct) =>
        servico.EnviarDoCelularAsync(dados, ct);

    /// <summary>O PDV espera (até 10 s) pelos códigos que o celular ler depois de <c>depois</c>.</summary>
    [HttpGet("leitor")]
    [ExigeModulo(Modulo.Coletor)]
    public Task<LeiturasDoCelularDto> LeiturasDoCelular([FromQuery] long depois, CancellationToken ct) =>
        servico.LeiturasDoCelularAsync(depois, ct);

    /// <summary>Pelo código de barras (EAN-13) ou pelo código interno.</summary>
    [HttpGet("produtos/{codigo}")]
    public Task<ProdutoDoPdvDto> Produto(string codigo, CancellationToken ct) => servico.ProdutoAsync(codigo, ct);

    /// <summary>Busca pelo nome (F2 no caixa).</summary>
    [HttpGet("produtos")]
    public Task<List<ProdutoDoPdvDto>> Buscar([FromQuery] string? busca, CancellationToken ct) =>
        servico.BuscarProdutosAsync(busca, ct);

    /// <summary>O cliente pelo código ou CPF. POST para o CPF não ir parar na URL (e nos logs).</summary>
    [HttpPost("cliente")]
    public Task<ClienteDoPdvDto> Cliente(ClienteDoPdvRequest dados, CancellationToken ct) =>
        servico.ClienteAsync(dados, ct);

    /// <summary>O cupom (não fiscal) de uma venda já fechada, para reimprimir.</summary>
    [HttpGet("vendas/{numero:long}/cupom")]
    public async Task<CupomDaVendaDto> Cupom(long numero, CancellationToken ct)
    {
        var cupom = await servico.CupomAsync(numero, ct);
        try
        {
            return cupom with { Nfce = await nfce.DoCupomAsync(numero, ct) };
        }
        catch (Exception e) when (e is not OperationCanceledException)
        {
            // A nota da venda nunca impede reimprimir o cupom.
            log.LogWarning(e, "Não deu para ler a situação da NFC-e da venda {Numero} para o cupom.", numero);
            return cupom;
        }
    }

    [HttpPost("vendas")]
    [ExigeTerminal]
    public async Task<VendaFinalizadaDto> Finalizar(NovaVendaRequest dados, CancellationToken ct)
    {
        // CPF na nota errado volta para o caixa corrigir, antes de a venda fechar.
        var cpfNaNota = await nfce.ConferirCpfNaNotaAsync(dados.CpfNaNota, ct);
        var venda = await servico.FinalizarAsync(dados, usuario.IdObrigatorio(), ct);
        // A venda já está gravada: a fila da NFC-e é por conta e risco dela, nunca derruba a venda.
        // O reenvio da mesma venda cai aqui de novo, e a fila não duplica.
        try
        {
            await nfce.RegistrarDaVendaAsync(venda.Id, venda.Numero, cpfNaNota, CancellationToken.None);
        }
        catch (Exception e)
        {
            log.LogError(e, "A venda {Numero} foi gravada, mas não entrou na fila da NFC-e.", venda.Numero);
        }
        return venda;
    }

    /// <summary>
    /// O PDV avisa que trocou de API, com o motivo (RN-6.9). Quem chama é a API que ele passou a usar
    /// (a reserva), então o registro entra no mesmo banco das duas.
    /// </summary>
    [HttpPost("troca-de-api")]
    public async Task<IActionResult> TrocaDeApi(TrocaDeApiRequest dados, CancellationToken ct)
    {
        await terminais.RegistrarTrocaDeApiAsync(dados, terminal.Id, ct);
        return NoContent();
    }
}