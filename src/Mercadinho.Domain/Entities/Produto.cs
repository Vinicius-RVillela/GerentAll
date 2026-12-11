using Mercadinho.Domain.Enums;
using Mercadinho.Domain.Fiscal;
using Mercadinho.Domain.ValueObjects;

namespace Mercadinho.Domain.Entities;

/// <summary>
/// Produto vendido no mercadinho.
/// O saldo do estoque NÃO fica aqui: ele é a soma das movimentações (Fase 2).
/// </summary>
public class Produto
{
    public const int TamanhoMaximoNome = 120;
    public const int TamanhoMaximoDescricao = 500;

    public Guid Id { get; private set; } = Guid.CreateVersion7();

    /// <summary>Código interno (1, 2, 3...), dado pelo banco ao gravar. Até lá fica 0.</summary>
    public int Codigo { get; private set; }
    public string Nome { get; private set; } = null!;
    public string? Descricao { get; private set; }
    public CodigoBarras? CodigoBarras { get; private set; }
    public Unidade Unidade { get; private set; }
    public decimal PrecoCusto { get; private set; }
    public decimal PrecoVenda { get; private set; }
    public decimal EstoqueMinimo { get; private set; }
    public bool Ativo { get; private set; } = true;

    public Guid? CategoriaId { get; private set; }
    public Categoria? Categoria { get; private set; }

    /// <summary>Fornecedor principal: de quem a loja costuma comprar.</summary>
    public Guid? FornecedorId { get; private set; }
    public Fornecedor? Fornecedor { get; private set; }

    /// <summary>Quanto do produto costuma estragar, vencer ou quebrar, em %.</summary>
    public decimal PerdaPercentual { get; private set; }

    /// <summary>NCM, CEST, origem e tributação: o que a NFC-e precisa.</summary>
    public FiscalDoProduto Fiscal { get; private set; } = FiscalDoProduto.Vazio;

    /// <summary>Margem bruta, sobre o preço de venda. Ex.: custo 10 e venda 15 = 33,33%.</summary>
    public decimal MargemPercentual => Math.Round((PrecoVenda - PrecoCusto) / PrecoVenda * 100, 2);

    /// <summary>Markup, sobre o custo. Ex.: custo 10 e venda 15 = 50%. Sem custo, não tem.</summary>
    public decimal? MarkupPercentual =>
        PrecoCusto == 0 ? null : Math.Round((PrecoVenda - PrecoCusto) / PrecoCusto * 100, 2);

    // Usado só pelo Entity Framework para montar o objeto a partir do banco.
    private Produto() { }

    public Produto(
        string nome,
        Unidade unidade,
        decimal precoCusto,
        decimal precoVenda,
        CodigoBarras? codigoBarras = null,
        string? descricao = null,
        decimal estoqueMinimo = 0)
    {
        // O construtor usa os mesmos métodos de alteração: as regras ficam num lugar só.
        Renomear(nome);
        AlterarDescricao(descricao);
        DefinirUnidade(unidade);
        DefinirPrecos(precoCusto, precoVenda);
        DefinirEstoqueMinimo(estoqueMinimo);
        CodigoBarras = codigoBarras;
    }

    public void Renomear(string nome)
    {
        if (string.IsNullOrWhiteSpace(nome))
            throw new ArgumentException("O nome não pode ficar vazio.", nameof(nome));

        var limpo = nome.Trim();
        if (limpo.Length > TamanhoMaximoNome)
            throw new ArgumentException($"O nome pode ter no máximo {TamanhoMaximoNome} caracteres.", nameof(nome));

        Nome = limpo;
    }

    public void AlterarDescricao(string? descricao)
    {
        if (string.IsNullOrWhiteSpace(descricao))
        {
            Descricao = null;
            return;
        }

        var limpa = descricao.Trim();

        if (limpa.Length > TamanhoMaximoDescricao)
            throw new ArgumentException(
                $"A descrição pode ter no máximo {TamanhoMaximoDescricao} caracteres.", nameof(descricao));

        Descricao = limpa;
    }

    public void DefinirUnidade(Unidade unidade)
    {
        if (!Enum.IsDefined(unidade))
            throw new ArgumentException($"Unidade inválida: {unidade}.", nameof(unidade));
        Unidade = unidade;
    }

    public void DefinirPrecos(decimal custo, decimal venda)
    {
        if (custo < 0)
            throw new ArgumentException("O preço de custo não pode ser negativo.", nameof(custo));
        if (venda <= 0)
            throw new ArgumentException("O preço de venda precisa ser maior que zero.", nameof(venda));

        PrecoCusto = custo;
        PrecoVenda = venda;
    }

    public void DefinirCodigoBarras(CodigoBarras? codigo) => CodigoBarras = codigo;

    public void DefinirCategoria(Categoria? categoria)
    {
        Categoria = categoria;
        CategoriaId = categoria?.Id;
    }

    public void DefinirFornecedor(Fornecedor? fornecedor)
    {
        Fornecedor = fornecedor;
        FornecedorId = fornecedor?.Id;
    }

    public void DefinirPerda(decimal percentual)
    {
        if (percentual is < 0 or >= 100)
            throw new ArgumentException("A perda fica entre 0% e 99,99%.", nameof(percentual));
        PerdaPercentual = Math.Round(percentual, 2);
    }

    public void DefinirEstoqueMinimo(decimal minimo)
    {
        if (minimo < 0)
            throw new ArgumentException("O estoque mínimo não pode ser negativo.", nameof(minimo));
        EstoqueMinimo = minimo;
    }

    public void DefinirFiscal(FiscalDoProduto fiscal) =>
        Fiscal = fiscal ?? throw new ArgumentException("Informe os dados fiscais.", nameof(fiscal));

    /// <summary>
    /// Usa o que veio na nota de compra, mas só se o produto ainda não tem NCM:
    /// o que alguém já preencheu à mão não é trocado. Devolve se mudou.
    /// </summary>
    public bool CompletarFiscalPelaNota(FiscalDoProduto daNota)
    {
        if (Fiscal.Ncm is not null || daNota.Ncm is null)
            return false;
        Fiscal = daNota;
        return true;
    }

    /// <summary>Produto fora de linha: some das buscas, mas o histórico continua.</summary>
    public void Desativar() => Ativo = false;

    public void Ativar() => Ativo = true;
}
