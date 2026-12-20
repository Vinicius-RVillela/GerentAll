using GerentAll.Application.Auditoria;
using GerentAll.Application.Categorias;
using GerentAll.Application.Comum;
using GerentAll.Application.Estoque;
using GerentAll.Application.Produtos;
using GerentAll.Domain.Auditoria;
using GerentAll.Domain.Entities;
using GerentAll.Domain.Enums;
using GerentAll.Domain.Precos;
using GerentAll.Domain.ValueObjects;

namespace GerentAll.Application.Importacao;

/// <summary>Os campos do produto que a planilha pode trazer. O nome é o texto que a API e a tela usam.</summary>
public static class CamposDeProduto
{
    public const string Nome = "nome";
    public const string CodigoDeBarras = "codigoDeBarras";
    public const string Unidade = "unidade";
    public const string PrecoDeVenda = "precoDeVenda";
    public const string PrecoDeCusto = "precoDeCusto";
    public const string Estoque = "estoque";
    public const string EstoqueMinimo = "estoqueMinimo";
    public const string Categoria = "categoria";
    public const string Ncm = "ncm";

    public static readonly IReadOnlyList<string> Todos =
        [Nome, CodigoDeBarras, Unidade, PrecoDeVenda, PrecoDeCusto, Estoque, EstoqueMinimo, Categoria, Ncm];

    /// <summary>Sem eles não há o que importar.</summary>
    public static readonly IReadOnlyList<string> Obrigatorios = [Nome, PrecoDeVenda];

    /// <summary>Nomes de coluna comuns nas planilhas e nos sistemas de gestão (já normalizados).</summary>
    internal static readonly IReadOnlyDictionary<string, string[]> Sinonimos = new Dictionary<string, string[]>
    {
        [Nome] = ["nome", "produto", "nomedoproduto", "descricao", "descricaodoproduto", "item"],
        [CodigoDeBarras] = ["codigodebarras", "codigobarras", "codbarras", "ean", "ean13", "gtin", "barras"],
        [Unidade] = ["unidade", "un", "und", "unid", "unidadedemedida", "medida"],
        [PrecoDeVenda] = ["precodevenda", "precovenda", "preco", "valordevenda", "valorvenda", "valor", "venda", "pvenda"],
        [PrecoDeCusto] = ["precodecusto", "precocusto", "custo", "valordecusto", "valorcusto", "pcusto"],
        [Estoque] = ["estoque", "estoqueatual", "quantidade", "qtd", "qtde", "saldo"],
        [EstoqueMinimo] = ["estoqueminimo", "minimo", "estmin", "estoquemin"],
        [Categoria] = ["categoria", "grupo", "departamento", "secao", "familia"],
        [Ncm] = ["ncm"],
    };
}

public record ImportarProdutosRequest(
    // O texto do arquivo CSV.
    string Conteudo,
    // Campo do GerentAll → nome da coluna na planilha. Sem isso (ou sem um campo), o sistema tenta descobrir pelos nomes.
    Dictionary<string, string?>? Mapeamento = null,
    // Categoria que ainda não existe: cria (true) ou recusa a linha (false).
    bool CriarCategorias = true,
    // Coluna de estoque: lança como entrada de estoque inicial (true) ou ignora (false).
    bool LancarEstoque = true);

public record LinhaDaImportacaoDto(
    int Linha,
    // Nova, JaExiste ou Erro.
    string Situacao,
    string? Nome,
    string? CodigoDeBarras,
    string? Unidade,
    decimal? PrecoDeVenda,
    decimal? PrecoDeCusto,
    decimal? Estoque,
    string? Categoria,
    List<string> Problemas,
    List<string> Avisos);

public record ErroDaImportacaoDto(int Linha, string Mensagem);

public record PreviaDaImportacaoDto(
    List<string> Colunas,
    string Delimitador,
    // O mapeamento que vale (o que veio ou o descoberto).
    Dictionary<string, string?> Mapeamento,
    // Campos obrigatórios sem coluna.
    List<string> CamposQueFaltam,
    int TotalDeLinhas,
    int Novas,
    int JaExistem,
    int ComErro,
    int ComAviso,
    int CategoriasNovas,
    List<LinhaDaImportacaoDto> Amostra,
    List<ErroDaImportacaoDto> Erros);

public record ResultadoDaImportacaoDto(
    int Criados,
    int JaExistiam,
    int ComErro,
    int EstoqueLancado,
    int CategoriasCriadas,
    // Parou no meio por um problema que não é da linha (os já criados ficam).
    bool Interrompida,
    string? MotivoDaInterrupcao,
    List<ErroDaImportacaoDto> Erros);

