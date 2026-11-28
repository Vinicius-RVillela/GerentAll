using System.Collections.Concurrent;
using System.Security.Cryptography;
using System.Text;

namespace Mercadinho.Application.Autenticacao;

/// <summary>
/// Códigos de 6 dígitos para trocar a senha. Ficam só na memória da API:
/// valem 15 minutos, aceitam 5 tentativas e são de uso único. Guarda o
/// SHA-256 do código, não o código.
/// </summary>
public class CodigosDeRedefinicao(TimeProvider relogio)
{
    public static readonly TimeSpan Validade = TimeSpan.FromMinutes(15);
    public const int TentativasMaximas = 5;

    private sealed class Pendente
    {
        public required byte[] Hash { get; init; }
        public required DateTimeOffset ExpiraEm { get; init; }
        public int Tentativas { get; set; }
    }

    private readonly ConcurrentDictionary<Guid, Pendente> _pendentes = new();

    /// <summary>Gera um código novo; um pedido anterior deixa de valer.</summary>
    public string Gerar(Guid usuarioId)
    {
        var codigo = RandomNumberGenerator.GetInt32(0, 1_000_000).ToString("D6");
        _pendentes[usuarioId] = new Pendente
        {
            Hash = Resumo(codigo),
            ExpiraEm = relogio.GetUtcNow() + Validade,
        };
        return codigo;
    }

    /// <summary>true se o código bate; nesse caso ele é consumido.</summary>
    public bool Usar(Guid usuarioId, string? codigo)
    {
        if (!_pendentes.TryGetValue(usuarioId, out var pendente))
            return false;

        lock (pendente)
        {
            if (relogio.GetUtcNow() > pendente.ExpiraEm
                || pendente.Tentativas >= TentativasMaximas)
            {
                _pendentes.TryRemove(usuarioId, out _);
                return false;
            }

            pendente.Tentativas++;
            var certo = CryptographicOperations.FixedTimeEquals(
                pendente.Hash, Resumo((codigo ?? "").Trim()));
            if (certo)
                _pendentes.TryRemove(usuarioId, out _);
            return certo;
        }
    }

    private static byte[] Resumo(string codigo) => SHA256.HashData(Encoding.UTF8.GetBytes(codigo));
}
