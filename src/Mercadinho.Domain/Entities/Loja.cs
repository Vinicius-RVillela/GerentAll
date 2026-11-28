using Mercadinho.Domain.Enums;
using Mercadinho.Domain.Fiscal;
using Mercadinho.Domain.Precos;
using Mercadinho.Domain.ValueObjects;

namespace Mercadinho.Domain.Entities;

/// <summary>
/// Dados da própria loja (tabela <c>loja_config</c>, uma linha só).
/// O resumo fiscal do fornecedor usa a UF, o município e o regime daqui.
/// </summary>
public class Loja
{
    public const byte IdUnico = 1;
    public const int TamanhoMaximoNome = 120;

    public byte Id { get; private set; } = IdUnico;
    public string Nome { get; private set; } = null!;
    public Cnpj? Cnpj { get; private set; }
    public string? Uf { get; private set; }
    public string? Municipio { get; private set; }
    public string? CodigoMunicipio { get; private set; }
    public RegimeTributario? Regime { get; private set; }

    /// <summary>Imposto, taxa de cartão e despesas fixas: o que sai de cada venda.</summary>
    public ParametrosDeVenda Despesas { get; private set; } = ParametrosDeVenda.Nenhuma;

    /// <summary>Lote que vence dentro destes dias entra no alerta de validade.</summary>
    public int DiasAlertaValidade { get; private set; } = 7;

    private Loja() { }

    public Loja(string nome) => AlterarNome(nome);

    public void AlterarNome(string nome)
    {
        if (string.IsNullOrWhiteSpace(nome))
            throw new ArgumentException("O nome da loja não pode ficar vazio.", nameof(nome));
        var limpo = nome.Trim();
        if (limpo.Length > TamanhoMaximoNome)
            throw new ArgumentException($"O nome da loja pode ter no máximo {TamanhoMaximoNome} caracteres.", nameof(nome));
        Nome = limpo;
    }

    public void DefinirCnpj(Cnpj? cnpj) => Cnpj = cnpj;

    public void AlterarLocal(string? uf, string? municipio, string? codigoMunicipio) =>
        (Uf, Municipio, CodigoMunicipio) = Ufs.ValidarLocal(uf, municipio, codigoMunicipio);

    public void AlterarDiasAlertaValidade(int dias)
    {
        if (dias is < 1 or > 365)
            throw new ArgumentException("O aviso de validade fica entre 1 e 365 dias.", nameof(dias));
        DiasAlertaValidade = dias;
    }

    public void AlterarDespesas(ParametrosDeVenda despesas) => Despesas = despesas.Conferir();

    public void AlterarRegime(RegimeTributario? regime)
    {
        if (regime is { } r && !Enum.IsDefined(r))
            throw new ArgumentException("Regime tributário inválido.", nameof(regime));
        Regime = regime;
    }
}
