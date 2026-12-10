using Mercadinho.Application.Notas;
using Mercadinho.Domain.Notas;

namespace Mercadinho.Api.Tests.Notas;

public class NotaRepositorioEmMemoria : INotaRepositorio
{
    public readonly List<NotaDeEntrada> Notas = [];

    public Task<NotaDeEntrada?> BuscarPorChaveAsync(string chave, CancellationToken ct) =>
        Task.FromResult(Notas.FirstOrDefault(n => n.ChaveAcesso.Valor == chave));

    public Task<NotaDeEntrada?> BuscarAsync(Guid id, CancellationToken ct) =>
        Task.FromResult(Notas.FirstOrDefault(n => n.Id == id));

    public Task<List<NotaResumida>> ListarAsync(StatusDaNota? status, CancellationToken ct, Guid? fornecedorId = null) =>
        Task.FromResult(Notas.Where(n => (status is null || n.Status == status) && (fornecedorId is null || n.FornecedorId == fornecedorId))
            .Select(n => new NotaResumida(n, n.Itens.Count)).ToList());

    public Task<VinculoAnterior?> UltimoVinculoAsync(Guid fornecedorId, string codigoFornecedor, CancellationToken ct)
    {
        var item = Notas.Where(n => n.FornecedorId == fornecedorId)
            .OrderByDescending(n => n.ImportadaEm)
            .SelectMany(n => n.Itens)
            .FirstOrDefault(i => i.CodigoFornecedor == codigoFornecedor && i.ProdutoId is not null);
        return Task.FromResult(item is null ? null : new VinculoAnterior(item.ProdutoId!.Value, item.FatorConversao, item.UnidadeComercial));
    }

    public void Adicionar(NotaDeEntrada nota) => Notas.Add(nota);

    public Task SalvarAsync(CancellationToken ct) => Task.CompletedTask;
}
