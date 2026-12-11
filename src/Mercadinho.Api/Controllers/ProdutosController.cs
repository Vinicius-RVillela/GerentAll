using Mercadinho.Api.Autenticacao;
using Mercadinho.Application.Produtos;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;

namespace Mercadinho.Api.Controllers;

/// <summary>
/// Cadastro de produtos. Produto não é apagado: é desativado, para as
/// vendas e notas antigas continuarem apontando para ele.
/// </summary>
[ApiController]
[Route("api/produtos")]
public class ProdutosController(ProdutoService servico) : ControllerBase
{
    /// <summary>
    /// Tabela de produtos. A busca acha pelo código interno, pelo código de
    /// barras ou por parte do nome.
    /// </summary>
    [HttpGet]
    public async Task<List<ProdutoDto>> Listar(
        [FromQuery] string? busca, [FromQuery] Guid? categoriaId, [FromQuery] Guid? fornecedorId,
        [FromQuery] bool incluirInativos, [FromQuery] bool soComPendenciaFiscal, CancellationToken ct) =>
        Sigilo(await servico.ListarAsync(
            new FiltroDeProdutos(busca, categoriaId, fornecedorId, incluirInativos, soComPendenciaFiscal), ct));

    [HttpGet("{id:guid}")]
    public async Task<ProdutoDto> Buscar(Guid id, CancellationToken ct) => Sigilo(await servico.BuscarAsync(id, ct));

    /// <summary>Acha pelo código interno: /api/produtos/codigo/7.</summary>
    [HttpGet("codigo/{codigo:int}")]
    public async Task<ProdutoDto> BuscarPorCodigo(int codigo, CancellationToken ct) =>
        Sigilo(await servico.BuscarPorCodigoAsync(codigo, ct));

    /// <summary>O que mudou no produto, quem mudou e quando (inclui as mudanças de custo).</summary>
    [HttpGet("{id:guid}/historico")]
    [Authorize(Roles = Perfis.Gestao)]
    public Task<List<AlteracaoDoProdutoDto>> Historico(Guid id, CancellationToken ct) =>
        servico.HistoricoAsync(id, ct);

    /// <summary>Põe o produto na tabela de um fornecedor; fornecedorId null tira.</summary>
    [HttpPut("{id:guid}/fornecedor")]
    [Authorize(Roles = Perfis.Gestao)]
    public Task<ProdutoDto> TrocarFornecedor(Guid id, TrocarFornecedorRequest dados, CancellationToken ct) =>
        servico.TrocarFornecedorAsync(id, dados.FornecedorId, ct);

    [HttpPost]
    [Authorize(Roles = Perfis.Gestao)]
    [ProducesResponseType<ProdutoDto>(StatusCodes.Status201Created)]
    public async Task<IActionResult> Criar(SalvarProdutoRequest dados, CancellationToken ct)
    {
        var criado = await servico.CriarAsync(dados, ct);
        return CreatedAtAction(nameof(Buscar), new { id = criado.Id }, criado);
    }

    [HttpPut("{id:guid}")]
    [Authorize(Roles = Perfis.Gestao)]
    public Task<ProdutoDto> Atualizar(Guid id, SalvarProdutoRequest dados, CancellationToken ct) =>
        servico.AtualizarAsync(id, dados, ct);

    [HttpPut("{id:guid}/preco-venda")]
    [Authorize(Roles = Perfis.Gestao)]
    public Task<ProdutoDto> AlterarPrecoDeVenda(Guid id, AlterarPrecoDeVendaRequest dados, CancellationToken ct) =>
        servico.AlterarPrecoDeVendaAsync(id, dados.PrecoVenda, ct);

    [HttpPost("{id:guid}/desativar")]
    [Authorize(Roles = Perfis.Gestao)]
    public async Task<IActionResult> Desativar(Guid id, CancellationToken ct)
    {
        await servico.DesativarAsync(id, ct);
        return NoContent();
    }

    [HttpPost("{id:guid}/ativar")]
    [Authorize(Roles = Perfis.Gestao)]
    public async Task<IActionResult> Ativar(Guid id, CancellationToken ct)
    {
        await servico.AtivarAsync(id, ct);
        return NoContent();
    }

    // O Operador consulta o produto sem o custo e a margem da loja.
    private ProdutoDto Sigilo(ProdutoDto p) => User.EhGestao() ? p : p.SemCusto();
    private List<ProdutoDto> Sigilo(List<ProdutoDto> lista) => User.EhGestao() ? lista : lista.Select(p => p.SemCusto()).ToList();
}
