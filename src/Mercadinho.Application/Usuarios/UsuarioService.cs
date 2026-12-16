using System.Security.Cryptography;
using Mercadinho.Application.Autenticacao;
using Mercadinho.Application.Comum;
using Mercadinho.Domain.Entities;
using Mercadinho.Domain.Enums;

namespace Mercadinho.Application.Usuarios;

/// <summary>Uma linha da tela de Usuários. Nunca leva o hash da senha.</summary>
public record UsuarioDto(
    Guid Id,
    string Nome,
    string? Email,
    string Perfil,
    bool Ativo,
    DateTime CriadoEm,
    DateTime? UltimoAcessoEm,
    bool Bloqueado,
    string? CodigoPdv = null)
{
    public static UsuarioDto De(Usuario u, DateTime agoraUtc) => new(
        u.Id, u.Nome, u.Email, u.Perfil.ToString(), u.Ativo, u.CriadoEm, u.UltimoAcessoEm, u.EstaBloqueado(agoraUtc),
        u.CodigoPdvFormatado);
}

/// <param name="Perfil">"Admin", "Gerente" ou "Operador".</param>
/// <param name="Email">Obrigatório para Admin e Gerente; o Operador não usa.</param>
/// <param name="Senha">Senha inicial, que o Admin passa para a pessoa (mínimo 8 caracteres). O Operador não usa.</param>
public record CriarUsuarioRequest(string Nome, string? Email, string Perfil, string? Senha);

public record AlterarUsuarioRequest(string Nome, string? Email, string Perfil);

public record DefinirSenhaRequest(string NovaSenha);

/// <summary>
/// Cadastro de usuários, só para o Admin. Usuário não é apagado: é desativado,
/// para as movimentações antigas continuarem mostrando quem fez.
///
/// Trocar perfil, senha ou desativar derruba os logins abertos daquela pessoa
/// (o carimbo de segurança muda). E a loja nunca fica sem um Admin ativo: o
/// Admin não pode se desativar nem tirar o próprio perfil de Admin.
/// </summary>
public class UsuarioService(IUsuarioRepositorio repositorio, IHasherDeSenha hasher, TimeProvider relogio)
{
    private DateTime Agora => relogio.GetUtcNow().UtcDateTime;

    public async Task<List<UsuarioDto>> ListarAsync(CancellationToken ct) =>
        (await repositorio.ListarAsync(ct)).Select(u => UsuarioDto.De(u, Agora)).ToList();

    public async Task<UsuarioDto> CriarAsync(CriarUsuarioRequest dados, CancellationToken ct)
    {
        var perfil = LerPerfil(dados.Perfil);
        if (perfil == Perfil.Operador)
            return await CriarOperadorAsync(dados.Nome ?? "", ct);

        AutenticacaoService.ValidarSenhaNova(dados.Senha);
        var usuario = new Usuario(dados.Nome ?? "", dados.Email ?? "", hasher.Gerar(dados.Senha!), perfil);
        await ConferirEmailLivre(usuario.Email!, null, ct);

        repositorio.Adicionar(usuario);
        await repositorio.SalvarAsync(ct);
        return UsuarioDto.De(usuario, Agora);
    }

    /// <summary>
    /// Operador do caixa: só o nome. O código do PDV é o próximo da sequência
    /// (0001, 0002...) e a senha é sorteada e jogada fora: ele entra só com o código.
    /// </summary>
    private async Task<UsuarioDto> CriarOperadorAsync(string nome, CancellationToken ct)
    {
        var proximo = await repositorio.MaiorCodigoPdvAsync(ct) + 1;
        if (proximo > Usuario.MaiorCodigoPdv)
            throw new ConflitoException($"Os códigos do PDV acabaram (o último é {Usuario.MaiorCodigoPdv}).");

        var senhaSorteada = Convert.ToHexString(RandomNumberGenerator.GetBytes(32));
        var usuario = Usuario.NovoOperador(nome, proximo, hasher.Gerar(senhaSorteada));
        repositorio.Adicionar(usuario);
        await repositorio.SalvarAsync(ct);
        return UsuarioDto.De(usuario, Agora);
    }

