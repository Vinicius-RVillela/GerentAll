using System.Text.Json.Serialization;

namespace Mercadinho.Domain.Financeiro;

/// <summary>Como uma conta é (ou vai ser) paga. Devolução é o abatimento por mercadoria devolvida.</summary>
[JsonConverter(typeof(JsonStringEnumConverter<FormaDePagamento>))]
public enum FormaDePagamento
{
    Dinheiro,
    Cheque,
    CartaoCredito,
    CartaoDebito,
    Boleto,
    Pix,
    Transferencia,
    Deposito,
    CreditoLoja,
    Devolucao,
    Outro,
}

public static class FormasDePagamento
{
    /// <summary>
    /// O meio de pagamento da NF-e (tPag do grupo pag): 01 dinheiro, 15 boleto,
    /// 17 PIX... "90 – sem pagamento" e código vazio ficam sem forma (null).
    /// </summary>
    public static FormaDePagamento? DoTPag(string? tPag) => tPag?.Trim() switch
    {
        null or "" or "90" => null,
        "01" => FormaDePagamento.Dinheiro,
        "02" => FormaDePagamento.Cheque,
        "03" => FormaDePagamento.CartaoCredito,
        "04" => FormaDePagamento.CartaoDebito,
        "05" => FormaDePagamento.CreditoLoja,
        "15" => FormaDePagamento.Boleto,
        "16" => FormaDePagamento.Deposito,
        "17" or "20" => FormaDePagamento.Pix,   // 20 = PIX estático
        "18" => FormaDePagamento.Transferencia,
        _ => FormaDePagamento.Outro,
    };
}

[JsonConverter(typeof(JsonStringEnumConverter<SituacaoDaConta>))]
public enum SituacaoDaConta
{
    /// <summary>Nada pago e ainda não venceu.</summary>
    Aberta,
    /// <summary>Parte paga e ainda não venceu.</summary>
    Parcial,
    /// <summary>Passou do vencimento com saldo.</summary>
    Vencida,
    Paga,
}

/// <summary>
/// Uma conta a pagar: parcela de uma nota de compra (duplicata do XML) ou
/// lançada à mão (aluguel, luz). Aceita pagamentos parciais; o saldo é o
/// valor menos o que já foi pago (os juros pagos não abatem a dívida).
/// </summary>
public class ContaAPagar
{
    public const int TamanhoMaximoDescricao = 200;
    public const int TamanhoMaximoParcela = 60;
    public const int TamanhoMaximoCodigo = 500;
    public const int TamanhoMaximoObservacao = 500;
    /// <summary>DECIMAL(12,2) no banco.</summary>
    public const decimal ValorMaximo = 9_999_999_999.99m;

    private readonly List<PagamentoDaConta> _pagamentos = [];

    public Guid Id { get; private set; } = Guid.CreateVersion7();
    public string Descricao { get; private set; } = null!;
    public Guid? FornecedorId { get; private set; }
    public Guid? NotaEntradaId { get; private set; }
    /// <summary>Lançada para um pedido de compra (fica, mesmo depois de passar para a nota).</summary>
    public Guid? PedidoCompraId { get; private set; }
    /// <summary>Parcela criada na importação da nota: fica presa a ela.</summary>
    public bool CriadaPelaNota { get; private set; }
    public string? Parcela { get; private set; }
    public DateOnly Vencimento { get; private set; }
    public decimal Valor { get; private set; }
    public FormaDePagamento? Forma { get; private set; }
    public string? CodigoPagamento { get; private set; }
    public string? Observacao { get; private set; }
    public DateTime CriadaEm { get; private set; }
    public Guid CriadaPor { get; private set; }
    public IReadOnlyList<PagamentoDaConta> Pagamentos => _pagamentos;

    public decimal TotalPago => _pagamentos.Sum(p => p.Valor);
    public decimal Saldo => Valor - TotalPago;
    public bool Quitada => Saldo <= 0;

    public SituacaoDaConta Situacao(DateOnly hoje) =>
        Quitada ? SituacaoDaConta.Paga
        : Vencimento < hoje ? SituacaoDaConta.Vencida
        : TotalPago > 0 ? SituacaoDaConta.Parcial
        : SituacaoDaConta.Aberta;

    private ContaAPagar() { }

