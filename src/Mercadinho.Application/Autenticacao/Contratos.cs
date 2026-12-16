using Mercadinho.Domain.Entities;

namespace Mercadinho.Application.Autenticacao;

public record EntrarRequest(string Login, string Senha);

/// <summary>Entrada do Operador no PDV, pela tela de login: só o código (até 4 números).</summary>
public record EntrarNoPdvRequest(string Codigo);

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

/// <summary>Um e-mail com as duas versões: texto puro e HTML.</summary>
public record MensagemDeEmail(string Para, string Assunto, string Texto, string Html);

public interface IEnviadorDeEmail
{
    /// <summary>
    /// Entrega o e-mail para ser enviado. Pode voltar antes do envio
    /// terminar: a implementação real usa uma fila.
    /// </summary>
    Task EnviarAsync(MensagemDeEmail mensagem, CancellationToken ct);
}

public interface IUsuarioRepositorio
{
    /// <summary>
    /// Procura pelo e-mail ou pelo nome. Pelo nome só acha se houver um
    /// único usuário com aquele nome.
    /// </summary>
    Task<Usuario?> BuscarPorLoginAsync(string login, CancellationToken ct);

    /// <summary>
    /// O carimbo de segurança atual e se o usuário está ativo (null se não
    /// existe). Cada requisição confere o carimbo do token contra este.
    /// </summary>
    Task<(Guid Carimbo, bool Ativo)?> SituacaoDoLoginAsync(Guid usuarioId, CancellationToken ct);

    /// <summary>Todos os usuários, ativos e inativos (tela de Usuários do Admin).</summary>
    Task<List<Usuario>> ListarAsync(CancellationToken ct);

    Task<Usuario?> BuscarAsync(Guid id, CancellationToken ct);

    /// <summary>O usuário com este código do PDV (null se não há).</summary>
    Task<Usuario?> BuscarPorCodigoPdvAsync(int codigo, CancellationToken ct);

    /// <summary>O maior código do PDV já dado (0 se nenhum): o próximo é este + 1.</summary>
    Task<int> MaiorCodigoPdvAsync(CancellationToken ct);

    void Adicionar(Usuario usuario);

    void RegistrarAcesso(RegistroDeAcesso registro);

    Task SalvarAsync(CancellationToken ct);
}
