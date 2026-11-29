using System.Formats.Asn1;
using System.Net;
using System.Net.Http.Json;
using System.Security.Cryptography;
using System.Security.Cryptography.X509Certificates;
using System.Security.Cryptography.Xml;
using System.Xml;
using Mercadinho.Application.Notas;
using Mercadinho.Infrastructure.Notas;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Extensions.Logging.Abstractions;

namespace Mercadinho.Api.Tests.Notas;

/// <summary>Certificados e assinaturas de mentira, no mesmo formato da NF-e.</summary>
public static class AssinadorDeTeste
{
    private static readonly DateTimeOffset Inicio = new(2026, 1, 1, 0, 0, 0, TimeSpan.Zero);
    private static readonly DateTimeOffset Fim = new(2027, 12, 31, 0, 0, 0, TimeSpan.Zero);

    public static X509Certificate2 Raiz(string nome = "AC Raiz de Teste")
    {
        using var rsa = RSA.Create(2048);
        var pedido = new CertificateRequest($"CN={nome}", rsa, HashAlgorithmName.SHA256, RSASignaturePadding.Pkcs1);
        pedido.CertificateExtensions.Add(new X509BasicConstraintsExtension(true, false, 0, true));
        pedido.CertificateExtensions.Add(new X509KeyUsageExtension(X509KeyUsageFlags.KeyCertSign | X509KeyUsageFlags.CrlSign, true));
        return pedido.CreateSelfSigned(Inicio.AddYears(-1), Fim.AddYears(5));
    }

    /// <summary>e-CNPJ: o CNPJ vai no "outro nome" 2.16.76.1.3.3, como na ICP-Brasil.</summary>
    public static X509Certificate2 ECnpj(string cnpj, X509Certificate2 raiz, DateTimeOffset? inicio = null, DateTimeOffset? fim = null)
    {
        using var rsa = RSA.Create(2048);
        var pedido = new CertificateRequest($"CN=EMPRESA DE TESTE:{cnpj}", rsa, HashAlgorithmName.SHA256, RSASignaturePadding.Pkcs1);
        var san = new AsnWriter(AsnEncodingRules.DER);
        using (san.PushSequence())
        using (san.PushSequence(new Asn1Tag(TagClass.ContextSpecific, 0, true)))
        {
            san.WriteObjectIdentifier("2.16.76.1.3.3");
            using (san.PushSequence(new Asn1Tag(TagClass.ContextSpecific, 0, true)))
                san.WriteOctetString(System.Text.Encoding.ASCII.GetBytes(cnpj));
        }
        pedido.CertificateExtensions.Add(new X509Extension("2.5.29.17", san.Encode(), false));
        using var certificado = pedido.Create(raiz, inicio ?? Inicio, fim ?? Fim, RandomNumberGenerator.GetBytes(8));
        return certificado.CopyWithPrivateKey(rsa);
    }

    /// <summary>Assina o infNFe como a NF-e: RSA-SHA1, envelopada e C14N.</summary>
    public static string Assinar(string xml, X509Certificate2 certificado)
    {
        var doc = new XmlDocument { PreserveWhitespace = true };
        doc.LoadXml(xml);
        var ns = new XmlNamespaceManager(doc.NameTable);
        ns.AddNamespace("n", "http://www.portalfiscal.inf.br/nfe");
        var inf = (XmlElement)doc.SelectSingleNode("//n:NFe/n:infNFe", ns)!;

        var assinado = new SignedXml(doc) { SigningKey = certificado.GetRSAPrivateKey() };
        assinado.SignedInfo!.CanonicalizationMethod = SignedXml.XmlDsigC14NTransformUrl;
        assinado.SignedInfo.SignatureMethod = SignedXml.XmlDsigRSASHA1Url;
        var referencia = new Reference("#" + inf.GetAttribute("Id")) { DigestMethod = SignedXml.XmlDsigSHA1Url };
        referencia.AddTransform(new XmlDsigEnvelopedSignatureTransform());
        referencia.AddTransform(new XmlDsigC14NTransform());
        assinado.AddReference(referencia);
        var info = new KeyInfo();
        info.AddClause(new KeyInfoX509Data(certificado));
        assinado.KeyInfo = info;
        assinado.ComputeSignature();

        inf.ParentNode!.AppendChild(doc.ImportNode(assinado.GetXml(), true));
        return doc.OuterXml;
    }

