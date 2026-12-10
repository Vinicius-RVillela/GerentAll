using Mercadinho.Application.Comum;
using Mercadinho.Application.Compras;
using Mercadinho.Application.Fornecedores;
using Mercadinho.Application.Notas;
using Mercadinho.Application.Relatorios;
using Mercadinho.Domain.Financeiro;

namespace Mercadinho.Application.Financeiro;

/// <summary>
/// Contas a pagar: as parcelas que vêm na nota (criadas na importação) e as
/// lançadas à mão. Pagamento pode ser parcial; devolução ao fornecedor abate
/// a conta da nota sozinha (ver DevolucaoService).
/// </summary>
public class ContaAPagarService(
    IContaAPagarRepositorio contas,
    IFornecedorRepositorio fornecedores,
    INotaRepositorio notas,
    IPedidoDeCompraRepositorio pedidos,
    TimeProvider relogio)
{
    public const int Proximas = 6;

    public async Task<List<ContaAPagarDto>> ListarAsync(FiltroDeContas filtro, CancellationToken ct)
    {
        var hoje = relogio.Hoje();
        var lista = await contas.ListarAsync(filtro.VencimentoDe, filtro.VencimentoAte, filtro.FornecedorId,
            filtro.NotaEntradaId, comSaldo: filtro.Situacao switch
            {
                FiltroDeSituacao.EmAberto or FiltroDeSituacao.Vencidas => true,
                FiltroDeSituacao.Pagas => false,
                _ => null,
            }, ct, filtro.PedidoCompraId);

        var busca = filtro.Busca?.Trim();
        return lista
            .Where(c => filtro.Situacao switch
            {
                FiltroDeSituacao.EmAberto => !c.Conta.Quitada,
                FiltroDeSituacao.Vencidas => c.Conta.Situacao(hoje) == SituacaoDaConta.Vencida,
                FiltroDeSituacao.Pagas => c.Conta.Quitada,
                _ => true,
            })
            .Where(c => string.IsNullOrEmpty(busca)
                        || c.Conta.Descricao.Contains(busca, StringComparison.CurrentCultureIgnoreCase)
                        || (c.Fornecedor?.Contains(busca, StringComparison.CurrentCultureIgnoreCase) ?? false)
                        || c.NotaNumero?.ToString() == busca
                        || c.PedidoNumero?.ToString() == busca)
            // Pagas: a mais recente primeiro; as outras: a que vence primeiro.
            .OrderBy(c => filtro.Situacao == FiltroDeSituacao.Pagas ? -c.Conta.Vencimento.DayNumber : c.Conta.Vencimento.DayNumber)
            .ThenBy(c => c.Conta.Parcela)
            .Select(c => Dto(c, hoje, comPagamentos: false))
            .ToList();
    }

    public async Task<ContaAPagarDto> BuscarAsync(Guid id, CancellationToken ct) =>
        Dto(await Achar(id, ct), relogio.Hoje(), comPagamentos: true);

    public async Task<ResumoDeContasDto> ResumoAsync(CancellationToken ct)
    {
        var hoje = relogio.Hoje();
        var abertas = (await contas.ListarAsync(null, null, null, null, comSaldo: true, ct))
            .Where(c => !c.Conta.Quitada).ToList();
        TotalDeContasDto Total(IEnumerable<ContaResumida> l) =>
            new(l.Count(), l.Sum(c => c.Conta.Saldo));

        return new ResumoDeContasDto(
            Total(abertas.Where(c => c.Conta.Vencimento < hoje)),
            Total(abertas.Where(c => c.Conta.Vencimento == hoje)),
            Total(abertas.Where(c => c.Conta.Vencimento > hoje && c.Conta.Vencimento <= hoje.AddDays(7))),
            Total(abertas),
            abertas.OrderBy(c => c.Conta.Vencimento).Take(Proximas).Select(c => Dto(c, hoje, comPagamentos: false)).ToList());
    }

    /// <summary>
    /// Conta à mão, para um pedido em aberto ou ligada a uma nota já importada.
    /// No pedido e na nota, o fornecedor é o deles.
    /// </summary>
    public async Task<ContaAPagarDto> CriarAsync(SalvarContaRequest dados, Guid usuarioId, CancellationToken ct)
    {
        var fornecedorId = (await Fornecedor(dados.FornecedorId, ct))?.Id;
        if (dados.PedidoCompraId is { } pedidoId)
        {
            if (dados.NotaEntradaId is not null)
                throw new ArgumentException("Lance a conta no pedido ou na nota, não nos dois.", "pedidoCompraId");
            var pedido = (await pedidos.BuscarAsync(pedidoId, ct))?.Pedido
                         ?? throw new ArgumentException("Pedido de compra não encontrado.", "pedidoCompraId");
            if (!pedido.Aberto)
                throw new ArgumentException(pedido.NotaEntradaId is null
                    ? $"O pedido nº {pedido.Numero} foi cancelado: não recebe conta."
                    : $"O pedido nº {pedido.Numero} já recebeu a nota: lance a conta na nota.", "pedidoCompraId");
            fornecedorId = DoMesmoFornecedor(fornecedorId, pedido.FornecedorId, "O pedido");
        }
        if (dados.NotaEntradaId is { } notaId)
            fornecedorId = DoMesmoFornecedor(fornecedorId, (await Nota(notaId, ct)).FornecedorId, "A nota");

        var conta = new ContaAPagar(dados.Descricao, dados.Vencimento, dados.Valor, usuarioId, relogio.GetUtcNow().UtcDateTime,
            fornecedorId, dados.NotaEntradaId, dados.Parcela, dados.Forma, dados.CodigoPagamento, dados.Observacao,
            dados.PedidoCompraId);
        contas.Adicionar(conta);
        await contas.SalvarAsync(ct);
        return await BuscarAsync(conta.Id, ct);
    }

    public async Task<ContaAPagarDto> AlterarAsync(Guid id, SalvarContaRequest dados, CancellationToken ct)
    {
        var atual = await Achar(id, ct);
        var conta = atual.Conta;
        if (dados.PedidoCompraId is { } pedidoId && pedidoId != conta.PedidoCompraId)
            throw new ArgumentException("O pedido de uma conta não muda depois de lançada.", "pedidoCompraId");

        // A parcela criada pela nota fica com a nota e o fornecedor dela.
        if (!conta.CriadaPelaNota)
        {
            if (dados.FornecedorId != conta.FornecedorId)
            {
                if (conta.FornecedorId is not null || dados.FornecedorId is null)
                    throw new ArgumentException("O fornecedor de uma conta não muda depois de lançada: exclua e lance de novo.",
                        "fornecedorId");
                conta.DefinirFornecedor((await Fornecedor(dados.FornecedorId, ct))!.Id);
            }
            if (dados.NotaEntradaId != conta.NotaEntradaId)
            {
                if (dados.NotaEntradaId is { } notaId)
                    conta.LigarANota(notaId, (await Nota(notaId, ct)).FornecedorId);
                else
                    conta.DesligarDaNota();
            }
        }
        conta.Alterar(dados.Descricao, dados.Vencimento, dados.Valor, dados.Parcela, dados.Forma,
            dados.CodigoPagamento, dados.Observacao);
        await contas.SalvarAsync(ct);
        return await BuscarAsync(id, ct);
    }

    private static Guid DoMesmoFornecedor(Guid? escolhido, Guid doDocumento, string documento) =>
        escolhido is { } id && id != doDocumento
            ? throw new ArgumentException($"{documento} é de outro fornecedor.", "fornecedorId")
            : doDocumento;

    private async Task<Domain.Notas.NotaDeEntrada> Nota(Guid id, CancellationToken ct) =>
        await notas.BuscarAsync(id, ct) ?? throw new ArgumentException("Nota não encontrada.", "notaEntradaId");

    /// <summary>Só conta sem nenhum pagamento: depois de pagar, desfaça os pagamentos primeiro.</summary>
    public async Task ExcluirAsync(Guid id, CancellationToken ct)
    {
        var atual = await Achar(id, ct);
        if (atual.Conta.Pagamentos.Count > 0)
            throw new ConflitoException("Esta conta tem pagamentos: desfaça os pagamentos antes de excluir.");
        contas.Remover(atual.Conta);
        await contas.SalvarAsync(ct);
    }

    public async Task<ContaAPagarDto> PagarAsync(Guid id, PagarContaRequest dados, Guid usuarioId, CancellationToken ct)
    {
        var hoje = relogio.Hoje();
        if (dados.PagoEm > hoje)
            throw new ArgumentException("A data do pagamento não pode ser depois de hoje.", "pagoEm");
        if (dados.PagoEm < hoje.AddYears(-10))
            throw new ArgumentException("Data do pagamento antiga demais: confira o ano.", "pagoEm");
        var atual = await Achar(id, ct);
        atual.Conta.Pagar(dados.PagoEm, dados.Valor, dados.Juros, dados.Forma, dados.Observacao, usuarioId,
            relogio.GetUtcNow().UtcDateTime);
        await contas.SalvarAsync(ct);
        return Dto(atual, hoje, comPagamentos: true);
    }

    public async Task<ContaAPagarDto> DesfazerPagamentoAsync(Guid id, long pagamentoId, CancellationToken ct)
    {
        var atual = await Achar(id, ct);
        atual.Conta.DesfazerPagamento(pagamentoId);
        await contas.SalvarAsync(ct);
        return Dto(atual, relogio.Hoje(), comPagamentos: true);
    }

    private async Task<ContaResumida> Achar(Guid id, CancellationToken ct) =>
        await contas.BuscarAsync(id, ct) ?? throw new RecursoNaoEncontradoException("Conta não encontrada.");

    private async Task<Domain.Entities.Fornecedor?> Fornecedor(Guid? id, CancellationToken ct) =>
        id is { } fid
            ? await fornecedores.BuscarAsync(fid, ct) ?? throw new ArgumentException("Fornecedor não encontrado.", "fornecedorId")
            : null;

    public static ContaAPagarDto Dto(ContaResumida r, DateOnly hoje, bool comPagamentos)
    {
        var c = r.Conta;
        return new ContaAPagarDto(c.Id, c.Descricao, c.FornecedorId, r.Fornecedor, c.NotaEntradaId, r.NotaNumero, c.Parcela,
            c.Vencimento, c.Valor, c.TotalPago, c.Pagamentos.Sum(p => p.Juros), c.Saldo, c.Situacao(hoje),
            c.Vencimento.DayNumber - hoje.DayNumber, c.Forma, c.CodigoPagamento, c.Observacao, c.CriadaEm,
            comPagamentos
                ? c.Pagamentos.OrderBy(p => p.PagoEm).ThenBy(p => p.RegistradoEm)
                    .Select(p => new PagamentoDaContaDto(p.Id, p.PagoEm, p.Valor, p.Juros, p.Forma, p.DevolucaoId,
                        p.Observacao, p.RegistradoEm)).ToList()
                : null,
            c.PedidoCompraId, r.PedidoNumero, c.CriadaPelaNota);
    }
}
