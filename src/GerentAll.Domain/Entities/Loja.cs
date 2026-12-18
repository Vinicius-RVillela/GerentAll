using GerentAll.Domain.Clientes;
using GerentAll.Domain.Empresa;
using GerentAll.Domain.Enums;
using GerentAll.Domain.Fiscal;
using GerentAll.Domain.Precos;
using GerentAll.Domain.ValueObjects;

namespace GerentAll.Domain.Entities;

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

    /// <summary>Só números. A NFC-e sai com a inscrição estadual da loja.</summary>
    public string? InscricaoEstadual { get; private set; }

    // Endereço da loja, campo a campo, como vai na NFC-e.
    public string? Cep { get; private set; }
    public string? Logradouro { get; private set; }
    public string? Numero { get; private set; }
    public string? Complemento { get; private set; }
    public string? Bairro { get; private set; }

    public AmbienteDaNfce AmbienteNfce { get; private set; } = AmbienteDaNfce.Homologacao;
    public int SerieNfce { get; private set; } = 1;

    /// <summary>Identificador do CSC (o "token" da NFC-e) que a SEFAZ deu à loja.</summary>
    public string? CscId { get; private set; }

    /// <summary>O CSC em si. É segredo da loja: a API nunca devolve, só diz se está guardado.</summary>
    public string? Csc { get; private set; }

    public const int SerieNfceMaxima = 889;   // 890 a 999 são de nota avulsa e de contingência

    /// <summary>Imposto, taxa de cartão e despesas fixas: o que sai de cada venda.</summary>
    public ParametrosDeVenda Despesas { get; private set; } = ParametrosDeVenda.Nenhuma;

    /// <summary>Lote que vence dentro destes dias entra no alerta de validade.</summary>
    public int DiasAlertaValidade { get; private set; } = 7;

    /// <summary>Ramo do negócio: define só os módulos ligados por padrão.</summary>
    public RamoDoNegocio Ramo { get; private set; } = RamoDoNegocio.Mercado;

    public const decimal ToleranciaPadrao = 2m;
    public const decimal ToleranciaMaxima = 1_000m;

    /// <summary>Diferença na gaveta (para mais ou para menos) que o fechamento aceita sem justificativa.</summary>
    public decimal ToleranciaDiferencaCaixa { get; private set; } = ToleranciaPadrao;

    public const decimal MultaMaximaDoFiado = 2m;      // CDC, art. 52, §1º
    public const decimal JurosMaximosDoFiado = 1m;     // ao mês
    public const int ToleranciaPadraoDoFiado = 5;

    /// <summary>Multa única sobre o fiado pago em atraso (0 a 2%).</summary>
    public decimal MultaDeAtrasoPercentual { get; private set; } = MultaMaximaDoFiado;

    /// <summary>Juros ao mês sobre o fiado pago em atraso, proporcionais aos dias (0 a 1%).</summary>
    public decimal JurosAoMesPercentual { get; private set; } = JurosMaximosDoFiado;

    /// <summary>Dias depois do vencimento até o fiado do cliente ser suspenso.</summary>
    public int DiasToleranciaDoFiado { get; private set; } = ToleranciaPadraoDoFiado;

    private Loja() { }

    public Loja(string nome) => AlterarNome(nome);

    public void AlterarNome(string nome)
    {
        if (string.IsNullOrWhiteSpace(nome))
            throw new ArgumentException("O nome da empresa não pode ficar vazio.", nameof(nome));
        var limpo = nome.Trim();
        if (limpo.Length > TamanhoMaximoNome)
            throw new ArgumentException($"O nome da empresa pode ter no máximo {TamanhoMaximoNome} caracteres.", nameof(nome));
        Nome = limpo;
    }

    public void DefinirCnpj(Cnpj? cnpj) => Cnpj = cnpj;

    public void AlterarRamo(RamoDoNegocio ramo) => Ramo = PadroesDoRamo.Conferir(ramo);

    public void AlterarLocal(string? uf, string? municipio, string? codigoMunicipio) =>
        (Uf, Municipio, CodigoMunicipio) = Ufs.ValidarLocal(uf, municipio, codigoMunicipio);

    public void AlterarDiasAlertaValidade(int dias)
    {
        if (dias is < 1 or > 365)
            throw new ArgumentException("O aviso de validade fica entre 1 e 365 dias.", nameof(dias));
        DiasAlertaValidade = dias;
    }

    public void AlterarDespesas(ParametrosDeVenda despesas) => Despesas = despesas.Conferir();

    public void AlterarToleranciaDiferencaCaixa(decimal tolerancia)
    {
        if (tolerancia < 0 || tolerancia > ToleranciaMaxima)
            throw new ArgumentException("A tolerância de diferença no caixa fica entre R$ 0,00 e R$ 1.000,00.",
                "toleranciaDiferencaCaixa");
        if (decimal.Round(tolerancia, 2) != tolerancia)
            throw new ArgumentException("Use no máximo dois centavos de casas na tolerância.", "toleranciaDiferencaCaixa");
        ToleranciaDiferencaCaixa = tolerancia;
    }

    public void AlterarRegrasDoFiado(decimal multaPercentual, decimal jurosAoMesPercentual, int diasDeTolerancia)
    {
        if (multaPercentual < 0 || multaPercentual > MultaMaximaDoFiado)
            throw new ArgumentException("A multa por atraso fica entre 0% e 2% (limite do Código de Defesa do Consumidor).",
                nameof(multaPercentual));
        if (jurosAoMesPercentual < 0 || jurosAoMesPercentual > JurosMaximosDoFiado)
            throw new ArgumentException("Os juros por atraso ficam entre 0% e 1% ao mês.", nameof(jurosAoMesPercentual));
        if (decimal.Round(multaPercentual, 2) != multaPercentual || decimal.Round(jurosAoMesPercentual, 2) != jurosAoMesPercentual)
            throw new ArgumentException("Use no máximo duas casas na multa e nos juros.", nameof(multaPercentual));
        if (diasDeTolerancia is < 0 or > 60)
            throw new ArgumentException("A tolerância do fiado fica entre 0 e 60 dias.", nameof(diasDeTolerancia));
        MultaDeAtrasoPercentual = multaPercentual;
        JurosAoMesPercentual = jurosAoMesPercentual;
        DiasToleranciaDoFiado = diasDeTolerancia;
    }

    public void AlterarInscricaoEstadual(string? inscricao)
    {
        var ie = inscricao?.Trim().Replace(".", "").Replace("-", "").Replace("/", "").Replace(" ", "");
        if (string.IsNullOrEmpty(ie))
        {
            InscricaoEstadual = null;
            return;
        }
        if (ie.Length is < 2 or > 14 || !ie.All(char.IsAsciiDigit))
            throw new ArgumentException("A inscrição estadual tem de 2 a 14 números.", nameof(inscricao));
        InscricaoEstadual = ie;
    }

    /// <summary>Cada campo é opcional no cadastro; a NFC-e só sai com todos menos o complemento.</summary>
    public void AlterarEndereco(string? cep, string? logradouro, string? numero, string? complemento, string? bairro)
    {
        string? cepLimpo = null;
        if (!string.IsNullOrWhiteSpace(cep))
        {
            var texto = cep.Trim();
            var numeros = new string(texto.Where(char.IsAsciiDigit).ToArray());
            if (numeros.Length != 8 || texto.Any(c => !char.IsAsciiDigit(c) && c is not ('-' or '.' or ' ')))
                throw new ArgumentException("O CEP da empresa precisa ter 8 números.", nameof(cep));
            cepLimpo = numeros;
        }

        Cep = cepLimpo;
        Logradouro = Opcional(logradouro, Endereco.TamanhoMaximoLogradouro, "logradouro");
        Numero = Opcional(numero, Endereco.TamanhoMaximoNumero, "numero")?.ToUpperInvariant();
        Complemento = Opcional(complemento, Endereco.TamanhoMaximoComplemento, "complemento");
        Bairro = Opcional(bairro, Endereco.TamanhoMaximoBairro, "bairro");
    }

    /// <summary>
    /// Ambiente, série e CSC da NFC-e. CSC vazio mantém o que já está
    /// guardado, para a tela não precisar mostrar o segredo para salvar.
    /// </summary>
    public void AlterarNfce(AmbienteDaNfce ambiente, int serie, string? cscId, string? csc)
    {
        if (!Enum.IsDefined(ambiente))
            throw new ArgumentException("Ambiente da NFC-e inválido.", nameof(ambiente));
        if (serie is < 0 or > SerieNfceMaxima)
            throw new ArgumentException($"A série da NFC-e fica entre 0 e {SerieNfceMaxima}.", nameof(serie));

        var id = cscId?.Trim();
        if (string.IsNullOrEmpty(id))
            id = null;
        else if (id.Length > 6 || !id.All(char.IsAsciiDigit))
            throw new ArgumentException("O identificador do CSC tem até 6 números.", nameof(cscId));

        var novo = csc?.Trim();
        if (!string.IsNullOrEmpty(novo) && (novo.Length is < 16 or > 36 || !novo.All(char.IsAsciiLetterOrDigit)))
            throw new ArgumentException("O CSC tem de 16 a 36 letras e números.", nameof(csc));

        AmbienteNfce = ambiente;
        SerieNfce = serie;
        CscId = id;
        if (!string.IsNullOrEmpty(novo))
            Csc = novo;
        if (CscId is null)
            Csc = null;   // sem o identificador, o CSC não serve para nada
    }

    /// <summary>O que falta nos dados da loja para emitir NFC-e, em frases curtas.</summary>
    public IReadOnlyList<string> PendenciasDaNfce()
    {
        var lista = new List<string>();
        if (Cnpj is null) lista.Add("Falta o CNPJ.");
        if (InscricaoEstadual is null) lista.Add("Falta a inscrição estadual.");
        if (Regime is null) lista.Add("Falta o regime tributário.");
        if (Uf is null || Municipio is null || CodigoMunicipio is null)
            lista.Add("Falta a UF, o município ou o código IBGE.");
        if (Cep is null || Logradouro is null || Numero is null || Bairro is null)
            lista.Add("Falta parte do endereço (CEP, rua, número ou bairro).");
        if (CscId is null || Csc is null)
            lista.Add("Falta o CSC da NFC-e (a SEFAZ dá no credenciamento).");
        return lista;
    }

    private static string? Opcional(string? texto, int maximo, string campo)
    {
        var limpo = texto?.Trim();
        if (string.IsNullOrEmpty(limpo))
            return null;
        if (limpo.Length > maximo)
            throw new ArgumentException($"O campo {campo} pode ter no máximo {maximo} caracteres.", campo);
        return limpo;
    }

    public void AlterarRegime(RegimeTributario? regime)
    {
        if (regime is { } r && !Enum.IsDefined(r))
            throw new ArgumentException("Regime tributário inválido.", nameof(regime));
        Regime = regime;
    }
}
