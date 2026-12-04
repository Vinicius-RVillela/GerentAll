using Mercadinho.Api.Autenticacao;
using Mercadinho.Application.Comum;
using Mercadinho.Application.Usuarios;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;

namespace Mercadinho.Api.Controllers;

/// <summary>Cadastro de quem usa o sistema: só o Admin.</summary>
[ApiController]
[Route("api/usuarios")]
[Authorize(Roles = Perfis.Admin)]
public class UsuariosController(UsuarioService servico, IUsuarioAtual usuario) : ControllerBase
{
    [HttpGet]
    public Task<List<UsuarioDto>> Listar(CancellationToken ct) => servico.ListarAsync(ct);

    [HttpPost]
    [ProducesResponseType<UsuarioDto>(StatusCodes.Status201Created)]
    public async Task<IActionResult> Criar(CriarUsuarioRequest dados, CancellationToken ct)
    {
        var criado = await servico.CriarAsync(dados, ct);
        return Created($"/api/usuarios/{criado.Id}", criado);
    }

    [HttpPut("{id:guid}")]
    public Task<UsuarioDto> Alterar(Guid id, AlterarUsuarioRequest dados, CancellationToken ct) =>
        servico.AlterarAsync(id, dados, usuario.IdObrigatorio(), ct);

    [HttpPost("{id:guid}/desativar")]
    public async Task<IActionResult> Desativar(Guid id, CancellationToken ct)
    {
        await servico.DesativarAsync(id, usuario.IdObrigatorio(), ct);
        return NoContent();
    }

    [HttpPost("{id:guid}/ativar")]
    public async Task<IActionResult> Ativar(Guid id, CancellationToken ct)
    {
        await servico.AtivarAsync(id, ct);
        return NoContent();
    }

    /// <summary>Senha nova definida pelo Admin; derruba os logins abertos da pessoa e destrava o login.</summary>
    [HttpPost("{id:guid}/senha")]
    public async Task<IActionResult> DefinirSenha(Guid id, DefinirSenhaRequest dados, CancellationToken ct)
    {
        await servico.DefinirSenhaAsync(id, dados, ct);
        return NoContent();
    }
}
