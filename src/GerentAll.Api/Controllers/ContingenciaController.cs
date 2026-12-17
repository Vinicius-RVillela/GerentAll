using GerentAll.Api.Autenticacao;
using GerentAll.Api.Banco;
using GerentAll.Application.Comum;
using GerentAll.Application.Contingencia;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;

namespace GerentAll.Api.Controllers;

/// <summary>
/// Contingência com banco próprio (9.4, modo B, e 9.6). Na RESERVA: a situação e a exportação do que ela
/// gravou. Na PRINCIPAL: a conferência (aplica o pacote da reserva) e as pendências que sobram.
/// A exportação e a conferência são só do Admin: o pacote tem todas as vendas da contingência.
/// </summary>
[ApiController]
[Route("api/contingencia")]
public class ContingenciaController(ContingenciaService servico, ConferidorDaContingencia conferidor, ServicoDeBackup backup,
    IUsuarioAtual usuario, ILogger<ContingenciaController> log) : ControllerBase
{
    /// <summary>Se esta API é a reserva em contingência e desde quando (o PDV mostra a faixa "Usando API reserva").</summary>
    [HttpGet]
    public Task<SituacaoDaContingenciaDto> Situacao(CancellationToken ct) => servico.SituacaoAsync(ct);

    /// <summary>Na reserva: tudo o que ela gravou desde que entrou em contingência.</summary>
    [HttpGet("exportacao")]
    [Authorize(Roles = Perfis.Admin)]
    public Task<PacoteDaContingencia> Exportar(CancellationToken ct) => servico.PacoteAsync(ct);

    /// <summary>
    /// Na principal: primeiro o backup dela mesma (o ponto de retorno se a conferência der errado), depois a
    /// importação pela chave de idempotência. Sem backup possível, não confere. Pode rodar de novo com o
    /// mesmo pacote: o que já entrou é ignorado.
    /// </summary>
    [HttpPost("conferir")]
    [Authorize(Roles = Perfis.Admin)]
    [RequestSizeLimit(200_000_000)]
    public async Task<ResultadoDaConferenciaDto> Conferir(PacoteDaContingencia pacote, CancellationToken ct)
    {
        // Pacote ruim volta 400 sem gastar um backup.
        pacote = ConferidorDaContingencia.Validar(pacote);
        if (backup.Indisponivel() is { } motivo)
            throw new ConflitoException($"Sem como fazer o backup de segurança da principal, a conferência não roda. {motivo}");
        var feito = await backup.FazerAsync(TiposDeBackup.AntesDeConferir, ct);
        log.LogWarning("Usuário {Usuario} vai conferir a contingência {Id}; backup antes: {Backup}.",
            usuario.Id, pacote.ContingenciaId, feito.Nome);
        return await conferidor.ConferirAsync(pacote, usuario.IdObrigatorio(), feito.Nome, ct);
    }

    [HttpGet("pendencias")]
    [Authorize(Roles = Perfis.Gestao)]
    public Task<List<PendenciaDto>> Pendencias([FromQuery] bool abertas = true, CancellationToken ct = default) =>
        conferidor.PendenciasAsync(abertas, ct);

    [HttpPost("pendencias/{id:long}/resolver")]
    [Authorize(Roles = Perfis.Gestao)]
    public async Task<IActionResult> Resolver(long id, ResolverPendenciaRequest dados, CancellationToken ct)
    {
        await conferidor.ResolverAsync(id, dados, usuario.IdObrigatorio(), ct);
        return NoContent();
    }
}
