using GerentAll.Application.Financeiro;
using GerentAll.Domain.Financeiro;
using Microsoft.EntityFrameworkCore;

namespace GerentAll.Infrastructure.Persistence.Repositorios;

public class ContaAReceberRepositorio(AppDbContext db) : IContaAReceberRepositorio
{
    private IQueryable<ContaAReceber> Contas => db.ContasAReceber.Include(c => c.Recebimentos);

    public Task<ContaAReceber?> BuscarAsync(Guid id, CancellationToken ct) =>
        Contas.FirstOrDefaultAsync(c => c.Id == id, ct);

    public Task<List<ContaAReceber>> EmAbertoDoClienteAsync(Guid clienteId, CancellationToken ct) =>
        Contas.Where(c => c.ClienteId == clienteId
                          && (c.Situacao == SituacaoDaContaAReceber.Aberta || c.Situacao == SituacaoDaContaAReceber.Parcial))
            .ToListAsync(ct);

    public async Task<List<ContaAReceber>> ListarAsync(Guid? clienteId, CancellationToken ct)
    {
        var consulta = Contas.AsNoTracking();
        if (clienteId is { } id)
            consulta = consulta.Where(c => c.ClienteId == id);
        return await consulta.OrderBy(c => c.Vencimento).ThenBy(c => c.Numero).ToListAsync(ct);
    }

    public Task<List<ContaAReceber>> EmAbertoAsync(CancellationToken ct) =>
        Contas.AsNoTracking()
            .Where(c => c.Situacao == SituacaoDaContaAReceber.Aberta || c.Situacao == SituacaoDaContaAReceber.Parcial)
            .ToListAsync(ct);

    public Task<ContaAReceber?> DaVendaAsync(Guid vendaId, CancellationToken ct) =>
        Contas.FirstOrDefaultAsync(c => c.VendaId == vendaId, ct);

    public async Task<ContaAReceber?> TravarDaVendaAsync(Guid vendaId, CancellationToken ct)
    {
        // Trava primeiro e lê depois: um recebimento ao mesmo tempo espera a devolução terminar.
        if (db.Database.IsRelational())
            await db.Database.ExecuteSqlInterpolatedAsync(
                $"SELECT id FROM conta_receber WHERE venda_id = {vendaId.ToString()} FOR UPDATE", ct);
        return await DaVendaAsync(vendaId, ct);
    }

    public async Task<List<CaixaAbertoDto>> SessoesAbertasAsync(CancellationToken ct)
    {
        var abertas = await db.SessoesDeCaixa.AsNoTracking().Where(s => s.FechadaEm == null)
            .Select(s => new { s.Id, s.CaixaId }).ToListAsync(ct);
        var nomes = await db.Database.SqlQuery<LinhaDoCaixa>($"SELECT CAST(id AS SIGNED) AS Id, nome AS Nome FROM caixa")
            .ToListAsync(ct);
        return abertas.OrderBy(a => a.CaixaId)
            .Select(a => new CaixaAbertoDto(a.CaixaId, nomes.FirstOrDefault(n => n.Id == a.CaixaId)?.Nome ?? $"Caixa {a.CaixaId}", a.Id))
            .ToList();
    }

    private sealed class LinhaDoCaixa
    {
        public long Id { get; set; }
        public string Nome { get; set; } = "";
    }

    public void Adicionar(ContaAReceber conta) => db.ContasAReceber.Add(conta);

    public async Task<T> ComContaTravadaAsync<T>(Guid id, Func<Task<T>> acao, CancellationToken ct)
    {
        if (!db.Database.IsRelational())
            return await acao();
        await using var transacao = await db.Database.BeginTransactionAsync(ct);
        await db.Database.ExecuteSqlInterpolatedAsync(
            $"SELECT id FROM conta_receber WHERE id = {id.ToString()} FOR UPDATE", ct);
        var resultado = await acao();
        await transacao.CommitAsync(ct);
        return resultado;
    }

    // Os erros do banco (trigger, índice único) o AppDbContext já traduz.
    public Task SalvarAsync(CancellationToken ct) => db.SaveChangesAsync(ct);
}
