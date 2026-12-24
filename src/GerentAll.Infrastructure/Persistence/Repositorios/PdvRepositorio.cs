using GerentAll.Application.Terminais;
using GerentAll.Application.Vendas;
using GerentAll.Domain.Financeiro;
using GerentAll.Domain.Vendas;
using Microsoft.EntityFrameworkCore;

namespace GerentAll.Infrastructure.Persistence.Repositorios;

public class PdvRepositorio(AppDbContext db, ITerminalAtual? terminal = null) : IPdvRepositorio
{
    private const string NomeDoPrimeiroCaixa = "Caixa 1";

    public async Task<(byte Id, string Nome)> CaixaAsync(CancellationToken ct)
    {
        // O terminal registrado representa o caixa dele (RN-6.1); sem terminal, o primeiro caixa ativo.
        if (terminal?.CaixaId is { } doTerminal)
        {
            var id = (long)doTerminal;
            var dele = await db.Database.SqlQuery<LinhaDoCaixa>(
                $"SELECT CAST(id AS SIGNED) AS Id, nome AS Nome FROM caixa WHERE id = {id} AND ativo").SingleOrDefaultAsync(ct);
            if (dele is not null)
                return ((byte)dele.Id, dele.Nome);
        }
        var caixa = await PrimeiroCaixa(ct);
        if (caixa is null)
        {
            // INSERT IGNORE: dois caixas abrindo o PDV ao mesmo tempo não dão erro de nome repetido.
            await db.Database.ExecuteSqlInterpolatedAsync(
                $"INSERT IGNORE INTO caixa (nome) VALUES ({NomeDoPrimeiroCaixa})", ct);
            caixa = await PrimeiroCaixa(ct) ?? throw new InvalidOperationException("Não deu para criar o caixa.");
        }
        return ((byte)caixa.Id, caixa.Nome);
    }

    private Task<LinhaDoCaixa?> PrimeiroCaixa(CancellationToken ct) =>
        db.Database.SqlQuery<LinhaDoCaixa>($"SELECT CAST(id AS SIGNED) AS Id, nome AS Nome FROM caixa WHERE ativo ORDER BY id LIMIT 1")
            .FirstOrDefaultAsync(ct);

    public Task<SessaoDeCaixa?> SessaoAbertaAsync(byte caixaId, CancellationToken ct) =>
        db.SessoesDeCaixa.FirstOrDefaultAsync(s => s.CaixaId == caixaId && s.FechadaEm == null, ct);

    public Task<SessaoDeCaixa?> SessaoAsync(Guid sessaoId, CancellationToken ct) =>
        db.SessoesDeCaixa.AsNoTracking().FirstOrDefaultAsync(s => s.Id == sessaoId, ct);

    public Task<SessaoDeCaixa?> SessaoParaAlterarAsync(Guid sessaoId, CancellationToken ct) =>
        db.SessoesDeCaixa.FirstOrDefaultAsync(s => s.Id == sessaoId, ct);

    public async Task<string> NomeDoCaixaAsync(byte caixaId, CancellationToken ct)
    {
        var id = (long)caixaId;
        return await db.Database.SqlQuery<string>($"SELECT nome AS Value FROM caixa WHERE id = {id}").SingleOrDefaultAsync(ct)
            ?? "Caixa";
    }

    public Task<RelatorioDeFechamento?> FotografiaAsync(Guid sessaoId, CancellationToken ct) =>
        db.RelatoriosDeFechamento.AsNoTracking().FirstOrDefaultAsync(r => r.SessaoDeCaixaId == sessaoId, ct);

