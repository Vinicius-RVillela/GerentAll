using System.Text.Json.Serialization;
using Mercadinho.Domain.Entities;
using Mercadinho.Domain.Enums;

namespace Mercadinho.Domain.Estoque;

[JsonConverter(typeof(JsonStringEnumConverter<TipoDeMovimentacao>))]
public enum TipoDeMovimentacao
{
    Entrada,
    Venda,
    Avaria,
    DevolucaoFornecedor,
    DevolucaoCliente,
    Ajuste,
}

public static class Unidades
{
    /// <summary>KG e L podem ter 0,350; UN, CX e FD só inteiros.</summary>
    public static bool AceitaFracao(this Unidade u) => u is Unidade.KG or Unidade.L;
}

/// <summary>Lote de um produto, com o código do fabricante e a validade (se tiver).</summary>
public class Lote
{
    public const int TamanhoMaximoCodigo = 40;

    public Guid Id { get; private set; } = Guid.CreateVersion7();
    public Guid ProdutoId { get; private set; }
    public string? Codigo { get; private set; }
    public DateOnly? Validade { get; private set; }

    private Lote() { }

    public Lote(Guid produtoId, string? codigo, DateOnly? validade)
    {
        var limpo = string.IsNullOrWhiteSpace(codigo) ? null : codigo.Trim();
        if (limpo?.Length > TamanhoMaximoCodigo)
            throw new ArgumentException($"O código do lote pode ter no máximo {TamanhoMaximoCodigo} caracteres.", nameof(codigo));
        if (limpo is null && validade is null)
            throw new ArgumentException("Lote precisa de código ou de validade.", nameof(codigo));

        ProdutoId = produtoId;
        Codigo = limpo;
        Validade = validade;
    }
}

/// <summary>
/// Uma linha do livro-razão do estoque. Nunca é alterada nem apagada: o
/// saldo é a soma das quantidades (entrada positiva, saída negativa).
/// O banco confere tudo de novo no trigger tg_mov_valida.
/// </summary>
public class MovimentacaoDeEstoque
{
    public const int TamanhoMaximoMotivo = 200;

    public long Id { get; private set; }
    public Guid ProdutoId { get; private set; }
    public Guid? LoteId { get; private set; }
    public Lote? Lote { get; private set; }
    public TipoDeMovimentacao Tipo { get; private set; }
    public decimal Quantidade { get; private set; }
    public decimal? CustoUnitario { get; private set; }
    public string? Motivo { get; private set; }
    public Guid? NotaEntradaId { get; private set; }
    public Guid UsuarioId { get; private set; }
    public DateTime OcorridoEm { get; private set; }

    private MovimentacaoDeEstoque() { }

    private MovimentacaoDeEstoque(Produto produto, TipoDeMovimentacao tipo, decimal quantidade, Guid usuarioId,
        DateTime quando, string? motivo = null, decimal? custo = null, Lote? lote = null, Guid? notaId = null)
    {
        if (quantidade == 0)
            throw new ArgumentException("A quantidade não pode ser zero.", nameof(quantidade));
        if (!produto.Unidade.AceitaFracao() && quantidade != decimal.Truncate(quantidade))
            throw new ArgumentException(
                $"{produto.Nome} é vendido em {produto.Unidade}: a quantidade tem que ser inteira.", nameof(quantidade));
        if (decimal.Round(quantidade, 3) != quantidade)
            throw new ArgumentException("Use no máximo 3 casas decimais na quantidade.", nameof(quantidade));
        if (lote is not null && lote.ProdutoId != produto.Id)
            throw new ArgumentException("O lote é de outro produto.", nameof(lote));

        var motivoLimpo = string.IsNullOrWhiteSpace(motivo) ? null : motivo.Trim();
        if (motivoLimpo?.Length > TamanhoMaximoMotivo)
            throw new ArgumentException($"O motivo pode ter no máximo {TamanhoMaximoMotivo} caracteres.", nameof(motivo));
        if (tipo is TipoDeMovimentacao.Avaria or TipoDeMovimentacao.Ajuste && motivoLimpo is null)
            throw new ArgumentException("Informe o motivo.", nameof(motivo));
        if (custo is < 0)
            throw new ArgumentException("O custo não pode ser negativo.", nameof(custo));

        ProdutoId = produto.Id;
        Tipo = tipo;
        Quantidade = quantidade;
        UsuarioId = usuarioId;
        OcorridoEm = quando;
        Motivo = motivoLimpo;
        CustoUnitario = custo is null ? null : decimal.Round(custo.Value, 4);
        Lote = lote;
        LoteId = lote?.Id;
        NotaEntradaId = notaId;
    }

