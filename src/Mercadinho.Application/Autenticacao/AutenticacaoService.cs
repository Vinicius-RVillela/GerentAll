using Mercadinho.Application.Comum;
using Mercadinho.Domain.Entities;
using Mercadinho.Domain.Enums;

namespace Mercadinho.Application.Autenticacao;

public class AutenticacaoService(
    IUsuarioRepositorio repositorio,
    IHasherDeSenha hasher,
    IGeradorDeToken gerador,
    IEnviadorDeEmail email,
    CodigosDeRedefinicao codigos,
    TimeProvider relogio)
{
    public const int TamanhoMinimoSenha = 8;
    public const int TamanhoMaximoSenha = 128;

    private const string LoginInvalido = "Usuário ou senha inválidos.";
    private const string CodigoInvalido = "Código inválido ou expirado.";
    private const string SoNoPdv = "Operador entra pelo botão PDV da tela de login, com o código.";
    private const string CodigoDoPdvInvalido = "Código de operador não encontrado ou desativado.";

    // Hash de uma senha qualquer, conferido quando o usuário não existe.
    // Assim a resposta leva o mesmo tempo e não entrega quais logins existem.
    // Estático: o serviço é criado a cada requisição, e gerar o hash custa
    // tanto quanto conferir (calcular de novo deixaria o login falso mais lento).
    private static string? _hashFalso;
    private string HashFalso => _hashFalso ??= hasher.Gerar(Guid.NewGuid().ToString());

    private DateTime Agora => relogio.GetUtcNow().UtcDateTime;

    public async Task<SessaoDto> EntrarAsync(EntrarRequest dados, string? ip, CancellationToken ct)
    {
        var login = dados.Login ?? "";
        var senha = dados.Senha ?? "";
        var usuario = await repositorio.BuscarPorLoginAsync(login, ct);

        if (usuario is null)
        {
            hasher.Conferir(senha, HashFalso);
            await Registrar(login, null, sucesso: false, ip, ct);
            throw new NaoAutorizadoException(LoginInvalido);
        }

        if (usuario.EstaBloqueado(Agora))
        {
            await Registrar(login, usuario.Id, sucesso: false, ip, ct);
            var ate = usuario.BloqueadoAte!.Value;
            var minutos = Math.Max(1, (int)Math.Ceiling((ate - Agora).TotalMinutes));
            throw new NaoAutorizadoException(
                $"Muitas senhas erradas. Tente de novo em {minutos} minuto(s).");
        }

        if (!usuario.Ativo || !hasher.Conferir(senha, usuario.SenhaHash))
        {
            if (usuario.Ativo)
                usuario.RegistrarFalhaDeLogin(Agora);
            await Registrar(login, usuario.Id, sucesso: false, ip, ct);
            throw new NaoAutorizadoException(LoginInvalido);
        }

        // O Operador não entra no gerenciamento: só no PDV, com o código.
        if (usuario.Perfil == Perfil.Operador)
        {
            await Registrar(login, usuario.Id, sucesso: false, ip, ct);
            throw new NaoAutorizadoException(SoNoPdv);
        }

        usuario.RegistrarLoginComSucesso(Agora);
        await Registrar(login, usuario.Id, sucesso: true, ip, ct);

        var token = gerador.Gerar(usuario);
        return new SessaoDto(token.Token, token.ExpiraEmUtc, usuario.Nome, usuario.Perfil.ToString());
    }

    /// <summary>
    /// O Operador entra no PDV pela tela de login, só com o código (1 a 4
    /// números: "7" é o 0007). O token dele só abre as rotas do PDV.
    /// </summary>
    public async Task<SessaoDto> EntrarNoPdvAsync(EntrarNoPdvRequest dados, string? ip, CancellationToken ct)
    {
        var texto = (dados.Codigo ?? "").Trim();
        var codigo = texto.Length is >= 1 and <= 4 && texto.All(char.IsAsciiDigit) ? int.Parse(texto) : 0;
        var registro = $"PDV {(codigo > 0 ? codigo.ToString("D4") : "?")}";
        var usuario = codigo > 0 ? await repositorio.BuscarPorCodigoPdvAsync(codigo, ct) : null;

        if (usuario is null || usuario.Perfil != Perfil.Operador || !usuario.Ativo)
        {
            await Registrar(registro, usuario?.Id, sucesso: false, ip, ct);
            throw new NaoAutorizadoException(CodigoDoPdvInvalido);
        }

        usuario.RegistrarLoginComSucesso(Agora);
        await Registrar(registro, usuario.Id, sucesso: true, ip, ct);

        var token = gerador.Gerar(usuario);
        return new SessaoDto(token.Token, token.ExpiraEmUtc, usuario.Nome, usuario.Perfil.ToString());
    }

    /// <summary>
    /// Confere o login e a senha de um Gerente ou Admin no caixa (desconto no
    /// item). Erra a senha: conta para o bloqueio do gerente e vai para o
    /// registro de acessos, como no login. Recusa com 400, não 401: o 401
    /// derrubaria a sessão de quem está no caixa.
    /// </summary>
    public async Task<Usuario> ConferirGerenteAsync(string? login, string? senha, string? ip, CancellationToken ct)
    {
        const string Invalido = "Usuário ou senha do gerente inválidos.";
        var usuario = await repositorio.BuscarPorLoginAsync(login ?? "", ct);
        if (usuario is null)
        {
            hasher.Conferir(senha ?? "", HashFalso);
            await Registrar(login ?? "", null, sucesso: false, ip, ct);
            throw new ArgumentException(Invalido);
        }
        if (usuario.EstaBloqueado(Agora))
        {
            await Registrar(login ?? "", usuario.Id, sucesso: false, ip, ct);
            throw new ArgumentException("Muitas senhas erradas para este gerente. Espere alguns minutos.");
        }
        if (!usuario.Ativo || !hasher.Conferir(senha ?? "", usuario.SenhaHash))
        {
            if (usuario.Ativo)
                usuario.RegistrarFalhaDeLogin(Agora);
            await Registrar(login ?? "", usuario.Id, sucesso: false, ip, ct);
            throw new ArgumentException(Invalido);
        }
        if (usuario.Perfil is not (Perfil.Admin or Perfil.Gerente))
            throw new ArgumentException($"{usuario.Nome} não é gerente: peça para um Gerente ou o Admin autorizar.");

        await Registrar(login ?? "", usuario.Id, sucesso: true, ip, ct);
        return usuario;
    }

    /// <summary>
    /// Manda o código por e-mail se o login existir. Quem chama não fica
    /// sabendo se existe: a resposta é sempre a mesma.
    /// </summary>
    public async Task SolicitarCodigoAsync(EsqueciSenhaRequest dados, CancellationToken ct)
    {
        var usuario = await repositorio.BuscarPorLoginAsync(dados.Login ?? "", ct);
        // O Operador não tem senha nem e-mail: não há o que redefinir.
        if (usuario is null || !usuario.Ativo || usuario.Email is null || usuario.Perfil == Perfil.Operador)
            return;

        // null: já pediu códigos demais nesta hora. Não manda e-mail (evita
        // encher a caixa da pessoa) e a resposta continua igual para quem pediu.
        var codigo = codigos.Gerar(usuario.Id);
        if (codigo is null)
            return;

        var minutos = (int)CodigosDeRedefinicao.Validade.TotalMinutes;
        await email.EnviarAsync(
            ModelosDeEmail.CodigoParaTrocarSenha(usuario.Email, usuario.Nome, codigo, minutos), ct);
    }

    public async Task RedefinirSenhaAsync(RedefinirSenhaRequest dados, CancellationToken ct)
    {
        ValidarSenhaNova(dados.NovaSenha);

        var usuario = await repositorio.BuscarPorLoginAsync(dados.Login ?? "", ct);
        if (usuario is null || !usuario.Ativo || usuario.Perfil == Perfil.Operador || !codigos.Usar(usuario.Id, dados.Codigo))
            throw new ArgumentException(CodigoInvalido);

        // Trocar o hash também zera o bloqueio e invalida os logins abertos.
        usuario.DefinirSenhaHash(hasher.Gerar(dados.NovaSenha));
        await repositorio.SalvarAsync(ct);
    }

    /// <summary>Cria o administrador inicial se ainda não existir. Não mexe na senha de quem já existe.</summary>
    public async Task<bool> CriarAdministradorAsync(string nome, string emailAdmin, string senha,
                                                    CancellationToken ct)
    {
        if (await repositorio.BuscarPorLoginAsync(emailAdmin, ct) is not null)
            return false;

        ValidarSenhaNova(senha);
        repositorio.Adicionar(new Usuario(nome, emailAdmin, hasher.Gerar(senha), Perfil.Admin));
        await repositorio.SalvarAsync(ct);
        return true;
    }

    /// <summary>Regra de toda senha nova (troca pelo e-mail e senha definida pelo Admin).</summary>
    internal static void ValidarSenhaNova(string? senha)
    {
        if (string.IsNullOrWhiteSpace(senha) || senha.Length < TamanhoMinimoSenha)
            throw new ArgumentException($"A senha precisa ter pelo menos {TamanhoMinimoSenha} caracteres.");
        if (senha.Length > TamanhoMaximoSenha)
            throw new ArgumentException($"A senha pode ter no máximo {TamanhoMaximoSenha} caracteres.");
    }

    private async Task Registrar(string login, Guid? usuarioId, bool sucesso, string? ip, CancellationToken ct)
    {
        repositorio.RegistrarAcesso(new RegistroDeAcesso(login, usuarioId, sucesso, ip, Agora));
        await repositorio.SalvarAsync(ct);
    }
}
