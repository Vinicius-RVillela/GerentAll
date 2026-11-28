using Mercadinho.Domain.Enums;
using Mercadinho.Domain.Fiscal;
using Mercadinho.Domain.ValueObjects;

namespace Mercadinho.Domain.Entities;

/// <summary>
/// Fornecedor de mercadorias ou serviços. Espelha a tabela <c>fornecedor</c>.
/// Empresa e MEI têm CNPJ; pessoa física tem CPF. Nunca os dois.
/// </summary>
public class Fornecedor
{
    public const int TamanhoMaximoRazaoSocial = 150;   // VARCHAR(150)
    public const int TamanhoMaximoNomeFantasia = 150;  // VARCHAR(150)
    public const int TamanhoMaximoTelefone = 20;       // VARCHAR(20)
    public const int TamanhoMaximoEmail = 254;         // VARCHAR(254)

    public Guid Id { get; private set; } = Guid.CreateVersion7();

    /// <summary>
    /// Código para as pessoas (1, 2, 3...). Quem dá o número é o banco, ao
    /// gravar; até lá fica 0. O Id continua sendo a chave do sistema.
    /// </summary>
    public int Codigo { get; private set; }
    public TipoDeFornecedor Tipo { get; private set; } = TipoDeFornecedor.Empresa;
    public Cnpj? Cnpj { get; private set; }
    public Cpf? Cpf { get; private set; }
    public string RazaoSocial { get; private set; } = null!;
    public string? NomeFantasia { get; private set; }
    public string? Telefone { get; private set; }
    public string? Email { get; private set; }
    public bool Ativo { get; private set; } = true;

    /// <summary>Situação do CNPJ na Receita na última consulta (null = nunca consultado).</summary>
    public SituacaoCadastral? Situacao { get; private set; }
    public DateOnly? SituacaoConsultadaEm { get; private set; }

    public DadosFiscais Fiscal { get; private set; } = new();

    /// <summary>CNPJ ou CPF, só os caracteres.</summary>
    public string Documento => Cnpj?.Valor ?? Cpf?.Valor ?? "";
    public string DocumentoFormatado => Cnpj?.Formatado ?? Cpf?.Formatado ?? "";

    private Fornecedor() { }

    public Fornecedor(Cnpj cnpj, string razaoSocial, TipoDeFornecedor tipo = TipoDeFornecedor.Empresa)
    {
        DefinirCnpj(cnpj, tipo);
        AlterarRazaoSocial(razaoSocial);
    }

    public Fornecedor(Cpf cpf, string nome)
    {
        DefinirCpf(cpf);
        AlterarRazaoSocial(nome);
    }

    public void DefinirCnpj(Cnpj novo, TipoDeFornecedor tipo = TipoDeFornecedor.Empresa)
    {
        if (!novo.EstaPreenchido)
            throw new ArgumentException("O CNPJ precisa ser válido.", nameof(novo));
        if (tipo is not (TipoDeFornecedor.Empresa or TipoDeFornecedor.Mei))
            throw new ArgumentException("CNPJ é de empresa ou de MEI.", nameof(tipo));

        MudarTipo(tipo);
        Cnpj = novo;
        Cpf = null;
    }

    public void DefinirCpf(Cpf novo)
    {
        if (!novo.EstaPreenchido)
            throw new ArgumentException("O CPF precisa ser válido.", nameof(novo));

        MudarTipo(TipoDeFornecedor.PessoaFisica);
        Cpf = novo;
        Cnpj = null;
        // Pessoa física não tem situação de CNPJ.
        Situacao = null;
        SituacaoConsultadaEm = null;
    }

    // Regime, alíquotas e retenções dependem do tipo: ao trocar, eles são
    // limpos e o resto (endereço, IE, o que fornece) fica.
    private void MudarTipo(TipoDeFornecedor tipo)
    {
        if (tipo == Tipo)
            return;

        Tipo = tipo;
        Fiscal = (Fiscal with
        {
            Regime = null, AliquotaCreditoIcms = null, IbsCbsRegimeRegular = false,
            AliquotaIss = null, RetemIr = false, RetemCsrf = false, RetemInss = false,
        }).Normalizar(tipo);
    }

    public void AlterarDadosFiscais(DadosFiscais dados) => Fiscal = dados.Normalizar(Tipo);

    public void RegistrarSituacao(SituacaoCadastral? situacao, DateOnly? consultadaEm)
    {
        if (situacao is not null && Tipo == TipoDeFornecedor.PessoaFisica)
            throw new ArgumentException("Situação cadastral é do CNPJ; pessoa física não tem.", nameof(situacao));
        if (situacao is { } s && !Enum.IsDefined(s))
            throw new ArgumentException("Situação cadastral inválida.", nameof(situacao));

        Situacao = situacao;
        SituacaoConsultadaEm = situacao is null ? null : consultadaEm;
    }

    public void AlterarRazaoSocial(string razaoSocial)
    {
        if (string.IsNullOrWhiteSpace(razaoSocial))
            throw new ArgumentException("A razão social não pode ficar vazia.", nameof(razaoSocial));

        var limpa = razaoSocial.Trim();

        if (limpa.Length > TamanhoMaximoRazaoSocial)
            throw new ArgumentException(
                $"A razão social pode ter no máximo {TamanhoMaximoRazaoSocial} caracteres.",
                nameof(razaoSocial));

        RazaoSocial = limpa;
    }

    public void AlterarNomeFantasia(string? nomeFantasia) =>
        NomeFantasia = Opcional(nomeFantasia, TamanhoMaximoNomeFantasia, "O nome fantasia", nameof(nomeFantasia));

    public void AlterarTelefone(string? telefone) =>
        Telefone = Opcional(telefone, TamanhoMaximoTelefone, "O telefone", nameof(telefone));

    public void AlterarEmail(string? email) =>
        Email = Opcional(email, TamanhoMaximoEmail, "O e-mail", nameof(email));

    public void Ativar() => Ativo = true;
    public void Desativar() => Ativo = false;

    private static string? Opcional(string? texto, int maximo, string nomeDoCampo, string parametro)
    {
        if (string.IsNullOrWhiteSpace(texto))
            return null;

        var limpo = texto.Trim();
        if (limpo.Length > maximo)
            throw new ArgumentException($"{nomeDoCampo} pode ter no máximo {maximo} caracteres.", parametro);
        return limpo;
    }
}
