using GerentAll.Application.Nfce;
using GerentAll.Domain.Entities;
using GerentAll.Domain.Enums;
using GerentAll.Domain.Fiscal;
using Microsoft.EntityFrameworkCore;

namespace GerentAll.Infrastructure.Persistence.Repositorios;

public class NfceRepositorio(AppDbContext db) : INfceRepositorio
{
    public Task<DocumentoFiscal?> BuscarAsync(Guid id, CancellationToken ct) =>
        db.DocumentosFiscais.FirstOrDefaultAsync(d => d.Id == id, ct);

    public Task<DocumentoFiscal?> BuscarPorVendaAsync(Guid vendaId, CancellationToken ct) =>
        db.DocumentosFiscais.FirstOrDefaultAsync(d => d.VendaId == vendaId, ct);

    public Task<DocumentoFiscal?> BuscarPorNumeroDaVendaAsync(long numeroDaVenda, CancellationToken ct) =>
        db.DocumentosFiscais.AsNoTracking().FirstOrDefaultAsync(d => d.NumeroDaVenda == numeroDaVenda, ct);

    public async Task<(List<DocumentoFiscal> Itens, int Total)> ListarAsync(SituacaoDoDocumentoFiscal? situacao, int pagina,
        int tamanho, CancellationToken ct)
    {
        var consulta = db.DocumentosFiscais.AsNoTracking();
        if (situacao is { } s)
            consulta = consulta.Where(d => d.Situacao == s);
        var total = await consulta.CountAsync(ct);
        var itens = await consulta.OrderByDescending(d => d.NumeroDaVenda).Skip((pagina - 1) * tamanho).Take(tamanho).ToListAsync(ct);
        return (itens, total);
    }

    public async Task<Dictionary<SituacaoDoDocumentoFiscal, int>> ContarPorSituacaoAsync(CancellationToken ct) =>
        await db.DocumentosFiscais.AsNoTracking().GroupBy(d => d.Situacao)
            .Select(g => new { g.Key, Quantas = g.Count() }).ToDictionaryAsync(g => g.Key, g => g.Quantas, ct);

    public Task<int> ContarProdutosSemNcmAsync(CancellationToken ct) =>
        db.Produtos.AsNoTracking().CountAsync(p => p.Ativo && p.Tipo == TipoDeItem.Produto && p.Fiscal.Ncm == null, ct);

    public async Task<T> ComDocumentoTravadoAsync<T>(Guid id, Func<DocumentoFiscal?, Task<T>> acao, CancellationToken ct)
    {
        if (!db.Database.IsRelational())
            return await acao(await db.DocumentosFiscais.FirstOrDefaultAsync(d => d.Id == id, ct));
        // READ COMMITTED: com o isolamento por snapshot do MariaDB novo, travar o contador da série depois de
        // a transação já ter lido a nota dá "Record has changed since last read" quando outro caixa numerou
        // no meio. Lendo o que está gravado na hora, as trava esperam em fila em vez de falhar.
        await using var transacao = await db.Database.BeginTransactionAsync(System.Data.IsolationLevel.ReadCommitted, ct);
        var chave = id.ToString();
        await db.Database.ExecuteSqlInterpolatedAsync($"SELECT id FROM documento_fiscal WHERE id = {chave} FOR UPDATE", ct);
        // Lê DEPOIS de travar: quem chegou primeiro já pode ter numerado ou autorizado a nota.
        // Recarrega do banco: a cópia que o contexto já tinha pode estar velha.
        var documento = await db.DocumentosFiscais.FirstOrDefaultAsync(d => d.Id == id, ct);
        if (documento is not null)
            await db.Entry(documento).ReloadAsync(ct);
        var resultado = await acao(documento);
        await transacao.CommitAsync(ct);
        return resultado;
    }

    public async Task<int> ProximoNumeroAsync(AmbienteDaNfce ambiente, int serie, CancellationToken ct)
    {
        if (!db.Database.IsRelational())
            throw new InvalidOperationException("A numeração da NFC-e precisa do banco de dados.");
        // Dentro da transação da nota (ComDocumentoTravadoAsync) o número volta se a nota não for gravada.
        // Fora dela, abre uma só para o incremento e a leitura não se misturarem com outro caixa.
        await using var propria = db.Database.CurrentTransaction is null
            ? await db.Database.BeginTransactionAsync(System.Data.IsolationLevel.ReadCommitted, ct)
            : null;
        // Um contador só por (ambiente, série). Uma instrução só cria a linha ou soma 1, já com a trava de
        // escrita (INSERT IGNORE + SELECT FOR UPDATE travam duas vezes e dão deadlock entre dois caixas).
        // A trava dura até o fim da transação: ninguém mais mexe no contador, e a leitura abaixo é a nossa.
        var nome = ambiente.ToString();
        await db.Database.ExecuteSqlInterpolatedAsync(
            $"INSERT INTO numeracao_nfce (ambiente, serie, ultimo_numero) VALUES ({nome}, {serie}, 1) ON DUPLICATE KEY UPDATE ultimo_numero = ultimo_numero + 1", ct);
        var atuais = await db.Database.SqlQuery<int>(
            $"SELECT CAST(ultimo_numero AS SIGNED) AS Value FROM numeracao_nfce WHERE ambiente = {nome} AND serie = {serie}")
            .ToListAsync(ct);
        if (propria is not null)
            await propria.CommitAsync(ct);
        return atuais.Single();
    }

    public void Adicionar(DocumentoFiscal documento) => db.DocumentosFiscais.Add(documento);

    public Task SalvarAsync(CancellationToken ct) => db.SaveChangesAsync(ct);
}
