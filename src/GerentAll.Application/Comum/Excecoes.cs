namespace GerentAll.Application.Comum;

/// <summary>O registro pedido não existe (a API responde 404).</summary>
public class RecursoNaoEncontradoException(string mensagem) : Exception(mensagem);

/// <summary>
/// O pedido é válido, mas bate com algo que já existe, como um CNPJ
/// repetido (a API responde 409).
/// </summary>
public class ConflitoException(string mensagem) : Exception(mensagem);

/// <summary>Login recusado: senha errada, conta bloqueada ou inativa (401).</summary>
public class NaoAutorizadoException(string mensagem) : Exception(mensagem);

/// <summary>Está logado, mas o perfil não pode ver este registro (403).</summary>
public class AcessoNegadoException(string mensagem) : Exception(mensagem);

/// <summary>Um serviço de fora (como a consulta de CNPJ) não respondeu (503).</summary>
public class ServicoIndisponivelException(string mensagem) : Exception(mensagem);

/// <summary>
/// O banco recusou por uma regra dele (trigger), como saldo negativo.
/// A mensagem é para o usuário ler (a API responde 409).
/// </summary>
public class RegraDoBancoException(string mensagem) : Exception(mensagem);

/// <summary>
/// O banco recusou a chave de idempotência (índice único) porque outra requisição
/// com a mesma chave gravou primeiro. Quem pegou a exceção relê o que ficou gravado.
/// </summary>
public class ChaveDeIdempotenciaRepetidaException() : Exception("Esta chave já foi usada.");

/// <summary>Quem está logado nesta requisição (null fora de uma requisição com login).</summary>
public interface IUsuarioAtual
{
    Guid? Id { get; }

    /// <summary>
    /// De onde veio a requisição, para a auditoria: GERENCIAMENTO, PDV,
    /// COLETOR ou SISTEMA (fora de uma requisição).
    /// </summary>
    string Origem => Domain.Auditoria.OrigemDaAuditoria.Sistema;

    /// <summary>IP de quem fez a requisição (null fora de uma requisição).</summary>
    string? Ip => null;
}

public static class UsuarioAtualExtensions
{
    /// <summary>O id de quem está logado. Rota com login sempre tem; sem ele, 401.</summary>
    public static Guid IdObrigatorio(this IUsuarioAtual usuario) =>
        usuario.Id ?? throw new NaoAutorizadoException("Entre de novo para continuar.");
}

public static class ArgumentExceptionExtensions
{
    /// <summary>A mensagem da <see cref="ArgumentException"/> sem o sufixo <c>(Parameter '...')</c>.</summary>
    public static string MensagemSemParametro(this ArgumentException e) =>
        string.IsNullOrEmpty(e.ParamName)
            ? e.Message
            : e.Message.Replace($" (Parameter '{e.ParamName}')", "");
}
