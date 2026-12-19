using GerentAll.Application.Auditoria;
using GerentAll.Application.Clientes;
using GerentAll.Application.Comum;
using GerentAll.Domain.Auditoria;
using GerentAll.Domain.Clientes;
using GerentAll.Domain.ValueObjects;

namespace GerentAll.Application.Importacao;

/// <summary>Os campos do cliente que a planilha pode trazer.</summary>
public static class CamposDeCliente
{
    public const string Nome = "nome";
    public const string Cpf = "cpf";
    public const string Cep = "cep";
    public const string Logradouro = "logradouro";
    public const string Numero = "numero";
    public const string Complemento = "complemento";
    public const string Bairro = "bairro";
    public const string Cidade = "cidade";
    public const string Uf = "uf";
    public const string LimiteDeCredito = "limiteDeCredito";
    public const string PrazoDias = "prazoDias";
    public const string DescontoPercentual = "descontoPercentual";

    public static readonly IReadOnlyList<string> Todos =
        [Nome, Cpf, Cep, Logradouro, Numero, Complemento, Bairro, Cidade, Uf, LimiteDeCredito, PrazoDias, DescontoPercentual];

    public static readonly IReadOnlyList<string> Obrigatorios = [Nome];

    internal static readonly IReadOnlyDictionary<string, string[]> Sinonimos = new Dictionary<string, string[]>
    {
        [Nome] = ["nome", "cliente", "nomedocliente", "razaosocial", "nomecompleto"],
        [Cpf] = ["cpf", "cpfcnpj", "documento"],
        [Cep] = ["cep"],
        [Logradouro] = ["logradouro", "rua", "endereco", "avenida"],
        [Numero] = ["numero", "num", "nro", "n"],
        [Complemento] = ["complemento", "compl"],
        [Bairro] = ["bairro"],
        [Cidade] = ["cidade", "municipio", "localidade"],
        [Uf] = ["uf", "estado"],
        [LimiteDeCredito] = ["limitedecredito", "limitecredito", "limite", "limitefiado", "limitedofiado", "limitedocredito"],
        [PrazoDias] = ["prazodias", "prazo", "prazodepagamento", "diasparapagar", "prazoemdias", "prazodofiado", "prazofiado"],
        [DescontoPercentual] = ["desconto", "descontopercentual", "descontopadrao"],
    };
}

/// <summary>
/// O endereço que vale para quem não tem endereço na planilha. O cadastro de cliente exige endereço;
/// sistemas antigos quase nunca têm. Sem este padrão, a linha sem endereço é recusada.
/// </summary>
public record EnderecoPadraoDaImportacao(
    string Cep, string Logradouro, string Numero, string Bairro, string Municipio, string Uf);

public record ImportarClientesRequest(
    string Conteudo,
    Dictionary<string, string?>? Mapeamento = null,
    EnderecoPadraoDaImportacao? EnderecoPadrao = null);

public record LinhaDeClienteDto(
    int Linha,
    // Nova, JaExiste ou Erro.
    string Situacao,
    string Nome,
    // CPF só mascarado (***.123.456-**), nunca inteiro.
    string? Cpf,
    decimal? LimiteDeCredito,
    bool UsaEnderecoPadrao,
    List<string> Problemas,
    List<string> Avisos);

public record PreviaDeClientesDto(
    List<string> Colunas,
    string Delimitador,
    Dictionary<string, string?> Mapeamento,
    List<string> CamposQueFaltam,
    int TotalDeLinhas,
    int Novas,
    int JaExistem,
    int ComErro,
    int ComAviso,
    List<LinhaDeClienteDto> Amostra,
    List<ErroDaImportacaoDto> Erros);

public record ResultadoDeClientesDto(
    int Criados,
    int JaExistiam,
    int ComErro,
    bool Interrompida,
    string? MotivoDaInterrupcao,
    List<ErroDaImportacaoDto> Erros);

