using Mercadinho.Api.Autenticacao;
using Mercadinho.Application.Relatorios;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;

namespace Mercadinho.Api.Controllers;

/// <summary>Faturamento, lucro e previsão: só para Gerente e Admin.</summary>
[ApiController]
[Route("api/relatorios")]
[Authorize(Roles = Perfis.Gestao)]
public class RelatoriosController(RelatorioService servico) : ControllerBase
{
    /// <summary>Vendas do período (datas na hora da loja, as duas inclusas) com a curva ABC.
    /// Sem datas: do dia 1 de dois meses atrás até hoje.</summary>
    [HttpGet("vendas")]
    public Task<RelatorioDeVendasDto> Vendas([FromQuery] DateOnly? de, [FromQuery] DateOnly? ate, CancellationToken ct) =>
        servico.VendasAsync(de, ate, ct);

    [HttpGet("margens")]
    public Task<List<MargemDoProdutoDto>> Margens(CancellationToken ct) => servico.MargensAsync(ct);

    [HttpGet("projecao")]
    public Task<List<ProjecaoDoProdutoDto>> Projecao(CancellationToken ct) => servico.ProjecaoAsync(ct);
}
