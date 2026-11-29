using System.Text.Json.Serialization;

namespace Mercadinho.Application.Notas;

[JsonConverter(typeof(JsonStringEnumConverter<SituacaoDaAssinatura>))]
public enum SituacaoDaAssinatura
{
    /// <summary>A assinatura confere: o XML é o mesmo que o emitente assinou.</summary>
    Valida,
    SemAssinatura,
    /// <summary>A assinatura não bate com o conteúdo: o XML foi mexido depois de assinado.</summary>
    Alterada,
    /// <summary>Assinado com certificado de outro CNPJ.</summary>
    DeOutroCnpj,
    /// <summary>O certificado não valia na data de emissão da nota.</summary>
    ForaDaValidade,
}

[JsonConverter(typeof(JsonStringEnumConverter<CadeiaDoCertificado>))]
public enum CadeiaDoCertificado
{
    /// <summary>O certificado leva até uma raiz da ICP-Brasil.</summary>
    IcpBrasil,
    /// <summary>Não leva a nenhuma raiz da ICP-Brasil: pode ser um certificado feito em casa.</summary>
    NaoConfiavel,
    /// <summary>Os certificados raiz da ICP-Brasil não estão instalados no servidor.</summary>
    NaoConferida,
}

public record AssinaturaDaNota(
    SituacaoDaAssinatura Situacao,
    CadeiaDoCertificado Cadeia,
    string? Titular,
    string? CnpjDoCertificado,
    string? Emissor,
    DateTime? ValidoDe,
    DateTime? ValidoAte,
    string Mensagem)
{
    /// <summary>XML mexido, de outro CNPJ ou com certificado vencido não entra. Vai no JSON: o programa não repete a regra.</summary>
    public bool Bloqueia => Situacao is SituacaoDaAssinatura.Alterada or SituacaoDaAssinatura.DeOutroCnpj
        or SituacaoDaAssinatura.ForaDaValidade;
}

/// <summary>Confere a assinatura digital (XMLDSig) da NF-e, sem internet.</summary>
public interface IConferenciaDeAssinatura
{
    AssinaturaDaNota Conferir(string xml, string? documentoDoEmitente, DateTime emissao);
}
