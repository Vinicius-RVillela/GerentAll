using Mercadinho.Api.Autenticacao;
using Mercadinho.Application.Fornecedores;
using Mercadinho.Domain.Fiscal;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;

namespace Mercadinho.Api.Controllers;

/// <summary>
/// Cadastro de fornecedores. Fornecedor não é apagado: é desativado,
/// para as notas antigas continuarem apontando para ele.
/// </summary>
[ApiController]
[Route("api/fornecedores")]
public class FornecedoresController(FornecedorService servico) : ControllerBase
{
    /// <summary>Lista os fornecedores, com busca por nome ou CNPJ.</summary>
    [HttpGet]
    public async Task<List<FornecedorDto>> Listar(
        [FromQuery] string? busca, [FromQuery] bool incluirInativos,
        CancellationToken ct)
    {
        var lista = await servico.ListarAsync(busca, incluirInativos, ct);
        return User.EhGestao() ? lista : lista.Select(f => f.SemFiscal()).ToList();
    }

    [HttpGet("{id:guid}")]
    public async Task<FornecedorDto> Buscar(Guid id, CancellationToken ct)
    {
        var f = await servico.BuscarAsync(id, ct);
        return User.EhGestao() ? f : f.SemFiscal();
    }

    [HttpPost]
    [Authorize(Roles = Perfis.Gestao)]
    [ProducesResponseType<FornecedorDto>(StatusCodes.Status201Created)]
    public async Task<IActionResult> Criar(
        SalvarFornecedorRequest dados, CancellationToken ct)
    {
        var criado = await servico.CriarAsync(dados, ct);
        return CreatedAtAction(nameof(Buscar), new { id = criado.Id }, criado);
    }

    [HttpPut("{id:guid}")]
    [Authorize(Roles = Perfis.Gestao)]
    public Task<FornecedorDto> Atualizar(
        Guid id, SalvarFornecedorRequest dados, CancellationToken ct) =>
        servico.AtualizarAsync(id, dados, ct);

    [HttpPost("{id:guid}/desativar")]
    [Authorize(Roles = Perfis.Gestao)]
    public async Task<IActionResult> Desativar(Guid id, CancellationToken ct)
    {
        await servico.DesativarAsync(id, ct);
        return NoContent();
    }

    /// <summary>Apaga de vez (pedido do titular). Só o Admin, e só sem notas importadas.</summary>
    [HttpDelete("{id:guid}")]
    [Authorize(Roles = Perfis.Admin)]
    public async Task<IActionResult> Apagar(Guid id, CancellationToken ct)
    {
        await servico.ApagarAsync(id, ct);
        return NoContent();
    }

    [HttpPost("{id:guid}/ativar")]
    [Authorize(Roles = Perfis.Gestao)]
    public async Task<IActionResult> Ativar(Guid id, CancellationToken ct)
    {
        await servico.AtivarAsync(id, ct);
        return NoContent();
    }

    /// <summary>
    /// Resumo fiscal do cadastro em edição (não grava nada): onde cada
    /// imposto é devido, quem paga, crédito e retenções.
    /// </summary>
    [HttpPost("resumo-fiscal")]
    [Authorize(Roles = Perfis.Gestao)]
    public Task<IReadOnlyList<AvisoFiscal>> ResumoFiscal(
        SalvarFornecedorRequest dados, CancellationToken ct) =>
        servico.ResumoFiscalAsync(dados, ct);

    /// <summary>Dados públicos do CNPJ na Receita Federal, para preencher o cadastro.</summary>
    [HttpGet("consulta-cnpj/{cnpj}")]
    [Authorize(Roles = Perfis.Gestao)]
    public Task<DadosDaReceita> ConsultarCnpj(string cnpj, CancellationToken ct) =>
        servico.ConsultarCnpjAsync(cnpj, ct);
}
