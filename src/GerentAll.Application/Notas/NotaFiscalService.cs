using System.Globalization;
using GerentAll.Application.Comum;
using GerentAll.Application.Compras;
using GerentAll.Application.Estoque;
using GerentAll.Application.Financeiro;
using GerentAll.Application.Fornecedores;
using GerentAll.Application.Lojas;
using GerentAll.Application.Produtos;
using GerentAll.Application.Relatorios;
using GerentAll.Domain.Entities;
using GerentAll.Domain.Enums;
using GerentAll.Domain.Estoque;
using GerentAll.Domain.Financeiro;
using GerentAll.Domain.Fiscal;
using GerentAll.Domain.Notas;
using GerentAll.Domain.Precos;
using GerentAll.Domain.ValueObjects;

namespace GerentAll.Application.Notas;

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
    TimeProvider relogio,
    IContaAPagarRepositorio contas,
    IDevolucaoRepositorio devolucoes,
    IPedidoDeCompraRepositorio pedidos)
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
                item.UnidadeComercial, item.QuantidadeComercial, item.ValorUnitario, Arredondar.Centavos(item.CustoTotal),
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
            assinatura, dtoFornecedor, avisos, itens,
            Parcelas(nfe).Select(p => new ParcelaDaNotaDto(p.Numero, p.Vencimento, p.Valor)).ToList(), nfe.Forma,
            fornecedor is null ? [] : await PedidosAbertos(fornecedor.Id, ct));
    }

    /// <summary>Os pedidos do fornecedor que esperam nota, com as contas já lançadas para eles.</summary>
    private async Task<List<PedidoAbertoDto>> PedidosAbertos(Guid fornecedorId, CancellationToken ct)
    {
        var lista = new List<PedidoAbertoDto>();
        foreach (var p in (await pedidos.AbertosAsync(fornecedorId, ct)).OrderByDescending(p => p.CriadoEm))
        {
            var doPedido = (await contas.DoPedidoAsync(p.Id, ct)).Where(c => c.NotaEntradaId is null).ToList();
            lista.Add(new PedidoAbertoDto(p.Id, p.Numero, p.Status, p.CriadoEm, p.ValorEstimado, doPedido.Count,
                doPedido.Sum(c => c.Valor)));
        }
        return lista;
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

        if (pedido.Itens.GroupBy(i => i.NumeroItem).FirstOrDefault(g => g.Count() > 1) is { } repetido)
            throw new ArgumentException($"O item {repetido.Key} veio mais de uma vez no pedido.", "itens");
        var decisoes = pedido.Itens.ToDictionary(i => i.NumeroItem);
        var produtosDaNota = new Dictionary<int, Produto>();
        var eansNovos = new HashSet<CodigoBarras>();
        foreach (var lido in nfe.Itens)
        {
            if (!decisoes.TryGetValue(lido.NumeroItem, out var decisao))
                throw new ArgumentException($"Falta dizer o que fazer com o item {lido.NumeroItem} ({lido.Descricao}).", "itens");

            var rastro = lido.Rastros.FirstOrDefault();
            var item = nota.AdicionarItem(new ItemDaNota(lido.NumeroItem, lido.CodigoFornecedor, lido.Descricao, lido.Gtin,
                lido.UnidadeComercial, lido.QuantidadeComercial, lido.ValorUnitario, rastro?.Lote, rastro?.Validade));
            item.DefinirRastros(lido.Rastros.Select(r => (r.Lote, r.Quantidade, r.Validade)));
            if (decisao.Ignorar)
                continue;

            var (produto, novo) = await ProdutoDoItem(decisao, lido, fornecedor, eansNovos, ct);
            item.Vincular(produto, decisao.Fator, lido.CustoTotal);
            // Produto novo nasce com o custo da nota; o que já existia, só se pediram.
            if ((novo || decisao.AtualizarCusto) && item.CustoUnitarioLoja is { } custo)
                produto.DefinirPrecos(Arredondar.Centavos(custo), produto.PrecoVenda);
            if (produto.FornecedorId is null)
                produto.DefinirFornecedor(fornecedor);
            // NCM, CEST, origem e tributação da nota, só no produto que ainda não tem NCM.
            produto.CompletarFiscalPelaNota(FiscalDoProduto.DaNotaDeCompra(
                lido.Ncm, lido.Cest, lido.Origem, lido.SituacaoIcms, lido.Cfop, lido.SituacaoPis));
            produtosDaNota[lido.NumeroItem] = produto;
        }

        // Nota de um pedido com contas: as contas do pedido passam para a nota, e as
        // parcelas do XML não viram conta (seria pagar duas vezes).
        var contasDoPedido = await ReceberPedido(pedido.PedidoCompraId, nota, fornecedor, ct);
        notas.Adicionar(nota);
        if (contasDoPedido.Count == 0)
            foreach (var (numero, vencimento, valor) in Parcelas(nfe))
                contas.Adicionar(new ContaAPagar(
                    $"NF-e {nfe.Numero} – {fornecedor.NomeFantasia ?? fornecedor.RazaoSocial}", vencimento, valor, usuarioId, agora,
                    fornecedor.Id, nota.Id, numero, nfe.Forma, criadaPelaNota: true));
        if (pedido.DarEntrada)
            await DarEntrada(nota, produtosDaNota, null, usuarioId, agora, ct);

        await notas.SalvarAsync(ct);
        return Dto(nota, fornecedor, produtosDaNota.Values, comItens: true);
    }

    /// <summary>Marca o pedido como recebido por esta nota e passa para ela as contas dele.</summary>
    private async Task<List<ContaAPagar>> ReceberPedido(Guid? pedidoId, NotaDeEntrada nota, Fornecedor fornecedor,
        CancellationToken ct)
    {
        if (pedidoId is not { } id)
            return [];
        var pedido = (await pedidos.BuscarAsync(id, ct))?.Pedido
                     ?? throw new ArgumentException("Pedido de compra não encontrado.", "pedidoCompraId");
        if (pedido.FornecedorId != fornecedor.Id)
            throw new ArgumentException($"O pedido nº {pedido.Numero} é de outro fornecedor.", "pedidoCompraId");
        pedido.Receber(nota.Id);
        var doPedido = (await contas.DoPedidoAsync(id, ct)).Where(c => c.NotaEntradaId is null).ToList();
        foreach (var conta in doPedido)
            conta.LigarANota(nota.Id, fornecedor.Id);
        return doPedido;
    }

    /// <summary>
    /// A mercadoria de uma nota importada chegou: dá entrada no estoque. Com
    /// as quantidades contadas, entra só o que chegou, e o que faltou dos itens
    /// ligados a produtos vira uma devolução que abate as contas da nota.
    /// </summary>
    public async Task<NotaDto> ReceberAsync(Guid id, ReceberNotaRequest? pedido, Guid usuarioId, CancellationToken ct)
    {
        var nota = await notas.BuscarAsync(id, ct) ?? throw new RecursoNaoEncontradoException("Nota não encontrada.");
        var agora = relogio.GetUtcNow().UtcDateTime;
        var vinculados = new Dictionary<int, Produto>();
        foreach (var item in nota.Itens.Where(i => i.ProdutoId is not null))
            vinculados[item.NumeroItem] = await produtos.BuscarAsync(item.ProdutoId!.Value, ct)
                ?? throw new ArgumentException($"O produto do item {item.NumeroItem} não existe mais.");

        var recebidos = Recebidos(nota, pedido?.Itens);
        await DarEntrada(nota, vinculados, recebidos, usuarioId, agora, ct);

        var devolucoesDaNota = new List<DevolucaoDto>();
        if (await GerarDevolucao(nota, recebidos, pedido?.MotivoDaDevolucao, usuarioId, agora, ct) is { } gerada)
            devolucoesDaNota.Add(gerada);
        await notas.SalvarAsync(ct);
        return Dto(nota, nota.Fornecedor, vinculados.Values, comItens: true) with { Devolucoes = devolucoesDaNota };
    }

    /// <summary>Quanto chegou de cada item, na unidade da loja (o que não veio na lista chegou inteiro).</summary>
    private static Dictionary<int, decimal> Recebidos(NotaDeEntrada nota, IReadOnlyList<ItemRecebido>? itens)
    {
        var recebidos = new Dictionary<int, decimal>();
        foreach (var r in itens ?? [])
        {
            var item = nota.Itens.FirstOrDefault(i => i.NumeroItem == r.NumeroItem)
                ?? throw new ArgumentException($"A nota não tem o item {r.NumeroItem}.", "itens");
            if (r.QuantidadeNaLoja < 0)
                throw new ArgumentException($"Quantidade recebida do item {r.NumeroItem} negativa.", "itens");
            if (!recebidos.TryAdd(r.NumeroItem, decimal.Round(r.QuantidadeNaLoja, 3)))
                throw new ArgumentException($"O item {r.NumeroItem} veio mais de uma vez.", "itens");
            // Sobrou: entra o da nota. A sobra se acerta pelo inventário (ela não foi faturada).
            if (recebidos[r.NumeroItem] > item.QuantidadeNaLoja)
                recebidos[r.NumeroItem] = item.QuantidadeNaLoja;
        }
        return recebidos;
    }

    /// <summary>
    /// O que faltou dos itens ligados a produtos vira devolução, pelo custo da
    /// nota, e abate as contas da nota (primeiro a que vence antes).
    /// </summary>
    private async Task<DevolucaoDto?> GerarDevolucao(NotaDeEntrada nota, Dictionary<int, decimal> recebidos, string? motivo,
        Guid usuarioId, DateTime agora, CancellationToken ct)
    {
        var faltas = nota.Itens
            .Where(i => i.ProdutoId is not null && recebidos.TryGetValue(i.NumeroItem, out var q) && q < i.QuantidadeNaLoja)
            .Select(i => (Item: i, Falta: i.QuantidadeNaLoja - recebidos[i.NumeroItem]))
            .ToList();
        if (faltas.Count == 0)
            return null;

        var devolucao = new Devolucao(nota, motivo, usuarioId, agora);
        foreach (var (item, falta) in faltas)
            devolucao.AdicionarItem(item, falta);
        devolucoes.Adicionar(devolucao);

        var hoje = relogio.Hoje();
        var restante = devolucao.ValorTotal;
        foreach (var conta in (await contas.DaNotaAsync(nota.Id, ct)).Where(c => !c.Quitada).OrderBy(c => c.Vencimento))
        {
            if (restante <= 0)
                break;
            if (conta.Abater(devolucao.Id, restante, hoje, usuarioId, agora) is { } abatimento)
                restante -= abatimento.Valor;
        }

        return DevolucaoService.Dto(new DevolucaoCompleta(devolucao, nota, nota.Fornecedor!),
            devolucao.ValorTotal - restante, comItens: true);
    }

    /// <summary>
    /// As parcelas da nota (grupo cobr). Sem parcela, a nota vira uma conta só,
    /// do valor total, vencendo na emissão; a não ser que a nota diga "sem
    /// pagamento" (tPag 90: bonificação, remessa). Parcela sem data vence na emissão.
    /// </summary>
    private static IEnumerable<(string? Numero, DateOnly Vencimento, decimal Valor)> Parcelas(NfeLida nfe)
    {
        var emissao = DateOnly.FromDateTime(nfe.Emissao);
        if (nfe.Parcelas.Count == 0)
            return nfe.ValorTotal > 0 && !nfe.SemPagamento ? [(null, emissao, decimal.Round(nfe.ValorTotal, 2))] : [];
        return nfe.Parcelas.Select(p => (p.Numero, p.Vencimento ?? emissao, decimal.Round(p.Valor, 2)));
    }

    public async Task<List<NotaDto>> ListarAsync(StatusDaNota? status, CancellationToken ct, Guid? fornecedorId = null) =>
        (await notas.ListarAsync(status, ct, fornecedorId))
            .Select(r => Dto(r.Nota, r.Nota.Fornecedor, [], comItens: false, quantidadeDeItens: r.QuantidadeDeItens)).ToList();

    public async Task<NotaDto> BuscarAsync(Guid id, CancellationToken ct)
    {
        return await ComDevolucoes(await BuscarSemDevolucoesAsync(id, ct), ct);
    }

    private async Task<NotaDto> ComDevolucoes(NotaDto nota, CancellationToken ct)
    {
        var lista = await devolucoes.ListarAsync(null, nota.Id, ct);
        if (lista.Count == 0)
            return nota with { Devolucoes = [] };
        var pagamentos = (await contas.DaNotaAsync(nota.Id, ct)).SelectMany(c => c.Pagamentos).ToList();
        return nota with
        {
            Devolucoes = lista.Select(d => DevolucaoService.Dto(d,
                pagamentos.Where(p => p.DevolucaoId == d.Devolucao.Id).Sum(p => p.Valor), comItens: true)).ToList(),
        };
    }

    private async Task<NotaDto> BuscarSemDevolucoesAsync(Guid id, CancellationToken ct)
    {
        var nota = await notas.BuscarAsync(id, ct) ?? throw new RecursoNaoEncontradoException("Nota não encontrada.");
        var lista = new List<Produto>();
        foreach (var pid in nota.Itens.Where(i => i.ProdutoId is not null).Select(i => i.ProdutoId!.Value).Distinct())
            if (await produtos.BuscarAsync(pid, ct) is { } p)
                lista.Add(p);
        return Dto(nota, nota.Fornecedor, lista, comItens: true);
    }

    // -----------------------------------------------------------------

    /// <param name="recebidos">Quanto chegou de cada item, na unidade da loja; null ou item fora dele = tudo.</param>
    private async Task DarEntrada(NotaDeEntrada nota, Dictionary<int, Produto> produtosDaNota,
        IReadOnlyDictionary<int, decimal>? recebidos, Guid usuarioId, DateTime agora, CancellationToken ct)
    {
        nota.Receber(usuarioId, agora);
        foreach (var item in nota.Itens.Where(i => i.ProdutoId is not null))
        {
            var produto = produtosDaNota[item.NumeroItem];
            var restante = recebidos?.GetValueOrDefault(item.NumeroItem, item.QuantidadeNaLoja) ?? item.QuantidadeNaLoja;
            if (restante <= 0)
                continue;
            // Vários lotes no mesmo item (rastro): uma entrada para cada um. Se faltou,
            // o que chegou vai enchendo os lotes na ordem da nota.
            foreach (var r in item.Rastros)
            {
                var quantidade = Math.Min(item.NaLoja(r.Quantidade), restante);
                if (quantidade <= 0)
                    break;
                restante -= quantidade;
                var lote = await estoque.LoteParaEntradaAsync(produto.Id, r.Lote, r.Validade, ct);
                estoque.Adicionar(MovimentacaoDeEstoque.Entrada(produto, quantidade, item.CustoUnitarioLoja,
                    usuarioId, agora, lote, nota.Id));
            }
            if (item.Rastros.Count > 0)
                continue;
            var unico = await estoque.LoteParaEntradaAsync(produto.Id, item.LoteCodigo, item.Validade, ct);
            estoque.Adicionar(MovimentacaoDeEstoque.Entrada(produto, restante, item.CustoUnitarioLoja,
                usuarioId, agora, unico, nota.Id));
        }
    }

    /// <param name="eansNovos">
    /// Códigos de barras dos produtos novos desta nota: o banco ainda não os
    /// vê, e o mesmo EAN em duas linhas fica só no primeiro produto.
    /// </param>
    private async Task<(Produto Produto, bool Novo)> ProdutoDoItem(ItemParaImportar decisao, ItemLido lido,
        Fornecedor fornecedor, HashSet<CodigoBarras> eansNovos, CancellationToken ct)
    {
        if (decisao.ProdutoId is { } id)
            return (await produtos.BuscarAsync(id, ct)
                ?? throw new ArgumentException($"O produto escolhido para o item {lido.NumeroItem} não existe.", "itens"), false);

        if (decisao.NovoProduto is not { } novo)
            throw new ArgumentException($"Escolha um produto para o item {lido.NumeroItem} ou marque para ignorar.", "itens");

        CodigoBarras? ean = null;
        if (novo.UsarCodigoDeBarras && CodigoBarras.TentarCriar(lido.Gtin, out var lidoEan)
            && !eansNovos.Contains(lidoEan)
            && !await produtos.CodigoBarrasEmUsoAsync(lidoEan, null, ct))
        {
            ean = lidoEan;
            eansNovos.Add(lidoEan);
        }

        // O custo vem do item da nota, depois de ligar (ImportarAsync).
        if (novo.Unidade is { Ativa: false })
            throw new ArgumentException($"A unidade {novo.Unidade.Sigla} está desativada.", "unidade");
        var produto = new Produto(novo.Nome, novo.Unidade, 0, novo.PrecoVenda, ean);
        produto.DefinirFornecedor(fornecedor);
        produtos.Adicionar(produto);
        return (produto, true);
    }

    private async Task<(ProdutoSugeridoDto?, decimal)> Sugerir(ItemLido item, Fornecedor? fornecedor, CancellationToken ct)
    {
        var fator = FatorPelaUnidadeTributavel(item);

        if (fornecedor is not null
            && await notas.UltimoVinculoAsync(fornecedor.Id, item.CodigoFornecedor, ct) is { } anterior
            && await produtos.BuscarAsync(anterior.ProdutoId, ct) is { } jaUsado)
        {
            // O fator da última nota só vale se ele vendeu na mesma unidade (CX, FD...).
            var mesmaUnidade = string.Equals(anterior.UnidadeComercial, ItemDaNota.CortarUnidade(item.UnidadeComercial),
                StringComparison.OrdinalIgnoreCase);
            return (Sugerido(jaUsado, "Nota anterior deste fornecedor"), mesmaUnidade ? anterior.Fator : fator);
        }

        if (CodigoBarras.TentarCriar(item.Gtin, out var ean) && await produtos.BuscarPorCodigoBarrasAsync(ean, ct) is { } pelaBarra)
            return (Sugerido(pelaBarra, "Código de barras"), fator);
        return (null, fator);
    }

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
        return documento is null ? null : await fornecedores.BuscarPorDocumentoAsync(documento, ct);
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
                $"A nota foi emitida para o documento {dest}, que não é o CNPJ da empresa.", NivelDoAviso.Alerta));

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

    private static NotaDto Dto(NotaDeEntrada n, Fornecedor? f, IEnumerable<Produto> produtosDaNota, bool comItens,
        int? quantidadeDeItens = null)
    {
        var porId = produtosDaNota.GroupBy(p => p.Id).ToDictionary(g => g.Key, g => g.First());
        return new NotaDto(n.Id, n.ChaveAcesso.Valor, n.Numero, n.Serie, n.DataEmissao, n.ValorTotal, n.Status,
            n.FornecedorId, f?.Codigo, f?.NomeFantasia ?? f?.RazaoSocial, n.ImportadaEm, n.RecebidaEm, quantidadeDeItens ?? n.Itens.Count,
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
