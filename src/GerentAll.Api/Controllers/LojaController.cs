using GerentAll.Api.Autenticacao;
using GerentAll.Application.Comum;
using GerentAll.Application.Lojas;
using GerentAll.Application.Relatorios;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;

namespace GerentAll.Api.Controllers;

/// <summary>Dados da própria loja (nome, endereço fiscal e regime).</summary>
[ApiController]
[Route("api/loja")]
public class LojaController(LojaService servico, CondicoesDasFormas condicoes, IUsuarioAtual usuario) : ControllerBase
{
    /// <summary>Devolve os dados da loja, ou 204 se ainda não foram cadastrados.</summary>
    [HttpGet]
    [ProducesResponseType<LojaDto>(StatusCodes.Status200OK)]
    [ProducesResponseType(StatusCodes.Status204NoContent)]
    public async Task<IActionResult> Buscar(CancellationToken ct) =>
        await servico.BuscarAsync(ct) is { } loja ? Ok(loja) : NoContent();

    [HttpPut]
    [Authorize(Roles = Perfis.Admin)]
    public Task<LojaDto> Salvar(LojaDto dados, CancellationToken ct) =>
        servico.SalvarAsync(dados, ct);

    /// <summary>Taxa e prazo de repasse de cada forma de pagamento do caixa.</summary>
    [HttpGet("formas-de-pagamento")]
    [Authorize(Roles = Perfis.Gestao)]
    public Task<List<CondicaoDaFormaDto>> Formas(CancellationToken ct) => condicoes.ListarAsync(ct);

    [HttpPut("formas-de-pagamento")]
    [Authorize(Roles = Perfis.Admin)]
    public Task<List<CondicaoDaFormaDto>> AlterarFormas(AlterarCondicoesRequest dados, CancellationToken ct) =>
        condicoes.AlterarAsync(dados, usuario.IdObrigatorio(), ct);
}
