namespace Mercadinho.Infrastructure.Persistence.Repositorios;

/// <summary>
/// Padrão de LIKE para "contém". O LIKE do MariaDB segue a collation da
/// coluna e ignora acento e maiúsculas ("acucar" acha "Açúcar"); o LOCATE
/// que o EF gera para string.Contains não ignora.
/// </summary>
internal static class Busca
{
    public static string Contendo(string termo) =>
        "%" + termo.Replace(@"\", @"\\").Replace("%", @"\%").Replace("_", @"\_") + "%";
}
