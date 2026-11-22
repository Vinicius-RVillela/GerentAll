using Mercadinho.Domain.ValueObjects;

namespace Mercadinho.Domain.Entities;

/// <summary>
/// Fornecedor de produtos. Espelha a tabela <c>fornecedor</c>.
/// </summary>
public class Fornecedor
{
    public const int TamanhoMaximoRazaoSocial = 150;   // VARCHAR(150)
    public const int TamanhoMaximoNomeFantasia = 150;  // VARCHAR(150)
    public const int TamanhoMaximoTelefone = 20;       // VARCHAR(20)
    public const int TamanhoMaximoEmail = 254;         // VARCHAR(254)

    public Guid Id { get; private set; } = Guid.CreateVersion7();
    public Cnpj Cnpj { get; private set; }
    public string RazaoSocial { get; private set; } = null!;
    public string? NomeFantasia { get; private set; }
    public string? Telefone { get; private set; }
    public string? Email { get; private set; }
    public bool Ativo { get; private set; } = true;

    // Usado só pelo Entity Framework para montar o objeto a partir do banco.
    private Fornecedor() { }

    public Fornecedor(Cnpj cnpj, string razaoSocial)
    {
        // Mesmo padrão do Produto: o construtor chama os métodos de alteração.
        DefinirCnpj(cnpj);
        AlterarRazaoSocial(razaoSocial);
    }

    public void DefinirCnpj(Cnpj novo)
    {
        if (!novo.EstaPreenchido)
            throw new ArgumentException("O CNPJ precisa ser válido.", nameof(novo));

        Cnpj = novo;
    }

    public void AlterarRazaoSocial(string razaoSocial)
    {
        if (string.IsNullOrWhiteSpace(razaoSocial))
            throw new ArgumentException("A razão social não pode ficar vazia.", nameof(razaoSocial));

        var limpa = razaoSocial.Trim();

        if (limpa.Length > TamanhoMaximoRazaoSocial)
            throw new ArgumentException(
                $"A razão social pode ter no máximo {TamanhoMaximoRazaoSocial} caracteres.",
                nameof(razaoSocial));

        RazaoSocial = limpa;
    }

    public void AlterarNomeFantasia(string? nomeFantasia)
    {
        if (string.IsNullOrWhiteSpace(nomeFantasia))
        {
            NomeFantasia = null;
            return;
        }

        var limpo = nomeFantasia.Trim();

        if (limpo.Length > TamanhoMaximoNomeFantasia)
            throw new ArgumentException(
                $"O nome fantasia pode ter no máximo {TamanhoMaximoNomeFantasia} caracteres.",
                nameof(nomeFantasia));

        NomeFantasia = limpo;
    }

    public void AlterarTelefone(string? telefone)
    {
        if (string.IsNullOrWhiteSpace(telefone))
        {
            Telefone = null;
            return;
        }

        var limpo = telefone.Trim();

        if (limpo.Length > TamanhoMaximoTelefone)
            throw new ArgumentException(
                $"O telefone pode ter no máximo {TamanhoMaximoTelefone} caracteres.",
                nameof(telefone));

        Telefone = limpo;
    }

    public void AlterarEmail(string? email)
    {
        if (string.IsNullOrWhiteSpace(email))
        {
            Email = null;
            return;
        }

        var limpo = email.Trim();

        if (limpo.Length > TamanhoMaximoEmail)
            throw new ArgumentException(
                $"O e-mail pode ter no máximo {TamanhoMaximoEmail} caracteres.",
                nameof(email));

        Email = limpo;
    }

    public void Ativar() => Ativo = true;
    public void Desativar() => Ativo = false;
}