using System.Text.Json.Serialization;
using GerentAll.Domain.Entities;
using GerentAll.Domain.Estoque;
using GerentAll.Domain.ValueObjects;

namespace GerentAll.Domain.Notas;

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
    private readonly List<RastroDoItem> _rastros = [];

    public const int TamanhoMaximoCodigo = 60;
    public const int TamanhoMaximoDescricao = 200;
    public const int TamanhoMaximoUnidade = 6;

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

    /// <summary>
    /// Os lotes do item quando ele veio em mais de um (grupo rastro da NF-e).
    /// Vazio quando é um lote só: aí vale <see cref="LoteCodigo"/> e <see cref="Validade"/>.
    /// </summary>
    public IReadOnlyList<RastroDoItem> Rastros => _rastros;

    /// <summary>Quanto entra no estoque, na unidade da loja.</summary>
    public decimal QuantidadeNaLoja => NaLoja(Quantidade);

    /// <summary>Uma quantidade do fornecedor (o item todo ou um lote dele) na unidade da loja.</summary>
    public decimal NaLoja(decimal quantidadeDoFornecedor) => decimal.Round(quantidadeDoFornecedor * FatorConversao, 3);

    /// <summary>A unidade como fica gravada (cortada no tamanho da coluna), para comparar com a de outra nota.</summary>
    public static string? CortarUnidade(string? unidade) => Cortar(unidade, TamanhoMaximoUnidade);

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
        UnidadeComercial = CortarUnidade(unidadeComercial);
        Quantidade = decimal.Round(quantidade, 3);
        ValorUnitario = decimal.Round(valorUnitario, 4);
        LoteCodigo = Cortar(loteCodigo, Lote.TamanhoMaximoCodigo);
        Validade = validade;
    }

    internal void LigarANota(Guid notaId) => NotaEntradaId = notaId;

    /// <summary>
    /// Guarda os lotes do item para a entrada no estoque, hoje ou quando a
    /// mercadoria chegar. Só divide quando os lotes somam a quantidade do item;
    /// se não somam, a nota está estranha e tudo entra no primeiro lote.
    /// </summary>
    public void DefinirRastros(IEnumerable<(string? Lote, decimal? Quantidade, DateOnly? Validade)> rastros)
    {
        var lista = rastros.ToList();
        _rastros.Clear();
        if (lista.Count < 2 || lista.Any(r => r.Quantidade is not > 0) || lista.Sum(r => r.Quantidade!.Value) != Quantidade)
            return;
        _rastros.AddRange(lista.Select(r => new RastroDoItem(Cortar(r.Lote, Lote.TamanhoMaximoCodigo), r.Quantidade!.Value, r.Validade)));
    }

    /// <summary>Liga ao produto da loja, com o fator de conversão e o custo de cada unidade da loja.</summary>
    public void Vincular(Produto produto, decimal fator, decimal custoTotalDoItem)
    {
        if (produto.EhServico)
            throw new ArgumentException(
                $"O item {NumeroItem} não pode ir para {produto.Nome}: é serviço e não tem estoque.", nameof(produto));
        if (fator <= 0)
            throw new ArgumentException($"O fator do item {NumeroItem} tem que ser maior que zero.", nameof(fator));
        if (decimal.Round(Quantidade * decimal.Round(fator, 4), 3) == 0)
            throw new ArgumentException($"Com esse fator, o item {NumeroItem} não daria nada no estoque.", nameof(fator));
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

/// <summary>Um dos lotes de um item da nota, na quantidade do fornecedor.</summary>
public class RastroDoItem
{
    public string? Lote { get; private set; }
    public decimal Quantidade { get; private set; }
    public DateOnly? Validade { get; private set; }

    private RastroDoItem() { }

    internal RastroDoItem(string? lote, decimal quantidade, DateOnly? validade)
    {
        Lote = lote;
        Quantidade = decimal.Round(quantidade, 3);
        Validade = validade;
    }
}

internal static class ChaveExtensions
{
    public static bool EstaPreenchida(this ChaveDeAcesso c) => c.Valor is not null;
}
