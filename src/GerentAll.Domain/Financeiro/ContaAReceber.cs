using System.Text.Json.Serialization;
using GerentAll.Domain.Precos;

namespace GerentAll.Domain.Financeiro;

[JsonConverter(typeof(JsonStringEnumConverter<OrigemDaContaAReceber>))]
public enum OrigemDaContaAReceber
{
    /// <summary>Nasceu de uma venda com pagamento no fiado (PDV).</summary>
    VendaFiado,
    /// <summary>Lançada à mão pelo Gerente (ex.: serviço a prazo).</summary>
    Manual,
}

/// <summary>
/// O que está guardado. "Vencida" não é guardada: vem de <see cref="ContaAReceber.Vencida"/>,
/// calculada com a data de hoje, para não ficar dado velho no banco.
/// </summary>
[JsonConverter(typeof(JsonStringEnumConverter<SituacaoDaContaAReceber>))]
public enum SituacaoDaContaAReceber
{
    Aberta,
    Parcial,
    Paga,
    Cancelada,
}

[JsonConverter(typeof(JsonStringEnumConverter<FormaDeRecebimento>))]
public enum FormaDeRecebimento
{
    Dinheiro,
    Pix,
    Debito,
    Credito,
}

/// <summary>Multa e juros de um pagamento em atraso (RN-3.10), calculados sobre o que está sendo pago.</summary>
public readonly record struct Encargos(int DiasDeAtraso, decimal Multa, decimal Juros)
{
    public decimal Total => Multa + Juros;
}

/// <summary>
/// Um valor que o cliente deve à empresa: o fiado de uma venda (ou um lançamento manual).
/// Aceita recebimentos parciais; o saldo é o valor menos o que os recebimentos
/// não estornados abateram. Os encargos (multa e juros) não entram no saldo: são cobrados na hora.
/// Espelha a tabela <c>conta_receber</c>.
/// </summary>
public class ContaAReceber
{
    public const int TamanhoMaximoDescricao = 200;
    /// <summary>DECIMAL(12,2) no banco.</summary>
    public const decimal ValorMaximo = 9_999_999_999.99m;

    private readonly List<Recebimento> _recebimentos = [];

    public Guid Id { get; private set; } = Guid.CreateVersion7();

    /// <summary>O número para as pessoas (o banco numera).</summary>
    public long Numero { get; private set; }

    public Guid ClienteId { get; private set; }
    public OrigemDaContaAReceber Origem { get; private set; }
    public Guid? VendaId { get; private set; }
    public string Descricao { get; private set; } = null!;
    public decimal Valor { get; private set; }
    public DateOnly Vencimento { get; private set; }

    /// <summary>O que devoluções de mercadoria tiraram desta dívida (RN-3.16). Não é dinheiro que entrou.</summary>
    public decimal ValorDevolvido { get; private set; }

    public SituacaoDaContaAReceber Situacao { get; private set; } = SituacaoDaContaAReceber.Aberta;

    /// <summary>O gerente que deixou a venda passar do limite (RN-3.5), se foi o caso.</summary>
    public Guid? AutorizadoPor { get; private set; }

    public Guid CriadaPor { get; private set; }
    public DateTime CriadaEm { get; private set; }
    public IReadOnlyList<Recebimento> Recebimentos => _recebimentos;

    /// <summary>O que já foi abatido da dívida (recebimentos que não foram estornados).</summary>
    public decimal Abatido => _recebimentos.Where(r => r.EstornadoEm is null).Sum(r => r.ValorPrincipal);

    public decimal Saldo => Situacao == SituacaoDaContaAReceber.Cancelada ? 0m : Valor - ValorDevolvido - Abatido;

    /// <summary>Passou do vencimento e ainda deve alguma coisa.</summary>
    public bool Vencida(DateOnly hoje) => Saldo > 0 && Vencimento < hoje;

    private ContaAReceber() { }

    /// <summary>O fiado de uma venda (RN-3.6/3.7): o vencimento é a data da venda mais o prazo do cliente.</summary>
    public static ContaAReceber DeVendaFiado(Guid clienteId, Guid vendaId, long numeroDaVenda, decimal valor,
        DateOnly diaDaVenda, int prazoDias, Guid usuarioId, DateTime agoraUtc, Guid? autorizadoPor)
    {
        if (vendaId == Guid.Empty)
            throw new ArgumentException("O fiado precisa da venda.", nameof(vendaId));
        return new ContaAReceber(clienteId, OrigemDaContaAReceber.VendaFiado, vendaId, $"Venda nº {numeroDaVenda} no fiado",
            valor, diaDaVenda.AddDays(prazoDias), usuarioId, agoraUtc, autorizadoPor);
    }

