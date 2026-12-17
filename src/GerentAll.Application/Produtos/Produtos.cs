using GerentAll.Domain.Entities;
using GerentAll.Domain.Enums;
using GerentAll.Domain.Fiscal;
using GerentAll.Domain.Precos;
using GerentAll.Domain.ValueObjects;

namespace GerentAll.Application.Produtos;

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
    // Custo, margem, perda e a conta do preço vão vazios (null) para o Operador.
    decimal? PrecoCusto,
    decimal PrecoVenda,
    decimal? MargemPercentual,
    decimal? MarkupPercentual,
    decimal? PerdaPercentual,
    decimal EstoqueMinimo,
    bool Ativo,
    ContaDoPrecoDto? Preco,
    FiscalDoProdutoDto? Fiscal = null,
    TipoDeItem Tipo = TipoDeItem.Produto)
{
    /// <summary>O mesmo produto sem o que revela a margem da loja.</summary>
    public ProdutoDto SemCusto() => this with
    {
        PrecoCusto = null, MargemPercentual = null, MarkupPercentual = null, PerdaPercentual = null, Preco = null,
    };

    public static ProdutoDto De(Produto p, ParametrosDeVenda despesas, RegimeTributario? regimeDaLoja = null) => new(
        p.Id, p.Codigo, p.Nome, p.Descricao, p.CodigoBarras?.Valor, p.Unidade,
        p.CategoriaId, p.Categoria?.Nome,
        p.FornecedorId, p.Fornecedor?.Codigo, p.Fornecedor?.NomeFantasia ?? p.Fornecedor?.RazaoSocial,
        p.PrecoCusto, p.PrecoVenda, p.MargemPercentual, p.MarkupPercentual, p.PerdaPercentual,
        p.EstoqueMinimo, p.Ativo,
        ContaDoPrecoDto.De(new CalculoDePreco(p.PrecoCusto, p.PrecoVenda, p.PerdaPercentual, despesas)),
        FiscalDoProdutoDto.De(p.Fiscal, regimeDaLoja),
        p.Tipo);
}

/// <summary>
/// Dados fiscais do produto, com os códigos da NFC-e já calculados pelo
/// regime da loja (null sem o regime) e o que falta para emitir.
/// </summary>
public record FiscalDoProdutoDto(
    string? Ncm,
    string? Cest,
    OrigemDaMercadoria Origem,
    TributacaoIcms Icms,
    decimal? AliquotaIcms,
    TributacaoPisCofins PisCofins,
    string? Cfop,
    string? SituacaoIcms,
    string? SituacaoPisCofins,
    IReadOnlyList<string> Pendencias)
{
    public static FiscalDoProdutoDto De(FiscalDoProduto f, RegimeTributario? regimeDaLoja)
    {
        var codigos = f.Codigos(regimeDaLoja);
        return new(f.Ncm, f.Cest, f.Origem, f.Icms, f.AliquotaIcms, f.PisCofins,
            codigos?.Cfop,
            codigos is null ? null : $"{(codigos.Csosn ? "CSOSN" : "CST")} {codigos.SituacaoIcms}",
            codigos?.SituacaoPisCofins,
            f.Pendencias(regimeDaLoja));
    }
}

/// <summary>O que a tela manda dos dados fiscais. Vazio no NCM e no CEST quer dizer "não sei ainda".</summary>
public record FiscalDoProdutoRequest(
    string? Ncm = null,
    string? Cest = null,
    OrigemDaMercadoria Origem = OrigemDaMercadoria.Nacional,
    TributacaoIcms Icms = TributacaoIcms.Tributado,
    decimal? AliquotaIcms = null,
    TributacaoPisCofins PisCofins = TributacaoPisCofins.Normal)
{
    public FiscalDoProduto Criar() => FiscalDoProduto.Criar(Ncm, Cest, Origem, Icms, AliquotaIcms, PisCofins);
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
    decimal PerdaPercentual = 0,
    // Sem os dados fiscais (null), o produto fica com os que já tinha.
    FiscalDoProdutoRequest? Fiscal = null,
    // Sem o tipo (null): produto ao criar; ao alterar, fica o que já era.
    TipoDeItem? Tipo = null);

/// <summary>Põe o produto na tabela de um fornecedor (ou tira, com null).</summary>
public record TrocarFornecedorRequest(Guid? FornecedorId);

/// <summary>Só o preço de venda (ex.: aplicar o reajuste sugerido pelo alerta de margem).</summary>
public record AlterarPrecoDeVendaRequest(decimal PrecoVenda);

/// <summary>Filtros da tabela de produtos. Tudo opcional.</summary>
public record FiltroDeProdutos(
    string? Busca = null,
    Guid? CategoriaId = null,
    Guid? FornecedorId = null,
    bool IncluirInativos = false,
    bool SoComPendenciaFiscal = false);

/// <summary>Uma mudança do produto, como o banco gravou (campo da tabela e valores em texto).</summary>
public record AlteracaoLida(string Campo, string? ValorAntigo, string? ValorNovo, string? Usuario, DateTime AlteradoEmUtc);

/// <summary>Uma mudança do produto, pronta para mostrar.</summary>
public record AlteracaoDoProdutoDto(string Campo, string? De, string? Para, string? Usuario, DateTime AlteradoEm);

public interface IProdutoRepositorio
{
    /// <summary>As últimas mudanças do produto, da mais nova para a mais antiga.</summary>
    Task<List<AlteracaoLida>> HistoricoAsync(Guid produtoId, int limite, CancellationToken ct);

    /// <summary>Lista com a categoria e o fornecedor já carregados.</summary>
    Task<List<Produto>> ListarAsync(FiltroDeProdutos filtro, CancellationToken ct);

    Task<Produto?> BuscarAsync(Guid id, CancellationToken ct);

    Task<Produto?> BuscarPorCodigoAsync(int codigo, CancellationToken ct);

    Task<bool> CodigoBarrasEmUsoAsync(CodigoBarras codigo, Guid? ignorarId, CancellationToken ct);

    Task<Produto?> BuscarPorCodigoBarrasAsync(CodigoBarras codigo, CancellationToken ct);

    /// <summary>Se o item já tem movimentação de estoque ou venda.</summary>
    Task<bool> TemMovimentacaoAsync(Guid produtoId, CancellationToken ct);

    void Adicionar(Produto produto);

    Task SalvarAsync(CancellationToken ct);
}