    public async Task<ResumoDaSessao> ResumoAsync(Guid sessaoId, CancellationToken ct)
    {
        var vendas = db.Vendas.Where(v => v.SessaoDeCaixaId == sessaoId && v.Status == StatusDaVenda.Finalizada);
        var quantas = await vendas.CountAsync(ct);
        var total = await vendas.SumAsync(v => (decimal?)(v.Subtotal - v.Desconto), ct) ?? 0;
        var porForma = await vendas.SelectMany(v => v.Pagamentos)
            .GroupBy(p => p.Forma)
            .Select(g => new { Forma = g.Key, Liquido = g.Sum(p => p.Valor - p.Troco) })
            .ToListAsync(ct);
        // Fiado recebido em dinheiro neste turno (sem os estornados): é dinheiro que entrou na gaveta.
        var recebido = await db.Recebimentos
            .Where(r => r.SessaoDeCaixaId == sessaoId && r.Forma == FormaDeRecebimento.Dinheiro && r.EstornadoEm == null)
            .SumAsync(r => (decimal?)(r.ValorPrincipal + r.Multa + r.Juros - r.Desconto), ct) ?? 0m;
        return new ResumoDaSessao(quantas, total, porForma.ToDictionary(x => x.Forma, x => x.Liquido), recebido);
    }

    public async Task<decimal> TotalSangriasAsync(Guid sessaoId, CancellationToken ct) =>
        await db.SangriasDeCaixa
            .Where(s => s.SessaoDeCaixaId == sessaoId)
            .SumAsync(s => (decimal?)s.Valor, ct) ?? 0m;

    public Task<List<SangriaDto>> SangriasAsync(Guid sessaoId, CancellationToken ct) =>
        (from s in db.SangriasDeCaixa.AsNoTracking()
         where s.SessaoDeCaixaId == sessaoId
         join u in db.Usuarios on s.UsuarioId equals u.Id into ju
         from u in ju.DefaultIfEmpty()
         orderby s.OcorridaEm descending
         select new SangriaDto(s.Id, s.Valor, s.Motivo, u == null ? "" : u.Nome, s.OcorridaEm))
        .ToListAsync(ct);

    public async Task<decimal> TotalSuprimentosAsync(Guid sessaoId, CancellationToken ct) =>
        await db.SuprimentosDeCaixa
            .Where(s => s.SessaoDeCaixaId == sessaoId)
            .SumAsync(s => (decimal?)s.Valor, ct) ?? 0m;

    public Task<List<SuprimentoDto>> SuprimentosAsync(Guid sessaoId, CancellationToken ct) =>
        (from s in db.SuprimentosDeCaixa.AsNoTracking()
         where s.SessaoDeCaixaId == sessaoId
         join u in db.Usuarios on s.UsuarioId equals u.Id into ju
         from u in ju.DefaultIfEmpty()
         orderby s.OcorridaEm descending
         select new SuprimentoDto(s.Id, s.Valor, s.Motivo, u == null ? "" : u.Nome, s.OcorridaEm))
        .ToListAsync(ct);

    public async Task<string> NomeDoUsuarioAsync(Guid usuarioId, CancellationToken ct) =>
        await db.Usuarios.Where(u => u.Id == usuarioId).Select(u => u.Nome).FirstOrDefaultAsync(ct) ?? "";

    public async Task<List<VendaDoTurnoDto>> VendasAsync(Guid sessaoId, CancellationToken ct)
    {
        var lista = await (from v in db.Vendas.AsNoTracking().Include(v => v.Pagamentos).Include(v => v.Itens)
                           where v.SessaoDeCaixaId == sessaoId && v.Status == StatusDaVenda.Finalizada
                           join c in db.Clientes on v.ClienteId equals c.Id into jc
                           from c in jc.DefaultIfEmpty()
                           orderby v.Numero descending
                           select new { Venda = v, Cliente = c == null ? null : c.Nome })
                          .ToListAsync(ct);
        return lista.Select(x => Pdv.VendaDoTurno(x.Venda, x.Cliente)).ToList();
    }

    public Task<Venda?> VendaFinalizadaAsync(long numero, CancellationToken ct) =>
        db.Vendas.AsNoTracking().Include(v => v.Itens).Include(v => v.Pagamentos)
            .FirstOrDefaultAsync(v => v.Numero == numero && v.Status == StatusDaVenda.Finalizada, ct);

