using System.Data.Common;
using Microsoft.EntityFrameworkCore.Diagnostics;

namespace GerentAll.Infrastructure.Persistence;

/// <summary>
/// Toda vez que o EF abre uma conexão (do pool, inclusive), diz ao banco quem está
/// logado, de onde e o IP (@usuario_id, @origem, @ip). Sem isto, um comando SQL direto
/// (o pareamento do terminal, por exemplo) herdaria os valores da requisição que usou a
/// conexão antes, e a auditoria atribuiria a ação à pessoa ou à origem errada.
/// </summary>
public class ConexaoComQuem : DbConnectionInterceptor
{
    public override void ConnectionOpened(DbConnection conexao, ConnectionEndEventData dados)
    {
        if (dados.Context is AppDbContext contexto)
            contexto.DefinirQuemNaConexao(conexao);
    }

    public override async Task ConnectionOpenedAsync(DbConnection conexao, ConnectionEndEventData dados, CancellationToken ct = default)
    {
        if (dados.Context is AppDbContext contexto)
            await contexto.DefinirQuemNaConexaoAsync(conexao, ct);
    }
}