/// <summary>
/// Importa produtos (e o estoque de abertura) de uma planilha CSV. A prévia lê e confere tudo sem gravar nada,
/// com as mesmas regras do cadastro; a importação grava linha por linha pelos mesmos casos de uso do cadastro, então
/// auditoria, histórico e regras são os de sempre. Um produto cujo código de barras já existe é pulado, nunca alterado.
/// </summary>
public class ImportacaoDeProdutosService(
    IProdutoRepositorio produtos,
    ProdutoService cadastro,
    ICategoriaRepositorio categorias,
    CategoriaService categoriasService,
    EstoqueService estoque,
    AuditoriaService auditoria)
{
    public const int TamanhoDaAmostra = 15;
    public const int MaximoDeErrosMostrados = 100;
    public const string MotivoDoEstoqueInicial = "Estoque inicial (importação de planilha)";

    private sealed class Avaliada
    {
        public int Linha;
        public string Situacao = "Nova";
        public string? Nome;
        public CodigoBarras? Barras;
        public string? BarrasTexto;
        public Unidade? Unidade;
        public decimal? Venda;
        public decimal? Custo;
        public decimal? Estoque;
        public decimal Minimo;
        public string? Categoria;
        public string? Ncm;
        public List<string> Problemas = [];
        public List<string> Avisos = [];
        public bool Valida => Problemas.Count == 0;
    }

    public async Task<PreviaDaImportacaoDto> PreviaAsync(ImportarProdutosRequest dados, CancellationToken ct)
    {
        var (planilha, mapeamento, faltam) = Preparar(dados);
        var avaliadas = faltam.Count > 0 ? [] : await AvaliarAsync(planilha, mapeamento, dados, ct);
        var novasCategorias = await CategoriasNovasAsync(avaliadas, dados, ct);

        return new PreviaDaImportacaoDto(
            [.. planilha.Colunas], planilha.Delimitador.ToString(), mapeamento, faltam,
            planilha.Linhas.Count,
            avaliadas.Count(a => a.Valida && a.Situacao == "Nova"),
            avaliadas.Count(a => a.Valida && a.Situacao == "JaExiste"),
            avaliadas.Count(a => !a.Valida),
            avaliadas.Count(a => a.Avisos.Count > 0),
            novasCategorias.Count,
            [.. avaliadas.Take(TamanhoDaAmostra).Select(Dto)],
            [.. avaliadas.Where(a => !a.Valida).Take(MaximoDeErrosMostrados)
                .Select(a => new ErroDaImportacaoDto(a.Linha, string.Join(" ", a.Problemas)))]);
    }

    public async Task<ResultadoDaImportacaoDto> ImportarAsync(ImportarProdutosRequest dados, Guid usuarioId, CancellationToken ct)
    {
        var (planilha, mapeamento, faltam) = Preparar(dados);
        if (faltam.Count > 0)
            throw new ArgumentException(
                "Falta indicar a coluna de: " + string.Join(", ", faltam.Select(NomeDoCampo)) + ".", "mapeamento");
        var avaliadas = await AvaliarAsync(planilha, mapeamento, dados, ct);
        await CategoriasNovasAsync(avaliadas, dados, ct);

        var erros = avaliadas.Where(a => !a.Valida)
            .Select(a => new ErroDaImportacaoDto(a.Linha, string.Join(" ", a.Problemas))).ToList();
        var criados = 0;
        var estoqueLancado = 0;
        var categoriasCriadas = 0;
        var jaExistiam = avaliadas.Count(a => a.Valida && a.Situacao == "JaExiste");
        var idsDeCategoria = new Dictionary<string, Guid>(NomeParaComparar.Comparador);
        bool interrompida = false;
        string? motivo = null;

        try
        {
            foreach (var a in avaliadas.Where(a => a.Valida && a.Situacao == "Nova"))
            {
                ct.ThrowIfCancellationRequested();
                try
                {
                    Guid? categoriaId = null;
                    if (a.Categoria is { } nomeDaCategoria)
                    {
                        if (!idsDeCategoria.TryGetValue(nomeDaCategoria, out var id))
                        {
                            (id, var criada) = await CategoriaAsync(nomeDaCategoria, ct);
                            idsDeCategoria[nomeDaCategoria] = id;
                            if (criada)
                                categoriasCriadas++;
                        }
                        categoriaId = id;
                    }

                    var produto = await cadastro.CriarAsync(new SalvarProdutoRequest(
                        a.Nome!, a.Unidade!, a.Venda!.Value, a.Custo ?? 0, a.Barras?.Valor, null, categoriaId, null, a.Minimo,
                        Fiscal: a.Ncm is null ? null : new FiscalDoProdutoRequest(a.Ncm)), ct);
                    criados++;

                    if (dados.LancarEstoque && a.Estoque is > 0)
                    {
                        try
                        {
                            await estoque.EntradaAsync(produto.Id,
                                new EntradaRequest(a.Estoque.Value, a.Custo is > 0 ? a.Custo : null, Motivo: MotivoDoEstoqueInicial),
                                usuarioId, ct);
                            estoqueLancado++;
                        }
                        catch (ArgumentException e)
                        {
                            erros.Add(new ErroDaImportacaoDto(a.Linha, $"O produto foi criado, mas o estoque não foi lançado: {e.MensagemSemParametro()}"));
                        }
                    }
                }
                catch (ArgumentException e)
                {
                    erros.Add(new ErroDaImportacaoDto(a.Linha, e.MensagemSemParametro()));
                }
                catch (Exception e) when (e is ConflitoException or RecursoNaoEncontradoException or RegraDoBancoException)
                {
                    // Não é problema da linha (o banco recusou ou algo mudou no meio): para aqui, o que já entrou fica.
                    interrompida = true;
                    motivo = $"Linha {a.Linha}: {e.Message}";
                    break;
                }
            }
        }
        finally
        {
            // Grava mesmo se o pedido foi cancelado ou um erro inesperado parou tudo: o que já entrou tem de constar.
            await auditoria.RegistrarAsync(AcaoDaAuditoria.ImportacaoDeProdutos, "produto", null, null,
                new { linhas = planilha.Linhas.Count, criados, jaExistiam, comErro = erros.Count, estoqueLancado, categoriasCriadas, interrompida },
                CancellationToken.None);
        }

        erros = [.. erros.OrderBy(e => e.Linha)];
        return new ResultadoDaImportacaoDto(criados, jaExistiam, erros.Count, estoqueLancado, categoriasCriadas, interrompida, motivo,
            [.. erros.Take(MaximoDeErrosMostrados)]);
    }

    // ------------------------------------------------------------------ leitura e conferência

    private static (Planilha Planilha, Dictionary<string, string?> Mapeamento, List<string> Faltam) Preparar(ImportarProdutosRequest dados)
    {
        var planilha = Planilha.Ler(dados.Conteudo);
        var mapeamento = new Dictionary<string, string?>();
        foreach (var campo in CamposDeProduto.Todos)
        {
            string? coluna = null;
            if (dados.Mapeamento is not null && dados.Mapeamento.TryGetValue(campo, out var pedida))
            {
                // O mapeamento é da pessoa: coluna que não existe no arquivo é erro, vazio é "não importar".
                if (!string.IsNullOrWhiteSpace(pedida))
                    coluna = planilha.Colunas.FirstOrDefault(c => string.Equals(c, pedida.Trim(), StringComparison.OrdinalIgnoreCase))
                        ?? throw new ArgumentException($"A coluna \"{pedida}\" não existe no arquivo.", "mapeamento");
            }
            else
                coluna = Descobrir(campo, planilha.Colunas);
            mapeamento[campo] = coluna;
        }
        var faltam = CamposDeProduto.Obrigatorios.Where(c => mapeamento[c] is null).ToList();
        return (planilha, mapeamento, faltam);
    }

    private static string? Descobrir(string campo, IReadOnlyList<string> colunas)
    {
        foreach (var sinonimo in CamposDeProduto.Sinonimos[campo])
        {
            var achada = colunas.FirstOrDefault(c => NomeDeColuna.Normalizar(c) == sinonimo);
            if (achada is not null)
                return achada;
        }
        return null;
    }

    private async Task<List<Avaliada>> AvaliarAsync(Planilha planilha, Dictionary<string, string?> mapeamento,
        ImportarProdutosRequest dados, CancellationToken ct)
    {
        string Celula(string[] linha, string campo) =>
            mapeamento[campo] is { } coluna ? linha[IndexOf(planilha, coluna)] : "";

        var avaliadas = new List<Avaliada>();
        var barrasNaPlanilha = new Dictionary<string, int>();
        foreach (var (numero, celulas) in planilha.Linhas)
        {
            var a = new Avaliada { Linha = numero };
            avaliadas.Add(a);

            a.Nome = Celula(celulas, CamposDeProduto.Nome);
            if (string.IsNullOrWhiteSpace(a.Nome))
                a.Problemas.Add("Falta o nome do produto.");
            else if (a.Nome.Length > Produto.TamanhoMaximoNome)
                a.Problemas.Add($"O nome passa de {Produto.TamanhoMaximoNome} letras.");

            var venda = Celula(celulas, CamposDeProduto.PrecoDeVenda);
            AvisarSePontoAmbiguo(a, "preço de venda", venda);
            if (!LeitorDeNumero.TentarLer(venda, out var precoVenda) || precoVenda < 0)
                a.Problemas.Add(string.IsNullOrWhiteSpace(venda) ? "Falta o preço de venda." : $"Preço de venda inválido: \"{venda}\".");
            else
                a.Venda = Arredondar.Centavos(precoVenda);

            var custo = Celula(celulas, CamposDeProduto.PrecoDeCusto);
            AvisarSePontoAmbiguo(a, "preço de custo", custo);
            if (!string.IsNullOrWhiteSpace(custo))
            {
                if (!LeitorDeNumero.TentarLer(custo, out var precoCusto) || precoCusto < 0)
                    a.Problemas.Add($"Preço de custo inválido: \"{custo}\".");
                else
                    a.Custo = Arredondar.Centavos(precoCusto);
            }

            a.Unidade = LerUnidade(Celula(celulas, CamposDeProduto.Unidade), a);

            var minimo = Celula(celulas, CamposDeProduto.EstoqueMinimo);
            AvisarSePontoAmbiguo(a, "estoque mínimo", minimo);
            if (!string.IsNullOrWhiteSpace(minimo))
            {
                if (!LeitorDeNumero.TentarLer(minimo, out var m) || m < 0)
                    a.Problemas.Add($"Estoque mínimo inválido: \"{minimo}\".");
                else
                    a.Minimo = m;
            }

            var saldo = Celula(celulas, CamposDeProduto.Estoque);
            AvisarSePontoAmbiguo(a, "estoque", saldo);
            if (!string.IsNullOrWhiteSpace(saldo))
            {
                if (!LeitorDeNumero.TentarLer(saldo, out var qtd) || qtd < 0)
                    a.Problemas.Add($"Estoque inválido: \"{saldo}\".");
                else if (a.Unidade is { } un && !un.Cabe(qtd))
                    a.Problemas.Add($"A unidade {un.Sigla} não aceita fração (estoque {qtd}).");
                else
                    a.Estoque = qtd;
            }

            var categoria = Celula(celulas, CamposDeProduto.Categoria);
            if (!string.IsNullOrWhiteSpace(categoria))
                a.Categoria = categoria.Trim();

            var ncm = Celula(celulas, CamposDeProduto.Ncm);
            if (!string.IsNullOrWhiteSpace(ncm))
            {
                var texto = ncm.Trim();
                var soDigitosESeparadores = texto.All(c => char.IsAsciiDigit(c) || c is '.' or '-' or ' ');
                var digitos = soDigitosESeparadores ? new string(texto.Where(char.IsAsciiDigit).ToArray()) : "";
                if (digitos.Length == 7 && digitos != "0000000")
                {
                    a.Ncm = "0" + digitos;
                    a.Avisos.Add($"O NCM \"{texto}\" perdeu o zero da frente (o Excel faz isso): usei {a.Ncm}.");
                }
                else
                    a.Ncm = texto;
            }

            LerCodigoDeBarras(Celula(celulas, CamposDeProduto.CodigoDeBarras), a, barrasNaPlanilha);

            // As regras do cadastro, sem gravar: o produto é só montado na memória.
            if (a.Valida && a.Unidade is not null)
            {
                try
                {
                    _ = new Produto(a.Nome!, a.Unidade, a.Custo ?? 0, a.Venda!.Value, a.Barras, null, a.Minimo);
                    if (a.Ncm is not null)
                        _ = new FiscalDoProdutoRequest(a.Ncm).Criar();
                }
                catch (ArgumentException e)
                {
                    a.Problemas.Add(e.MensagemSemParametro());
                }
            }
        }

        // Já existe no cadastro: pula, sem mexer no que já está lá. Pelo código de barras; sem ele, pelo nome.
        // Uma leitura só do cadastro (com os inativos): conferir linha por linha no banco demoraria demais.
        var jaCadastrados = await produtos.ListarAsync(new FiltroDeProdutos(IncluirInativos: true), ct);
        var barrasCadastradas = jaCadastrados.Where(p => p.CodigoBarras is not null)
            .Select(p => p.CodigoBarras!.Value.Valor).ToHashSet();
        var nomesCadastrados = jaCadastrados.Select(p => p.Nome).ToHashSet(NomeParaComparar.Comparador);
        var nomesSemCodigo = jaCadastrados.Where(p => p.CodigoBarras is null)
            .Select(p => p.Nome).ToHashSet(NomeParaComparar.Comparador);
        foreach (var a in avaliadas.Where(a => a.Valida))
        {
            if (a.Barras is { } barras)
            {
                if (barrasCadastradas.Contains(barras.Valor))
                {
                    a.Situacao = "JaExiste";
                    a.Avisos.Add("Já existe um produto com este código de barras: foi pulado.");
                }
                else if (nomesSemCodigo.Contains(a.Nome!))
                {
                    a.Situacao = "JaExiste";
                    a.Avisos.Add("Já existe um produto com este nome, mas sem código de barras: foi pulado. " +
                                 "Se é o mesmo produto, cadastre o código nele à mão.");
                }
            }
            else if (nomesCadastrados.Contains(a.Nome!))
            {
                a.Situacao = "JaExiste";
                a.Avisos.Add("Já existe um produto com este nome (e sem código de barras para conferir): foi pulado.");
            }
        }

        // Sem código de barras, o nome é o único jeito de reconhecer o mesmo produto numa linha repetida.
        // Mantém a mesma regra do cadastro: só duas linhas novas com códigos diferentes podem ter o mesmo nome.
        var nomesSemBarras = new Dictionary<string, int>(NomeParaComparar.Comparador);
        var nomesComBarras = new Dictionary<string, int>(NomeParaComparar.Comparador);
        foreach (var a in avaliadas.Where(a => a.Valida && a.Situacao != "JaExiste"))
        {
            if (a.Barras is null)
            {
                if (nomesSemBarras.TryGetValue(a.Nome!, out var outraSem))
                    a.Problemas.Add($"O produto \"{a.Nome}\" aparece de novo na linha {outraSem} (sem código de barras não dá para saber se são dois).");
                else if (nomesComBarras.TryGetValue(a.Nome!, out var outraCom))
                    a.Problemas.Add($"O produto \"{a.Nome}\" já aparece com código de barras na linha {outraCom} (sem código de barras não dá para saber se são dois).");
                else
                    nomesSemBarras[a.Nome!] = a.Linha;
            }
            else if (nomesSemBarras.TryGetValue(a.Nome!, out var semCodigo))
            {
                a.Problemas.Add($"O produto \"{a.Nome}\" já aparece sem código de barras na linha {semCodigo} (não dá para saber se são dois).");
            }
            else
            {
                nomesComBarras.TryAdd(a.Nome!, a.Linha);
            }
        }
        return avaliadas;
        }
    /// <summary>"1.250" lido como 1250 (ponto de milhar) pode ser 1,25 numa planilha que usa ponto decimal: avisa.</summary>
    private static void AvisarSePontoAmbiguo(Avaliada a, string campo, string texto)
    {
        if (LeitorDeNumero.PontoAmbiguo(texto))
            a.Avisos.Add($"O {campo} \"{texto}\" foi lido com o ponto como milhar ({texto.Replace(".", "")}). " +
                         "Se o ponto era decimal, use vírgula na planilha.");
    }

    private static int IndexOf(Planilha planilha, string coluna)
    {
        for (var i = 0; i < planilha.Colunas.Count; i++)
            if (planilha.Colunas[i] == coluna)
                return i;
        throw new InvalidOperationException("Coluna fora da planilha.");
    }

    private static Unidade LerUnidade(string texto, Avaliada a)
    {
        var sigla = NomeDeColuna.Normalizar(texto);
        if (sigla.Length == 0)
            return Unidade.UN;
        sigla = sigla switch
        {
            "und" or "unid" or "unidade" or "un" => "un",
            "lt" or "lts" or "litro" or "litros" => "l",
            "quilo" or "quilos" or "kilo" or "kg" => "kg",
            "metro" or "metros" => "m",
            "caixa" => "cx",
            "peca" or "pecas" => "pc",
            "fardo" => "fd",
            "saco" => "sc",
            "par" => "par",
            "hora" => "h",
            _ => sigla,
        };
        if (!CatalogoDeUnidades.TentarPorSigla(sigla, out var unidade))
        {
            a.Problemas.Add($"Unidade desconhecida: \"{texto}\" (use UN, KG, CX, L, FD, M, M2, PC, PAR, SC, H ou uma unidade cadastrada).");
            return Unidade.UN;
        }
        if (!unidade.Ativa)
            a.Problemas.Add($"A unidade {unidade.Sigla} está desativada.");
        return unidade;
    }

    private static void LerCodigoDeBarras(string texto, Avaliada a, Dictionary<string, int> jaVistos)
    {
        if (string.IsNullOrWhiteSpace(texto))
            return;
        var limpo = texto.Trim();
        // Planilha salva pelo Excel vira "7,89E+12" em código longo: não dá para recuperar o número.
        if (limpo.Contains("E+", StringComparison.OrdinalIgnoreCase))
        {
            a.Avisos.Add("O código de barras veio em notação científica (o Excel estragou); ele foi ignorado. Formate a coluna como texto.");
            return;
        }
        if (limpo.EndsWith(".0", StringComparison.Ordinal))
            limpo = limpo[..^2];
        if (!CodigoBarras.TentarCriar(limpo, out var barras))
        {
            a.Avisos.Add($"O código \"{limpo}\" não é um EAN-13 válido; o produto entra sem código de barras.");
            return;
        }
        if (jaVistos.TryGetValue(barras.Valor, out var outraLinha))
        {
            a.Problemas.Add($"O código de barras {barras.Valor} já aparece na linha {outraLinha} da planilha.");
            return;
        }
        jaVistos[barras.Valor] = a.Linha;
        a.Barras = barras;
        a.BarrasTexto = barras.Valor;
    }

    // ------------------------------------------------------------------ categorias

    private async Task<HashSet<string>> CategoriasNovasAsync(List<Avaliada> avaliadas, ImportarProdutosRequest dados, CancellationToken ct)
    {
        var novas = new HashSet<string>(NomeParaComparar.Comparador);
        foreach (var nome in avaliadas.Where(a => a.Valida && a.Situacao == "Nova" && a.Categoria is not null)
                     .Select(a => a.Categoria!).Distinct(NomeParaComparar.Comparador))
        {
            if (await categorias.NomeEmUsoAsync(nome, null, ct))
                continue;
            string? invalida = null;
            try
            {
                _ = new Categoria(nome);
            }
            catch (ArgumentException e)
            {
                invalida = e.MensagemSemParametro();
            }
            if (invalida is not null)
                foreach (var a in avaliadas.Where(a => a.Categoria is not null && NomeParaComparar.Igual(a.Categoria, nome)))
                    a.Problemas.Add($"Categoria \"{nome}\" inválida: {invalida}");
            else if (dados.CriarCategorias)
                novas.Add(nome);
            else
                foreach (var a in avaliadas.Where(a => a.Categoria is not null && NomeParaComparar.Igual(a.Categoria, nome)))
                    a.Problemas.Add($"A categoria \"{nome}\" não existe (marque para criar as categorias novas).");
        }
        return novas;
    }

    private async Task<(Guid Id, bool Criada)> CategoriaAsync(string nome, CancellationToken ct)
    {
        var existente = (await categorias.ListarAsync(nome, true, ct))
            .FirstOrDefault(c => NomeParaComparar.Igual(c.Nome, nome));
        if (existente is not null)
            return (existente.Id, false);
        var criada = await categoriasService.CriarAsync(new SalvarCategoriaRequest(nome), ct);
        return (criada.Id, true);
    }

    // ------------------------------------------------------------------ saída

    private static LinhaDaImportacaoDto Dto(Avaliada a) => new(
        a.Linha, !a.Valida ? "Erro" : a.Situacao, a.Nome, a.BarrasTexto, a.Unidade?.Sigla, a.Venda, a.Custo, a.Estoque,
        a.Categoria, a.Problemas, a.Avisos);

    private static string NomeDoCampo(string campo) => campo switch
    {
        CamposDeProduto.Nome => "nome",
        CamposDeProduto.PrecoDeVenda => "preço de venda",
        CamposDeProduto.CodigoDeBarras => "código de barras",
        CamposDeProduto.Unidade => "unidade",
        CamposDeProduto.PrecoDeCusto => "preço de custo",
        CamposDeProduto.Estoque => "estoque",
        CamposDeProduto.EstoqueMinimo => "estoque mínimo",
        CamposDeProduto.Categoria => "categoria",
        CamposDeProduto.Ncm => "NCM",
        _ => campo,
    };
}
