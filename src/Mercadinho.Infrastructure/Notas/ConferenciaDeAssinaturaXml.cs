using System.Formats.Asn1;
using System.Security.Cryptography.X509Certificates;
using System.Security.Cryptography.Xml;
using System.Xml;
using Mercadinho.Application.Notas;
using Microsoft.Extensions.Logging;

namespace Mercadinho.Infrastructure.Notas;

/// <summary>
/// Confere a assinatura XMLDSig da NF-e:
/// 1) a assinatura bate com o conteúdo (ninguém mexeu no XML);
/// 2) ela cobre o grupo infNFe da própria nota;
/// 3) o CNPJ do certificado é o do emitente;
/// 4) o certificado valia na data de emissão;
/// 5) o certificado leva a uma raiz da ICP-Brasil (se as raízes estiverem
///    na pasta configurada; sem elas, esse item fica "não conferido").
/// Não consulta revogação nem a SEFAZ: tudo roda sem internet.
/// </summary>
public class ConferenciaDeAssinaturaXml : IConferenciaDeAssinatura
{
    private const string NsNfe = "http://www.portalfiscal.inf.br/nfe";
    private const string NsAssinatura = "http://www.w3.org/2000/09/xmldsig#";

    // OID que a ICP-Brasil usa para o CNPJ dentro do certificado (e-CNPJ).
    private const string OidCnpj = "2.16.76.1.3.3";

    private readonly X509Certificate2Collection _raizes = [];
    private readonly X509Certificate2Collection _intermediarias = [];

    /// <param name="pastaDosCertificados">
    /// Pasta com os certificados da ICP-Brasil (.cer/.crt/.pem), raízes e ACs
    /// intermediárias. Pode não existir: aí a cadeia fica "não conferida".
    /// </param>
    public ConferenciaDeAssinaturaXml(string? pastaDosCertificados, ILogger<ConferenciaDeAssinaturaXml> log)
    {
        if (string.IsNullOrWhiteSpace(pastaDosCertificados) || !Directory.Exists(pastaDosCertificados))
            return;

        foreach (var arquivo in Directory.EnumerateFiles(pastaDosCertificados, "*", SearchOption.AllDirectories)
                     .Where(a => a.EndsWith(".cer", StringComparison.OrdinalIgnoreCase)
                                 || a.EndsWith(".crt", StringComparison.OrdinalIgnoreCase)
                                 || a.EndsWith(".pem", StringComparison.OrdinalIgnoreCase)))
        {
            try
            {
                var cert = X509CertificateLoader.LoadCertificateFromFile(arquivo);
                (cert.SubjectName.RawData.SequenceEqual(cert.IssuerName.RawData) ? _raizes : _intermediarias).Add(cert);
            }
            catch (Exception e) when (e is System.Security.Cryptography.CryptographicException)
            {
                log.LogWarning("Certificado ignorado (não deu para ler): {Arquivo}", Path.GetFileName(arquivo));
            }
        }
        log.LogInformation("ICP-Brasil: {Raizes} raízes e {Acs} ACs carregadas para conferir a NF-e.",
            _raizes.Count, _intermediarias.Count);
    }

    public bool TemRaizes => _raizes.Count > 0;

    public AssinaturaDaNota Conferir(string xml, string? documentoDoEmitente, DateTime emissao)
    {
        var doc = new XmlDocument { PreserveWhitespace = true, XmlResolver = null };
        using (var leitor = XmlReader.Create(new StringReader(xml),
                   new XmlReaderSettings { DtdProcessing = DtdProcessing.Prohibit, XmlResolver = null }))
            doc.Load(leitor);

        var gerenciador = new XmlNamespaceManager(doc.NameTable);
        gerenciador.AddNamespace("n", NsNfe);
        gerenciador.AddNamespace("ds", NsAssinatura);
        // Um infNFe só (o leitor exige o mesmo): assim a assinatura conferida
        // aqui é a do conteúdo que o leitor importa.
        var infs = doc.GetElementsByTagName("infNFe", NsNfe);
        if (infs.Count > 1)
            return Resultado(SituacaoDaAssinatura.Alterada, CadeiaDoCertificado.NaoConferida, null,
                "O XML tem mais de uma NF-e dentro: não dá para saber qual foi assinada. Não importe.");
        var inf = infs.Count == 1 ? infs[0] as XmlElement : null;
        // A assinatura do emitente fica dentro de <NFe>; a do protocolo, se houver, é da SEFAZ.
        var assinatura = inf?.ParentNode?.SelectSingleNode("ds:Signature", gerenciador) as XmlElement;
        if (inf is null || assinatura is null)
            return Resultado(SituacaoDaAssinatura.SemAssinatura, CadeiaDoCertificado.NaoConferida, null,
                "O XML não tem assinatura digital: não dá para garantir que é a nota original do fornecedor.");

        var assinado = new SignedXml(doc);
        X509Certificate2 certificado;
        try
        {
            assinado.LoadXml(assinatura);
            var dados = assinado.KeyInfo.OfType<KeyInfoX509Data>().FirstOrDefault()?.Certificates?.OfType<X509Certificate>().FirstOrDefault();
            if (dados is null)
                return Resultado(SituacaoDaAssinatura.Alterada, CadeiaDoCertificado.NaoConferida, null,
                    "A assinatura não traz o certificado de quem assinou.");
            certificado = X509CertificateLoader.LoadCertificate(dados.GetRawCertData());
        }
        catch (Exception e) when (e is System.Security.Cryptography.CryptographicException or XmlException)
        {
            return Resultado(SituacaoDaAssinatura.Alterada, CadeiaDoCertificado.NaoConferida, null,
                "A assinatura digital está quebrada.");
        }

        // Ela tem que cobrir exatamente o infNFe desta nota (evita assinatura "emprestada").
        var referencia = assinado.SignedInfo?.References.OfType<Reference>().SingleOrDefault();
        var conteudoConfere = referencia?.Uri == "#" + inf.GetAttribute("Id")
                              && assinado.CheckSignature(certificado, verifySignatureOnly: true);
        if (!conteudoConfere)
            return Resultado(SituacaoDaAssinatura.Alterada, CadeiaDoCertificado.NaoConferida, certificado,
                "A assinatura não confere com o conteúdo: o XML foi alterado depois de assinado. Não importe.");

        var cnpj = CnpjDoCertificado(certificado);
        var cadeia = ConferirCadeia(certificado, emissao);
        if (documentoDoEmitente is not null && cnpj is not null && cnpj != documentoDoEmitente)
            return Resultado(SituacaoDaAssinatura.DeOutroCnpj, cadeia, certificado,
                $"A nota foi assinada pelo CNPJ {cnpj}, que não é o do emitente.", cnpj);

        if (emissao < certificado.NotBefore || emissao > certificado.NotAfter)
            return Resultado(SituacaoDaAssinatura.ForaDaValidade, cadeia, certificado,
                "O certificado que assinou não valia na data de emissão da nota.", cnpj);

        var mensagem = cadeia switch
        {
            CadeiaDoCertificado.IcpBrasil => "Assinatura válida, com certificado ICP-Brasil do emitente.",
            CadeiaDoCertificado.NaoConfiavel =>
                "A assinatura confere, mas o certificado não é da ICP-Brasil. Pode ser uma nota falsa assinada em casa.",
            _ => "A assinatura confere com o conteúdo. A cadeia ICP-Brasil não foi conferida: faltam os certificados raiz no servidor.",
        };
        return Resultado(SituacaoDaAssinatura.Valida, cadeia, certificado, mensagem, cnpj);
    }

