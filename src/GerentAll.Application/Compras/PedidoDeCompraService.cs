using GerentAll.Application.Comum;
using GerentAll.Application.Estoque;
using GerentAll.Application.Financeiro;
using GerentAll.Application.Fornecedores;
using GerentAll.Application.Relatorios;
using GerentAll.Domain.Compras;
using GerentAll.Domain.Entities;

namespace GerentAll.Application.Compras;

/// <summary>
/// Pedidos de compra ao fornecedor. Os itens só vêm da tabela dele, com o
/// preço da última compra como referência (o fornecedor pode ter mudado o
/// preço). Contas lançadas para o pedido passam para a nota quando ela é
/// importada (ver NotaFiscalService).
/// </summary>
public class PedidoDeCompraService(
    IPedidoDeCompraRepositorio pedidos,
    IFornecedorRepositorio fornecedores,
    IEstoqueRepositorio estoque,
    IContaAPagarRepositorio contas,
    TimeProvider relogio)
{
    public async Task<List<PedidoDto>> ListarAsync(StatusDoPedido? status, Guid? fornecedorId, CancellationToken ct) =>
        (await pedidos.ListarAsync(status, fornecedorId, ct)).Select(p => Dto(p, null, null)).ToList();

    public async Task<PedidoDto> BuscarAsync(Guid id, CancellationToken ct)
    {
        var completo = await Achar(id, ct);
        return await Detalhe(completo, ct);
    }

    /// <summary>A tabela do fornecedor: o que dá para pedir dele.</summary>
    public async Task<List<ItemDoCatalogoDto>> CatalogoAsync(Guid fornecedorId, CancellationToken ct)
    {
        var fornecedor = await fornecedores.BuscarAsync(fornecedorId, ct)
                         ?? throw new RecursoNaoEncontradoException("Fornecedor não encontrado.");
        return (await Catalogo(fornecedor.Id, ct)).Values.OrderBy(i => i.ProdutoNome, StringComparer.CurrentCultureIgnoreCase).ToList();
    }

    public async Task<PedidoDto> CriarAsync(SalvarPedidoRequest dados, Guid usuarioId, CancellationToken ct)
    {
        var fornecedor = await fornecedores.BuscarAsync(dados.FornecedorId, ct)
                         ?? throw new ArgumentException("Fornecedor não encontrado.", "fornecedorId");
        if (!fornecedor.Ativo)
            throw new ArgumentException("Este fornecedor está desativado: ative o cadastro para fazer pedido.", "fornecedorId");
        var pedido = new PedidoDeCompra(fornecedor.Id, usuarioId, relogio.GetUtcNow().UtcDateTime);
        pedido.Alterar(dados.PrevisaoEntrega, dados.Observacao);
        pedido.DefinirItens(await Itens(pedido, dados.Itens, ct));
        pedidos.Adicionar(pedido);
        await pedidos.SalvarAsync(ct);
        return await Detalhe(new PedidoCompleto(pedido, fornecedor, null), ct);
    }

    public async Task<PedidoDto> AlterarAsync(Guid id, SalvarPedidoRequest dados, CancellationToken ct)
    {
        var completo = await Achar(id, ct);
        if (dados.FornecedorId != completo.Pedido.FornecedorId)
            throw new ArgumentException("O fornecedor do pedido não muda: faça outro pedido.", "fornecedorId");
        completo.Pedido.Alterar(dados.PrevisaoEntrega, dados.Observacao);
        completo.Pedido.DefinirItens(await Itens(completo.Pedido, dados.Itens, ct));
        await pedidos.SalvarAsync(ct);
        return await Detalhe(completo, ct);
    }

    public async Task<PedidoDto> MarcarComoEnviadoAsync(Guid id, CancellationToken ct)
    {
        var completo = await Achar(id, ct);
        completo.Pedido.MarcarComoEnviado(relogio.GetUtcNow().UtcDateTime);
        await pedidos.SalvarAsync(ct);
        return await Detalhe(completo, ct);
    }

    /// <summary>Não cancela com conta a pagar do pedido que ainda não foi para uma nota.</summary>
    public async Task<PedidoDto> CancelarAsync(Guid id, CancellationToken ct)
    {
        var completo = await Achar(id, ct);
        await GarantirSemContasPendentes(completo.Pedido, "cancelar", ct);
        completo.Pedido.Cancelar();
        await pedidos.SalvarAsync(ct);
        return await Detalhe(completo, ct);
    }

    /// <summary>Só o rascunho sem conta: o que já foi para o fornecedor é cancelado, não apagado.</summary>
    public async Task ExcluirAsync(Guid id, CancellationToken ct)
    {
        var completo = await Achar(id, ct);
        if (completo.Pedido.Status != StatusDoPedido.Rascunho)
            throw new ConflitoException("Só o pedido em rascunho é excluído. Este já foi enviado: cancele em vez de excluir.");
        if ((await contas.DoPedidoAsync(id, ct)).Count > 0)
            throw new ConflitoException("O pedido tem contas a pagar: exclua as contas antes.");
        pedidos.Remover(completo.Pedido);
        await pedidos.SalvarAsync(ct);
    }

    private async Task GarantirSemContasPendentes(PedidoDeCompra pedido, string acao, CancellationToken ct)
    {
        if ((await contas.DoPedidoAsync(pedido.Id, ct)).Any(c => c.NotaEntradaId is null))
            throw new ConflitoException($"O pedido tem contas a pagar: exclua as contas (ou ligue a uma nota) antes de {acao}.");
    }

    /// <summary>
    /// Monta os itens pela tabela do fornecedor. O item que já estava no pedido
    /// guarda a unidade e o fator de quando entrou (a quantidade foi pensada nela).
    /// </summary>
    private async Task<List<ItemDoPedido>> Itens(PedidoDeCompra pedido, IReadOnlyList<ItemPedidoRequest>? pedidosDeItem,
        CancellationToken ct)
    {
        var catalogo = await Catalogo(pedido.FornecedorId, ct);
        var atuais = pedido.Itens.ToDictionary(i => i.ProdutoId);
        var itens = new List<ItemDoPedido>();
        foreach (var item in pedidosDeItem ?? [])
        {
            if (atuais.TryGetValue(item.ProdutoId, out var atual))
                itens.Add(new ItemDoPedido(atual.ProdutoId, atual.Descricao, atual.CodigoFornecedor, atual.Unidade, atual.Fator,
                    item.Quantidade, item.PrecoEstimado ?? atual.PrecoEstimado));
            else if (catalogo.TryGetValue(item.ProdutoId, out var c))
                itens.Add(new ItemDoPedido(c.ProdutoId, c.Descricao, c.CodigoFornecedor, c.Unidade, c.Fator,
                    item.Quantidade, item.PrecoEstimado ?? c.PrecoReferencia));
            else
                throw new ArgumentException("Um dos produtos não está na tabela deste fornecedor (nem comprado dele, " +
                                            "nem com ele de fornecedor principal).", "itens");
        }
        return itens;
    }

    private async Task<Dictionary<Guid, ItemDoCatalogoDto>> Catalogo(Guid fornecedorId, CancellationToken ct)
    {
        var compras = (await pedidos.UltimasComprasAsync(fornecedorId, ct)).ToDictionary(c => c.ProdutoId);
        var produtos = (await pedidos.ProdutosAsync(compras.Keys, fornecedorId, ct)).Where(p => p.Ativo && !p.EhServico).ToList();   // serviço não se compra
        var saldos = await estoque.SaldosAsync(produtos.Select(p => p.Id).ToList(), ct);

        var catalogo = new Dictionary<Guid, ItemDoCatalogoDto>();
        foreach (var p in produtos)
        {
            compras.TryGetValue(p.Id, out var compra);
            var fator = compra?.Fator ?? 1m;
            var saldo = saldos.GetValueOrDefault(p.Id);
            decimal? sugestao = p.EstoqueMinimo > 0 && saldo < p.EstoqueMinimo
                ? Math.Max(1, Math.Ceiling((p.EstoqueMinimo - saldo) / fator))
                : null;
            catalogo[p.Id] = new ItemDoCatalogoDto(p.Id, p.Codigo, p.Nome, p.Unidade,
                compra?.Descricao ?? p.Nome, compra?.CodigoFornecedor, compra?.Unidade, fator,
                compra?.ValorUnitario, compra is null ? null : DateOnly.FromDateTime(compra.Emissao),
                compra?.ValorUnitario ?? decimal.Round(p.PrecoCusto * fator, 4),
                saldo, p.EstoqueMinimo, sugestao);
        }
        return catalogo;
    }

    private async Task<PedidoCompleto> Achar(Guid id, CancellationToken ct) =>
        await pedidos.BuscarAsync(id, ct) ?? throw new RecursoNaoEncontradoException("Pedido não encontrado.");

    private async Task<PedidoDto> Detalhe(PedidoCompleto completo, CancellationToken ct)
    {
        var p = completo.Pedido;
        var produtos = (await pedidos.ProdutosAsync(p.Itens.Select(i => i.ProdutoId).ToList(), null, ct))
            .ToDictionary(x => x.Id);
        var hoje = relogio.Hoje();
        var contasDoPedido = (await contas.ListarAsync(null, null, null, null, comSaldo: null, ct, pedidoCompraId: p.Id))
            .OrderBy(c => c.Conta.Vencimento)
            .Select(c => ContaAPagarService.Dto(c, hoje, comPagamentos: false))
            .ToList();
        return Dto(completo, produtos, contasDoPedido);
    }

    private static PedidoDto Dto(PedidoCompleto completo, IReadOnlyDictionary<Guid, Produto>? produtos,
        IReadOnlyList<Financeiro.ContaAPagarDto>? contasDoPedido)
    {
        var (p, f) = (completo.Pedido, completo.Fornecedor);
        return new PedidoDto(p.Id, p.Numero, f.Id, f.NomeFantasia ?? f.RazaoSocial, f.DocumentoFormatado, f.Telefone, f.Email,
            p.Status, p.PrevisaoEntrega, p.Observacao, p.NotaEntradaId, completo.NotaNumero, p.CriadoEm, p.EnviadoEm,
            p.Itens.Count, p.ValorEstimado,
            produtos is null
                ? null
                : p.Itens.Select(i =>
                {
                    var produto = produtos.GetValueOrDefault(i.ProdutoId);
                    return new ItemDoPedidoDto(i.Id, i.ProdutoId, produto?.Codigo, produto?.Nome, i.Descricao, i.CodigoFornecedor,
                        i.Unidade, produto?.Unidade, i.Fator, i.Quantidade, i.QuantidadeNaLoja, i.PrecoEstimado, i.ValorEstimado);
                }).ToList(),
            contasDoPedido);
    }
}