    /// <summary>RN-3.17: lançamento manual, com descrição, só do Gerente.</summary>
    public static ContaAReceber Manual(Guid clienteId, string descricao, decimal valor, DateOnly vencimento,
        Guid usuarioId, DateTime agoraUtc)
    {
        if (string.IsNullOrWhiteSpace(descricao))
            throw new ArgumentException("Descreva o lançamento (ex.: serviço de entrega a prazo).", nameof(descricao));
        return new ContaAReceber(clienteId, OrigemDaContaAReceber.Manual, null, descricao, valor, vencimento, usuarioId,
            agoraUtc, null);
    }

    private ContaAReceber(Guid clienteId, OrigemDaContaAReceber origem, Guid? vendaId, string descricao, decimal valor,
        DateOnly vencimento, Guid usuarioId, DateTime agoraUtc, Guid? autorizadoPor)
    {
        if (clienteId == Guid.Empty)
            throw new ArgumentException("Escolha o cliente.", nameof(clienteId));
        if (valor <= 0 || valor > ValorMaximo)
            throw new ArgumentException("O valor da conta tem que ser maior que zero.", nameof(valor));
        if (decimal.Round(valor, 2) != valor)
            throw new ArgumentException("O valor da conta vai até os centavos.", nameof(valor));
        var limpa = descricao.Trim();
        if (limpa.Length > TamanhoMaximoDescricao)
            throw new ArgumentException($"A descrição pode ter no máximo {TamanhoMaximoDescricao} caracteres.", nameof(descricao));
        ClienteId = clienteId;
        Origem = origem;
        VendaId = vendaId;
        Descricao = limpa;
        Valor = valor;
        Vencimento = vencimento;
        AutorizadoPor = autorizadoPor;
        CriadaPor = usuarioId;
        CriadaEm = agoraUtc;
    }

    /// <summary>
    /// RN-3.10: a multa vale uma vez (até 2%) e os juros são proporcionais aos dias de atraso (até 1% ao mês, mês de
    /// 30 dias), os dois sobre o valor que está sendo pago. Em dia: sem encargos.
    /// Exemplo: R$ 200,00 pagos com 15 dias de atraso, 2% e 1% → multa 4,00 e juros 1,00.
    /// </summary>
    public static Encargos CalcularEncargos(decimal valorPrincipal, DateOnly vencimento, DateOnly hoje,
        decimal multaPercentual, decimal jurosAoMesPercentual)
    {
        var dias = hoje.DayNumber - vencimento.DayNumber;
        if (dias <= 0 || valorPrincipal <= 0)
            return new Encargos(0, 0m, 0m);
        return new Encargos(dias,
            Arredondar.Centavos(valorPrincipal * multaPercentual / 100m),
            Arredondar.Centavos(valorPrincipal * jurosAoMesPercentual / 100m * dias / 30m));
    }

    /// <summary>
    /// RN-3.9: abate <paramref name="valorPrincipal"/> da dívida (parcial é permitido, até o saldo). Quem recebe
    /// já traz os encargos calculados; <paramref name="dispensarEncargos"/> (o gerente) vira desconto (RN-3.10).
    /// </summary>
    public Recebimento Receber(decimal valorPrincipal, Encargos encargos, bool dispensarEncargos, FormaDeRecebimento forma,
        Guid? sessaoDeCaixaId, Guid usuarioId, DateTime agoraUtc)
    {
        if (Situacao == SituacaoDaContaAReceber.Cancelada)
            throw new InvalidOperationException("Esta conta foi cancelada.");
        if (!Enum.IsDefined(forma))
            throw new ArgumentException("Forma de recebimento inválida.", nameof(forma));
        if (valorPrincipal <= 0)
            throw new ArgumentException("O valor recebido tem que ser maior que zero.", nameof(valorPrincipal));
        if (decimal.Round(valorPrincipal, 2) != valorPrincipal)
            throw new ArgumentException("O valor recebido vai até os centavos.", nameof(valorPrincipal));
        if (valorPrincipal > Saldo)
            throw new ArgumentException(
                string.Create(System.Globalization.CultureInfo.GetCultureInfo("pt-BR"),
                    $"O saldo desta conta é R$ {Saldo:N2}: não dá para receber R$ {valorPrincipal:N2}."),
                nameof(valorPrincipal));

        var desconto = dispensarEncargos ? encargos.Total : 0m;
        var recebimento = new Recebimento(Id, valorPrincipal, encargos.Multa, encargos.Juros, desconto, forma,
            sessaoDeCaixaId, usuarioId, agoraUtc);
        _recebimentos.Add(recebimento);
        Recalcular();
        return recebimento;
    }