    public static MovimentacaoDeEstoque Entrada(Produto produto, decimal quantidade, decimal? custoUnitario,
        Guid usuarioId, DateTime quando, Lote? lote = null, Guid? notaId = null, string? motivo = null)
    {
        if (quantidade <= 0)
            throw new ArgumentException("A entrada precisa de quantidade maior que zero.", nameof(quantidade));
        return new(produto, TipoDeMovimentacao.Entrada, quantidade, usuarioId, quando, motivo, custoUnitario, lote, notaId);
    }

    /// <summary>Produto que estragou, venceu ou quebrou. A quantidade vem positiva e sai do estoque.</summary>
    public static MovimentacaoDeEstoque Avaria(Produto produto, decimal quantidade, string motivo,
        decimal saldoAtual, Guid usuarioId, DateTime quando, Lote? lote = null, decimal? saldoDoLote = null)
    {
        if (quantidade <= 0)
            throw new ArgumentException("A avaria precisa de quantidade maior que zero.", nameof(quantidade));
        if (quantidade > saldoAtual)
            throw new ArgumentException($"Só há {saldoAtual:0.###} em estoque.", nameof(quantidade));
        if (lote is not null && saldoDoLote is { } s && quantidade > s)
            throw new ArgumentException($"Só há {s:0.###} neste lote.", nameof(quantidade));
        return new(produto, TipoDeMovimentacao.Avaria, -quantidade, usuarioId, quando, motivo, lote: lote);
    }

    /// <summary>
    /// Venda lançada à mão (sem cupom do caixa). A quantidade vem positiva e
    /// sai do estoque. Não entra no faturamento: isso é da venda do caixa.
    /// </summary>
    public static MovimentacaoDeEstoque Venda(Produto produto, decimal quantidade, decimal saldoAtual,
        Guid usuarioId, DateTime quando, Lote? lote = null, decimal? saldoDoLote = null, string? motivo = null)
    {
        if (!produto.Ativo)
            throw new ArgumentException("Produto desativado não pode ser vendido.", nameof(produto));
        if (quantidade <= 0)
            throw new ArgumentException("A venda precisa de quantidade maior que zero.", nameof(quantidade));
        if (quantidade > saldoAtual)
            throw new ArgumentException($"Só há {saldoAtual:0.###} em estoque.", nameof(quantidade));
        if (lote is not null && saldoDoLote is { } s && quantidade > s)
            throw new ArgumentException($"Só há {s:0.###} neste lote.", nameof(quantidade));
        return new(produto, TipoDeMovimentacao.Venda, -quantidade, usuarioId, quando, motivo, lote: lote);
    }

    /// <summary>
    /// Inventário: a pessoa conta o que tem na prateleira e o ajuste é a
    /// diferença para o saldo do sistema (pode ser para mais ou para menos).
    /// </summary>
    public static MovimentacaoDeEstoque Ajuste(Produto produto, decimal saldoContado, decimal saldoAtual,
        string motivo, Guid usuarioId, DateTime quando)
    {
        if (saldoContado < 0)
            throw new ArgumentException("O saldo contado não pode ser negativo.", nameof(saldoContado));
        var diferenca = saldoContado - saldoAtual;
        if (diferenca == 0)
            throw new ArgumentException("O saldo do sistema já é esse: não há o que ajustar.", nameof(saldoContado));
        return new(produto, TipoDeMovimentacao.Ajuste, diferenca, usuarioId, quando, motivo);
    }
}