    public async Task<UsuarioDto> AlterarAsync(Guid id, AlterarUsuarioRequest dados, Guid quemPede, CancellationToken ct)
    {
        var usuario = await Carregar(id, ct);
        var perfil = LerPerfil(dados.Perfil);
        if (usuario.Perfil == Perfil.Admin && perfil != Perfil.Admin)
        {
            if (id == quemPede)
                throw new ArgumentException("Você não pode tirar o seu próprio perfil de Admin.", nameof(dados));
            await ConferirOutroAdminAtivo(id, ct);
        }

        // Operador (código do PDV) e conta do gerenciamento (e-mail e senha) são cadastros diferentes.
        if (perfil != usuario.Perfil && (perfil == Perfil.Operador || usuario.Perfil == Perfil.Operador))
            throw new ArgumentException(
                "Operador do PDV e conta do gerenciamento são cadastros diferentes: crie um usuário novo.", nameof(dados));

        usuario.Renomear(dados.Nome ?? "");
        if (usuario.Perfil != Perfil.Operador)
        {
            usuario.AlterarEmail(dados.Email ?? "");
            await ConferirEmailLivre(usuario.Email!, id, ct);
        }
        usuario.AlterarPerfil(perfil);
        await repositorio.SalvarAsync(ct);
        return UsuarioDto.De(usuario, Agora);
    }

    public async Task DesativarAsync(Guid id, Guid quemPede, CancellationToken ct)
    {
        var usuario = await Carregar(id, ct);
        if (id == quemPede)
            throw new ArgumentException("Você não pode desativar o seu próprio usuário.", nameof(id));
        if (usuario.Perfil == Perfil.Admin)
            await ConferirOutroAdminAtivo(id, ct);
        usuario.Desativar();
        await repositorio.SalvarAsync(ct);
    }

    public async Task AtivarAsync(Guid id, CancellationToken ct)
    {
        var usuario = await Carregar(id, ct);
        usuario.Ativar();
        await repositorio.SalvarAsync(ct);
    }

    /// <summary>O Admin define uma senha nova (a pessoa esqueceu). Também destrava o login.</summary>
    public async Task DefinirSenhaAsync(Guid id, DefinirSenhaRequest dados, CancellationToken ct)
    {
        var usuario = await Carregar(id, ct);
        if (usuario.Perfil == Perfil.Operador)
            throw new ArgumentException("O Operador não usa senha: entra no PDV só com o código.", nameof(id));
        AutenticacaoService.ValidarSenhaNova(dados.NovaSenha);
        usuario.DefinirSenhaHash(hasher.Gerar(dados.NovaSenha));
        await repositorio.SalvarAsync(ct);
    }

    private static Perfil LerPerfil(string? texto) =>
        Enum.TryParse<Perfil>(texto, ignoreCase: true, out var p) && Enum.IsDefined(p) && !int.TryParse(texto, out _)
            ? p
            : throw new ArgumentException("Perfil inválido: escolha Admin, Gerente ou Operador.", nameof(texto));

    private async Task<Usuario> Carregar(Guid id, CancellationToken ct) =>
        await repositorio.BuscarAsync(id, ct) ?? throw new RecursoNaoEncontradoException($"Usuário {id} não encontrado.");

    private async Task ConferirEmailLivre(string email, Guid? exceto, CancellationToken ct)
    {
        var lista = await repositorio.ListarAsync(ct);
        if (lista.Any(u => u.Email == email && u.Id != exceto))
            throw new ConflitoException($"Já existe um usuário com o e-mail {email}.");
    }

    private async Task ConferirOutroAdminAtivo(Guid id, CancellationToken ct)
    {
        var lista = await repositorio.ListarAsync(ct);
        if (!lista.Any(u => u.Id != id && u.Ativo && u.Perfil == Perfil.Admin))
            throw new ArgumentException("A loja precisa de pelo menos um Admin ativo.", nameof(id));
    }
}
