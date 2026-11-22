namespace Mercadinho.Domain.Entities;

/// <summary>
/// Categoria de produtos do mercadinho (ex.: "Bebidas", "Frios", "Limpeza").
/// Espelha a tabela <c>categoria</c> do banco: id, nome e ativo.
/// </summary>
public class Categoria
{
    /// <summary>Mesmo limite da coluna nome VARCHAR(80) no MariaDB.</summary>
    public const int TamanhoMaximoNome = 80;

    public Guid Id { get; private set; } = Guid.CreateVersion7();
    public string Nome { get; private set; } = null!;
    public bool Ativo { get; private set; } = true;

    // Usado só pelo Entity Framework para montar o objeto a partir do banco.
    private Categoria() { }

    public Categoria(string nome)
    {
        // O construtor usa o mesmo método de alteração: a regra fica num lugar só.
        Renomear(nome);
    }

    public void Renomear(string nome)
    {
        if (string.IsNullOrWhiteSpace(nome))
            throw new ArgumentException("O nome da categoria não pode ficar vazio.", nameof(nome));

        var limpo = nome.Trim();

        if (limpo.Length > TamanhoMaximoNome)
            throw new ArgumentException(
                $"O nome da categoria pode ter no máximo {TamanhoMaximoNome} caracteres.", nameof(nome));

        Nome = limpo;
    }

    public void Desativar() => Ativo = false;

    public void Ativar() => Ativo = true;

    public override string ToString() => Nome;
}