    public static string PastaCom(params X509Certificate2[] certificados)
    {
        var pasta = Path.Combine(Path.GetTempPath(), "gerentall-icp-" + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(pasta);
        for (var i = 0; i < certificados.Length; i++)
            File.WriteAllBytes(Path.Combine(pasta, $"ac{i}.cer"), certificados[i].Export(X509ContentType.Cert));
        return pasta;
    }
}

public class AssinaturaTests
{
    private const string Cnpj = "11222333000181";
    private static readonly DateTime Emissao = new(2026, 11, 25, 10, 30, 0);

    private static ConferenciaDeAssinaturaXml Conferencia(string? pasta = null) =>
        new(pasta, NullLogger<ConferenciaDeAssinaturaXml>.Instance);

    [Fact]
    public void Xml_assinado_pelo_emitente_e_valido()
    {
        var raiz = AssinadorDeTeste.Raiz();
        var xml = AssinadorDeTeste.Assinar(LeitorDeNfeTests.Xml(), AssinadorDeTeste.ECnpj(Cnpj, raiz));

        var r = Conferencia().Conferir(xml, Cnpj, Emissao);

        Assert.Equal(SituacaoDaAssinatura.Valida, r.Situacao);
        Assert.Equal(CadeiaDoCertificado.NaoConferida, r.Cadeia);   // sem pasta de raízes
        Assert.Equal(Cnpj, r.CnpjDoCertificado);
        Assert.False(r.Bloqueia);
        Assert.Equal(4321, LeitorDeNfe.Ler(xml).Numero);   // o leitor continua lendo o XML assinado
    }

    [Fact]
    public void Xml_alterado_depois_de_assinado_e_recusado()
    {
        var raiz = AssinadorDeTeste.Raiz();
        var xml = AssinadorDeTeste.Assinar(LeitorDeNfeTests.Xml(), AssinadorDeTeste.ECnpj(Cnpj, raiz));
        var alterado = xml.Replace("<qCom>30.0000</qCom>", "<qCom>300.0000</qCom>");

        var r = Conferencia().Conferir(alterado, Cnpj, Emissao);

        Assert.Equal(SituacaoDaAssinatura.Alterada, r.Situacao);
        Assert.True(r.Bloqueia);
    }

    [Fact]
    public void Assinado_por_outro_cnpj_e_recusado()
    {
        var xml = AssinadorDeTeste.Assinar(LeitorDeNfeTests.Xml(), AssinadorDeTeste.ECnpj("04252011000110", AssinadorDeTeste.Raiz()));

        var r = Conferencia().Conferir(xml, Cnpj, Emissao);

        Assert.Equal(SituacaoDaAssinatura.DeOutroCnpj, r.Situacao);
        Assert.Contains("04252011000110", r.Mensagem);
    }

    [Fact]
    public void Certificado_vencido_na_emissao_e_recusado()
    {
        var vencido = AssinadorDeTeste.ECnpj(Cnpj, AssinadorDeTeste.Raiz(),
            new DateTimeOffset(2025, 1, 1, 0, 0, 0, TimeSpan.Zero), new DateTimeOffset(2026, 1, 1, 0, 0, 0, TimeSpan.Zero));
        var xml = AssinadorDeTeste.Assinar(LeitorDeNfeTests.Xml(), vencido);

        Assert.Equal(SituacaoDaAssinatura.ForaDaValidade, Conferencia().Conferir(xml, Cnpj, Emissao).Situacao);
    }

    [Fact]
    public void Cadeia_leva_a_raiz_confiavel_ou_nao()
    {
        var raiz = AssinadorDeTeste.Raiz();
        var xml = AssinadorDeTeste.Assinar(LeitorDeNfeTests.Xml(), AssinadorDeTeste.ECnpj(Cnpj, raiz));

        var confiavel = Conferencia(AssinadorDeTeste.PastaCom(raiz)).Conferir(xml, Cnpj, Emissao);
        var outraRaiz = Conferencia(AssinadorDeTeste.PastaCom(AssinadorDeTeste.Raiz("Outra raiz"))).Conferir(xml, Cnpj, Emissao);

        Assert.Equal(CadeiaDoCertificado.IcpBrasil, confiavel.Cadeia);
        Assert.Equal(CadeiaDoCertificado.NaoConfiavel, outraRaiz.Cadeia);
        Assert.Equal(SituacaoDaAssinatura.Valida, outraRaiz.Situacao);   // avisa, mas não bloqueia
    }

