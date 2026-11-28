namespace Mercadinho.Application.Comum;

/// <summary>O registro pedido não existe (a API responde 404).</summary>
public class RecursoNaoEncontradoException(string mensagem) : Exception(mensagem);

/// <summary>
/// O pedido é válido, mas bate com algo que já existe, como um CNPJ
/// repetido (a API responde 409).
/// </summary>
public class ConflitoException(string mensagem) : Exception(mensagem);

/// <summary>Login recusado: senha errada, conta bloqueada ou inativa (401).</summary>
public class NaoAutorizadoException(string mensagem) : Exception(mensagem);

/// <summary>Um serviço de fora (como a consulta de CNPJ) não respondeu (503).</summary>
public class ServicoIndisponivelException(string mensagem) : Exception(mensagem);
