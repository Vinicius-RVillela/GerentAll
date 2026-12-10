using Mercadinho.Api.Autenticacao;
using Mercadinho.Api.Banco;
using Mercadinho.Application.Comum;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;

namespace Mercadinho.Api.Controllers;

/// <summary>
/// Tela Banco de dados: backup, verificação e restauração. Sem SQL livre.
/// Tudo só do Admin: o backup tem os dados da loja inteira, com hash de senha.
/// Quem fez backup, baixou ou restaurou fica no log da API: depois de uma
/// restauração o log_acesso volta a como estava no backup, o log da API não.
/// </summary>
[ApiController]
[Route("api/banco")]
[Authorize(Roles = Perfis.Admin)]
public class BancoController(ServicoDeBackup backup, IUsuarioAtual usuario, ILogger<BancoController> log) : ControllerBase
{
    [HttpGet]
    public Task<SituacaoDoBancoDto> Situacao(CancellationToken ct) => backup.SituacaoAsync(ct);

    [HttpPost("backups")]
    public async Task<BackupDto> FazerBackup(CancellationToken ct)
    {
        var feito = await backup.FazerAsync(TiposDeBackup.Manual, ct);
        log.LogInformation("Usuário {Usuario} fez o backup manual {Nome}.", usuario.Id, feito.Nome);
        return feito;
    }

    /// <summary>Baixa o arquivo do backup, para guardar uma cópia fora deste computador.</summary>
    [HttpGet("backups/{nome}")]
    public IActionResult Baixar(string nome)
    {
        var caminho = backup.CaminhoParaBaixar(nome);
        log.LogWarning("Usuário {Usuario} baixou uma cópia do backup {Nome}.", usuario.Id, Path.GetFileName(caminho));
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
        return preparada;
    }
}
