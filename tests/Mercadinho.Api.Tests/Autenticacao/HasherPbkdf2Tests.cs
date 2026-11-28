using Mercadinho.Infrastructure.Seguranca;

namespace Mercadinho.Api.Tests.Autenticacao;

public class HasherPbkdf2Tests
{
    private readonly HasherPbkdf2 _hasher = new();

    [Fact]
    public void Confere_a_senha_certa_e_recusa_a_errada()
    {
        var hash = _hasher.Gerar("senha-de-teste");

        Assert.True(_hasher.Conferir("senha-de-teste", hash));
        Assert.False(_hasher.Conferir("senha-de-Teste", hash));
    }

    [Fact]
    public void O_hash_nao_contem_a_senha_e_muda_a_cada_vez()
    {
        var a = _hasher.Gerar("senha-de-teste");
        var b = _hasher.Gerar("senha-de-teste");

        Assert.DoesNotContain("senha-de-teste", a);
        Assert.NotEqual(a, b);   // sal diferente
        Assert.StartsWith("pbkdf2-sha256$600000$", a);
    }

    [Theory]
    [InlineData("SEM_SENHA_crie_pelo_sistema")]   // o hash dos usuários de exemplo do banco
    [InlineData("pbkdf2-sha256$abc$x$y")]
    [InlineData("pbkdf2-sha256$1000$nao-e-base64!$tambem-nao!")]
    [InlineData("")]
    public void Hash_em_formato_desconhecido_nao_confere(string hash)
    {
        Assert.False(_hasher.Conferir("qualquer", hash));
    }
}
