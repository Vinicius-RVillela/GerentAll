using System.Text.Json.Serialization;
using Mercadinho.Domain.Entities;
using Mercadinho.Domain.ValueObjects;

namespace Mercadinho.Domain.Notas;

[JsonConverter(typeof(JsonStringEnumConverter<StatusDaNota>))]
public enum StatusDaNota
{
    /// <summary>XML lido e itens ligados aos produtos, mercadoria ainda não chegou.</summary>
    Importada,
    EmTransito,
    /// <summary>Mercadoria conferida: deu entrada no estoque.</summary>
    Recebida,
    Cancelada,
}

/// <summary>Nota fiscal de compra (NF-e) importada do XML.</summary>
public class NotaDeEntrada
{
    private readonly List<ItemDaNota> _itens = [];

    public Guid Id { get; private set; } = Guid.CreateVersion7();
    public ChaveDeAcesso ChaveAcesso { get; private set; }
    public Guid FornecedorId { get; private set; }
    public Fornecedor? Fornecedor { get; private set; }
    public int Numero { get; private set; }
    public int Serie { get; private set; }
    public DateTime DataEmissao { get; private set; }
    public decimal ValorTotal { get; private set; }
    public StatusDaNota Status { get; private set; } = StatusDaNota.Importada;
    public DateTime ImportadaEm { get; private set; }
    public Guid ImportadaPor { get; private set; }
    public DateTime? RecebidaEm { get; private set; }
    public Guid? RecebidaPor { get; private set; }
    public IReadOnlyList<ItemDaNota> Itens => _itens;

    private NotaDeEntrada() { }

    public NotaDeEntrada(ChaveDeAcesso chave, Fornecedor fornecedor, int numero, int serie, DateTime emissao,
        decimal valorTotal, Guid usuarioId, DateTime agora)
    {
        if (!chave.EstaPreenchida())
            throw new ArgumentException("Chave de acesso inválida.", nameof(chave));
        if (numero <= 0 || serie < 0)
            throw new ArgumentException("Número ou série da nota inválidos.", nameof(numero));
        if (valorTotal < 0)
            throw new ArgumentException("O valor da nota não pode ser negativo.", nameof(valorTotal));

        ChaveAcesso = chave;
        Fornecedor = fornecedor;
        FornecedorId = fornecedor.Id;
        Numero = numero;
        Serie = serie;
        DataEmissao = emissao;
        ValorTotal = valorTotal;
        ImportadaEm = agora;
        ImportadaPor = usuarioId;
    }

    public ItemDaNota AdicionarItem(ItemDaNota item)
    {
        if (_itens.Any(i => i.NumeroItem == item.NumeroItem))
            throw new ArgumentException($"O item {item.NumeroItem} já está na nota.", nameof(item));
        item.LigarANota(Id);
        _itens.Add(item);
        return item;
    }

    /// <summary>A mercadoria chegou: marca como recebida. Quem dá a entrada no estoque é o serviço.</summary>
    public void Receber(Guid usuarioId, DateTime agora)
    {
        if (Status is not (StatusDaNota.Importada or StatusDaNota.EmTransito))
            throw new ArgumentException(Status == StatusDaNota.Recebida
                ? "Esta nota já foi recebida."
                : "Nota cancelada não pode ser recebida.", nameof(usuarioId));
        Status = StatusDaNota.Recebida;
        RecebidaEm = agora;
        RecebidaPor = usuarioId;
    }
}

/// <summary>
/// Um item da nota. Quantidade e valor são os do fornecedor (qCom e vUnCom);
/// o fator converte para a unidade da loja (ex.: 1 caixa = 12 unidades).
/// </summary>
public class ItemDaNota
{
    public const int TamanhoMaximoCodigo = 60;
    public const int TamanhoMaximoDescricao = 200;

    public long Id { get; private set; }
    public Guid NotaEntradaId { get; private set; }
    public int NumeroItem { get; private set; }
    public string CodigoFornecedor { get; private set; } = null!;
    public string Descricao { get; private set; } = null!;
    public string? Gtin { get; private set; }
    public string? UnidadeComercial { get; private set; }
    public decimal Quantidade { get; private set; }
    public decimal ValorUnitario { get; private set; }
    public decimal FatorConversao { get; private set; } = 1;
    public decimal? CustoUnitarioLoja { get; private set; }
    public Guid? ProdutoId { get; private set; }
    public string? LoteCodigo { get; private set; }
    public DateOnly? Validade { get; private set; }

    /// <summary>Quanto entra no estoque, na unidade da loja.</summary>
    public decimal QuantidadeNaLoja => decimal.Round(Quantidade * FatorConversao, 3);

    private ItemDaNota() { }

    public ItemDaNota(int numeroItem, string codigoFornecedor, string descricao, string? gtin, string? unidadeComercial,
        decimal quantidade, decimal valorUnitario, string? loteCodigo = null, DateOnly? validade = null)
    {
        if (numeroItem <= 0)
            throw new ArgumentException("Número do item inválido.", nameof(numeroItem));
        if (quantidade <= 0)
            throw new ArgumentException($"O item {numeroItem} está com quantidade zero.", nameof(quantidade));
        if (valorUnitario < 0)
            throw new ArgumentException($"O item {numeroItem} está com valor negativo.", nameof(valorUnitario));

        NumeroItem = numeroItem;
        CodigoFornecedor = Cortar(codigoFornecedor, TamanhoMaximoCodigo) ?? "?";
        Descricao = Cortar(descricao, TamanhoMaximoDescricao) ?? "(sem descrição)";
        Gtin = gtin is { Length: >= 8 and <= 14 } g && g.All(char.IsAsciiDigit) ? g : null;
        UnidadeComercial = Cortar(unidadeComercial, 6);
        Quantidade = decimal.Round(quantidade, 3);
        ValorUnitario = decimal.Round(valorUnitario, 4);
        LoteCodigo = Cortar(loteCodigo, 40);
        Validade = validade;
    }

    internal void LigarANota(Guid notaId) => NotaEntradaId = notaId;

    /// <summary>Liga ao produto da loja, com o fator de conversão e o custo de cada unidade da loja.</summary>
    public void Vincular(Produto produto, decimal fator, decimal custoTotalDoItem)
    {
        if (fator <= 0)
            throw new ArgumentException($"O fator do item {NumeroItem} tem que ser maior que zero.", nameof(fator));
        ProdutoId = produto.Id;
        FatorConversao = decimal.Round(fator, 4);
        CustoUnitarioLoja = decimal.Round(custoTotalDoItem / QuantidadeNaLoja, 4);
    }

    private static string? Cortar(string? texto, int maximo)
    {
        if (string.IsNullOrWhiteSpace(texto))
            return null;
        var limpo = texto.Trim();
        return limpo.Length <= maximo ? limpo : limpo[..maximo];
    }
}

internal static class ChaveExtensions
{
    public static bool EstaPreenchida(this ChaveDeAcesso c) => c.Valor is not null;
}
