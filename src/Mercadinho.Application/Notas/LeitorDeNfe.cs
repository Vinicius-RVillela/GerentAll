using System.Globalization;
using System.Xml;
using System.Xml.Linq;
using Mercadinho.Domain.Financeiro;
using Mercadinho.Domain.ValueObjects;

namespace Mercadinho.Application.Notas;

public record EmitenteLido(
    string? Cnpj, string? Cpf, string RazaoSocial, string? NomeFantasia, string? InscricaoEstadual,
    string? Uf, string? Municipio, string? CodigoMunicipio, string? Telefone, int? Crt);

public record RastroLido(string? Lote, decimal? Quantidade, DateOnly? Validade);

public record ItemLido(
    int NumeroItem,
    string CodigoFornecedor,
    string Descricao,
    string? Gtin,
    string? Ncm,
    string? Cfop,
    string UnidadeComercial,
    decimal QuantidadeComercial,
    decimal ValorUnitario,
    decimal ValorProdutos,
    string? UnidadeTributavel,
    decimal? QuantidadeTributavel,
    decimal Frete,
    decimal Seguro,
    decimal Desconto,
    decimal Outros,
    decimal Ipi,
    decimal IcmsSt,
    decimal CreditoIcmsSimples,
    IReadOnlyList<RastroLido> Rastros,
    string? Cest = null,
    /// <summary>orig do grupo ICMS (0 a 8).</summary>
    string? Origem = null,
    /// <summary>CST (2 números) ou CSOSN (3 números) do ICMS.</summary>
    string? SituacaoIcms = null,
    string? SituacaoPis = null)
{
    /// <summary>
    /// Quanto o item custou de verdade: produtos + frete + seguro + outras
    /// despesas + IPI + ICMS-ST − desconto.
    /// </summary>
    public decimal CustoTotal => ValorProdutos + Frete + Seguro + Outros + Ipi + IcmsSt - Desconto;
}

public record NfeLida(
    ChaveDeAcesso Chave,
    int Modelo,
    int Numero,
    int Serie,
    DateTime Emissao,
    decimal ValorTotal,
    EmitenteLido Emitente,
    string? DocumentoDoDestinatario,
    bool Autorizada,
    IReadOnlyList<ItemLido> Itens,
    IReadOnlyList<DuplicataLida>? Duplicatas = null,
    FormaDePagamento? Forma = null,
    bool SemPagamento = false)
{
    /// <summary>As parcelas do grupo cobr (vazio quando a nota não tem).</summary>
    public IReadOnlyList<DuplicataLida> Parcelas => Duplicatas ?? [];
}

/// <summary>Uma parcela (duplicata) do grupo cobr: número, vencimento e valor.</summary>
public record DuplicataLida(string? Numero, DateOnly? Vencimento, decimal Valor);

/// <summary>
/// Lê o XML da NF-e (modelo 55), com ou sem o protocolo de autorização
/// (nfeProc). Não confere a assinatura digital nem consulta a SEFAZ.
/// </summary>
public static class LeitorDeNfe
{
    private static readonly XNamespace Ns = "http://www.portalfiscal.inf.br/nfe";
    private static readonly CultureInfo Ponto = CultureInfo.InvariantCulture;