    public ContaAPagar(string descricao, DateOnly vencimento, decimal valor, Guid usuarioId, DateTime agora,
        Guid? fornecedorId = null, Guid? notaEntradaId = null, string? parcela = null,
        FormaDePagamento? forma = null, string? codigoPagamento = null, string? observacao = null,
        Guid? pedidoCompraId = null, bool criadaPelaNota = false)
    {
        if (criadaPelaNota && notaEntradaId is null)
            throw new ArgumentException("Conta criada pela nota precisa da nota.", nameof(notaEntradaId));
        if (pedidoCompraId is not null && notaEntradaId is not null)
            throw new ArgumentException("Lance a conta no pedido ou na nota, não nos dois.", nameof(pedidoCompraId));
        FornecedorId = fornecedorId;
        NotaEntradaId = notaEntradaId;
        PedidoCompraId = pedidoCompraId;
        CriadaPelaNota = criadaPelaNota;
        CriadaPor = usuarioId;
        CriadaEm = agora;
        Alterar(descricao, vencimento, valor, parcela, forma, codigoPagamento, observacao);
    }

    /// <summary>Muda os dados da conta. O valor não pode ficar menor que o já pago.</summary>
    public void Alterar(string descricao, DateOnly vencimento, decimal valor, string? parcela,
        FormaDePagamento? forma, string? codigoPagamento, string? observacao)
    {
        if (string.IsNullOrWhiteSpace(descricao))
            throw new ArgumentException("Descreva a conta (ex.: NF-e 123, aluguel de dezembro).", nameof(descricao));
        if (valor <= 0 || valor > ValorMaximo)
            throw new ArgumentException("O valor da conta tem que ser maior que zero.", nameof(valor));
        if (decimal.Round(valor, 2) != valor)
            throw new ArgumentException("O valor da conta vai até os centavos.", nameof(valor));
        if (valor < TotalPago)
            throw new ArgumentException($"Já foram pagos {TotalPago:N2}: o valor não pode ficar menor que isso.", nameof(valor));
        if (forma == FormaDePagamento.Devolucao)
            throw new ArgumentException("Devolução não é forma de pagamento da conta: ela abate a conta sozinha.", nameof(forma));

        Descricao = Cortar(descricao, TamanhoMaximoDescricao, nameof(descricao), "A descrição")!;
        Vencimento = vencimento;
        Valor = valor;
        Parcela = Cortar(parcela, TamanhoMaximoParcela, nameof(parcela), "A parcela");
        Forma = forma;
        CodigoPagamento = Cortar(codigoPagamento, TamanhoMaximoCodigo, nameof(codigoPagamento), "O código do boleto ou PIX");
        Observacao = Cortar(observacao, TamanhoMaximoObservacao, nameof(observacao), "A observação");
    }

    /// <summary>
    /// Liga a conta a uma nota já importada: a devolução dessa nota passa a
    /// abater esta conta. A conta sem fornecedor fica com o da nota.
    /// </summary>
    public void LigarANota(Guid notaEntradaId, Guid fornecedorDaNota)
    {
        if (NotaEntradaId == notaEntradaId)
            return;
        if (CriadaPelaNota)
            throw new ArgumentException("Esta conta foi criada pela nota e não troca de nota.", "notaEntradaId");
        if (FornecedorId is { } fornecedor && fornecedor != fornecedorDaNota)
            throw new ArgumentException("Esta nota é de outro fornecedor.", "notaEntradaId");
        GarantirSemAbatimento();
        NotaEntradaId = notaEntradaId;
        FornecedorId = fornecedorDaNota;
    }

    /// <summary>Põe o fornecedor na conta lançada sem fornecedor. O que já tem não troca.</summary>
    public void DefinirFornecedor(Guid fornecedorId)
    {
        if (FornecedorId is { } atual && atual != fornecedorId)
            throw new ArgumentException("O fornecedor de uma conta não muda depois de lançada: exclua e lance de novo.",
                nameof(fornecedorId));
        FornecedorId = fornecedorId;
    }

    /// <summary>Tira a ligação com a nota (feita à mão ou pelo pedido).</summary>
    public void DesligarDaNota()
    {
        if (NotaEntradaId is null)
            return;
        if (CriadaPelaNota)
            throw new ArgumentException("Esta conta foi criada pela nota e não sai dela.", "notaEntradaId");
        GarantirSemAbatimento();
        NotaEntradaId = null;
    }

    private void GarantirSemAbatimento()
    {
        if (_pagamentos.Any(p => p.DevolucaoId is not null))
            throw new ArgumentException("A conta tem abatimento de devolução: cancele a devolução antes de trocar a nota.",
                "notaEntradaId");
    }

    /// <summary>
    /// Registra um pagamento (pode ser parcial). <paramref name="valor"/> abate
    /// a dívida; <paramref name="juros"/> é o que foi pago a mais.
    /// </summary>
    public PagamentoDaConta Pagar(DateOnly pagoEm, decimal valor, decimal juros, FormaDePagamento forma,
        string? observacao, Guid usuarioId, DateTime agora)
    {
        if (forma == FormaDePagamento.Devolucao)
            throw new ArgumentException("O abatimento por devolução é feito pela devolução, não à mão.", nameof(forma));
        return Registrar(pagoEm, valor, juros, forma, null, observacao, usuarioId, agora);
    }

