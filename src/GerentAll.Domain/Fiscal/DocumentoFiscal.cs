using System.Text.Json.Serialization;
using GerentAll.Domain.Enums;
using GerentAll.Domain.ValueObjects;

namespace GerentAll.Domain.Fiscal;

/// <summary>Em que pé está a nota fiscal de uma venda.</summary>
[JsonConverter(typeof(JsonStringEnumConverter<SituacaoDoDocumentoFiscal>))]
public enum SituacaoDoDocumentoFiscal
{
    /// <summary>Na fila: a venda ainda não tem NFC-e autorizada.</summary>
    Pendente = 1,
    /// <summary>A SEFAZ autorizou: tem protocolo. Só este estado vale como documento fiscal.</summary>
    Autorizada = 2,
    /// <summary>A SEFAZ recusou: a mensagem diz o motivo e o que corrigir.</summary>
    Rejeitada = 3,
    Cancelada = 4,
    /// <summary>Emitida sem a SEFAZ (offline) e ainda por transmitir.</summary>
    Contingencia = 5,
}

/// <summary>
/// A NFC-e de uma venda (tabela <c>documento_fiscal</c>): uma por venda, criada na fila quando o módulo
/// está ligado. Só uma resposta de autorização, com protocolo, leva a nota a <see cref="SituacaoDoDocumentoFiscal.Autorizada"/>:
/// nada neste programa marca uma nota como autorizada por conta própria.
/// O número, a série, o ambiente e a chave só nascem na hora de transmitir (<see cref="Numerar"/>),
/// para não gastar número da série à toa.
/// </summary>
public class DocumentoFiscal
{
    public const int TamanhoMaximoDaMensagem = 300;
    public const int TamanhoDoProtocolo = 15;
    public const int MinimoDaJustificativa = 15;

    public Guid Id { get; private set; } = Guid.CreateVersion7();
    public Guid VendaId { get; private set; }

    /// <summary>O número da venda para as pessoas (guardado aqui para a lista não precisar buscar a venda).</summary>
    public long NumeroDaVenda { get; private set; }

    public SituacaoDoDocumentoFiscal Situacao { get; private set; } = SituacaoDoDocumentoFiscal.Pendente;

    /// <summary>Ambiente, série e número nascem juntos, na numeração. Antes disso, nulos.</summary>
    public AmbienteDaNfce? Ambiente { get; private set; }
    public int? Serie { get; private set; }
    public int? Numero { get; private set; }

    /// <summary>Chave de acesso (44 caracteres), montada na numeração.</summary>
    public string? Chave { get; private set; }

    /// <summary>Protocolo de autorização da SEFAZ (15 números). Só existe se a SEFAZ autorizou.</summary>
    public string? Protocolo { get; private set; }

    /// <summary>A última resposta ou aviso, em frase curta.</summary>
    public string? Mensagem { get; private set; }

    /// <summary>
    /// CPF do consumidor na nota (só números), se ele pediu. É dado pessoal: vive só aqui, não vai
    /// para auditoria nem para log, e as listas mostram mascarado.
    /// </summary>
    public string? CpfDoConsumidor { get; private set; }

    public int Tentativas { get; private set; }
    public DateTime CriadoEm { get; private set; }
    public DateTime? AtualizadoEm { get; private set; }
    public DateTime? AutorizadoEm { get; private set; }
    public DateTime? CanceladoEm { get; private set; }

    private DocumentoFiscal() { }

    /// <summary>Entra na fila. O CPF, se vier, tem de ser válido.</summary>
    public static DocumentoFiscal Criar(Guid vendaId, long numeroDaVenda, string? cpfDoConsumidor, DateTime agora)
    {
        if (vendaId == Guid.Empty)
            throw new ArgumentException("Informe a venda.", nameof(vendaId));
        if (numeroDaVenda <= 0)
            throw new ArgumentException("Número da venda inválido.", nameof(numeroDaVenda));
        return new DocumentoFiscal
        {
            VendaId = vendaId,
            NumeroDaVenda = numeroDaVenda,
            CpfDoConsumidor = ConferirCpf(cpfDoConsumidor),
            CriadoEm = agora,
        };
    }

    /// <summary>O CPF só com números, ou null se não veio. Inválido: erro (o caixa corrige antes de fechar a venda).</summary>
    public static string? ConferirCpf(string? texto)
    {
        if (string.IsNullOrWhiteSpace(texto))
            return null;
        return Cpf.TentarCriar(texto, out var cpf)
            ? cpf.Valor
            : throw new ArgumentException("O CPF na nota é inválido.", "cpfNaNota");
    }

    /// <summary>"***.456.789-**": o suficiente para o gerente reconhecer, sem mostrar o CPF inteiro.</summary>
    public static string? Mascarar(string? cpf) =>
        cpf is { Length: 11 } ? $"***.{cpf[3..6]}.{cpf[6..9]}-**" : null;

    public bool Numerado => Numero is not null;