    public async Task<long> ProximoNumeroDeVendaAsync(bool contingencia, CancellationToken ct)
    {
        if (!db.Database.IsRelational())
            return DateTime.UtcNow.Ticks;
        // Duas consultas fixas, sem montar SQL com texto de fora.
        var linhas = contingencia
            ? db.Database.SqlQuery<long>($"SELECT CAST(NEXTVAL(seq_venda_contingencia) AS SIGNED) AS Value")
            : db.Database.SqlQuery<long>($"SELECT CAST(NEXTVAL(seq_venda_numero) AS SIGNED) AS Value");
        return await linhas.SingleAsync(ct);
    }

    public Task<Venda?> VendaPorChaveAsync(Guid chave, CancellationToken ct) =>
        db.Vendas.AsNoTracking().Include(v => v.Itens).Include(v => v.Pagamentos)
            .FirstOrDefaultAsync(v => v.ChaveDeIdempotencia == chave, ct);

    public Task<SangriaDeCaixa?> SangriaPorChaveAsync(Guid chave, CancellationToken ct) =>
        db.SangriasDeCaixa.AsNoTracking().FirstOrDefaultAsync(s => s.ChaveDeIdempotencia == chave, ct);

    public Task<SuprimentoDeCaixa?> SuprimentoPorChaveAsync(Guid chave, CancellationToken ct) =>
        db.SuprimentosDeCaixa.AsNoTracking().FirstOrDefaultAsync(s => s.ChaveDeIdempotencia == chave, ct);

    public void Adicionar(SessaoDeCaixa sessao) => db.SessoesDeCaixa.Add(sessao);
    public void Adicionar(SangriaDeCaixa sangria) => db.SangriasDeCaixa.Add(sangria);
    public void Adicionar(SuprimentoDeCaixa suprimento) => db.SuprimentosDeCaixa.Add(suprimento);
    public void Adicionar(Venda venda) => db.Vendas.Add(venda);
    public void Adicionar(RelatorioDeFechamento fotografia) => db.RelatoriosDeFechamento.Add(fotografia);

    public async Task TravarSessaoAsync(Guid sessaoId, CancellationToken ct)
    {
        if (db.Database.IsRelational())
            await db.Database.ExecuteSqlInterpolatedAsync(
                $"SELECT id FROM sessao_caixa WHERE id = {sessaoId.ToString()} FOR UPDATE", ct);
    }

    public async Task<T> ComProdutosTravadosAsync<T>(Guid sessaoId, IReadOnlyCollection<Guid> produtos,
        Func<Task<T>> acao, CancellationToken ct, Guid? clienteId = null)
    {
        if (!db.Database.IsRelational())
            return await acao();
        await using var transacao = await db.Database.BeginTransactionAsync(ct);
        // Primeiro o turno: o fechamento, a sangria e o suprimento esperam a operação em andamento.
        await db.Database.ExecuteSqlInterpolatedAsync(
            $"SELECT id FROM sessao_caixa WHERE id = {sessaoId.ToString()} FOR UPDATE", ct);
        // Fiado: o cliente também fica travado, para duas vendas ao mesmo tempo não passarem juntas do limite.
        if (clienteId is { } cliente)
            await db.Database.ExecuteSqlInterpolatedAsync(
                $"SELECT id FROM cliente WHERE id = {cliente.ToString()} FOR UPDATE", ct);
        // Sempre na mesma ordem: duas vendas com os mesmos produtos esperam uma
        // pela outra em vez de cada uma travar um e esperar o outro para sempre.
        foreach (var id in produtos.Select(p => p.ToString()).Order(StringComparer.Ordinal))
            await db.Database.ExecuteSqlInterpolatedAsync($"SELECT id FROM produto WHERE id = {id} FOR UPDATE", ct);
        var resultado = await acao();
        await transacao.CommitAsync(ct);
        return resultado;
    }

    // Os erros do banco (trigger, índice único) o AppDbContext já traduz.
    public Task SalvarAsync(CancellationToken ct) => db.SaveChangesAsync(ct);

    private sealed class LinhaDoCaixa
    {
        public long Id { get; set; }
        public string Nome { get; set; } = "";
    }
}