using Mercadinho.Domain.Entities;
using Mercadinho.Domain.Enums;
using Mercadinho.Domain.Precos;
using Mercadinho.Domain.ValueObjects;

namespace Mercadinho.Application.Produtos;

/// <summary>
/// O que a API devolve sobre um produto, já com os nomes da categoria e do
/// fornecedor e a conta do preço (com as despesas da loja).
/// </summary>
public record ProdutoDto(
    Guid Id,
    int Codigo,
    string Nome,
    string? Descricao,
    string? CodigoBarras,
    Unidade Unidade,
    Guid? CategoriaId,
    string? CategoriaNome,
    Guid? FornecedorId,
    int? FornecedorCodigo,
    string? FornecedorNome,
    decimal PrecoCusto,
    decimal PrecoVenda,
    decimal MargemPercentual,
    decimal? MarkupPercentual,
    decimal PerdaPercentual,
    decimal EstoqueMinimo,
    bool Ativo,
    ContaDoPrecoDto Preco)
{
    public static ProdutoDto De(Produto p, ParametrosDeVenda despesas) => new(
        p.Id, p.Codigo, p.Nome, p.Descricao, p.CodigoBarras?.Valor, p.Unidade,
        p.CategoriaId, p.Categoria?.Nome,
        p.FornecedorId, p.Fornecedor?.Codigo, p.Fornecedor?.NomeFantasia ?? p.Fornecedor?.RazaoSocial,
        p.PrecoCusto, p.PrecoVenda, p.MargemPercentual, p.MarkupPercentual, p.PerdaPercentual,
        p.EstoqueMinimo, p.Ativo,
        ContaDoPrecoDto.De(new CalculoDePreco(p.PrecoCusto, p.PrecoVenda, p.PerdaPercentual, despesas)));
}

/// <summary>A conta do preço de venda, por unidade. Veja <see cref="CalculoDePreco"/>.</summary>
public record ContaDoPrecoDto(
    decimal CustoComPerda,
    decimal ValorPerda,
    decimal LucroBruto,
    decimal MargemBrutaPercentual,
    decimal? MarkupPercentual,
    decimal ValorImposto,
    decimal ValorTaxaCartao,
    decimal ValorDespesasFixas,
    decimal LucroLiquido,
    decimal MargemLiquidaPercentual,
    decimal? PrecoMinimo,
    SituacaoDoPreco Situacao)
{
    public static ContaDoPrecoDto De(CalculoDePreco c) => new(
        c.CustoComPerda, c.ValorPerda, c.LucroBruto, c.MargemBrutaPercentual, c.MarkupPercentual,
        c.ValorImposto, c.ValorTaxaCartao, c.ValorDespesasFixas, c.LucroLiquido,
        c.MargemLiquidaPercentual, c.PrecoMinimo, c.Situacao);
}

public record SalvarProdutoRequest(
    string Nome,
    Unidade Unidade,
    decimal PrecoVenda,
    decimal PrecoCusto = 0,
    string? CodigoBarras = null,
    string? Descricao = null,
    Guid? CategoriaId = null,
    Guid? FornecedorId = null,
    decimal EstoqueMinimo = 0,
    decimal PerdaPercentual = 0);

/// <summary>Põe o produto na tabela de um fornecedor (ou tira, com null).</summary>
public record TrocarFornecedorRequest(Guid? FornecedorId);

/// <summary>Filtros da tabela de produtos. Tudo opcional.</summary>
public record FiltroDeProdutos(
    string? Busca = null,
    Guid? CategoriaId = null,
    Guid? FornecedorId = null,
    bool IncluirInativos = false);

public interface IProdutoRepositorio
{
    /// <summary>Lista com a categoria e o fornecedor já carregados.</summary>
    Task<List<Produto>> ListarAsync(FiltroDeProdutos filtro, CancellationToken ct);

    Task<Produto?> BuscarAsync(Guid id, CancellationToken ct);

    Task<Produto?> BuscarPorCodigoAsync(int codigo, CancellationToken ct);

    Task<bool> CodigoBarrasEmUsoAsync(CodigoBarras codigo, Guid? ignorarId, CancellationToken ct);

    void Adicionar(Produto produto);

    Task SalvarAsync(CancellationToken ct);
}