    /// <summary>Se ainda dá para tentar transmitir (nem autorizada nem cancelada).</summary>
    public bool PodeTransmitir => Situacao is SituacaoDoDocumentoFiscal.Pendente or SituacaoDoDocumentoFiscal.Rejeitada
        or SituacaoDoDocumentoFiscal.Contingencia;

    /// <summary>
    /// Dá número à nota (uma vez só). A chave tem de ser de NFC-e (modelo 65) e bater com a série e o número.
    /// Repetir não troca o número: a mesma nota mantém o dela por toda a vida.
    /// </summary>
    public void Numerar(AmbienteDaNfce ambiente, int serie, int numero, ChaveDeAcesso chave, DateTime agora)
    {
        if (!PodeTransmitir)
            throw new InvalidOperationException("Esta nota não pode mais receber número.");
        if (Numerado)
            throw new InvalidOperationException("Esta nota já tem número.");
        if (!Enum.IsDefined(ambiente))
            throw new ArgumentException("Ambiente da NFC-e inválido.", nameof(ambiente));
        if (chave.Modelo != ChaveDeAcesso.ModeloNfce || chave.Serie != serie || chave.Numero != numero)
            throw new ArgumentException("A chave não bate com o modelo, a série e o número da nota.", nameof(chave));
        Ambiente = ambiente;
        Serie = serie;
        Numero = numero;
        Chave = chave.Valor;
        AtualizadoEm = agora;
    }

    /// <summary>Uma tentativa de transmitir (gasta ou não a rede): conta e guarda o que a SEFAZ (ou a falta dela) respondeu.</summary>
    public void RegistrarTentativa(string? mensagem, DateTime agora)
    {
        Tentativas++;
        Mensagem = Limitar(mensagem);
        AtualizadoEm = agora;
    }

    /// <summary>A SEFAZ autorizou. Exige a nota numerada e o protocolo de 15 números que ela devolveu.</summary>
    public void Autorizar(string protocolo, DateTime autorizadoEm, DateTime agora)
    {
        if (!PodeTransmitir)
            throw new InvalidOperationException("Esta nota não está esperando autorização.");
        if (!Numerado)
            throw new InvalidOperationException("A nota precisa de número antes de ser autorizada.");
        var limpo = protocolo?.Trim() ?? "";
        if (limpo.Length != TamanhoDoProtocolo || !limpo.All(char.IsAsciiDigit))
            throw new ArgumentException($"O protocolo de autorização tem {TamanhoDoProtocolo} números.", nameof(protocolo));
        Situacao = SituacaoDoDocumentoFiscal.Autorizada;
        Protocolo = limpo;
        AutorizadoEm = autorizadoEm;
        Mensagem = "Autorizada.";
        AtualizadoEm = agora;
    }

    /// <summary>A SEFAZ recusou: a nota fica com o motivo e pode ser corrigida e transmitida de novo.</summary>
    public void Rejeitar(string motivo, DateTime agora)
    {
        if (!PodeTransmitir)
            throw new InvalidOperationException("Esta nota não está esperando autorização.");
        if (string.IsNullOrWhiteSpace(motivo))
            throw new ArgumentException("Diga o motivo da rejeição.", nameof(motivo));
        Situacao = SituacaoDoDocumentoFiscal.Rejeitada;
        Mensagem = Limitar(motivo);
        AtualizadoEm = agora;
    }

    /// <summary>Emitida em contingência (sem a SEFAZ): precisa ser transmitida quando a SEFAZ voltar.</summary>
    public void EntrarEmContingencia(string motivo, DateTime agora)
    {
        if (!PodeTransmitir)
            throw new InvalidOperationException("Esta nota não está esperando autorização.");
        if (!Numerado)
            throw new InvalidOperationException("A nota precisa de número antes de ir para a contingência.");
        Situacao = SituacaoDoDocumentoFiscal.Contingencia;
        Mensagem = Limitar(motivo);
        AtualizadoEm = agora;
    }

    /// <summary>Só nota autorizada se cancela, com justificativa de pelo menos 15 caracteres (regra da SEFAZ).</summary>
    public void Cancelar(string justificativa, DateTime agora)
    {
        if (Situacao != SituacaoDoDocumentoFiscal.Autorizada)
            throw new InvalidOperationException("Só uma nota autorizada pode ser cancelada.");
        if ((justificativa?.Trim().Length ?? 0) < MinimoDaJustificativa)
            throw new ArgumentException($"A justificativa do cancelamento tem no mínimo {MinimoDaJustificativa} caracteres.",
                nameof(justificativa));
        Situacao = SituacaoDoDocumentoFiscal.Cancelada;
        CanceladoEm = agora;
        Mensagem = Limitar("Cancelada: " + justificativa.Trim());
        AtualizadoEm = agora;
    }

    private static string? Limitar(string? texto)
    {
        var limpo = texto?.Trim();
        if (string.IsNullOrEmpty(limpo))
            return null;
        return limpo.Length <= TamanhoMaximoDaMensagem ? limpo : limpo[..(TamanhoMaximoDaMensagem - 1)] + "…";
    }
}