    /// <summary>Abate a conta com o valor de uma devolução ao fornecedor (até o saldo).</summary>
    public PagamentoDaConta? Abater(Guid devolucaoId, decimal valor, DateOnly dia, Guid usuarioId, DateTime agora)
    {
        var abatido = Math.Min(valor, Saldo);
        return abatido <= 0
            ? null
            : Registrar(dia, abatido, 0, FormaDePagamento.Devolucao, devolucaoId, "Abatimento por devolução", usuarioId, agora);
    }

    /// <summary>Desfaz um pagamento lançado errado. O abatimento de devolução só sai cancelando a devolução.</summary>
    public PagamentoDaConta DesfazerPagamento(long pagamentoId)
    {
        var pagamento = _pagamentos.FirstOrDefault(p => p.Id == pagamentoId)
            ?? throw new ArgumentException("Pagamento não encontrado nesta conta.", nameof(pagamentoId));
        if (pagamento.DevolucaoId is not null)
            throw new ArgumentException("Este abatimento é de uma devolução: cancele a devolução para desfazê-lo.", nameof(pagamentoId));
        _pagamentos.Remove(pagamento);
        return pagamento;
    }

    /// <summary>Tira os abatimentos de uma devolução cancelada.</summary>
    public IReadOnlyList<PagamentoDaConta> RemoverAbatimentos(Guid devolucaoId)
    {
        var removidos = _pagamentos.Where(p => p.DevolucaoId == devolucaoId).ToList();
        foreach (var p in removidos)
            _pagamentos.Remove(p);
        return removidos;
    }

    private PagamentoDaConta Registrar(DateOnly pagoEm, decimal valor, decimal juros, FormaDePagamento forma,
        Guid? devolucaoId, string? observacao, Guid usuarioId, DateTime agora)
    {
        if (valor <= 0)
            throw new ArgumentException("O valor pago tem que ser maior que zero.", nameof(valor));
        if (decimal.Round(valor, 2) != valor || decimal.Round(juros, 2) != juros)
            throw new ArgumentException("Os valores vão até os centavos.", nameof(valor));
        if (juros < 0)
            throw new ArgumentException("Juros e multa não podem ser negativos.", nameof(juros));
        if (Quitada)
            throw new ArgumentException("Esta conta já está paga.", nameof(valor));
        if (valor > Saldo)
            throw new ArgumentException($"Falta pagar {Saldo:N2}: o pagamento não pode passar disso. " +
                                        "Juros e multa vão no campo próprio.", nameof(valor));

        var pagamento = new PagamentoDaConta(Id, pagoEm, valor, juros, forma, devolucaoId,
            Cortar(observacao, TamanhoMaximoObservacao, nameof(observacao), "A observação"), usuarioId, agora);
        _pagamentos.Add(pagamento);
        return pagamento;
    }

    private static string? Cortar(string? texto, int maximo, string campo, string nome)
    {
        if (string.IsNullOrWhiteSpace(texto))
            return null;
        var limpo = texto.Trim();
        if (limpo.Length > maximo)
            throw new ArgumentException($"{nome} pode ter no máximo {maximo} caracteres.", campo);
        return limpo;
    }
}

/// <summary>Um pagamento (ou abatimento por devolução) de uma conta.</summary>
public class PagamentoDaConta
{
    public long Id { get; private set; }
    public Guid ContaAPagarId { get; private set; }
    public DateOnly PagoEm { get; private set; }
    public decimal Valor { get; private set; }
    public decimal Juros { get; private set; }
    public FormaDePagamento Forma { get; private set; }
    public Guid? DevolucaoId { get; private set; }
    public string? Observacao { get; private set; }
    public DateTime RegistradoEm { get; private set; }
    public Guid RegistradoPor { get; private set; }

    private PagamentoDaConta() { }

    internal PagamentoDaConta(Guid contaId, DateOnly pagoEm, decimal valor, decimal juros, FormaDePagamento forma,
        Guid? devolucaoId, string? observacao, Guid usuarioId, DateTime agora)
    {
        ContaAPagarId = contaId;
        PagoEm = pagoEm;
        Valor = valor;
        Juros = juros;
        Forma = forma;
        DevolucaoId = devolucaoId;
        Observacao = observacao;
        RegistradoPor = usuarioId;
        RegistradoEm = agora;
    }
}
