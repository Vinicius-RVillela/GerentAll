namespace Mercadinho.Api.Autenticacao;

/// <summary>
/// Quem pode o quê, como está em <see cref="Domain.Enums.Perfil"/>: o
/// Operador consulta, vende e registra avaria; cadastros, notas, entrada e
/// ajuste de estoque são do Gerente; os dados da loja e a atualização, do Admin.
/// </summary>
public static class Perfis
{
    public const string Gestao = "Admin,Gerente";
    public const string Admin = "Admin";
}
