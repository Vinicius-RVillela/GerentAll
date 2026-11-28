namespace Mercadinho.Domain.Fiscal;

/// <summary>Estados, código IBGE de cada um e a alíquota interestadual de ICMS.</summary>
public static class Ufs
{
    // Os 2 primeiros números do código IBGE do município são o código do estado.
    public static readonly IReadOnlyDictionary<string, int> CodigoIbge = new Dictionary<string, int>
    {
        ["RO"] = 11, ["AC"] = 12, ["AM"] = 13, ["RR"] = 14, ["PA"] = 15, ["AP"] = 16, ["TO"] = 17,
        ["MA"] = 21, ["PI"] = 22, ["CE"] = 23, ["RN"] = 24, ["PB"] = 25, ["PE"] = 26, ["AL"] = 27,
        ["SE"] = 28, ["BA"] = 29, ["MG"] = 31, ["ES"] = 32, ["RJ"] = 33, ["SP"] = 35, ["PR"] = 41,
        ["SC"] = 42, ["RS"] = 43, ["MS"] = 50, ["MT"] = 51, ["GO"] = 52, ["DF"] = 53,
    };

    // Resolução do Senado 22/1989: Sul e Sudeste (menos o ES) vendem a 7%
    // para Norte, Nordeste, Centro-Oeste e ES. Nos outros casos, 12%.
    private static readonly HashSet<string> SulSudesteSemEs = ["SP", "RJ", "MG", "PR", "SC", "RS"];

    public static int AliquotaInterestadual(string origem, string destino) =>
        SulSudesteSemEs.Contains(origem) && !SulSudesteSemEs.Contains(destino) ? 7 : 12;

    /// <summary>
    /// Confere UF, município e código IBGE juntos e devolve os três limpos.
    /// Tudo é opcional, mas o código IBGE precisa ser do mesmo estado da UF.
    /// </summary>
    public static (string? Uf, string? Municipio, string? Codigo) ValidarLocal(
        string? uf, string? municipio, string? codigoIbge)
    {
        var siglaLimpa = string.IsNullOrWhiteSpace(uf) ? null : uf.Trim().ToUpperInvariant();
        if (siglaLimpa is not null && !CodigoIbge.ContainsKey(siglaLimpa))
            throw new ArgumentException($"UF inválida: '{uf}'.", nameof(uf));

        var nomeLimpo = string.IsNullOrWhiteSpace(municipio) ? null : municipio.Trim();
        if (nomeLimpo?.Length > 60)
            throw new ArgumentException("O município pode ter no máximo 60 caracteres.", nameof(municipio));

        var codigoLimpo = string.IsNullOrWhiteSpace(codigoIbge) ? null : codigoIbge.Trim();
        if (codigoLimpo is not null)
        {
            if (codigoLimpo.Length != 7 || !codigoLimpo.All(char.IsAsciiDigit))
                throw new ArgumentException("O código IBGE do município tem 7 números.", nameof(codigoIbge));
            if (siglaLimpa is null)
                throw new ArgumentException("Informe a UF junto com o código IBGE.", nameof(uf));
            if (codigoLimpo[..2] != CodigoIbge[siglaLimpa].ToString())
                throw new ArgumentException(
                    $"O código IBGE {codigoLimpo} não é de um município de {siglaLimpa}.", nameof(codigoIbge));
        }

        return (siglaLimpa, nomeLimpo, codigoLimpo);
    }
}
