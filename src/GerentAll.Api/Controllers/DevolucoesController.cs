using GerentAll.Domain.Empresa;
using GerentAll.Api.Autenticacao;
using GerentAll.Application.Comum;
using GerentAll.Application.Notas;
using GerentAll.Domain.Notas;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;

namespace GerentAll.Api.Controllers;

/// <summary>
/// Devoluções ao fornecedor, geradas no recebimento da nota. O sistema não
/// emite a NF-e de devolução: aqui fica o que emitir e o número da nota emitida.
/// </summary>
[ApiController]
[Route("api/devolucoes")]
[ExigeModulo(Modulo.NfeEntrada)]
[Authorize(Roles = Perfis.Gestao)]
public class DevolucoesController(DevolucaoService servico, IUsuarioAtual usuario, ILogger<DevolucoesController> log)
    : ControllerBase
{
    [HttpGet]
    public Task<List<DevolucaoDto>> Listar([FromQuery] StatusDaDevolucao? status, [FromQuery] Guid? notaId,
        CancellationToken ct) =>
        servico.ListarAsync(status, notaId, ct);

    [HttpGet("{id:guid}")]
    public Task<DevolucaoDto> Buscar(Guid id, CancellationToken ct) => servico.BuscarAsync(id, ct);

    /// <summary>Registra o número (e a chave) da NF-e de devolução emitida no emissor da loja.</summary>
    [HttpPost("{id:guid}/emissao")]
    public Task<DevolucaoDto> RegistrarEmissao(Guid id, RegistrarEmissaoRequest dados, CancellationToken ct) =>
        servico.RegistrarEmissaoAsync(id, dados, usuario.IdObrigatorio(), ct);

    /// <summary>Cancela a devolução ainda não emitida e tira o abatimento das contas da nota.</summary>
    [HttpPost("{id:guid}/cancelar")]
    public async Task<DevolucaoDto> Cancelar(Guid id, CancellationToken ct)
    {
        var d = await servico.CancelarAsync(id, ct);
        log.LogWarning("Usuário {Usuario} cancelou a devolução {Devolucao} da NF-e {Nota} ({Valor}); o abatimento saiu das contas.",
            usuario.Id, id, d.NotaNumero, d.ValorTotal);
        return d;
    }
}
