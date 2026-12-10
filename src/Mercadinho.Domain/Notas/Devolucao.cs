using System.Text.Json.Serialization;
using Mercadinho.Domain.ValueObjects;

namespace Mercadinho.Domain.Notas;

[JsonConverter(typeof(JsonStringEnumConverter<StatusDaDevolucao>))]
public enum StatusDaDevolucao
{
    /// <summary>Gerada no recebimento: falta emitir a NF-e de devolução.</summary>
    AEmitir,
    /// <summary>A NF-e de devolução foi emitida (número registrado aqui).</summary>
    Emitida,
    Cancelada,
}

/// <summary>
/// Devolução ao fornecedor do que veio na nota e não chegou (ou foi
/// recusado). Não é a NF-e de devolução: é o documento com o que emitir.
/// Quem emite é o emissor de notas da loja ou o contador; o número da nota
/// emitida fica registrado aqui.
/// </summary>
public class Devolucao
{
    public const int TamanhoMaximoMotivo = 200;
    public const string MotivoPadrao = "Mercadoria da nota não entregue";

    private readonly List<ItemDaDevolucao> _itens = [];

    public Guid Id { get; private set; } = Guid.CreateVersion7();
    public Guid NotaEntradaId { get; private set; }
    public Guid FornecedorId { get; private set; }
    public StatusDaDevolucao Status { get; private set; } = StatusDaDevolucao.AEmitir;
    public string Motivo { get; private set; } = null!;
    public decimal ValorTotal { get; private set; }
    public int? NumeroNota { get; private set; }
    public ChaveDeAcesso? ChaveAcesso { get; private set; }
    public DateTime CriadaEm { get; private set; }
    public Guid CriadaPor { get; private set; }
    public DateTime? EmitidaEm { get; private set; }
    public Guid? EmitidaPor { get; private set; }
    public IReadOnlyList<ItemDaDevolucao> Itens => _itens;

    private Devolucao() { }

    public Devolucao(NotaDeEntrada nota, string? motivo, Guid usuarioId, DateTime agora)
    {
        NotaEntradaId = nota.Id;
        FornecedorId = nota.FornecedorId;
        var limpo = string.IsNullOrWhiteSpace(motivo) ? MotivoPadrao : motivo.Trim();
        if (limpo.Length > TamanhoMaximoMotivo)
            throw new ArgumentException($"O motivo da devolução pode ter no máximo {TamanhoMaximoMotivo} caracteres.", nameof(motivo));
        Motivo = limpo;
        CriadaPor = usuarioId;
        CriadaEm = agora;
    }

    /// <summary>
    /// Devolve <paramref name="quantidadeNaLoja"/> do item (na unidade da loja,
    /// a da contagem), pelo custo dele na nota (com impostos e frete).
    /// </summary>
    public ItemDaDevolucao AdicionarItem(ItemDaNota item, decimal quantidadeNaLoja)
    {
        if (item.NotaEntradaId != NotaEntradaId)
            throw new ArgumentException($"O item {item.NumeroItem} é de outra nota.", nameof(item));
        quantidadeNaLoja = decimal.Round(quantidadeNaLoja, 3);
        if (quantidadeNaLoja <= 0 || quantidadeNaLoja > item.QuantidadeNaLoja)
            throw new ArgumentException($"Quantidade a devolver do item {item.NumeroItem} inválida.", nameof(quantidadeNaLoja));
        if (_itens.Any(i => i.NumeroItem == item.NumeroItem))
            throw new ArgumentException($"O item {item.NumeroItem} já está na devolução.", nameof(item));

        var devolvido = new ItemDaDevolucao(item, quantidadeNaLoja);
        _itens.Add(devolvido);
        ValorTotal = _itens.Sum(i => i.ValorTotal);
        return devolvido;
    }

    /// <summary>Registra a NF-e de devolução emitida fora do sistema.</summary>
    public void RegistrarEmissao(int numero, ChaveDeAcesso? chave, Guid usuarioId, DateTime agora)
    {
        if (Status != StatusDaDevolucao.AEmitir)
            throw new ArgumentException(Status == StatusDaDevolucao.Emitida
                ? "Esta devolução já tem a nota emitida."
                : "Devolução cancelada não recebe nota.", nameof(numero));
        if (numero <= 0)
            throw new ArgumentException("Número da nota de devolução inválido.", nameof(numero));
        NumeroNota = numero;
        ChaveAcesso = chave;
        EmitidaEm = agora;
        EmitidaPor = usuarioId;
        Status = StatusDaDevolucao.Emitida;
    }

    /// <summary>Cancela antes de emitir (a mercadoria apareceu, por exemplo). Quem tira o abatimento é o serviço.</summary>
    public void Cancelar()
    {
        if (Status != StatusDaDevolucao.AEmitir)
            throw new ArgumentException(Status == StatusDaDevolucao.Emitida
                ? "A nota de devolução já foi emitida: cancele a NF-e no emissor primeiro."
                : "Esta devolução já está cancelada.", nameof(Status));
        Status = StatusDaDevolucao.Cancelada;
    }
}

/// <summary>Um item devolvido, copiado do item da nota de compra.</summary>
public class ItemDaDevolucao
{
    public long Id { get; private set; }
    public long ItemDaNotaId { get; private set; }
    public int NumeroItem { get; private set; }
    public string CodigoFornecedor { get; private set; } = null!;
    public string Descricao { get; private set; } = null!;
    public string? Gtin { get; private set; }
    public string? UnidadeComercial { get; private set; }
    /// <summary>Na unidade do fornecedor (a da NF-e de devolução).</summary>
    public decimal Quantidade { get; private set; }
    /// <summary>Na unidade da loja (o que faltou na contagem).</summary>
    public decimal QuantidadeNaLoja { get; private set; }
    public decimal ValorUnitario { get; private set; }
    public decimal ValorTotal { get; private set; }

    private ItemDaDevolucao() { }

    internal ItemDaDevolucao(ItemDaNota item, decimal quantidadeNaLoja)
    {
        ItemDaNotaId = item.Id;
        NumeroItem = item.NumeroItem;
        CodigoFornecedor = item.CodigoFornecedor;
        Descricao = item.Descricao;
        Gtin = item.Gtin;
        UnidadeComercial = item.UnidadeComercial;
        QuantidadeNaLoja = quantidadeNaLoja;
        // Faltou a nota inteira do item: a quantidade é a da nota, sem a conta de volta pelo fator.
        Quantidade = quantidadeNaLoja == item.QuantidadeNaLoja
            ? item.Quantidade
            : Math.Max(0.0001m, decimal.Round(quantidadeNaLoja / item.FatorConversao, 4));
        // O custo de verdade (com IPI, ST e frete) quando o item foi ligado a um produto; senão o preço da nota.
        // O valor sai da quantidade na loja: 2 UN de um fardo com 6 custam 2 × o custo da unidade, sem o
        // arredondamento de 0,333 fardo.
        if (item.CustoUnitarioLoja is { } custo)
        {
            ValorUnitario = decimal.Round(custo * item.FatorConversao, 4);
            ValorTotal = decimal.Round(custo * quantidadeNaLoja, 2);
        }
        else
        {
            ValorUnitario = item.ValorUnitario;
            ValorTotal = decimal.Round(item.ValorUnitario * Quantidade, 2);
        }
    }
}
