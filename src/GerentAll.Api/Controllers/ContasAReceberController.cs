using GerentAll.Api.Autenticacao;
using GerentAll.Application.Comum;
using GerentAll.Application.Financeiro;
using GerentAll.Domain.Empresa;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;

namespace GerentAll.Api.Controllers;

/// <summary>
/// Contas a receber do fiado: o que os clientes devem, recebimento com multa e juros, estorno e lançamento manual.
/// Só Gerente e Admin: é o financeiro da loja. O fiado nasce na venda (PDV), não aqui.
/// </summary>
[ApiController]
[Route("api/contas-a-receber")]
[Authorize(Roles = Perfis.Gestao)]
[ExigeModulo(Modulo.Fiado)]
public class ContasAReceberController(ContaAReceberService servico, IUsuarioAtual usuario, ILogger<ContasAReceberController> log)
    : ControllerBase
{
    [HttpGet]
    public Task<List<ContaAReceberDto>> Listar([FromQuery] FiltroDeContaAReceber situacao, [FromQuery] Guid? clienteId,
        [FromQuery] string? busca, CancellationToken ct) =>
        servico.ListarAsync(situacao, clienteId, busca, ct);

    [HttpGet("resumo")]
    public Task<ResumoDeContasAReceberDto> Resumo(CancellationToken ct) => servico.ResumoAsync(ct);

    /// <summary>Quem está com fiado vencido, o total de hoje e o texto de cobrança de cada um (só leitura).</summary>
    /// <summary>Os caixas com turno aberto: onde o dinheiro recebido pode entrar.</summary>
    [HttpGet("caixas-abertos")]
    public Task<List<CaixaAbertoDto>> CaixasAbertos(CancellationToken ct) => servico.CaixasAbertosAsync(ct);

    [HttpGet("cobranca")]
    public Task<CobrancaDoFiadoDto> Cobranca(CancellationToken ct) => servico.CobrancaAsync(ct);

    /// <summary>O limite, o que o cliente deve e o que ainda cabe no fiado dele.</summary>
    [HttpGet("credito/{clienteId:guid}")]
    public Task<CreditoDoClienteDto> Credito(Guid clienteId, CancellationToken ct) => servico.CreditoAsync(clienteId, ct);

    [HttpGet("{id:guid}")]
    public Task<ContaAReceberDto> Buscar(Guid id, CancellationToken ct) => servico.BuscarAsync(id, ct);

    /// <summary>Quanto custa receber <c>valor</c> da conta hoje (multa e juros incluídos).</summary>
    [HttpGet("{id:guid}/simulacao")]
    public Task<SimulacaoDeRecebimentoDto> Simular(Guid id, [FromQuery] decimal valor, CancellationToken ct) =>
        servico.SimularAsync(id, valor, ct);

    /// <summary>RN-3.17: lançamento manual (ex.: serviço a prazo), só do Gerente.</summary>
    [HttpPost]
    public async Task<IActionResult> Lancar(LancarContaAReceberRequest dados, CancellationToken ct)
    {
        var conta = await servico.LancarAsync(dados, usuario.IdObrigatorio(), ct);
        log.LogInformation("Usuário {Usuario} lançou a conta a receber {Conta} de R$ {Valor}.", usuario.Id, conta.Id, conta.Valor);
        return CreatedAtAction(nameof(Buscar), new { id = conta.Id }, conta);
    }

    [HttpPost("{id:guid}/recebimentos")]
    public async Task<ContaAReceberDto> Receber(Guid id, ReceberRequest dados, CancellationToken ct)
    {
        var conta = await servico.ReceberAsync(id, dados, usuario.IdObrigatorio(), ct);
        log.LogInformation("Usuário {Usuario} recebeu R$ {Valor} da conta a receber {Conta}.", usuario.Id, dados.Valor, id);
        return conta;
    }

    /// <summary>RN-3.12: estorno de um recebimento, só do Gerente, com motivo e no mesmo dia.</summary>
    [HttpPost("{id:guid}/recebimentos/{recebimentoId:guid}/estorno")]
    public async Task<ContaAReceberDto> Estornar(Guid id, Guid recebimentoId, EstornarRecebimentoRequest dados,
        CancellationToken ct)
    {
        var conta = await servico.EstornarAsync(id, recebimentoId, dados, usuario.IdObrigatorio(), ct);
        log.LogWarning("Usuário {Usuario} estornou o recebimento {Recebimento} da conta {Conta}.", usuario.Id, recebimentoId, id);
        return conta;
    }
}
