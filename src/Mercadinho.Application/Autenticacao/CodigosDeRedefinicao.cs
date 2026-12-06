using System.Collections.Concurrent;
using System.Security.Cryptography;
using System.Text;

namespace Mercadinho.Application.Autenticacao;

/// <summary>
/// Códigos de 6 dígitos para trocar a senha. Ficam só na memória da API:
/// valem 15 minutos e são de uso único. Guarda o SHA-256 do código, não o código.
///
/// SEGURANÇA: os limites contam por usuário numa janela de 1 hora, e não por
/// código. Antes, pedir um código novo zerava as tentativas: dava para pedir,
/// chutar 5 vezes, pedir de novo... sem fim, e ainda encher o e-mail da pessoa.
/// Agora, por hora: no máximo <see cref="CodigosPorHora"/> e-mails e
/// <see cref="TentativasMaximas"/> chutes, somando todos os códigos.
/// </summary>
public class CodigosDeRedefinicao(TimeProvider relogio)
{
    public static readonly TimeSpan Validade = TimeSpan.FromMinutes(15);
    public static readonly TimeSpan Janela = TimeSpan.FromHours(1);
    public const int CodigosPorHora = 3;
    public const int TentativasMaximas = 5;

    /// <summary>Situação de um usuário na janela atual. Mexa só dentro do lock.</summary>
    private sealed class Controle
    {
        public DateTimeOffset InicioDaJanela;
        public int CodigosGerados;
        public int Tentativas;
        public byte[]? Hash;
        public DateTimeOffset ExpiraEm;
    }

    // Uma entrada por usuário que pediu código (cresce no máximo até o número de usuários).
    private readonly ConcurrentDictionary<Guid, Controle> _controles = new();

    /// <summary>
    /// Gera um código novo; um pedido anterior deixa de valer. Devolve null
    /// quando o usuário já pediu <see cref="CodigosPorHora"/> códigos nesta
    /// hora: quem chama não manda e-mail (e responde igual, para não revelar nada).
    /// </summary>
    public string? Gerar(Guid usuarioId)
    {
        var agora = relogio.GetUtcNow();
        var controle = _controles.GetOrAdd(usuarioId, _ => new Controle { InicioDaJanela = agora });

        lock (controle)
        {
            RenovarJanelaSeVenceu(controle, agora);
            if (controle.CodigosGerados >= CodigosPorHora)
                return null;

            controle.CodigosGerados++;
            var codigo = RandomNumberGenerator.GetInt32(0, 1_000_000).ToString("D6");
            controle.Hash = Resumo(codigo);
            controle.ExpiraEm = agora + Validade;
            return codigo;
        }
    }

    /// <summary>true se o código bate; nesse caso ele é consumido e os limites zeram.</summary>
    public bool Usar(Guid usuarioId, string? codigo)
    {
        if (!_controles.TryGetValue(usuarioId, out var controle))
            return false;

        var agora = relogio.GetUtcNow();
        lock (controle)
        {
            RenovarJanelaSeVenceu(controle, agora);
            if (controle.Hash is null || agora > controle.ExpiraEm)
            {
                controle.Hash = null;
                return false;
            }

            // Passou do limite: o código pendente morre. Só volta a valer um
            // código pedido depois que a janela de 1 hora vencer.
            if (controle.Tentativas >= TentativasMaximas)
            {
                controle.Hash = null;
                return false;
            }

            controle.Tentativas++;
            var certo = CryptographicOperations.FixedTimeEquals(
                controle.Hash, Resumo((codigo ?? "").Trim()));
            if (certo)
            {
                // Deu certo: a pessoa provou que é dona do e-mail, recomeça do zero.
                controle.Hash = null;
                controle.CodigosGerados = 0;
                controle.Tentativas = 0;
                controle.InicioDaJanela = agora;
            }
            return certo;
        }
    }

    private static void RenovarJanelaSeVenceu(Controle controle, DateTimeOffset agora)
    {
        if (agora - controle.InicioDaJanela < Janela)
            return;
        controle.InicioDaJanela = agora;
        controle.CodigosGerados = 0;
        controle.Tentativas = 0;
    }

    private static byte[] Resumo(string codigo) => SHA256.HashData(Encoding.UTF8.GetBytes(codigo));
}
