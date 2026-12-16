using System.Collections.Concurrent;
using System.Security.Cryptography;

namespace Mercadinho.Application.Vendas;

/// <summary>
/// Autorizações do gerente para o desconto no item (F7 no caixa). O gerente
/// digita o login e a senha no caixa; a API confere e devolve um token que vale
/// <see cref="Validade"/> e serve para a venda em andamento (vários itens).
/// Ficam só na memória da API, como os códigos de troca de senha: reiniciar a
/// API derruba as autorizações abertas e o caixa pede a senha de novo.
/// </summary>
public class AutorizacoesDeDesconto(TimeProvider relogio)
{
    public static readonly TimeSpan Validade = TimeSpan.FromMinutes(15);

    private readonly ConcurrentDictionary<string, (Guid Gerente, DateTimeOffset ExpiraEm)> _abertas = new();

    /// <summary>Gera o token para o gerente (já conferido) e devolve quando ele vence.</summary>
    public (string Token, DateTimeOffset ExpiraEm) Emitir(Guid gerenteId)
    {
        var agora = relogio.GetUtcNow();
        // As vencidas saem aqui: o dicionário não cresce sem fim.
        foreach (var (token, autorizacao) in _abertas)
            if (autorizacao.ExpiraEm <= agora)
                _abertas.TryRemove(token, out _);

        var novo = Convert.ToHexString(RandomNumberGenerator.GetBytes(24));
        var expira = agora + Validade;
        _abertas[novo] = (gerenteId, expira);
        return (novo, expira);
    }

    /// <summary>O gerente que autorizou, ou null se o token não existe ou venceu.</summary>
    public Guid? Conferir(string? token)
    {
        if (string.IsNullOrWhiteSpace(token) || !_abertas.TryGetValue(token.Trim(), out var autorizacao))
            return null;
        if (autorizacao.ExpiraEm <= relogio.GetUtcNow())
        {
            _abertas.TryRemove(token.Trim(), out _);
            return null;
        }
        return autorizacao.Gerente;
    }
}
