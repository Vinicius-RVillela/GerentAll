using Mercadinho.Api.Autenticacao;
using Mercadinho.Application.Comum;
using Mercadinho.Application.Estoque;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;

namespace Mercadinho.Api.Controllers;

/// <summary>
/// Saldo, extrato e lotes de cada produto, e as movimentações feitas à mão.
/// O Operador só consulta, sem o custo; entrada, avaria, venda e ajuste são
/// do Gerente e do Admin (o ajuste, o banco ainda confere de novo).
/// </summary>
[ApiController]
[Route("api/estoque")]
public class EstoqueController(EstoqueService servico, IUsuarioAtual usuario) : ControllerBase
{
    [HttpGet]
    public async Task<List<SaldoDto>> Listar(
        [FromQuery] string? busca, [FromQuery] Guid? categoriaId, [FromQuery] Guid? fornecedorId,
        [FromQuery] FiltroDeSituacao situacao, [FromQuery] bool incluirInativos, CancellationToken ct)
    {
        var lista = await servico.ListarAsync(new FiltroDeEstoque(busca, categoriaId, fornecedorId, situacao, incluirInativos), ct);
        return User.EhGestao() ? lista : lista.Select(s => s.SemCusto()).ToList();
    }

    [HttpGet("{produtoId:guid}/movimentacoes")]
    public async Task<List<MovimentacaoDto>> Movimentacoes(Guid produtoId, CancellationToken ct)
    {
        var lista = await servico.MovimentacoesAsync(produtoId, ct);
        return User.EhGestao() ? lista : lista.Select(m => m.SemCusto()).ToList();
    }

    [HttpGet("{produtoId:guid}/lotes")]
    public Task<List<LoteDto>> Lotes(Guid produtoId, CancellationToken ct) => servico.LotesAsync(produtoId, ct);

    [HttpPost("{produtoId:guid}/entrada")]
    [Authorize(Roles = Perfis.Gestao)]
    public Task<MovimentacaoDto> Entrada(Guid produtoId, EntradaRequest dados, CancellationToken ct) =>
        servico.EntradaAsync(produtoId, dados, usuario.IdObrigatorio(), ct);

    [HttpPost("{produtoId:guid}/avaria")]
    [Authorize(Roles = Perfis.Gestao)]
    public Task<MovimentacaoDto> Avaria(Guid produtoId, AvariaRequest dados, CancellationToken ct) =>
        servico.AvariaAsync(produtoId, dados, usuario.IdObrigatorio(), ct);

    [HttpPost("{produtoId:guid}/venda")]
    [Authorize(Roles = Perfis.Gestao)]
    public Task<MovimentacaoDto> Venda(Guid produtoId, VendaRequest dados, CancellationToken ct) =>
        servico.VendaAsync(produtoId, dados, usuario.IdObrigatorio(), ct);

    [HttpPost("{produtoId:guid}/ajuste")]
    [Authorize(Roles = Perfis.Gestao)]
    public Task<MovimentacaoDto> Ajuste(Guid produtoId, AjusteRequest dados, CancellationToken ct) =>
        servico.AjusteAsync(produtoId, dados, usuario.IdObrigatorio(), ct);
}