    [Fact]
    public void Xml_sem_assinatura_avisa()
    {
        var r = Conferencia().Conferir(LeitorDeNfeTests.Xml(), Cnpj, Emissao);

        Assert.Equal(SituacaoDaAssinatura.SemAssinatura, r.Situacao);
        Assert.False(r.Bloqueia);
    }

    [Fact]
    public void Assinatura_de_outra_parte_do_xml_nao_vale()
    {
        // Assinatura copiada de outra nota: a referência aponta para outro Id.
        var raiz = AssinadorDeTeste.Raiz();
        var xml = AssinadorDeTeste.Assinar(LeitorDeNfeTests.Xml(), AssinadorDeTeste.ECnpj(Cnpj, raiz));
        var trocada = xml.Replace("URI=\"#NFe31261111222333000181550010000043211000043218\"",
            "URI=\"#NFe31261111222333000181550010000099991000099990\"");

        Assert.Equal(SituacaoDaAssinatura.Alterada, Conferencia().Conferir(trocada, Cnpj, Emissao).Situacao);
    }

    [Fact]
    public void Nota_falsa_escondida_ao_lado_da_assinada_e_recusada()
    {
        // A NF-e original continua assinada; antes dela vai uma cópia mexida,
        // fora do <NFe>. O leitor não pode ler a cópia enquanto a assinatura
        // confere a original.
        var raiz = AssinadorDeTeste.Raiz();
        var xml = AssinadorDeTeste.Assinar(LeitorDeNfeTests.Xml(), AssinadorDeTeste.ECnpj(Cnpj, raiz));
        var inicio = xml.IndexOf("<infNFe ", StringComparison.Ordinal);
        var fim = xml.IndexOf("</infNFe>", StringComparison.Ordinal) + "</infNFe>".Length;
        var falsa = xml[inicio..fim]
            .Replace("<qCom>30.0000</qCom>", "<qCom>300.0000</qCom>")
            .Replace("Id=\"NFe31261111222333000181550010000043211000043218\"",
                "Id=\"NFe31261111222333000181550010000099991000099990\"");
        var comFalsa = xml.Replace("<NFe>", "<extra>" + falsa + "</extra><NFe>");

        var erro = Assert.Throws<ArgumentException>(() => LeitorDeNfe.Ler(comFalsa));
        Assert.Contains("mais de uma NF-e", erro.Message);
        Assert.Equal(SituacaoDaAssinatura.Alterada, Conferencia().Conferir(comFalsa, Cnpj, Emissao).Situacao);
    }
}

public class AssinaturaNaApiTests : IDisposable
{
    private readonly NotasApiTests _base = new();

    public void Dispose() => _base.Dispose();

    [Fact]
    public async Task Previa_mostra_a_assinatura_e_importar_xml_alterado_da_400()
    {
        var raiz = AssinadorDeTeste.Raiz();
        var xml = AssinadorDeTeste.Assinar(LeitorDeNfeTests.Xml(), AssinadorDeTeste.ECnpj("11222333000181", raiz));

        var previa = await (await _base.Cliente.PostAsJsonAsync("/api/notas/previa", new XmlDaNotaRequest(xml)))
            .Content.ReadFromJsonAsync<PreviaDaNotaDto>();
        Assert.Equal(SituacaoDaAssinatura.Valida, previa!.Assinatura.Situacao);
        Assert.Equal("11222333000181", previa.Assinatura.CnpjDoCertificado);
        Assert.Contains("confere com o conteúdo", previa.Assinatura.Mensagem);

        var alterado = xml.Replace("<vUnCom>2.5000000000</vUnCom>", "<vUnCom>0.2500000000</vUnCom>");
        var r = await _base.Cliente.PostAsJsonAsync("/api/notas/importar",
            new ImportarNotaRequest(alterado, true, [new ItemParaImportar(1, Ignorar: true)]));
        Assert.Equal(HttpStatusCode.BadRequest, r.StatusCode);
        Assert.StartsWith("A assinatura não confere",
            (await r.Content.ReadFromJsonAsync<ProblemDetails>())!.Detail);
    }
}
