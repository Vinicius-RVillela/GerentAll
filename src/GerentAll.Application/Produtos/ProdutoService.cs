using GerentAll.Application.Categorias;
using GerentAll.Application.Comum;
using GerentAll.Application.Empresa;
using GerentAll.Application.Fornecedores;
using GerentAll.Application.Lojas;
using GerentAll.Domain.Empresa;
using GerentAll.Domain.Entities;
using GerentAll.Domain.Enums;
using GerentAll.Domain.Precos;
using GerentAll.Domain.ValueObjects;

namespace GerentAll.Application.Produtos;

/// <summary>
/// Cadastro de produtos. As regras de cada campo ficam na entidade
/// <see cref="Produto"/>; aqui ficam as que dependem de outros registros:
/// código de barras sem repetir, categoria e fornecedor existentes.
/// </summary>
public class ProdutoService(
    IProdutoRepositorio repositorio,
    ICategoriaRepositorio categorias,
    IFornecedorRepositorio fornecedores,
    ILojaRepositorio lojas,
    ModulosAtivos modulos)
{
    public async Task<List<ProdutoDto>> ListarAsync(FiltroDeProdutos filtro, CancellationToken ct)
    {
        var loja = await DaLoja(ct);
        var lista = (await repositorio.ListarAsync(filtro, ct)).Select(p => Dto(p, loja));
        if (filtro.SoComPendenciaFiscal)
            lista = lista.Where(p => p.Fiscal!.Pendencias.Count > 0);
        return lista.ToList();
    }

    public async Task<ProdutoDto> BuscarAsync(Guid id, CancellationToken ct) =>
        Dto(await Carregar(id, ct), await DaLoja(ct));

    /// <summary>Acha pelo código interno (o 1, 2, 3... que as pessoas usam).</summary>
    public async Task<ProdutoDto> BuscarPorCodigoAsync(int codigo, CancellationToken ct) =>
        Dto(
            await repositorio.BuscarPorCodigoAsync(codigo, ct)
            ?? throw new RecursoNaoEncontradoException($"Nenhum produto com o código {codigo}."),
            await DaLoja(ct));

    public const int LimiteDoHistorico = 300;

    /// <summary>
    /// O que mudou no produto e quem mudou, já escrito para gente: nomes no
    /// lugar dos ids, preço em reais, unidade em sigla.
    /// </summary>
    public async Task<List<AlteracaoDoProdutoDto>> HistoricoAsync(Guid id, CancellationToken ct)
    {
        await Carregar(id, ct);
        var nomes = new Dictionary<string, string>();
        async Task<string?> Nome(string campo, string? valor)
        {
            if (string.IsNullOrEmpty(valor) || !Guid.TryParse(valor, out var gid))
                return valor;
            var chave = campo + valor;
            if (!nomes.TryGetValue(chave, out var nome))
            {
                nome = campo == "categoria_id"
                    ? (await categorias.BuscarAsync(gid, ct))?.Nome ?? "(categoria apagada)"
                    : await fornecedores.BuscarAsync(gid, ct) is { } f
                        ? $"#{f.Codigo} · {f.NomeFantasia ?? f.RazaoSocial}"
                        : "(fornecedor apagado)";
                nomes[chave] = nome;
            }
            return nome;
        }

        var lista = new List<AlteracaoDoProdutoDto>();
        foreach (var a in await repositorio.HistoricoAsync(id, LimiteDoHistorico, ct))
        {
            var (rotulo, de, para) = a.Campo switch
            {
                "cadastro" => ("Cadastro", null, Cadastro(a.ValorNovo)),
                "nome" => ("Nome", a.ValorAntigo, a.ValorNovo),
                "preco_custo" => ("Preço de custo", Reais(a.ValorAntigo), Reais(a.ValorNovo)),
                "preco_venda" => ("Preço de venda", Reais(a.ValorAntigo), Reais(a.ValorNovo)),
                "codigo_barras" => ("Código de barras", a.ValorAntigo, a.ValorNovo),
                "estoque_minimo" => ("Estoque mínimo", Numero(a.ValorAntigo), Numero(a.ValorNovo)),
                "unidade_id" => ("Unidade", Unidade(a.ValorAntigo), Unidade(a.ValorNovo)),
                "categoria_id" => ("Categoria", await Nome(a.Campo, a.ValorAntigo), await Nome(a.Campo, a.ValorNovo)),
                "fornecedor_id" => ("Fornecedor", await Nome(a.Campo, a.ValorAntigo), await Nome(a.Campo, a.ValorNovo)),
                "ativo" => ("Situação", Ativo(a.ValorAntigo), Ativo(a.ValorNovo)),
                "ncm" => ("NCM", a.ValorAntigo, a.ValorNovo),
                "cest" => ("CEST", a.ValorAntigo, a.ValorNovo),
                "origem" => ("Origem", Origem(a.ValorAntigo), Origem(a.ValorNovo)),
                "tributacao_icms" => ("ICMS", Tributacao(a.ValorAntigo), Tributacao(a.ValorNovo)),
                "aliquota_icms" => ("Alíquota de ICMS", Numero(a.ValorAntigo), Numero(a.ValorNovo)),
                "tributacao_pis_cofins" => ("PIS/Cofins", Tributacao(a.ValorAntigo), Tributacao(a.ValorNovo)),
                _ => (a.Campo, a.ValorAntigo, a.ValorNovo),
            };
            lista.Add(new AlteracaoDoProdutoDto(rotulo, de, para, a.Usuario, a.AlteradoEmUtc));
        }
        return lista;
    }

    private static readonly System.Globalization.CultureInfo Br = System.Globalization.CultureInfo.GetCultureInfo("pt-BR");
    private static readonly System.Globalization.CultureInfo Ponto = System.Globalization.CultureInfo.InvariantCulture;

    private static string? Reais(string? v) =>
        decimal.TryParse(v, Ponto, out var d) ? d.ToString("C2", Br) : v;

    private static string? Numero(string? v) =>
        decimal.TryParse(v, Ponto, out var d) ? d.ToString("0.###", Br) : v;

    private static string? Unidade(string? v) =>
        byte.TryParse(v, out var n) && n > 0 ? Domain.Enums.CatalogoDeUnidades.PorId(n).Sigla : v;

    // O trigger grava o número (0 a 8); a tela mostra "0 · Nacional".
    private static string? Origem(string? v) =>
        byte.TryParse(v, out var n) && Enum.IsDefined((Domain.Enums.OrigemDaMercadoria)n)
            ? $"{n} · {(Domain.Enums.OrigemDaMercadoria)n}"
            : v;

    private static string? Tributacao(string? v) => v switch
    {
        "Tributado" => "Tributado",
        "SubstituicaoTributaria" => "Substituição tributária",
        "Isento" => "Isento",
        "Normal" => "Normal",
        "Monofasico" => "Monofásico",
        "AliquotaZero" => "Alíquota zero",
        _ => v,
    };

    private static string? Ativo(string? v) => v switch { "1" => "Ativo", "0" => "Inativo", _ => v };

    // O trigger grava "Arroz 5kg | venda 27.90" (o último " | venda " é o separador).
    private const string SeparadorDaVenda = " | venda ";

    private static string? Cadastro(string? v)
    {
        var i = v?.LastIndexOf(SeparadorDaVenda, StringComparison.Ordinal) ?? -1;
        return i < 0 ? v : $"{v![..i]} · venda {Reais(v[(i + SeparadorDaVenda.Length)..])}";
    }

    /// <summary>Põe o produto na tabela do fornecedor; null tira de qualquer tabela.</summary>
    public async Task<ProdutoDto> TrocarFornecedorAsync(Guid id, Guid? fornecedorId, CancellationToken ct)
    {
        var produto = await Carregar(id, ct);
        produto.DefinirFornecedor(await LerFornecedor(produto, fornecedorId, ct));
        await repositorio.SalvarAsync(ct);
        return Dto(produto, await DaLoja(ct));
    }

    // Virar serviço precisa do módulo Serviços ligado; um serviço que já existe continua.
    private async Task DefinirTipo(Produto produto, TipoDeItem tipo, bool temMovimentacao, CancellationToken ct)
    {
        if (tipo == TipoDeItem.Servico && !await modulos.EstaAtivoAsync(Modulo.Servicos, ct))
            throw new ArgumentException(
                "O módulo Serviços está desligado nas configurações da empresa.", "tipo");
        produto.DefinirTipo(tipo, temMovimentacao);
    }

    // Unidade desativada não entra em produto novo nem troca; quem já usa continua.
    private static void ConferirUnidadeAtiva(Unidade? nova, Unidade? atual)
    {
        if (nova is not null && nova != atual && !nova.Ativa)
            throw new ArgumentException($"A unidade {nova.Sigla} está desativada.", "unidade");
    }

    public async Task<ProdutoDto> CriarAsync(SalvarProdutoRequest dados, CancellationToken ct)
    {
        ConferirUnidadeAtiva(dados.Unidade, null);
        var produto = new Produto(dados.Nome, dados.Unidade, dados.PrecoCusto, dados.PrecoVenda,
            LerCodigoBarras(dados.CodigoBarras), dados.Descricao, dados.EstoqueMinimo);
        await DefinirTipo(produto, dados.Tipo ?? TipoDeItem.Produto, temMovimentacao: false, ct);
        produto.DefinirPerda(dados.PerdaPercentual);
        if (dados.Fiscal is { } fiscal)
            produto.DefinirFiscal(fiscal.Criar());
        await AplicarVinculos(produto, dados, ct);
        await GarantirCodigoBarrasLivre(produto, ct);

        repositorio.Adicionar(produto);
        await repositorio.SalvarAsync(ct);
        return Dto(produto, await DaLoja(ct));
    }

    public async Task<ProdutoDto> AtualizarAsync(Guid id, SalvarProdutoRequest dados, CancellationToken ct)
    {
        var produto = await Carregar(id, ct);
        produto.Renomear(dados.Nome);
        produto.AlterarDescricao(dados.Descricao);
        ConferirUnidadeAtiva(dados.Unidade, produto.Unidade);
        produto.DefinirUnidade(dados.Unidade);
        produto.DefinirPrecos(dados.PrecoCusto, dados.PrecoVenda);
        if (dados.Tipo is { } tipo && tipo != produto.Tipo)
        {
            // Para virar serviço o mínimo zera antes; para virar produto, o tipo muda antes.
            if (tipo == TipoDeItem.Servico)
                produto.DefinirEstoqueMinimo(dados.EstoqueMinimo);
            await DefinirTipo(produto, tipo, await repositorio.TemMovimentacaoAsync(produto.Id, ct), ct);
        }
        produto.DefinirEstoqueMinimo(dados.EstoqueMinimo);
        produto.DefinirPerda(dados.PerdaPercentual);
        produto.DefinirCodigoBarras(LerCodigoBarras(dados.CodigoBarras));
        if (dados.Fiscal is { } fiscal)
            produto.DefinirFiscal(fiscal.Criar());
        await AplicarVinculos(produto, dados, ct);
        await GarantirCodigoBarrasLivre(produto, ct);

        await repositorio.SalvarAsync(ct);
        return Dto(produto, await DaLoja(ct));
    }

    /// <summary>Muda só o preço de venda; o custo continua o mesmo. Fica no histórico do produto.</summary>
    public async Task<ProdutoDto> AlterarPrecoDeVendaAsync(Guid id, decimal precoVenda, CancellationToken ct)
    {
        var produto = await Carregar(id, ct);
        produto.DefinirPrecos(produto.PrecoCusto, Arredondar.Centavos(precoVenda));
        await repositorio.SalvarAsync(ct);
        return Dto(produto, await DaLoja(ct));
    }

    public async Task DesativarAsync(Guid id, CancellationToken ct)
    {
        (await Carregar(id, ct)).Desativar();
        await repositorio.SalvarAsync(ct);
    }

    public async Task AtivarAsync(Guid id, CancellationToken ct)
    {
        (await Carregar(id, ct)).Ativar();
        await repositorio.SalvarAsync(ct);
    }

    // As despesas entram na conta do preço; o regime, nos códigos da NFC-e.
    private async Task<(ParametrosDeVenda Despesas, Domain.Enums.RegimeTributario? Regime)> DaLoja(CancellationToken ct)
    {
        var loja = await lojas.BuscarAsync(ct);
        return (loja?.Despesas ?? ParametrosDeVenda.Nenhuma, loja?.Regime);
    }

    private static ProdutoDto Dto(Produto p, (ParametrosDeVenda Despesas, Domain.Enums.RegimeTributario? Regime) loja) =>
        ProdutoDto.De(p, loja.Despesas, loja.Regime);

    private async Task<Produto> Carregar(Guid id, CancellationToken ct) =>
        await repositorio.BuscarAsync(id, ct)
        ?? throw new RecursoNaoEncontradoException($"Produto {id} não encontrado.");

    private static CodigoBarras? LerCodigoBarras(string? texto)
    {
        if (string.IsNullOrWhiteSpace(texto))
            return null;
        return CodigoBarras.TentarCriar(texto, out var codigo)
            ? codigo
            : throw new ArgumentException(
                "Código de barras inválido: o EAN-13 tem 13 números e o último confere os outros.", "codigoBarras");
    }

    private async Task GarantirCodigoBarrasLivre(Produto p, CancellationToken ct)
    {
        if (p.CodigoBarras is { } codigo && await repositorio.CodigoBarrasEmUsoAsync(codigo, p.Id, ct))
            throw new ConflitoException($"Já existe um produto com o código de barras {codigo}.");
    }

    // Categoria e fornecedor desativados não entram em produto novo, mas um
    // produto que já estava ligado a eles pode ser salvo sem trocar.
    private async Task AplicarVinculos(Produto p, SalvarProdutoRequest dados, CancellationToken ct)
    {
        Categoria? categoria = null;
        if (dados.CategoriaId is { } categoriaId)
        {
            categoria = await categorias.BuscarAsync(categoriaId, ct)
                ?? throw new ArgumentException("Categoria não encontrada.", "categoriaId");
            if (!categoria.Ativo && p.CategoriaId != categoriaId)
                throw new ArgumentException($"A categoria {categoria.Nome} está desativada.", "categoriaId");
        }

        var fornecedor = await LerFornecedor(p, dados.FornecedorId, ct);
        p.DefinirCategoria(categoria);
        p.DefinirFornecedor(fornecedor);
    }

    private async Task<Fornecedor?> LerFornecedor(Produto p, Guid? fornecedorId, CancellationToken ct)
    {
        if (fornecedorId is not { } id)
            return null;
        var fornecedor = await fornecedores.BuscarAsync(id, ct)
            ?? throw new ArgumentException("Fornecedor não encontrado.", "fornecedorId");
        if (!fornecedor.Ativo && p.FornecedorId != id)
            throw new ArgumentException($"O fornecedor {fornecedor.RazaoSocial} está desativado.", "fornecedorId");
        return fornecedor;
    }
}