    public static NfeLida Ler(string xml)
    {
        XDocument doc;
        try
        {
            // Sem DTD: um XML malicioso não consegue ler arquivos nem explodir a memória.
            using var leitor = XmlReader.Create(new StringReader(xml),
                new XmlReaderSettings { DtdProcessing = DtdProcessing.Prohibit, XmlResolver = null });
            doc = XDocument.Load(leitor);
        }
        catch (XmlException)
        {
            throw new ArgumentException("O arquivo não é um XML válido.", nameof(xml));
        }

        var inf = InfNFe(doc);

        var id = ((string?)inf.Attribute("Id") ?? "").Replace("NFe", "");
        var chaveTexto = string.IsNullOrEmpty(id) ? Texto(doc.Root, "protNFe", "infProt", "chNFe") : id;
        if (!ChaveDeAcesso.TentarCriar(chaveTexto, out var chave))
            throw new ArgumentException("A chave de acesso da nota é inválida (o dígito não confere).", nameof(xml));

        var ide = inf.Element(Ns + "ide") ?? throw new ArgumentException("Falta o grupo ide na NF-e.", nameof(xml));
        var modelo = Inteiro(ide, "mod") ?? chave.Modelo;
        if (modelo == 65)
            throw new ArgumentException("Este XML é de uma NFC-e (cupom de venda ao consumidor), não de uma nota de compra.", nameof(xml));

        var emit = inf.Element(Ns + "emit") ?? throw new ArgumentException("Falta o emitente na NF-e.", nameof(xml));
        var ender = emit.Element(Ns + "enderEmit");
        var emitente = new EmitenteLido(
            Texto(emit, "CNPJ"), Texto(emit, "CPF"),
            Texto(emit, "xNome") ?? "(sem nome)", Texto(emit, "xFant"), Texto(emit, "IE"),
            Texto(ender, "UF"), Texto(ender, "xMun"), Texto(ender, "cMun"), Texto(ender, "fone"),
            Inteiro(emit, "CRT"));

        if (emitente.Cnpj is not null && emitente.Cnpj != chave.CnpjDoEmitente)
            throw new ArgumentException("O CNPJ do emitente não bate com o da chave de acesso.", nameof(xml));

        var dest = inf.Element(Ns + "dest");
        var emissaoTexto = Texto(ide, "dhEmi") ?? Texto(ide, "dEmi");
        var emissao = DateTimeOffset.TryParse(emissaoTexto, Ponto, DateTimeStyles.AssumeLocal, out var dto)
            ? dto.LocalDateTime
            : throw new ArgumentException("Data de emissão inválida na NF-e.", nameof(xml));

        var itens = inf.Elements(Ns + "det").Select(LerItem).ToList();
        if (itens.Count == 0)
            throw new ArgumentException("A nota não tem itens.", nameof(xml));

        var status = Texto(doc.Root, "protNFe", "infProt", "cStat");
        var duplicatas = inf.Element(Ns + "cobr")?.Elements(Ns + "dup")
            .Select(d => new DuplicataLida(Texto(d, "nDup"), Data(Texto(d, "dVenc")), Numero(d, "vDup") ?? 0))
            .Where(d => d.Valor > 0)
            .ToList() ?? [];
        // O primeiro meio de pagamento que diz alguma coisa ("90 – sem pagamento" não diz).
        var pagamentos = inf.Element(Ns + "pag")?.Elements(Ns + "detPag").ToList() ?? [];
        var forma = pagamentos.Select(d => FormasDePagamento.DoTPag(Texto(d, "tPag"))).FirstOrDefault(f => f is not null);
        // Bonificação, remessa, doação: a nota diz que não tem pagamento ("90").
        var semPagamento = pagamentos.Count > 0 && pagamentos.All(d => Texto(d, "tPag") == "90");
        return new NfeLida(
            chave, modelo,
            Inteiro(ide, "nNF") ?? chave.Numero,
            Inteiro(ide, "serie") ?? chave.Serie,
            emissao,
            Numero(inf.Element(Ns + "total")?.Element(Ns + "ICMSTot"), "vNF") ?? itens.Sum(i => i.CustoTotal),
            emitente,
            Texto(dest, "CNPJ") ?? Texto(dest, "CPF"),
            status is "100" or "150",
            itens,
            duplicatas,
            forma,
            semPagamento);
    }