/// <summary>
/// Importa clientes de uma planilha CSV pelos mesmos casos de uso do cadastro. Cliente que já existe (mesmo CPF, ou
/// mesmo nome quando não há CPF) é pulado, nunca alterado. O saldo devedor do fiado não é importado: o fiado nasce
/// das vendas e dos lançamentos do próprio sistema, e um saldo antigo se lança à mão como conta a receber.
/// </summary>
public class ImportacaoDeClientesService(
    IClienteRepositorio repositorio,
    ClienteService cadastro,
    AuditoriaService auditoria)
{
    public const int TamanhoDaAmostra = 15;
    public const int MaximoDeErrosMostrados = 100;

    private sealed class Avaliada
    {
        public int Linha;
        public string Situacao = "Nova";
        public string Nome = "";
        public Cpf? Cpf;
        public EnderecoDto? Endereco;
        public bool EnderecoPadrao;
        public decimal? Limite;
        public int? Prazo;
        public decimal Desconto;
        public List<string> Problemas = [];
        public List<string> Avisos = [];
        public bool Valida => Problemas.Count == 0;
    }

    public async Task<PreviaDeClientesDto> PreviaAsync(ImportarClientesRequest dados, CancellationToken ct)
    {
        var (planilha, mapeamento, faltam) = Preparar(dados);
        var avaliadas = faltam.Count > 0 ? [] : await AvaliarAsync(planilha, mapeamento, dados, ct);
        return new PreviaDeClientesDto(
            [.. planilha.Colunas], planilha.Delimitador.ToString(), mapeamento, faltam,
            planilha.Linhas.Count,
            avaliadas.Count(a => a.Valida && a.Situacao == "Nova"),
            avaliadas.Count(a => a.Valida && a.Situacao == "JaExiste"),
            avaliadas.Count(a => !a.Valida),
            avaliadas.Count(a => a.Avisos.Count > 0),
            [.. avaliadas.Take(TamanhoDaAmostra).Select(Dto)],
            [.. avaliadas.Where(a => !a.Valida).Take(MaximoDeErrosMostrados)
                .Select(a => new ErroDaImportacaoDto(a.Linha, string.Join(" ", a.Problemas)))]);
    }

    public async Task<ResultadoDeClientesDto> ImportarAsync(ImportarClientesRequest dados, CancellationToken ct)
    {
        var (planilha, mapeamento, faltam) = Preparar(dados);
        if (faltam.Count > 0)
            throw new ArgumentException("Falta indicar a coluna do nome do cliente.", "mapeamento");
        var avaliadas = await AvaliarAsync(planilha, mapeamento, dados, ct);

        var erros = avaliadas.Where(a => !a.Valida)
            .Select(a => new ErroDaImportacaoDto(a.Linha, string.Join(" ", a.Problemas))).ToList();
        var jaExistiam = avaliadas.Count(a => a.Valida && a.Situacao == "JaExiste");
        var criados = 0;
        var interrompida = false;
        string? motivo = null;

        try
        {
            foreach (var a in avaliadas.Where(a => a.Valida && a.Situacao == "Nova"))
            {
                ct.ThrowIfCancellationRequested();
                try
                {
                    await cadastro.CriarAsync(new SalvarClienteRequest(
                        a.Nome, a.Cpf?.Valor, a.Endereco!, DescontoPercentual: a.Desconto,
                        FiadoLiberado: a.Limite is > 0 ? true : null, LimiteDeCredito: a.Limite, PrazoDias: a.Prazo), ct);
                    criados++;
                }
                catch (ArgumentException e)
                {
                    erros.Add(new ErroDaImportacaoDto(a.Linha, e.MensagemSemParametro()));
                }
                catch (Exception e) when (e is ConflitoException or RecursoNaoEncontradoException or RegraDoBancoException)
                {
                    interrompida = true;
                    motivo = $"Linha {a.Linha}: {e.Message}";
                    break;
                }
            }
        }
        finally
        {
            // Só contagens: nome e CPF de cliente não vão para a auditoria. Grava mesmo se o pedido foi cancelado.
            await auditoria.RegistrarAsync(AcaoDaAuditoria.ImportacaoDeClientes, "cliente", null, null,
                new { linhas = planilha.Linhas.Count, criados, jaExistiam, comErro = erros.Count, interrompida }, CancellationToken.None);
        }

        erros = [.. erros.OrderBy(e => e.Linha)];
        return new ResultadoDeClientesDto(criados, jaExistiam, erros.Count, interrompida, motivo,
            [.. erros.Take(MaximoDeErrosMostrados)]);
    }

    private static (Planilha Planilha, Dictionary<string, string?> Mapeamento, List<string> Faltam) Preparar(ImportarClientesRequest dados)
    {
        var planilha = Planilha.Ler(dados.Conteudo);
        var mapeamento = new Dictionary<string, string?>();
        foreach (var campo in CamposDeCliente.Todos)
        {
            string? coluna = null;
            if (dados.Mapeamento is not null && dados.Mapeamento.TryGetValue(campo, out var pedida))
            {
                if (!string.IsNullOrWhiteSpace(pedida))
                    coluna = planilha.Colunas.FirstOrDefault(c => string.Equals(c, pedida.Trim(), StringComparison.OrdinalIgnoreCase))
                        ?? throw new ArgumentException($"A coluna \"{pedida}\" não existe no arquivo.", "mapeamento");
            }
            else
                foreach (var sinonimo in CamposDeCliente.Sinonimos[campo])
                    if ((coluna = planilha.Colunas.FirstOrDefault(c => NomeDeColuna.Normalizar(c) == sinonimo)) is not null)
                        break;
            mapeamento[campo] = coluna;
        }
        var faltam = CamposDeCliente.Obrigatorios.Where(c => mapeamento[c] is null).ToList();
        return (planilha, mapeamento, faltam);
    }

    private async Task<List<Avaliada>> AvaliarAsync(Planilha planilha, Dictionary<string, string?> mapeamento,
        ImportarClientesRequest dados, CancellationToken ct)
    {
        string Celula(string[] linha, string campo)
        {
            if (mapeamento[campo] is not { } coluna)
                return "";
            for (var i = 0; i < planilha.Colunas.Count; i++)
                if (planilha.Colunas[i] == coluna)
                    return linha[i];
            return "";
        }

        EnderecoDto? padrao = null;
        string? problemaDoPadrao = null;
        if (dados.EnderecoPadrao is { } p)
        {
            try
            {
                padrao = new EnderecoDto(p.Cep, p.Logradouro, p.Numero, null, p.Bairro, p.Municipio, p.Uf);
                _ = padrao.ParaDominio();
            }
            catch (ArgumentException e)
            {
                problemaDoPadrao = $"Endereço padrão inválido: {e.MensagemSemParametro()}";
                padrao = null;
            }
        }
        if (problemaDoPadrao is not null)
            throw new ArgumentException(problemaDoPadrao, "enderecoPadrao");

        var avaliadas = new List<Avaliada>();
        var cpfsNaPlanilha = new Dictionary<string, int>();
        foreach (var (numero, celulas) in planilha.Linhas)
        {
            var a = new Avaliada { Linha = numero, Nome = Celula(celulas, CamposDeCliente.Nome) };
            avaliadas.Add(a);

            if (string.IsNullOrWhiteSpace(a.Nome))
                a.Problemas.Add("Falta o nome do cliente.");
            else if (a.Nome.Length > Cliente.TamanhoMaximoNome)
                a.Problemas.Add($"O nome passa de {Cliente.TamanhoMaximoNome} letras.");

            var cpf = Celula(celulas, CamposDeCliente.Cpf);
            if (!string.IsNullOrWhiteSpace(cpf))
            {
                var digitos = new string(cpf.Where(char.IsAsciiDigit).ToArray());
                if (digitos.Length == 14)
                    a.Avisos.Add("Este documento é um CNPJ: o cliente entra sem CPF.");
                else if (digitos.Length == 10)
                    a.Problemas.Add("CPF inválido (parece ter perdido o zero da frente: formate a coluna como texto).");
                else if (!Cpf.TentarCriar(cpf, out var valido))
                    a.Problemas.Add("CPF inválido.");
                else if (cpfsNaPlanilha.TryGetValue(valido.Valor, out var outra))
                    a.Problemas.Add($"O mesmo CPF já aparece na linha {outra} da planilha.");
                else
                {
                    a.Cpf = valido;
                    cpfsNaPlanilha[valido.Valor] = numero;
                }
            }

            a.Endereco = LerEndereco(celulas, Celula, padrao, a);

            var limite = Celula(celulas, CamposDeCliente.LimiteDeCredito);
            if (LeitorDeNumero.PontoAmbiguo(limite))
                a.Avisos.Add($"O limite \"{limite}\" foi lido com o ponto como milhar ({limite.Replace(".", "")}). Se o ponto era decimal, use vírgula na planilha.");
            if (!string.IsNullOrWhiteSpace(limite))
            {
                if (!LeitorDeNumero.TentarLer(limite, out var l) || l < 0 || l > Cliente.LimiteMaximoDeCredito)
                    a.Problemas.Add($"Limite de crédito inválido: \"{limite}\".");
                else
                    a.Limite = decimal.Round(l, 2);
            }

            var prazo = Celula(celulas, CamposDeCliente.PrazoDias);
            if (!string.IsNullOrWhiteSpace(prazo))
            {
                if (!LeitorDeNumero.TentarLer(prazo, out var d) || d != decimal.Truncate(d)
                    || d < Cliente.PrazoMinimoDoFiado || d > Cliente.PrazoMaximoDoFiado)
                    a.Problemas.Add($"Prazo inválido: \"{prazo}\" (de {Cliente.PrazoMinimoDoFiado} a {Cliente.PrazoMaximoDoFiado} dias).");
                else
                    a.Prazo = (int)d;
            }

            var desconto = Celula(celulas, CamposDeCliente.DescontoPercentual);
            if (!string.IsNullOrWhiteSpace(desconto))
            {
                if (!LeitorDeNumero.TentarLer(desconto.Replace("%", ""), out var d) || d < 0 || d > 100)
                    a.Problemas.Add($"Desconto inválido: \"{desconto}\" (de 0 a 100).");
                else
                    a.Desconto = d;
            }

            // As regras do cadastro, sem gravar: o cliente é só montado na memória.
            if (a.Valida)
            {
                try
                {
                    var teste = new Cliente(CodigoDeCliente.Sortear(), a.Nome, a.Endereco!.ParaDominio(), DateTime.UtcNow);
                    teste.DefinirDesconto(a.Desconto);
                    if (a.Limite is not null || a.Prazo is not null)
                        teste.ConfigurarFiado(a.Limite is > 0, a.Limite ?? 0, a.Prazo ?? Cliente.PrazoPadraoDoFiado);
                }
                catch (ArgumentException e)
                {
                    a.Problemas.Add(e.MensagemSemParametro());
                }
            }
        }

        // Já existe no cadastro: pula, sem mexer no que já está lá. Uma leitura só do cadastro.
        var jaCadastrados = await repositorio.ListarAsync(null, FiltroDeCliente.Todos, ct);
        var cpfsCadastrados = jaCadastrados.Where(c => c.Cpf is { EstaPreenchido: true }).Select(c => c.Cpf!.Value.Valor).ToHashSet();
        var nomesCadastrados = jaCadastrados.Select(c => c.Nome).ToHashSet(StringComparer.OrdinalIgnoreCase);
        foreach (var a in avaliadas.Where(a => a.Valida))
        {
            if (a.Cpf is { } cpf)
            {
                if (cpfsCadastrados.Contains(cpf.Valor))
                {
                    a.Situacao = "JaExiste";
                    a.Avisos.Add("Já existe um cliente com este CPF: foi pulado.");
                }
            }
            else if (nomesCadastrados.Contains(a.Nome))
            {
                a.Situacao = "JaExiste";
                a.Avisos.Add("Já existe um cliente com este nome (e sem CPF para conferir): foi pulado. Se for outra pessoa, cadastre à mão.");
            }
        }
        return avaliadas;
    }

    private static EnderecoDto? LerEndereco(string[] celulas, Func<string[], string, string> celula, EnderecoDto? padrao, Avaliada a)
    {
        var cep = celula(celulas, CamposDeCliente.Cep);
        var rua = celula(celulas, CamposDeCliente.Logradouro);
        var numero = celula(celulas, CamposDeCliente.Numero);
        var bairro = celula(celulas, CamposDeCliente.Bairro);
        var cidade = celula(celulas, CamposDeCliente.Cidade);
        var uf = celula(celulas, CamposDeCliente.Uf);
        var complemento = celula(celulas, CamposDeCliente.Complemento);

        var algum = new[] { cep, rua, bairro, cidade, uf }.Any(t => !string.IsNullOrWhiteSpace(t));
        if (!algum)
        {
            if (padrao is null)
            {
                a.Problemas.Add("Falta o endereço (e nenhum endereço padrão foi informado).");
                return null;
            }
            a.EnderecoPadrao = true;
            a.Avisos.Add("Sem endereço na planilha: usa o endereço padrão.");
            return padrao;
        }

        // CEP da planilha costuma perder o zero da frente (01001000 vira 1001000).
        var soNumeros = new string(cep.Where(char.IsAsciiDigit).ToArray());
        if (soNumeros.Length == 7)
            cep = soNumeros.PadLeft(8, '0');
        var endereco = new EnderecoDto(cep, rua, string.IsNullOrWhiteSpace(numero) ? "S/N" : numero,
            string.IsNullOrWhiteSpace(complemento) ? null : complemento, bairro, cidade, uf);
        try
        {
            _ = endereco.ParaDominio();
            return endereco;
        }
        catch (ArgumentException e)
        {
            a.Problemas.Add(e.MensagemSemParametro());
            return null;
        }
    }

    private static LinhaDeClienteDto Dto(Avaliada a) => new(
        a.Linha, !a.Valida ? "Erro" : a.Situacao, a.Nome, a.Cpf is { } cpf ? Mascarar(cpf.Valor) : null,
        a.Limite, a.EnderecoPadrao, a.Problemas, a.Avisos);

    private static string Mascarar(string cpf)
    {
        var d = new string(cpf.Where(char.IsAsciiDigit).ToArray());
        return d.Length == 11 ? $"***.{d[3..6]}.{d[6..9]}-**" : "***";
    }
}