    private CadeiaDoCertificado ConferirCadeia(X509Certificate2 certificado, DateTime emissao)
    {
        if (!TemRaizes)
            return CadeiaDoCertificado.NaoConferida;

        using var cadeia = new X509Chain();
        cadeia.ChainPolicy.TrustMode = X509ChainTrustMode.CustomRootTrust;
        cadeia.ChainPolicy.CustomTrustStore.AddRange(_raizes);
        cadeia.ChainPolicy.ExtraStore.AddRange(_intermediarias);
        // Sem internet: não baixa ACs nem consulta revogação.
        cadeia.ChainPolicy.RevocationMode = X509RevocationMode.NoCheck;
        cadeia.ChainPolicy.DisableCertificateDownloads = true;
        cadeia.ChainPolicy.VerificationTime = emissao;
        return cadeia.Build(certificado) ? CadeiaDoCertificado.IcpBrasil : CadeiaDoCertificado.NaoConfiavel;
    }

    /// <summary>
    /// No e-CNPJ o CNPJ vem no "outro nome" 2.16.76.1.3.3 do certificado; nos
    /// antigos, no fim do CN ("RAZÃO SOCIAL:11222333000181").
    /// </summary>
    public static string? CnpjDoCertificado(X509Certificate2 certificado)
    {
        var extensao = certificado.Extensions["2.5.29.17"];
        if (extensao is not null)
        {
            try
            {
                var nomes = new AsnReader(extensao.RawData, AsnEncodingRules.DER).ReadSequence();
                while (nomes.HasData)
                {
                    var tag = nomes.PeekTag();
                    if (tag != new Asn1Tag(TagClass.ContextSpecific, 0, isConstructed: true))
                    {
                        nomes.ReadEncodedValue();
                        continue;
                    }
                    var outroNome = nomes.ReadSequence(tag);
                    var oid = outroNome.ReadObjectIdentifier();
                    var valor = outroNome.ReadSequence(new Asn1Tag(TagClass.ContextSpecific, 0, isConstructed: true));
                    if (oid != OidCnpj)
                        continue;
                    var texto = valor.PeekTag().TagValue == (int)UniversalTagNumber.OctetString
                        ? System.Text.Encoding.ASCII.GetString(valor.ReadOctetString())
                        : valor.ReadCharacterString(valor.PeekTag().TagValue switch
                        {
                            (int)UniversalTagNumber.UTF8String => UniversalTagNumber.UTF8String,
                            (int)UniversalTagNumber.IA5String => UniversalTagNumber.IA5String,
                            _ => UniversalTagNumber.PrintableString,
                        });
                    var digitos = texto.Trim();
                    if (digitos.Length >= 14)
                        return digitos[..14];
                }
            }
            catch (AsnContentException)
            {
                // extensão fora do padrão: tenta pelo CN
            }
        }

        var cn = certificado.GetNameInfo(X509NameType.SimpleName, forIssuer: false);
        var depoisDoDoisPontos = cn.LastIndexOf(':') is var i and >= 0 ? cn[(i + 1)..].Trim() : null;
        return depoisDoDoisPontos is { Length: 14 } ? depoisDoDoisPontos : null;
    }

    private static AssinaturaDaNota Resultado(SituacaoDaAssinatura situacao, CadeiaDoCertificado cadeia,
        X509Certificate2? cert, string mensagem, string? cnpj = null) =>
        new(situacao, cadeia,
            cert?.GetNameInfo(X509NameType.SimpleName, false),
            cnpj ?? (cert is null ? null : CnpjDoCertificado(cert)),
            cert?.GetNameInfo(X509NameType.SimpleName, true),
            cert?.NotBefore, cert?.NotAfter, mensagem);
}
