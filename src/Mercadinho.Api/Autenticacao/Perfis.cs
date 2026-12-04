using System.Security.Claims;

namespace Mercadinho.Api.Autenticacao;

/// <summary>
/// Quem pode o quê, como está em <see cref="Domain.Enums.Perfil"/>:
/// - Operador: só consulta. Vê saldo, validade e se o fornecedor está ativo,
///   sem custo, margem, valor em estoque nem dados fiscais.
/// - Gerente (Gestão): cadastros, notas, movimentações de estoque e relatórios.
/// - Admin: tudo do Gerente, mais usuários, dados da loja e atualização.
/// </summary>
public static class Perfis
{
    public const string Gestao = "Admin,Gerente";
    public const string Admin = "Admin";

    /// <summary>Admin ou Gerente: vê custo, margem, faturamento e dados fiscais.</summary>
    public static bool EhGestao(this ClaimsPrincipal usuario) => usuario.IsInRole("Admin") || usuario.IsInRole("Gerente");
}
