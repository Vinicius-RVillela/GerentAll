using GerentAll.Api.Autenticacao;
using GerentAll.Api.Banco;
using GerentAll.Application.Auditoria;
using GerentAll.Application.Comum;
using GerentAll.Domain.Auditoria;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;

namespace GerentAll.Api.Controllers;

/// <summary>
/// Tela Banco de dados: backup, verificação e restauração. Sem SQL livre.
/// Tudo só do Admin: o backup tem os dados da loja inteira, com hash de senha.
/// Quem fez backup, baixou ou restaurou fica na auditoria e no log da API:
/// depois de uma restauração o banco volta a como estava no backup, o log da
/// API não (e a restauração concluída é anotada de novo quando a API sobe).
/// </summary>
[ApiController]
[Route("api/banco")]
[Authorize(Roles = Perfis.Admin)]
public class BancoController(ServicoDeBackup backup, AuditoriaService auditoria, IUsuarioAtual usuario,
    ILogger<BancoController> log) : ControllerBase
{
    [HttpGet]
    public Task<SituacaoDoBancoDto> Situacao(CancellationToken ct) => backup.SituacaoAsync(ct);

    
       [HttpPost("backups")]
    public async Task<BackupDto> FazerBackup(CancellationToken ct)
    {
        var feito = await backup.FazerAsync(TiposDeBackup.Manual, ct);
        log.LogInformation("Usuário {Usuario} fez o backup manual {Nome}.", usuario.Id, feito.Nome);
        try
        {
            await auditoria.RegistrarAsync(AcaoDaAuditoria.Backup, "backup", feito.Nome, null,
                new { tipo = TiposDeBackup.Manual, feito.Tamanho }, ct);
        }
        catch (Exception e) when (e is not OperationCanceledException)
        {
            log.LogWarning(e, "O backup {Nome} foi feito, mas não entrou na auditoria.", feito.Nome);
        }
        return feito;
    }
    

    /// <summary>Baixa o arquivo do backup, para guardar uma cópia fora deste computador.</summary>
    [HttpGet("backups/{nome}")]
    public async Task<IActionResult> Baixar(string nome, CancellationToken ct)
    {
        var caminho = backup.CaminhoParaBaixar(nome);
        log.LogWarning("Usuário {Usuario} baixou uma cópia do backup {Nome}.", usuario.Id, Path.GetFileName(caminho));
        // A cópia leva os dados da loja inteira para fora: fica registrado quem levou.
        await auditoria.RegistrarAsync(AcaoDaAuditoria.Backup, "backup", Path.GetFileName(caminho), null,
            new { tipo = "baixado" }, ct);
        return PhysicalFile(caminho, "application/gzip", Path.GetFileName(caminho));
    }

    [HttpPost("verificacao")]
    public Task<VerificacaoDto> Verificar(CancellationToken ct) => backup.VerificarAsync(ct);

    /// <summary>
    /// Confere o backup e devolve o caminho para o restaurador.sh, que o
    /// programa chama em seguida (ele para a API, restaura e sobe de novo).
    /// </summary>
    [HttpPost("restauracao/preparar")]
    public async Task<RestauracaoPreparadaDto> PrepararRestauracao(PrepararRestauracaoRequest dados, CancellationToken ct)
    {
        var preparada = await backup.PrepararRestauracaoAsync(dados.Nome, ct);
        log.LogWarning("Usuário {Usuario} pediu para restaurar o backup {Nome}.",
            usuario.Id, Path.GetFileName(preparada.Arquivo));
        await auditoria.RegistrarAsync(AcaoDaAuditoria.RestauracaoPedida, "backup", Path.GetFileName(preparada.Arquivo),
            null, new { backupDe = preparada.CriadoEm }, ct);
        return preparada;
    }
}
