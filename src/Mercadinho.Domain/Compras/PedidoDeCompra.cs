using System.Text.Json.Serialization;

namespace Mercadinho.Domain.Compras;

[JsonConverter(typeof(JsonStringEnumConverter<StatusDoPedido>))]
public enum StatusDoPedido
{
    /// <summary>Ainda montando: dá para mudar tudo e excluir.</summary>
    Rascunho,
    /// <summary>Já foi para o fornecedor. Os itens ainda mudam (preço confirmado, quantidade acertada).</summary>
    Enviado,
    /// <summary>A nota do pedido foi importada.</summary>
    Recebido,
    Cancelado,
}

/// <summary>
/// Pedido de compra ao fornecedor. Os itens vêm da tabela dele (o que já foi
/// comprado dele, na unidade e com o preço da última nota), e o preço é só
/// referência: o fornecedor pode ter mudado. Quando a nota do pedido é
/// importada, o pedido fica recebido e as contas dele passam para a nota.
/// </summary>
public class PedidoDeCompra
{
    public const int TamanhoMaximoObservacao = 500;
    public const int MaximoDeItens = 300;

    private readonly List<ItemDoPedido> _itens = [];

    public Guid Id { get; private set; } = Guid.CreateVersion7();
    /// <summary>Número do pedido (AUTO_INCREMENT no banco).</summary>
    public int Numero { get; private set; }
    public Guid FornecedorId { get; private set; }
    public StatusDoPedido Status { get; private set; } = StatusDoPedido.Rascunho;
    public DateOnly? PrevisaoEntrega { get; private set; }
    public string? Observacao { get; private set; }
    public Guid? NotaEntradaId { get; private set; }
    public DateTime CriadoEm { get; private set; }
    public Guid CriadoPor { get; private set; }
    public DateTime? EnviadoEm { get; private set; }
    public IReadOnlyList<ItemDoPedido> Itens => _itens;

    /// <summary>Pelo preço de referência de cada item.</summary>
    public decimal ValorEstimado => _itens.Sum(i => i.ValorEstimado);

    /// <summary>Rascunho ou enviado: ainda espera a nota.</summary>
    public bool Aberto => Status is StatusDoPedido.Rascunho or StatusDoPedido.Enviado;

    private PedidoDeCompra() { }

    public PedidoDeCompra(Guid fornecedorId, Guid usuarioId, DateTime agora)
    {
        FornecedorId = fornecedorId;
        CriadoPor = usuarioId;
        CriadoEm = agora;
    }

    public void Alterar(DateOnly? previsaoEntrega, string? observacao)
    {
        GarantirAberto();
        var texto = string.IsNullOrWhiteSpace(observacao) ? null : observacao.Trim();
        if (texto?.Length > TamanhoMaximoObservacao)
            throw new ArgumentException($"A observação pode ter no máximo {TamanhoMaximoObservacao} caracteres.", nameof(observacao));
        PrevisaoEntrega = previsaoEntrega;
        Observacao = texto;
    }

    /// <summary>Troca a lista de itens. Cada produto aparece uma vez só.</summary>
    public void DefinirItens(IReadOnlyCollection<ItemDoPedido> itens)
    {
        GarantirAberto();
        if (itens.Count > MaximoDeItens)
            throw new ArgumentException($"O pedido pode ter no máximo {MaximoDeItens} itens.", nameof(itens));
        if (itens.GroupBy(i => i.ProdutoId).FirstOrDefault(g => g.Count() > 1) is { } repetido)
            throw new ArgumentException($"O produto \"{repetido.First().Descricao}\" está duas vezes no pedido.", nameof(itens));
        _itens.Clear();
        _itens.AddRange(itens);
    }

    public void MarcarComoEnviado(DateTime agora)
    {
        if (Status != StatusDoPedido.Rascunho)
            throw new ArgumentException("Só o pedido em rascunho é marcado como enviado.");
        if (_itens.Count == 0)
            throw new ArgumentException("Ponha pelo menos um item antes de enviar o pedido.");
        Status = StatusDoPedido.Enviado;
        EnviadoEm = agora;
    }

    public void Cancelar()
    {
        GarantirAberto();
        Status = StatusDoPedido.Cancelado;
    }

    /// <summary>A nota do pedido foi importada.</summary>
    public void Receber(Guid notaEntradaId)
    {
        if (!Aberto)
            throw new ArgumentException(
                $"O pedido nº {Numero} está {Status.ToString().ToLowerInvariant()}: só pedido em aberto recebe nota.", "pedidoCompraId");
        Status = StatusDoPedido.Recebido;
        NotaEntradaId = notaEntradaId;
    }

    private void GarantirAberto()
    {
        if (!Aberto)
            throw new ArgumentException($"O pedido já está {Status.ToString().ToLowerInvariant()} e não muda mais.");
    }
}

/// <summary>Um item do pedido, na unidade do fornecedor. O preço é o da última compra, só de referência.</summary>
public class ItemDoPedido
{
    public const int TamanhoMaximoDescricao = 200;
    public const decimal QuantidadeMaxima = 999_999m;

    public long Id { get; private set; }
    public Guid ProdutoId { get; private set; }
    public string Descricao { get; private set; } = null!;
    public string? CodigoFornecedor { get; private set; }
    /// <summary>CX, FD... da última nota. Null: a unidade da loja.</summary>
    public string? Unidade { get; private set; }
    public decimal Fator { get; private set; } = 1;
    public decimal Quantidade { get; private set; }
    public decimal PrecoEstimado { get; private set; }

    public decimal ValorEstimado => decimal.Round(Quantidade * PrecoEstimado, 2, MidpointRounding.AwayFromZero);
    /// <summary>Quantas unidades da loja chegam.</summary>
    public decimal QuantidadeNaLoja => decimal.Round(Quantidade * Fator, 3);

    private ItemDoPedido() { }

    public ItemDoPedido(Guid produtoId, string descricao, string? codigoFornecedor, string? unidade, decimal fator,
        decimal quantidade, decimal precoEstimado)
    {
        if (string.IsNullOrWhiteSpace(descricao))
            throw new ArgumentException("O item precisa de uma descrição.", nameof(descricao));
        if (quantidade <= 0)
            throw new ArgumentException($"A quantidade de \"{descricao.Trim()}\" tem que ser maior que zero.", nameof(quantidade));
        if (quantidade > QuantidadeMaxima)
            throw new ArgumentException($"A quantidade de \"{descricao.Trim()}\" passa do máximo ({QuantidadeMaxima:N0}).", nameof(quantidade));
        if (decimal.Round(quantidade, 3) != quantidade)
            throw new ArgumentException("A quantidade vai até 3 casas depois da vírgula.", nameof(quantidade));
        if (precoEstimado < 0)
            throw new ArgumentException("O preço não pode ser negativo.", nameof(precoEstimado));
        if (fator <= 0)
            throw new ArgumentException("O fator de conversão tem que ser maior que zero.", nameof(fator));

        var limpa = descricao.Trim();
        ProdutoId = produtoId;
        Descricao = limpa.Length > TamanhoMaximoDescricao ? limpa[..TamanhoMaximoDescricao] : limpa;
        CodigoFornecedor = string.IsNullOrWhiteSpace(codigoFornecedor) ? null : codigoFornecedor.Trim();
        Unidade = string.IsNullOrWhiteSpace(unidade) ? null : unidade.Trim().ToUpperInvariant();
        Fator = fator;
        Quantidade = quantidade;
        PrecoEstimado = decimal.Round(precoEstimado, 4);
    }
}
