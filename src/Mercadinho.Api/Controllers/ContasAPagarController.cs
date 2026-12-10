using Mercadinho.Api.Autenticacao;
using Mercadinho.Application.Comum;
using Mercadinho.Application.Financeiro;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;

namespace Mercadinho.Api.Controllers;

/// <summary>
/// Contas a pagar: parcelas das notas e contas lançadas à mão, com pagamentos
/// parciais. Só Gerente e Admin: é o financeiro da loja.
/// </summary>
[ApiController]
[Route("api/contas-a-pagar")]
[Authorize(Roles = Perfis.Gestao)]
public class ContasAPagarController(ContaAPagarService servico, IUsuarioAtual usuario, ILogger<ContasAPagarController> log)
    : ControllerBase
{
    [HttpGet]
    public Task<List<ContaAPagarDto>> Listar([FromQuery] FiltroDeSituacao situacao, [FromQuery] DateOnly? de,
        [FromQuery] DateOnly? ate, [FromQuery] Guid? fornecedorId, [FromQuery] Guid? notaId, [FromQuery] string? busca,
        [FromQuery] Guid? pedidoId, CancellationToken ct) =>
        servico.ListarAsync(new FiltroDeContas(situacao, de, ate, fornecedorId, notaId, busca, pedidoId), ct);

    /// <summary>Vencidas, de hoje, dos próximos 7 dias e as próximas: para o painel.</summary>
    [HttpGet("resumo")]
    public Task<ResumoDeContasDto> Resumo(CancellationToken ct) => servico.ResumoAsync(ct);

    [HttpGet("{id:guid}")]
    public Task<ContaAPagarDto> Buscar(Guid id, CancellationToken ct) => servico.BuscarAsync(id, ct);

    [HttpPost]
    public async Task<IActionResult> Criar(SalvarContaRequest dados, CancellationToken ct)
    {
        var conta = await servico.CriarAsync(dados, usuario.IdObrigatorio(), ct);
        return CreatedAtAction(nameof(Buscar), new { id = conta.Id }, conta);
    }

    [HttpPut("{id:guid}")]
    public async Task<ContaAPagarDto> Alterar(Guid id, SalvarContaRequest dados, CancellationToken ct)
    {
        var antes = await servico.BuscarAsync(id, ct);
        var depois = await servico.AlterarAsync(id, dados, ct);
        if (antes.Valor != depois.Valor || antes.Vencimento != depois.Vencimento)
            log.LogWarning("Usuário {Usuario} alterou a conta a pagar {Conta}: valor {ValorAntes} → {ValorDepois}, " +
                           "vencimento {VencimentoAntes} → {VencimentoDepois}.",
                usuario.Id, id, antes.Valor, depois.Valor, antes.Vencimento, depois.Vencimento);
        return depois;
    }

    [HttpDelete("{id:guid}")]
    public async Task<IActionResult> Excluir(Guid id, CancellationToken ct)
    {
        await servico.ExcluirAsync(id, ct);
        log.LogInformation("Usuário {Usuario} excluiu a conta a pagar {Conta}.", usuario.Id, id);
        return NoContent();
    }

    [HttpPost("{id:guid}/pagamentos")]
    public Task<ContaAPagarDto> Pagar(Guid id, PagarContaRequest dados, CancellationToken ct) =>
        servico.PagarAsync(id, dados, usuario.IdObrigatorio(), ct);

    [HttpDelete("{id:guid}/pagamentos/{pagamentoId:long}")]
    public async Task<ContaAPagarDto> DesfazerPagamento(Guid id, long pagamentoId, CancellationToken ct)
    {
        var conta = await servico.DesfazerPagamentoAsync(id, pagamentoId, ct);
        log.LogWarning("Usuário {Usuario} desfez o pagamento {Pagamento} da conta {Conta}.", usuario.Id, pagamentoId, id);
        return conta;
    }
}
