using System.Security.Cryptography;
using System.Text;

namespace GerentAll.Domain.Vendas;

/// <summary>
/// Taxa e prazo de repasse de uma forma de pagamento do caixa (tabela
/// <c>condicao_forma_pagamento</c>). A taxa entra no resultado do mês e o prazo
/// diz quando o dinheiro cai na conta, no fluxo de caixa.
/// </summary>
public class CondicaoDaForma
{
    public const decimal TaxaMaxima = 20m;
    public const int PrazoMaximo = 120;

    public FormaDePagamento Forma { get; private set; }

    /// <summary>Percentual que a maquininha ou o banco fica (ex.: 3,10).</summary>
    public decimal TaxaPercentual { get; private set; }

    /// <summary>Dias até o dinheiro cair (Pix D+0, débito D+1, crédito D+30).</summary>
    public int PrazoDias { get; private set; }

    public Guid? AlteradoPor { get; private set; }
    public DateTime? AlteradoEm { get; private set; }

    private CondicaoDaForma() { }

    public CondicaoDaForma(FormaDePagamento forma, decimal taxaPercentual, int prazoDias)
    {
        if (!Enum.IsDefined(forma))
            throw new ArgumentException("Forma de pagamento inválida.", nameof(forma));
        Forma = forma;
        Conferir(taxaPercentual, prazoDias);
        TaxaPercentual = taxaPercentual;
        PrazoDias = prazoDias;
    }

    public void Alterar(decimal taxaPercentual, int prazoDias, Guid usuarioId, DateTime agoraUtc)
    {
        Conferir(taxaPercentual, prazoDias);
        TaxaPercentual = taxaPercentual;
        PrazoDias = prazoDias;
        AlteradoPor = usuarioId;
        AlteradoEm = agoraUtc;
    }

    /// <summary>A taxa sobre o que entrou nesta forma, no centavo.</summary>
    public decimal Taxa(decimal valor) => Precos.Arredondar.Centavos(valor * TaxaPercentual / 100m);

    /// <summary>
    /// Sem nada guardado: dinheiro, Pix e vale sem taxa e na hora; débito em
    /// D+1 e crédito em D+30, com a taxa média do cartão que já existe nas
    /// configurações da empresa.
    /// </summary>
    public static CondicaoDaForma Padrao(FormaDePagamento forma, decimal taxaDoCartao) => forma switch
    {
        FormaDePagamento.Debito => new(forma, taxaDoCartao, 1),
        FormaDePagamento.Credito => new(forma, taxaDoCartao, 30),
        _ => new(forma, 0m, 0),
    };

    private static void Conferir(decimal taxa, int prazo)
    {
        if (taxa < 0 || taxa > TaxaMaxima)
            throw new ArgumentException($"A taxa fica entre 0 e {TaxaMaxima:0}%.", "taxaPercentual");
        if (decimal.Round(taxa, 2) != taxa)
            throw new ArgumentException("Use no máximo duas casas na taxa.", "taxaPercentual");
        if (prazo is < 0 or > PrazoMaximo)
            throw new ArgumentException($"O prazo fica entre 0 e {PrazoMaximo} dias.", "prazoDias");
    }
}

/// <summary>
/// A "fotografia" do fechamento do caixa (tabela <c>relatorio_fechamento</c>):
/// o relatório completo em JSON e o SHA-256 dele, gravados uma vez só. Um
/// estorno feito depois não muda esta fotografia; a reimpressão sai como 2ª via.
/// </summary>
public class RelatorioDeFechamento
{
    public Guid SessaoDeCaixaId { get; private set; }

    /// <summary>O relatório em JSON, exatamente como foi impresso.</summary>
    public string Conteudo { get; private set; } = null!;

    /// <summary>SHA-256 do conteúdo (UTF-8), em hexadecimal minúsculo.</summary>
    public string Hash { get; private set; } = null!;

    public DateTime GeradoEm { get; private set; }

    private RelatorioDeFechamento() { }

    public RelatorioDeFechamento(Guid sessaoDeCaixaId, string conteudo, DateTime geradoEm)
    {
        if (sessaoDeCaixaId == Guid.Empty)
            throw new ArgumentException("Sessão de caixa inválida.", nameof(sessaoDeCaixaId));
        if (string.IsNullOrWhiteSpace(conteudo))
            throw new ArgumentException("O relatório do fechamento está vazio.", nameof(conteudo));
        SessaoDeCaixaId = sessaoDeCaixaId;
        Conteudo = conteudo;
        Hash = Calcular(conteudo);
        GeradoEm = geradoEm;
    }

    /// <summary>Se o conteúdo ainda bate com o hash gravado (ninguém mexeu no banco).</summary>
    public bool Integro => string.Equals(Hash, Calcular(Conteudo), StringComparison.Ordinal);

    public static string Calcular(string conteudo) =>
        Convert.ToHexStringLower(SHA256.HashData(Encoding.UTF8.GetBytes(conteudo)));
}
