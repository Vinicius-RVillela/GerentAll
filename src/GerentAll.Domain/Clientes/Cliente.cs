using System.Security.Cryptography;
using GerentAll.Domain.Fiscal;
using GerentAll.Domain.ValueObjects;

namespace GerentAll.Domain.Clientes;

/// <summary>
/// Cliente do mercadinho. Espelha a tabela <c>cliente</c>. O <see cref="Codigo"/>
/// curto e aleatório (K7QM) é o que se fala no balcão e se digita no PDV; o
/// <see cref="Id"/> continua sendo a chave do sistema.
/// </summary>
public class Cliente
{
    public const int TamanhoMaximoNome = 150;            // VARCHAR(150)
    public const int TamanhoMaximoMotivoBloqueio = 200;  // VARCHAR(200)

    public Guid Id { get; private set; } = Guid.CreateVersion7();
    public CodigoDeCliente Codigo { get; private set; }
    public string Nome { get; private set; } = null!;

    /// <summary>Opcional: só se o cliente quiser informar.</summary>
    public Cpf? Cpf { get; private set; }

    public Endereco Endereco { get; private set; } = null!;

    /// <summary>Bloqueado por motivo financeiro (conta em aberto, cheque devolvido...).</summary>
    public bool Bloqueado { get; private set; }
    public string? MotivoBloqueio { get; private set; }

    /// <summary>Desconto do cliente em toda compra: 0 (sem desconto), 10, 15, 20 ou outro.</summary>
    public decimal DescontoPercentual { get; private set; }

    public DateTime CriadoEm { get; private set; }

    /// <summary>R$ 9.999.999.999,99: o que cabe no DECIMAL(12,2).</summary>
    public const decimal LimiteMaximoDeCredito = 9_999_999_999.99m;
    public const int PrazoMinimoDoFiado = 1;
    public const int PrazoMaximoDoFiado = 120;
    public const int PrazoPadraoDoFiado = 30;

    /// <summary>Pode comprar no fiado (RN-3.2). Não vale sozinho: bloqueado ou suspenso não compra.</summary>
    public bool FiadoLiberado { get; private set; }

    /// <summary>Quanto pode dever em aberto no fiado (RN-3.3).</summary>
    public decimal LimiteDeCredito { get; private set; }

    /// <summary>O vencimento do fiado é a data da venda mais estes dias (RN-3.7).</summary>
    public int PrazoDias { get; private set; } = PrazoPadraoDoFiado;

    /// <summary>Preenchido pelo sistema quando há conta vencida além da tolerância (RN-3.13).</summary>
    public DateTime? FiadoSuspensoEm { get; private set; }

    private Cliente() { }

    public Cliente(CodigoDeCliente codigo, string nome, Endereco endereco, DateTime criadoEm)
    {
        Codigo = codigo;
        AlterarNome(nome);
        AlterarEndereco(endereco);
        CriadoEm = criadoEm;
    }

    /// <summary>Troca o código: só quando o sorteado já era de outro cliente.</summary>
    public void TrocarCodigo(CodigoDeCliente codigo) => Codigo = codigo;

    public void AlterarNome(string nome)
    {
        var limpo = nome?.Trim();
        if (string.IsNullOrEmpty(limpo))
            throw new ArgumentException("Informe o nome do cliente.", nameof(nome));
        if (limpo.Length > TamanhoMaximoNome)
            throw new ArgumentException($"O nome pode ter no máximo {TamanhoMaximoNome} caracteres.", nameof(nome));
        Nome = limpo;
    }

    public void AlterarCpf(Cpf? cpf)
    {
        if (cpf is { EstaPreenchido: false })
            throw new ArgumentException("O CPF precisa ser válido.", nameof(cpf));
        Cpf = cpf;
    }

    public void AlterarEndereco(Endereco endereco) =>
        Endereco = endereco ?? throw new ArgumentException("Informe o endereço.", nameof(endereco));

    public void Bloquear(string motivo)
    {
        var limpo = motivo?.Trim();
        if (string.IsNullOrEmpty(limpo))
            throw new ArgumentException("Diga o motivo do bloqueio.", nameof(motivo));
        if (limpo.Length > TamanhoMaximoMotivoBloqueio)
            throw new ArgumentException(
                $"O motivo do bloqueio pode ter no máximo {TamanhoMaximoMotivoBloqueio} caracteres.", nameof(motivo));
        Bloqueado = true;
        MotivoBloqueio = limpo;
    }

    public void Desbloquear()
    {
        Bloqueado = false;
        MotivoBloqueio = null;
    }

    /// <summary>Libera ou fecha o fiado, com o limite e o prazo do cliente. Fechar não apaga o que ele já deve.</summary>
    public void ConfigurarFiado(bool liberado, decimal limite, int prazoDias)
    {
        if (limite < 0 || limite > LimiteMaximoDeCredito)
            throw new ArgumentException("O limite de crédito não pode ser negativo.", nameof(limite));
        if (decimal.Round(limite, 2) != limite)
            throw new ArgumentException("Use no máximo dois centavos de casas no limite de crédito.", nameof(limite));
        if (prazoDias is < PrazoMinimoDoFiado or > PrazoMaximoDoFiado)
            throw new ArgumentException(
                $"O prazo do fiado fica entre {PrazoMinimoDoFiado} e {PrazoMaximoDoFiado} dias.", nameof(prazoDias));
        FiadoLiberado = liberado;
        LimiteDeCredito = limite;
        PrazoDias = prazoDias;
    }

