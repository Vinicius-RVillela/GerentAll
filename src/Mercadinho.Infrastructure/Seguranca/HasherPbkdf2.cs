using System.Security.Cryptography;
using Mercadinho.Application.Autenticacao;

namespace Mercadinho.Infrastructure.Seguranca;

/// <summary>
/// PBKDF2-HMAC-SHA256 com sal aleatório. O hash guarda o algoritmo e as
/// iterações, então dá para aumentar as iterações depois sem quebrar os
/// hashes antigos. Formato: pbkdf2-sha256$iteracoes$sal$hash (Base64).
/// </summary>
public class HasherPbkdf2 : IHasherDeSenha
{
    private const string Prefixo = "pbkdf2-sha256";
    private const int Iteracoes = 600_000;   // recomendação da OWASP para SHA-256
    private const int TamanhoSal = 16;
    private const int TamanhoHash = 32;

    public string Gerar(string senha)
    {
        var sal = RandomNumberGenerator.GetBytes(TamanhoSal);
        var hash = Rfc2898DeriveBytes.Pbkdf2(senha, sal, Iteracoes, HashAlgorithmName.SHA256, TamanhoHash);
        return $"{Prefixo}${Iteracoes}${Convert.ToBase64String(sal)}${Convert.ToBase64String(hash)}";
    }

    public bool Conferir(string senha, string hash)
    {
        var partes = (hash ?? "").Split('$');
        if (partes.Length != 4 || partes[0] != Prefixo
            || !int.TryParse(partes[1], out var iteracoes) || iteracoes < 1)
            return false;

        try
        {
            var sal = Convert.FromBase64String(partes[2]);
            var esperado = Convert.FromBase64String(partes[3]);
            var calculado = Rfc2898DeriveBytes.Pbkdf2(
                senha ?? "", sal, iteracoes, HashAlgorithmName.SHA256, esperado.Length);
            return CryptographicOperations.FixedTimeEquals(calculado, esperado);
        }
        catch (FormatException)
        {
            return false;
        }
    }
}
