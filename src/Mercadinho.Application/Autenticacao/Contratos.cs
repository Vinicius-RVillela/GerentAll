using Mercadinho.Domain.Entities;

namespace Mercadinho.Application.Autenticacao;

public record EntrarRequest(string Login, string Senha);

/// <summary>O que o app recebe depois de um login certo.</summary>
public record SessaoDto(string Token, DateTime ExpiraEmUtc, string Nome, string Perfil);

public record EsqueciSenhaRequest(string Login);

public record RedefinirSenhaRequest(string Login, string Codigo, string NovaSenha);

public record TokenGerado(string Token, DateTime ExpiraEmUtc);

public interface IHasherDeSenha
{
    string Gerar(string senha);

    /// <summary>false também para hash em formato desconhecido.</summary>
    bool Conferir(string senha, string hash);
}

public interface IGeradorDeToken
{
    TokenGerado Gerar(Usuario usuario);
}

public interface IEnviadorDeEmail
{
    Task EnviarAsync(string para, string assunto, string corpo, CancellationToken ct);
}

public interface IUsuarioRepositorio
{
    /// <summary>
    /// Procura pelo e-mail ou pelo nome. Pelo nome só acha se houver um
    /// único usuário com aquele nome.
    /// </summary>
    Task<Usuario?> BuscarPorLoginAsync(string login, CancellationToken ct);

    void Adicionar(Usuario usuario);

    void RegistrarAcesso(RegistroDeAcesso registro);

    Task SalvarAsync(CancellationToken ct);
}