    /// <summary>Quem manda no fiado hoje: o motivo de não poder comprar no fiado, ou null se pode.</summary>
    public string? MotivoDoFiadoIndisponivel =>
        Bloqueado ? "Cliente bloqueado."
        : !FiadoLiberado ? "Este cliente não tem o fiado liberado."
        : FiadoSuspensoEm is not null ? "Fiado suspenso: há conta vencida."
        : null;

    public void SuspenderFiado(DateTime quando) => FiadoSuspensoEm ??= quando;

    public void ReativarFiado() => FiadoSuspensoEm = null;

    public void DefinirDesconto(decimal percentual)
    {
        if (percentual < 0 || percentual >= 100)
            throw new ArgumentException("O desconto tem que ser de 0% a 99,99%.", nameof(percentual));
        if (decimal.Round(percentual, 2) != percentual)
            throw new ArgumentException("Use no máximo 2 casas no desconto.", nameof(percentual));
        DescontoPercentual = percentual;
    }
}

/// <summary>
/// Código curto do cliente: 4 caracteres sorteados entre letras maiúsculas e
/// números, sem os que se confundem (0 com O, 1 com I). São 32⁴ ≈ 1 milhão
/// de códigos; quem confere se já existe é o serviço (e o índice único do banco).
/// </summary>
public readonly record struct CodigoDeCliente
{
    public const int Tamanho = 4;
    public const string Caracteres = "23456789ABCDEFGHJKLMNPQRSTUVWXYZ";

    public string Valor { get; }

    private CodigoDeCliente(string valor) => Valor = valor;

    public static CodigoDeCliente Sortear() =>
        new(new string(RandomNumberGenerator.GetItems<char>(Caracteres, Tamanho)));

    /// <summary>Aceita minúsculas e espaços nas pontas: " k7qm " vira K7QM.</summary>
    public static bool TentarCriar(string? texto, out CodigoDeCliente codigo)
    {
        var limpo = texto?.Trim().ToUpperInvariant();
        if (limpo is { Length: Tamanho } && limpo.All(Caracteres.Contains))
        {
            codigo = new(limpo);
            return true;
        }
        codigo = default;
        return false;
    }

    public override string ToString() => Valor;
}

/// <summary>Endereço completo, já conferido: CEP com 8 números, UF que existe e o resto preenchido.</summary>
public sealed record Endereco
{
    public const int TamanhoMaximoLogradouro = 150;
    public const int TamanhoMaximoNumero = 10;
    public const int TamanhoMaximoComplemento = 60;
    public const int TamanhoMaximoBairro = 80;
    public const int TamanhoMaximoMunicipio = 60;

    public string Cep { get; private init; } = "";
    public string Logradouro { get; private init; } = "";
    public string Numero { get; private init; } = "";
    public string? Complemento { get; private init; }
    public string Bairro { get; private init; } = "";
    public string Municipio { get; private init; } = "";
    public string Uf { get; private init; } = "";

    /// <summary>01001-000.</summary>
    public string CepFormatado => $"{Cep[..5]}-{Cep[5..]}";

    private Endereco() { }

    /// <summary>Confere e limpa cada campo. Sem número, use "S/N".</summary>
    public static Endereco Criar(string? cep, string? logradouro, string? numero, string? complemento,
        string? bairro, string? municipio, string? uf)
    {
        var soNumeros = new string((cep ?? "").Where(char.IsAsciiDigit).ToArray());
        if (soNumeros.Length != 8 || (cep ?? "").Any(c => !char.IsAsciiDigit(c) && c is not ('-' or '.' or ' ')))
            throw new ArgumentException("O CEP precisa ter 8 números.", nameof(cep));

        var sigla = uf?.Trim().ToUpperInvariant();
        if (sigla is null || !Ufs.CodigoIbge.ContainsKey(sigla))
            throw new ArgumentException("UF inválida.", nameof(uf));

        return new Endereco
        {
            Cep = soNumeros,
            Logradouro = Obrigatorio(logradouro, TamanhoMaximoLogradouro, "Informe a rua (logradouro).", "logradouro"),
            Numero = Obrigatorio(numero, TamanhoMaximoNumero, "Informe o número (ou S/N).", "numero").ToUpperInvariant(),
            Complemento = Opcional(complemento, TamanhoMaximoComplemento, "complemento"),
            Bairro = Obrigatorio(bairro, TamanhoMaximoBairro, "Informe o bairro.", "bairro"),
            Municipio = Obrigatorio(municipio, TamanhoMaximoMunicipio, "Informe a cidade.", "municipio"),
            Uf = sigla,
        };
    }

    private static string Obrigatorio(string? texto, int maximo, string seVazio, string campo)
    {
        var limpo = texto?.Trim();
        if (string.IsNullOrEmpty(limpo))
            throw new ArgumentException(seVazio, campo);
        if (limpo.Length > maximo)
            throw new ArgumentException($"O campo {campo} pode ter no máximo {maximo} caracteres.", campo);
        return limpo;
    }

    private static string? Opcional(string? texto, int maximo, string campo) =>
        string.IsNullOrWhiteSpace(texto) ? null : Obrigatorio(texto, maximo, "", campo);
}