    /// <summary>
    /// RN-3.12: só o Gerente, com motivo e no mesmo dia do recebimento (<paramref name="hoje"/> é o dia da loja de
    /// agora; <paramref name="diaDoRecebimento"/> o dia da loja em que o recebimento foi feito).
    /// </summary>
    public void Estornar(Guid recebimentoId, string motivo, Guid gerenteId, DateTime agoraUtc, DateOnly hoje,
        DateOnly diaDoRecebimento)
    {
        var recebimento = _recebimentos.FirstOrDefault(r => r.Id == recebimentoId)
            ?? throw new ArgumentException("Esse recebimento não é desta conta.", nameof(recebimentoId));
        if (recebimento.EstornadoEm is not null)
            throw new InvalidOperationException("Este recebimento já foi estornado.");
        if (diaDoRecebimento != hoje)
            throw new InvalidOperationException(
                "Só dá para estornar um recebimento no mesmo dia. Depois disso, lance um ajuste.");
        recebimento.Estornar(motivo, gerenteId, agoraUtc);
        Recalcular();
    }

    /// <summary>
    /// RN-3.15: cancelar a venda cancela a conta, desde que ela não tenha recebimento (o que foi estornado
    /// não conta). Com recebimento, o cancelamento é recusado até o estorno.
    /// </summary>
    public void Cancelar()
    {
        if (_recebimentos.Any(r => r.EstornadoEm is null))
            throw new InvalidOperationException(
                "Esta conta já tem recebimento: estorne os recebimentos antes de cancelar.");
        Situacao = SituacaoDaContaAReceber.Cancelada;
    }

    /// <summary>Quanto de uma devolução ficaria na dívida (sem mexer em nada).</summary>
    public decimal QuantoAbateria(decimal valorDevolvido)
    {
        if (valorDevolvido < 0)
            throw new ArgumentException("O valor devolvido não pode ser negativo.", nameof(valorDevolvido));
        return Math.Min(Arredondar.Centavos(valorDevolvido), Saldo);
    }

    /// <summary>
    /// RN-3.16: a devolução abate primeiro o que ainda se deve. Devolve quanto abateu: só o que passar
    /// disso volta para o cliente (dinheiro, Pix, troca ou vale).
    /// </summary>
    public decimal AbaterDevolucao(decimal valorDevolvido)
    {
        var abate = QuantoAbateria(valorDevolvido);
        if (abate <= 0)
            return 0m;
        ValorDevolvido += abate;
        Recalcular();
        return abate;
    }

    private void Recalcular()
    {
        if (Situacao == SituacaoDaContaAReceber.Cancelada)
            return;
        var abatido = Abatido + ValorDevolvido;
        Situacao = abatido <= 0 ? SituacaoDaContaAReceber.Aberta
            : abatido >= Valor ? SituacaoDaContaAReceber.Paga
            : SituacaoDaContaAReceber.Parcial;
    }
}

/// <summary>Um recebimento (parcial ou total) de uma conta. Espelha a tabela <c>recebimento</c>.</summary>
public class Recebimento
{
    public const int TamanhoMaximoMotivoDoEstorno = 200;

    public Guid Id { get; private set; } = Guid.CreateVersion7();
    public Guid ContaId { get; private set; }

    /// <summary>O quanto da dívida este recebimento abate.</summary>
    public decimal ValorPrincipal { get; private set; }

    public decimal Multa { get; private set; }
    public decimal Juros { get; private set; }

    /// <summary>Multa e juros que o gerente dispensou.</summary>
    public decimal Desconto { get; private set; }

    public FormaDeRecebimento Forma { get; private set; }
    public Guid? SessaoDeCaixaId { get; private set; }
    public Guid RecebidoPor { get; private set; }
    public DateTime RecebidoEm { get; private set; }
    public DateTime? EstornadoEm { get; private set; }
    public Guid? EstornadoPor { get; private set; }
    public string? MotivoDoEstorno { get; private set; }

    /// <summary>O que o cliente pagou de fato: principal mais encargos, menos o que foi dispensado.</summary>
    public decimal TotalCobrado => ValorPrincipal + Multa + Juros - Desconto;

    private Recebimento() { }

    internal Recebimento(Guid contaId, decimal valorPrincipal, decimal multa, decimal juros, decimal desconto,
        FormaDeRecebimento forma, Guid? sessaoDeCaixaId, Guid recebidoPor, DateTime recebidoEm)
    {
        ContaId = contaId;
        ValorPrincipal = valorPrincipal;
        Multa = multa;
        Juros = juros;
        Desconto = desconto;
        Forma = forma;
        SessaoDeCaixaId = sessaoDeCaixaId;
        RecebidoPor = recebidoPor;
        RecebidoEm = recebidoEm;
    }

    internal void Estornar(string motivo, Guid gerenteId, DateTime agoraUtc)
    {
        var limpo = motivo?.Trim();
        if (string.IsNullOrEmpty(limpo))
            throw new ArgumentException("Diga o motivo do estorno.", nameof(motivo));
        if (limpo.Length > TamanhoMaximoMotivoDoEstorno)
            throw new ArgumentException(
                $"O motivo do estorno pode ter no máximo {TamanhoMaximoMotivoDoEstorno} caracteres.", nameof(motivo));
        EstornadoEm = agoraUtc;
        EstornadoPor = gerenteId;
        MotivoDoEstorno = limpo;
    }
}