    /// <summary>
    /// O infNFe tem que ser um só e ficar no lugar de sempre: NFe na raiz, ou
    /// NFe dentro do nfeProc. Um segundo infNFe escondido em outro canto
    /// seria lido aqui enquanto a assinatura confere o verdadeiro.
    /// </summary>
    private static XElement InfNFe(XDocument doc)
    {
        var todos = doc.Descendants(Ns + "infNFe").ToList();
        if (todos.Count == 0)
            throw new ArgumentException("O arquivo não é uma NF-e (falta o grupo infNFe).", "xml");
        if (todos.Count > 1)
            throw new ArgumentException("O XML tem mais de uma NF-e dentro. Importe uma nota por arquivo.", "xml");

        var inf = todos[0];
        var nfe = inf.Parent;
        var noLugar = nfe?.Name == Ns + "NFe"
                      && (nfe.Parent is null || (nfe.Parent.Name == Ns + "nfeProc" && nfe.Parent.Parent is null));
        return noLugar ? inf : throw new ArgumentException("O XML não está no formato da NF-e (infNFe fora do lugar).", "xml");
    }

    private static ItemLido LerItem(XElement det)
    {
        var n = (int?)det.Attribute("nItem") ?? 0;
        var prod = det.Element(Ns + "prod") ?? throw new ArgumentException($"O item {n} não tem o grupo prod.");
        var imposto = det.Element(Ns + "imposto");
        var icms = imposto?.Element(Ns + "ICMS")?.Elements().FirstOrDefault();
        var ipi = imposto?.Element(Ns + "IPI")?.Element(Ns + "IPITrib");
        var pis = imposto?.Element(Ns + "PIS")?.Elements().FirstOrDefault();

        var rastros = prod.Elements(Ns + "rastro").Select(r => new RastroLido(
            Texto(r, "nLote"), Numero(r, "qLote"),
            DateOnly.TryParseExact(Texto(r, "dVal"), "yyyy-MM-dd", Ponto, DateTimeStyles.None, out var v) ? v : null)).ToList();

        return new ItemLido(
            n,
            Texto(prod, "cProd") ?? "?",
            Texto(prod, "xProd") ?? "(sem descrição)",
            Gtin(Texto(prod, "cEAN")) ?? Gtin(Texto(prod, "cEANTrib")),
            Texto(prod, "NCM"),
            Texto(prod, "CFOP"),
            Texto(prod, "uCom") ?? "UN",
            Numero(prod, "qCom") ?? throw new ArgumentException($"O item {n} não tem quantidade."),
            Numero(prod, "vUnCom") ?? 0,
            Numero(prod, "vProd") ?? 0,
            Texto(prod, "uTrib"),
            Numero(prod, "qTrib"),
            Numero(prod, "vFrete") ?? 0,
            Numero(prod, "vSeg") ?? 0,
            Numero(prod, "vDesc") ?? 0,
            Numero(prod, "vOutro") ?? 0,
            Numero(ipi, "vIPI") ?? 0,
            Numero(icms, "vICMSST") ?? 0,
            Numero(icms, "vCredICMSSN") ?? 0,
            rastros,
            Texto(prod, "CEST"),
            Texto(icms, "orig"),
            Texto(icms, "CST") ?? Texto(icms, "CSOSN"),
            Texto(pis, "CST"));
    }

    // "SEM GTIN" e códigos que não são só números ficam de fora.
    private static string? Gtin(string? texto) =>
        texto is { Length: >= 8 and <= 14 } && texto.All(char.IsAsciiDigit) ? texto : null;

    private static string? Texto(XElement? pai, params string[] caminho)
    {
        var atual = pai;
        foreach (var nome in caminho)
            atual = atual?.Element(Ns + nome);
        var valor = atual?.Value.Trim();
        return string.IsNullOrEmpty(valor) ? null : valor;
    }

    private static decimal? Numero(XElement? pai, string nome) =>
        decimal.TryParse(Texto(pai, nome), NumberStyles.Number, Ponto, out var v) ? v : null;

    private static DateOnly? Data(string? texto) =>
        DateOnly.TryParseExact(texto, "yyyy-MM-dd", Ponto, DateTimeStyles.None, out var d) ? d : null;

    private static int? Inteiro(XElement? pai, string nome) =>
        int.TryParse(Texto(pai, nome), NumberStyles.Integer, Ponto, out var v) ? v : null;
}
