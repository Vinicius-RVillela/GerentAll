using System.Text.Json.Serialization;
using GerentAll.Domain.Entities;
using GerentAll.Domain.Financeiro;

namespace GerentAll.Domain.Estoque;

/// <summary>Como o cliente recebeu de volta o que pagou.</summary>
[JsonConverter(typeof(JsonStringEnumConverter<FormaDeRessarcimento>))]
public enum FormaDeRessarcimento
{
    Dinheiro,
    Pix,

    /// <summary>Levou outro produto no lugar.</summary>
    Troca,

    /// <summary>Vale para usar numa próxima compra.</summary>
    Credito,
}

/// <summary>
/// Uma devolução de cliente: a venda de onde saiu, como o cliente foi
/// ressarcido, quanto e por quê. Cada produto que voltou é uma
/// <see cref="MovimentacaoDeEstoque"/> do tipo DevolucaoCliente ligada a ela.
/// Espelha a tabela <c>devolucao_cliente</c>.
/// </summary>
public class DevolucaoDeCliente
{
    public Guid Id { get; private set; } = Guid.CreateVersion7();

    /// <summary>Número para as pessoas (Devolução nº 12). Quem dá é o banco, ao gravar.</summary>
    public int Numero { get; private set; }

    public Guid VendaId { get; private set; }
    public FormaDeRessarcimento Ressarcimento { get; private set; }

    /// <summary>Quanto voltou para o cliente: a soma do que ele pagou pelos itens devolvidos.</summary>
    public decimal Valor { get; private set; }

    /// <summary>A parte do <see cref="Valor"/> que abateu o fiado da venda: não sai do caixa nem vira vale.</summary>
    public decimal AbatidoNoFiado { get; private set; }

    public string Motivo { get; private set; } = null!;
    public Guid UsuarioId { get; private set; }
    public DateTime OcorridaEm { get; private set; }

    private readonly List<MovimentacaoDeEstoque> _itens = [];
    public IReadOnlyList<MovimentacaoDeEstoque> Itens => _itens;

    private DevolucaoDeCliente() { }

    public DevolucaoDeCliente(Guid vendaId, FormaDeRessarcimento ressarcimento, string motivo, Guid usuarioId,
        DateTime quando)
    {
        if (vendaId == Guid.Empty)
            throw new ArgumentException("Informe a venda de origem da devolução.", nameof(vendaId));
        if (!Enum.IsDefined(ressarcimento))
            throw new ArgumentException("Forma de ressarcimento inválida.", nameof(ressarcimento));

        var motivoLimpo = Textos.LimparOuNulo(motivo)
            ?? throw new ArgumentException("Informe o motivo da devolução.", nameof(motivo));
        if (motivoLimpo.Length > MovimentacaoDeEstoque.TamanhoMaximoMotivo)
            throw new ArgumentException(
                $"O motivo pode ter no máximo {MovimentacaoDeEstoque.TamanhoMaximoMotivo} caracteres.", nameof(motivo));

        VendaId = vendaId;
        Ressarcimento = ressarcimento;
        Motivo = motivoLimpo;
        UsuarioId = usuarioId;
        OcorridaEm = quando;
    }

    /// <summary>
    /// RN-3.16: depois de todos os itens, abate o que o cliente ainda deve desta venda (se ela teve fiado).
    /// </summary>
    public void AbaterDoFiado(ContaAReceber? conta) => AbatidoNoFiado = conta?.AbaterDevolucao(Valor) ?? 0m;

    /// <summary>
    /// Um produto que voltou. <paramref name="valor"/> é o que o cliente pagou
    /// por esta quantidade; ele entra no total ressarcido.
    /// </summary>
    public MovimentacaoDeEstoque Devolver(Produto produto, decimal quantidade, decimal valor, Lote? lote = null)
    {
        if (_itens.Any(m => m.ProdutoId == produto.Id))
            throw new ArgumentException($"{produto.Nome} aparece duas vezes na devolução.", "itens");
        if (valor < 0)
            throw new ArgumentException("O valor devolvido não pode ser negativo.", nameof(valor));

        var item = MovimentacaoDeEstoque.DevolucaoDeCliente(
            produto, VendaId, quantidade, Motivo, UsuarioId, OcorridaEm, lote, Id);
        _itens.Add(item);
        Valor += decimal.Round(valor, 2, MidpointRounding.AwayFromZero);
        return item;
    }
}
