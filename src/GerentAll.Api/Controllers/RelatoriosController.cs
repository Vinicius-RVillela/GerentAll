using GerentAll.Domain.Empresa;
using GerentAll.Api.Autenticacao;
using GerentAll.Application.Relatorios;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;

namespace GerentAll.Api.Controllers;

/// <summary>Faturamento, lucro e previsão: só para Gerente e Admin.</summary>
[ApiController]
[Route("api/relatorios")]
[Authorize(Roles = Perfis.Gestao)]
public class RelatoriosController(RelatorioService servico, DesperdicioService desperdicio, ComprasService compras)
    : ControllerBase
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

    /// <summary>Lotes que vencem nos próximos dias (padrão 15) e os vencidos, com a promoção que ainda paga o custo.</summary>
    [HttpGet("validade")]
    [ExigeModulo(Modulo.ValidadeLote)]
    public Task<RelatorioDeValidadeDto> Validade([FromQuery] int? dias, CancellationToken ct) =>
        desperdicio.ValidadeAsync(dias, ct);

    /// <summary>Perdas em R$ por mês: vencimento, avaria e inventário. Sem datas: os últimos 6 meses.</summary>
    [HttpGet("perdas")]
    public Task<RelatorioDePerdasDto> Perdas([FromQuery] DateOnly? de, [FromQuery] DateOnly? ate, CancellationToken ct) =>
        desperdicio.PerdasAsync(de, ate, ct);

    /// <summary>Custo subiu e o preço não acompanhou. Com produtoId (pode repetir), só esses produtos.</summary>
    [HttpGet("alertas-de-margem")]
    public Task<List<AlertaDeMargemDto>> AlertasDeMargem([FromQuery(Name = "produtoId")] Guid[]? produtoIds,
        CancellationToken ct) =>
        compras.AlertasDeMargemAsync(produtoIds is { Length: > 0 } ? produtoIds : null, ct);

    /// <summary>Preço de cada fornecedor para o mesmo produto. todos=false: só quem tem mais de um fornecedor.</summary>
    [HttpGet("fornecedores")]
    public Task<List<ComparacaoDeFornecedoresDto>> Fornecedores([FromQuery] bool todos, CancellationToken ct) =>
        compras.FornecedoresAsync(todos, ct);
}
