using System.Buffers.Text;
using System.Security.Cryptography;
using System.Text;

namespace GerentAll.Application.Vendas;

/// <summary>
/// Autorizações do gerente para o desconto no item (F7 no caixa). O gerente
/// digita o login e a senha no caixa; a API confere e devolve um token que vale
/// <see cref="Validade"/> e serve para a venda em andamento (vários itens).
/// O token é assinado (HMAC-SHA256) com uma chave que as duas APIs, a principal
/// e a reserva, compartilham: uma venda com desconto autorizada numa vale na
/// outra, e reiniciar a API não derruba as autorizações abertas.
/// Formato: gerente.expiraEmUnix.assinatura (a assinatura cobre os dois primeiros).
/// </summary>
public class AutorizacoesDeDesconto
{
    public static readonly TimeSpan Validade = TimeSpan.FromMinutes(15);
    private const string Contexto = "gerentall/autorizacao-de-desconto/v1";
    // O fiado acima do limite (RN-3.5) tem chave própria: o token do desconto nunca autoriza passar do limite, nem o contrário.
    private const string ContextoDoFiado = "gerentall/autorizacao-de-fiado/v1";

    private readonly TimeProvider _relogio;
    private readonly byte[] _chave;
    private readonly byte[] _chaveDoFiado;

    /// <param name="chaveCompartilhada">A mesma chave nas duas APIs (a do JWT); a assinatura usa uma derivada dela.</param>
    public AutorizacoesDeDesconto(TimeProvider relogio, byte[] chaveCompartilhada)
    {
        _relogio = relogio;
        // Uma chave só para este uso: o token de desconto nunca vale como outra assinatura da API.
        _chave = HMACSHA256.HashData(chaveCompartilhada, Encoding.UTF8.GetBytes(Contexto));
        _chaveDoFiado = HMACSHA256.HashData(chaveCompartilhada, Encoding.UTF8.GetBytes(ContextoDoFiado));
    }

    /// <summary>Gera o token para o gerente (já conferido) e devolve quando ele vence.</summary>
    public (string Token, DateTimeOffset ExpiraEm) Emitir(Guid gerenteId, bool paraFiado = false)
    {
        var expira = _relogio.GetUtcNow() + Validade;
        var corpo = $"{gerenteId:N}.{expira.ToUnixTimeSeconds()}";
        return ($"{corpo}.{Assinar(corpo, paraFiado)}", expira);
    }

    /// <summary>O gerente que autorizou, ou null se o token é inválido, adulterado ou venceu.</summary>
    public Guid? Conferir(string? token, bool paraFiado = false)
    {
        var partes = (token ?? "").Trim().Split('.');
        if (partes.Length != 3 || partes[0].Length != 32 || !Guid.TryParseExact(partes[0], "N", out var gerente)
            || !long.TryParse(partes[1], out var expiraUnix))
            return null;
        var esperado = Assinar($"{partes[0]}.{partes[1]}", paraFiado);
        // Comparação em tempo constante: não revela quantos caracteres da assinatura acertou.
        if (!CryptographicOperations.FixedTimeEquals(Encoding.ASCII.GetBytes(esperado), Encoding.ASCII.GetBytes(partes[2])))
            return null;
        return DateTimeOffset.FromUnixTimeSeconds(expiraUnix) <= _relogio.GetUtcNow() ? null : gerente;
    }

    private string Assinar(string corpo, bool paraFiado) =>
        Base64Url.EncodeToString(HMACSHA256.HashData(paraFiado ? _chaveDoFiado : _chave, Encoding.UTF8.GetBytes(corpo)));
}
