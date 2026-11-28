namespace Mercadinho.Api.Tests;

/// <summary>Nos repositórios em memória, faz o papel do AUTO_INCREMENT do banco.</summary>
public static class Sequencia
{
    public static void Dar(object entidade, int codigo) =>
        entidade.GetType().GetProperty("Codigo")!.SetValue(entidade, codigo);
}
