using System.Globalization;
using Mercadinho.Application.Comum;
using Mercadinho.Application.Estoque;
using Mercadinho.Application.Fornecedores;
using Mercadinho.Application.Lojas;
using Mercadinho.Application.Produtos;
using Mercadinho.Domain.Entities;
using Mercadinho.Domain.Enums;
using Mercadinho.Domain.Estoque;
using Mercadinho.Domain.Fiscal;
using Mercadinho.Domain.Notas;
using Mercadinho.Domain.ValueObjects;

namespace Mercadinho.Application.Notas;

/// <summary>
/// Importação da NF-e de compra em duas etapas: a prévia lê o XML e sugere
/// o produto de cada item (sem gravar nada); a importação grava a nota,
/// cadastra o fornecedor e os produtos novos e, se a mercadoria já chegou,
/// dá entrada no estoque com o custo de verdade de cada item.
/// </summary>
public class NotaFiscalService(
    INotaRepositorio notas,
    IFornecedorRepositorio fornecedores,
    IProdutoRepositorio produtos,
    IEstoqueRepositorio estoque,
    ILojaRepositorio lojas,
    IConferenciaDeAssinatura assinaturas,
    TimeProvider relogio)
{
    private static readonly CultureInfo Br = CultureInfo.GetCultureInfo("pt-BR");

    public async Task<PreviaDaNotaDto> PreviaAsync(string xml, CancellationToken ct)
    {
        var nfe = LeitorDeNfe.Ler(xml);
        await GarantirQueNaoFoiImportada(nfe, ct);

        var fornecedor = await AcharFornecedor(nfe.Emitente, ct);
        var assinatura = assinaturas.Conferir(xml, nfe.Emitente.Cnpj ?? nfe.Emitente.Cpf, nfe.Emissao);
        var avisos = await Avisos(nfe, fornecedor, ct);

        var itens = new List<ItemDaPreviaDto>();
        foreach (var item in nfe.Itens)
        {
            var (sugerido, fator) = await Sugerir(item, fornecedor, ct);
            var rastro = item.Rastros.FirstOrDefault();
            itens.Add(new ItemDaPreviaDto(
                item.NumeroItem, item.CodigoFornecedor, item.Descricao, item.Gtin, item.Ncm, item.Cfop,
                item.UnidadeComercial, item.QuantidadeComercial, item.ValorUnitario, decimal.Round(item.CustoTotal, 2),
                fator, rastro?.Lote, rastro?.Validade, item.CreditoIcmsSimples, item.IcmsSt, sugerido));
        }

        var e = nfe.Emitente;
        var dtoFornecedor = fornecedor is null
            ? new FornecedorDaNotaDto(null, null, e.Cnpj ?? e.Cpf ?? "", e.RazaoSocial, e.NomeFantasia, e.Uf, e.Municipio,
                RegimeDoCrt(e.Crt), null, Novo: true)
            : new FornecedorDaNotaDto(fornecedor.Id, fornecedor.Codigo, fornecedor.DocumentoFormatado, fornecedor.RazaoSocial,
                fornecedor.NomeFantasia, fornecedor.Fiscal.Uf, fornecedor.Fiscal.Municipio, fornecedor.Fiscal.Regime,
                fornecedor.Situacao, Novo: false);

        return new PreviaDaNotaDto(nfe.Chave.Valor, nfe.Numero, nfe.Serie, nfe.Emissao, nfe.ValorTotal, nfe.Autorizada,
            assinatura, dtoFornecedor, avisos, itens);
    }

    public async Task<NotaDto> ImportarAsync(ImportarNotaRequest pedido, Guid usuarioId, CancellationToken ct)
    {
        var nfe = LeitorDeNfe.Ler(pedido.Xml);
        await GarantirQueNaoFoiImportada(nfe, ct);
        var assinatura = assinaturas.Conferir(pedido.Xml, nfe.Emitente.Cnpj ?? nfe.Emitente.Cpf, nfe.Emissao);
        if (assinatura.Bloqueia)
            throw new ArgumentException(assinatura.Mensagem, "xml");
        var agora = relogio.GetUtcNow().UtcDateTime;

        var fornecedor = await AcharFornecedor(nfe.Emitente, ct) ?? CriarFornecedor(nfe.Emitente);
        var nota = new NotaDeEntrada(nfe.Chave, fornecedor, nfe.Numero, nfe.Serie, nfe.Emissao, nfe.ValorTotal, usuarioId, agora);

        var decisoes = pedido.Itens.ToDictionary(i => i.NumeroItem);
        var produtosDaNota = new Dictionary<int, Produto>();
        foreach (var lido in nfe.Itens)
        {
            if (!decisoes.TryGetValue(lido.NumeroItem, out var decisao))
                throw new ArgumentException($"Falta dizer o que fazer com o item {lido.NumeroItem} ({lido.Descricao}).", "itens");

            var rastro = lido.Rastros.FirstOrDefault();
            var item = nota.AdicionarItem(new ItemDaNota(lido.NumeroItem, lido.CodigoFornecedor, lido.Descricao, lido.Gtin,
                lido.UnidadeComercial, lido.QuantidadeComercial, lido.ValorUnitario, rastro?.Lote, rastro?.Validade));
            if (decisao.Ignorar)
                continue;

            var produto = await ProdutoDoItem(decisao, lido, fornecedor, ct);
            item.Vincular(produto, decisao.Fator, lido.CustoTotal);
            if (decisao.AtualizarCusto && item.CustoUnitarioLoja is { } custo)
                produto.DefinirPrecos(Centavos(custo), produto.PrecoVenda);
            if (produto.FornecedorId is null)
                produto.DefinirFornecedor(fornecedor);
            produtosDaNota[lido.NumeroItem] = produto;
        }

        notas.Adicionar(nota);
        if (pedido.DarEntrada)
            await DarEntrada(nota, nfe, produtosDaNota, usuarioId, agora, ct);

        await notas.SalvarAsync(ct);
        return Dto(nota, fornecedor, produtosDaNota.Values, comItens: true);
    }

    /// <summary>A mercadoria de uma nota importada chegou: dá entrada no estoque.</summary>
    public async Task<NotaDto> ReceberAsync(Guid id, Guid usuarioId, CancellationToken ct)
    {
        var nota = await notas.BuscarAsync(id, ct) ?? throw new RecursoNaoEncontradoException("Nota não encontrada.");
        var agora = relogio.GetUtcNow().UtcDateTime;
        var vinculados = new Dictionary<int, Produto>();
        foreach (var item in nota.Itens.Where(i => i.ProdutoId is not null))
            vinculados[item.NumeroItem] = await produtos.BuscarAsync(item.ProdutoId!.Value, ct)
                ?? throw new ArgumentException($"O produto do item {item.NumeroItem} não existe mais.");

        await DarEntrada(nota, null, vinculados, usuarioId, agora, ct);
        await notas.SalvarAsync(ct);
        return Dto(nota, nota.Fornecedor, vinculados.Values, comItens: true);
    }

    public async Task<List<NotaDto>> ListarAsync(StatusDaNota? status, CancellationToken ct) =>
        (await notas.ListarAsync(status, ct)).Select(n => Dto(n, n.Fornecedor, [], comItens: false)).ToList();

    public async Task<NotaDto> BuscarAsync(Guid id, CancellationToken ct)
    {
        var nota = await notas.BuscarAsync(id, ct) ?? throw new RecursoNaoEncontradoException("Nota não encontrada.");
        var lista = new List<Produto>();
        foreach (var pid in nota.Itens.Where(i => i.ProdutoId is not null).Select(i => i.ProdutoId!.Value).Distinct())
            if (await produtos.BuscarAsync(pid, ct) is { } p)
                lista.Add(p);
        return Dto(nota, nota.Fornecedor, lista, comItens: true);
    }

    // -----------------------------------------------------------------

    private async Task DarEntrada(NotaDeEntrada nota, NfeLida? nfe, Dictionary<int, Produto> produtosDaNota,
        Guid usuarioId, DateTime agora, CancellationToken ct)
    {
        nota.Receber(usuarioId, agora);
        foreach (var item in nota.Itens.Where(i => i.ProdutoId is not null))
        {
            var produto = produtosDaNota[item.NumeroItem];
            // Vários lotes no mesmo item (rastro): uma entrada para cada um.
            var rastros = nfe?.Itens.First(i => i.NumeroItem == item.NumeroItem).Rastros ?? [];
            var somaDosLotes = rastros.Sum(r => r.Quantidade ?? 0);
            if (rastros.Count > 1 && somaDosLotes == item.Quantidade)
            {
                foreach (var r in rastros)
                {
                    var lote = await Lote(produto, r.Lote, r.Validade, ct);
                    estoque.Adicionar(MovimentacaoDeEstoque.Entrada(produto,
                        decimal.Round(r.Quantidade!.Value * item.FatorConversao, 3), item.CustoUnitarioLoja,
                        usuarioId, agora, lote, nota.Id));
                }
                continue;
            }
            var unico = await Lote(produto, item.LoteCodigo, item.Validade, ct);
            estoque.Adicionar(MovimentacaoDeEstoque.Entrada(produto, item.QuantidadeNaLoja, item.CustoUnitarioLoja,
                usuarioId, agora, unico, nota.Id));
        }
    }

    private async Task<Lote?> Lote(Produto produto, string? codigo, DateOnly? validade, CancellationToken ct)
    {
        if (string.IsNullOrWhiteSpace(codigo) && validade is null)
            return null;
        var limpo = string.IsNullOrWhiteSpace(codigo) ? null : codigo.Trim();
        if (await estoque.AcharLoteAsync(produto.Id, limpo, validade, ct) is { } existente)
            return existente;
        var novo = new Lote(produto.Id, limpo, validade);
        estoque.Adicionar(novo);
        return novo;
    }

    private async Task<Produto> ProdutoDoItem(ItemParaImportar decisao, ItemLido lido, Fornecedor fornecedor, CancellationToken ct)
    {
        if (decisao.ProdutoId is { } id)
            return await produtos.BuscarAsync(id, ct)
                ?? throw new ArgumentException($"O produto escolhido para o item {lido.NumeroItem} não existe.", "itens");

        if (decisao.NovoProduto is not { } novo)
            throw new ArgumentException($"Escolha um produto para o item {lido.NumeroItem} ou marque para ignorar.", "itens");

        CodigoBarras? ean = null;
        if (novo.UsarCodigoDeBarras && CodigoBarras.TentarCriar(lido.Gtin, out var lidoEan)
            && !await produtos.CodigoBarrasEmUsoAsync(lidoEan, null, ct))
            ean = lidoEan;

        var quantidadeNaLoja = lido.QuantidadeComercial * decisao.Fator;
        var custo = quantidadeNaLoja > 0 ? Centavos(lido.CustoTotal / quantidadeNaLoja) : 0;
        var produto = new Produto(novo.Nome, novo.Unidade, custo, novo.PrecoVenda, ean);
        produto.DefinirFornecedor(fornecedor);
        produtos.Adicionar(produto);
        return produto;
    }

    private async Task<(ProdutoSugeridoDto?, decimal)> Sugerir(ItemLido item, Fornecedor? fornecedor, CancellationToken ct)
    {
        var fator = FatorPelaUnidadeTributavel(item);

        if (fornecedor is not null
            && await notas.UltimoVinculoAsync(fornecedor.Id, item.CodigoFornecedor, ct) is { } anterior
            && await produtos.BuscarAsync(anterior.ProdutoId, ct) is { } jaUsado)
        {
            // O fator da última nota só vale se ele vendeu na mesma unidade (CX, FD...).
            var mesmaUnidade = string.Equals(anterior.UnidadeComercial, item.UnidadeComercial, StringComparison.OrdinalIgnoreCase);
            return (Sugerido(jaUsado, "Nota anterior deste fornecedor"), mesmaUnidade ? anterior.Fator : fator);
        }

        if (CodigoBarras.TentarCriar(item.Gtin, out var ean))
        {
            var achados = await produtos.ListarAsync(new FiltroDeProdutos(ean.Valor, IncluirInativos: true), ct);
            if (achados.FirstOrDefault() is { } pelaBarra)
                return (Sugerido(pelaBarra, "Código de barras"), fator);
        }
        return (null, fator);
    }

    private static decimal Centavos(decimal valor) => decimal.Round(valor, 2, MidpointRounding.AwayFromZero);

    // Caixa com 12: uCom "CX", qCom 2, uTrib "UN", qTrib 24 → fator 12.
    private static decimal FatorPelaUnidadeTributavel(ItemLido item) =>
        item.QuantidadeTributavel is { } qTrib && qTrib > 0 && item.QuantidadeComercial > 0
            && !string.Equals(item.UnidadeTributavel, item.UnidadeComercial, StringComparison.OrdinalIgnoreCase)
            ? decimal.Round(qTrib / item.QuantidadeComercial, 4)
            : 1;

    private static ProdutoSugeridoDto Sugerido(Produto p, string comoAchou) =>
        new(p.Id, p.Codigo, p.Nome, p.Unidade, p.PrecoCusto, p.PrecoVenda, comoAchou);

    private async Task GarantirQueNaoFoiImportada(NfeLida nfe, CancellationToken ct)
    {
        if (await notas.BuscarPorChaveAsync(nfe.Chave.Valor, ct) is { } existente)
            throw new ConflitoException(
                $"A nota {existente.Numero} já foi importada em {existente.ImportadaEm.ToLocalTime().ToString("dd/MM/yyyy", Br)}.");
    }

    private async Task<Fornecedor?> AcharFornecedor(EmitenteLido e, CancellationToken ct)
    {
        var documento = e.Cnpj ?? e.Cpf;
        if (documento is null)
            return null;
        var achados = await fornecedores.ListarAsync(documento, incluirInativos: true, ct);
        return achados.FirstOrDefault(f => f.Documento == documento);
    }

    private Fornecedor CriarFornecedor(EmitenteLido e)
    {
        Fornecedor f;
        if (e.Cnpj is not null)
            f = new Fornecedor(Cnpj.Criar(e.Cnpj), e.RazaoSocial, e.Crt == 4 ? TipoDeFornecedor.Mei : TipoDeFornecedor.Empresa);
        else if (e.Cpf is not null)
            f = new Fornecedor(Cpf.Criar(e.Cpf), e.RazaoSocial);
        else
            throw new ArgumentException("A nota não tem o CNPJ nem o CPF do emitente.", "xml");

        f.AlterarNomeFantasia(e.NomeFantasia);
        var fone = e.Telefone is { Length: >= 10 } t ? t : null;
        f.AlterarTelefone(fone);

        var ie = e.InscricaoEstadual is { } i && !i.Equals("ISENTO", StringComparison.OrdinalIgnoreCase) ? i : null;
        var codigo = e.CodigoMunicipio is { Length: 7 } c ? c : null;
        var dados = new DadosFiscais
        {
            Regime = f.Tipo == TipoDeFornecedor.Empresa ? RegimeDoCrt(e.Crt) : null,
            ContribuinteIcms = ie is null ? null : ContribuinteIcms.Contribuinte,
            InscricaoEstadual = ie,
            Uf = e.Uf,
            Municipio = e.Municipio,
            CodigoMunicipio = codigo,
            Fornecimento = Fornecimento.Mercadorias,
        };
        try
        {
            f.AlterarDadosFiscais(dados);
        }
        catch (ArgumentException)
        {
            // Dado fiscal estranho no XML não impede a importação: fica só o endereço.
            f.AlterarDadosFiscais(new DadosFiscais { Uf = e.Uf, Fornecimento = Fornecimento.Mercadorias });
        }
        fornecedores.Adicionar(f);
        return f;
    }

    // CRT da NF-e: 1 e 2 Simples Nacional, 3 regime normal (Presumido ou Real), 4 MEI.
    private static RegimeTributario? RegimeDoCrt(int? crt) => crt switch
    {
        1 or 2 => RegimeTributario.SimplesNacional,
        4 => RegimeTributario.Mei,
        _ => null,
    };

    private async Task<List<AvisoDaNota>> Avisos(NfeLida nfe, Fornecedor? fornecedor, CancellationToken ct)
    {
        var avisos = new List<AvisoDaNota>();
        if (!nfe.Autorizada)
            avisos.Add(new("Sem o protocolo de autorização",
                "O XML não traz a autorização da SEFAZ (cStat 100). Confira a nota no portal da NF-e antes de dar entrada.",
                NivelDoAviso.Atencao));

        var loja = await lojas.BuscarAsync(ct);
        if (loja?.Cnpj is { } cnpjDaLoja && nfe.DocumentoDoDestinatario is { } dest && dest != cnpjDaLoja.Valor)
            avisos.Add(new("Nota de outro destinatário",
                $"A nota foi emitida para o documento {dest}, que não é o CNPJ da loja.", NivelDoAviso.Alerta));

        if (fornecedor is null)
            avisos.Add(new("Fornecedor novo",
                $"{nfe.Emitente.RazaoSocial} ainda não está cadastrado e será cadastrado com os dados da nota.",
                NivelDoAviso.Info));
        else if (fornecedor.Situacao is { } s && s != SituacaoCadastral.Ativa)
            avisos.Add(new($"Fornecedor com CNPJ {s.ToString().ToLowerInvariant()}",
                "Nota de fornecedor irregular pode ser considerada inidônea; o crédito dos impostos pode ser recusado.",
                NivelDoAviso.Alerta));
        else if (!fornecedor.Ativo)
            avisos.Add(new("Fornecedor desativado", "O fornecedor está desativado no cadastro.", NivelDoAviso.Atencao));

        return avisos;
    }

    private static NotaDto Dto(NotaDeEntrada n, Fornecedor? f, IEnumerable<Produto> produtosDaNota, bool comItens)
    {
        var porId = produtosDaNota.GroupBy(p => p.Id).ToDictionary(g => g.Key, g => g.First());
        return new NotaDto(n.Id, n.ChaveAcesso.Valor, n.Numero, n.Serie, n.DataEmissao, n.ValorTotal, n.Status,
            n.FornecedorId, f?.Codigo, f?.NomeFantasia ?? f?.RazaoSocial, n.ImportadaEm, n.RecebidaEm, n.Itens.Count,
            comItens
                ? n.Itens.OrderBy(i => i.NumeroItem).Select(i =>
                {
                    var p = i.ProdutoId is { } pid ? porId.GetValueOrDefault(pid) : null;
                    return new ItemDaNotaDto(i.NumeroItem, i.CodigoFornecedor, i.Descricao, i.Gtin, i.UnidadeComercial,
                        i.Quantidade, i.ValorUnitario, i.FatorConversao, i.QuantidadeNaLoja, i.CustoUnitarioLoja,
                        i.ProdutoId, p?.Codigo, p?.Nome, p?.Unidade, i.LoteCodigo, i.Validade);
                }).ToList()
                : null);
    }
}
