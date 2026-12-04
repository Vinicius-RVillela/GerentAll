using Mercadinho.Api.Autenticacao;
using Mercadinho.Application.Relatorios;
using Microsoft.AspNetCore.Mvc;

namespace Mercadinho.Api.Controllers;

/// <summary>
/// A tela inicial. Todo perfil abre; os números de venda só vão para Gerente
/// e Admin (o Operador vê os alertas de estoque e validade).
/// </summary>
[ApiController]
[Route("api/painel")]
public class PainelController(PainelService servico) : ControllerBase
{
    [HttpGet]
    public Task<PainelDto> Montar(CancellationToken ct) =>
        servico.MontarAsync(comVendas: Perfis.Gestao.Split(',').Any(User.IsInRole), ct);
}
