using Mercadinho.Api.Tests.Notas;
using Mercadinho.Application.Financeiro;
using Mercadinho.Application.Fornecedores;
using Mercadinho.Application.Notas;
using Mercadinho.Domain.Financeiro;
using Mercadinho.Domain.Notas;

namespace Mercadinho.Api.Tests.Financeiro;

/// <summary>Contas a pagar em memória. Ao salvar, numera os pagamentos novos como o AUTO_INCREMENT do banco.</summary>
public class ContaAPagarRepositorioEmMemoria(NotaRepositorioEmMemoria? notas = null, IFornecedorRepositorio? fornecedores = null)
    : IContaAPagarRepositorio
{
    /// <summary>Para o número do pedido na lista (quem usa pedidos liga depois de criar).</summary>
    public Compras.PedidoDeCompraRepositorioEmMemoria? Pedidos { get; set; }

    public readonly List<ContaAPagar> Contas = [];
    private long _proximoPagamento = 1;

    private async Task<ContaResumida> Resumida(ContaAPagar c, CancellationToken ct)
    {
        var nota = notas?.Notas.FirstOrDefault(n => n.Id == c.NotaEntradaId);
        var fornecedor = c.FornecedorId is { } fid && fornecedores is not null ? await fornecedores.BuscarAsync(fid, ct) : null;
        var pedido = Pedidos?.Pedidos.FirstOrDefault(p => p.Id == c.PedidoCompraId);
        return new ContaResumida(c, fornecedor?.NomeFantasia ?? fornecedor?.RazaoSocial, nota?.Numero, pedido?.Numero);
    }

    public async Task<ContaResumida?> BuscarAsync(Guid id, CancellationToken ct) =>
        Contas.FirstOrDefault(c => c.Id == id) is { } c ? await Resumida(c, ct) : null;

    public async Task<List<ContaResumida>> ListarAsync(DateOnly? vencimentoDe, DateOnly? vencimentoAte, Guid? fornecedorId,
        Guid? notaEntradaId, bool? comSaldo, CancellationToken ct, Guid? pedidoCompraId = null)
    {
        var lista = new List<ContaResumida>();
        foreach (var c in Contas.Where(c => (vencimentoDe is null || c.Vencimento >= vencimentoDe)
                                            && (vencimentoAte is null || c.Vencimento <= vencimentoAte)
                                            && (fornecedorId is null || c.FornecedorId == fornecedorId)
                                            && (notaEntradaId is null || c.NotaEntradaId == notaEntradaId)
                                            && (pedidoCompraId is null || c.PedidoCompraId == pedidoCompraId)
                                            && (comSaldo is null || comSaldo == !c.Quitada))
                     .OrderBy(c => c.Vencimento))
            lista.Add(await Resumida(c, ct));
        return lista;
    }

    public Task<List<ContaAPagar>> DaNotaAsync(Guid notaEntradaId, CancellationToken ct) =>
        Task.FromResult(Contas.Where(c => c.NotaEntradaId == notaEntradaId).ToList());

    public Task<List<ContaAPagar>> DoPedidoAsync(Guid pedidoCompraId, CancellationToken ct) =>
        Task.FromResult(Contas.Where(c => c.PedidoCompraId == pedidoCompraId).ToList());

    public void Adicionar(ContaAPagar conta) => Contas.Add(conta);

    public void Remover(ContaAPagar conta) => Contas.Remove(conta);

    public Task SalvarAsync(CancellationToken ct)
    {
        var id = typeof(PagamentoDaConta).GetProperty(nameof(PagamentoDaConta.Id))!;
        foreach (var p in Contas.SelectMany(c => c.Pagamentos).Where(p => p.Id == 0))
            id.SetValue(p, _proximoPagamento++);
        return Task.CompletedTask;
    }
}

public class DevolucaoRepositorioEmMemoria(NotaRepositorioEmMemoria notas) : IDevolucaoRepositorio
{
    public readonly List<Devolucao> Devolucoes = [];

    private DevolucaoCompleta Completa(Devolucao d)
    {
        var nota = notas.Notas.First(n => n.Id == d.NotaEntradaId);
        return new DevolucaoCompleta(d, nota, nota.Fornecedor!);
    }

    public Task<DevolucaoCompleta?> BuscarAsync(Guid id, CancellationToken ct) =>
        Task.FromResult(Devolucoes.FirstOrDefault(d => d.Id == id) is { } d ? Completa(d) : null);

    public Task<List<DevolucaoCompleta>> ListarAsync(StatusDaDevolucao? status, Guid? notaEntradaId, CancellationToken ct) =>
        Task.FromResult(Devolucoes
            .Where(d => (status is null || d.Status == status) && (notaEntradaId is null || d.NotaEntradaId == notaEntradaId))
            .OrderByDescending(d => d.CriadaEm).Select(Completa).ToList());

    public void Adicionar(Devolucao devolucao) => Devolucoes.Add(devolucao);

    public Task SalvarAsync(CancellationToken ct) => Task.CompletedTask;
}
