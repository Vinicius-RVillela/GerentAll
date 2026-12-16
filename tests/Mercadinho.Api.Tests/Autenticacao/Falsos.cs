using Mercadinho.Application.Autenticacao;
using Mercadinho.Domain.Entities;

namespace Mercadinho.Api.Tests.Autenticacao;

public class UsuarioRepositorioEmMemoria : IUsuarioRepositorio
{
    public List<Usuario> Usuarios { get; } = [];
    public List<RegistroDeAcesso> Acessos { get; } = [];

    public Task<Usuario?> BuscarPorLoginAsync(string login, CancellationToken ct)
    {
        var texto = (login ?? "").Trim();
        var email = Usuario.NormalizarEmail(texto);
        var porEmail = Usuarios.FirstOrDefault(u => u.Email == email);
        if (porEmail is not null)
            return Task.FromResult<Usuario?>(porEmail);

        var porNome = Usuarios
            .Where(u => string.Equals(u.Nome, texto, StringComparison.OrdinalIgnoreCase))
            .ToList();
        return Task.FromResult(porNome.Count == 1 ? porNome[0] : null);
    }

    public Task<(Guid Carimbo, bool Ativo)?> SituacaoDoLoginAsync(Guid usuarioId, CancellationToken ct) =>
        Task.FromResult(Usuarios.FirstOrDefault(u => u.Id == usuarioId) is { } u
            ? ((Guid, bool)?)(u.CarimboSeguranca, u.Ativo)
            : null);

    public Task<List<Usuario>> ListarAsync(CancellationToken ct) =>
        Task.FromResult(Usuarios.OrderByDescending(u => u.Ativo).ThenBy(u => u.Nome).ToList());

    public Task<Usuario?> BuscarAsync(Guid id, CancellationToken ct) =>
        Task.FromResult(Usuarios.FirstOrDefault(u => u.Id == id));

    public Task<Usuario?> BuscarPorCodigoPdvAsync(int codigo, CancellationToken ct) =>
        Task.FromResult(Usuarios.FirstOrDefault(u => u.CodigoPdv == codigo));

    public Task<int> MaiorCodigoPdvAsync(CancellationToken ct) =>
        Task.FromResult(Usuarios.Max(u => u.CodigoPdv) ?? 0);

    public void Adicionar(Usuario usuario) => Usuarios.Add(usuario);

    public void RegistrarAcesso(RegistroDeAcesso registro) => Acessos.Add(registro);

    public Task SalvarAsync(CancellationToken ct) => Task.CompletedTask;
}

/// <summary>Guarda os e-mails em vez de enviar.</summary>
public class CaixaDeEntradaFalsa : IEnviadorDeEmail
{
    public List<MensagemDeEmail> Recebidos { get; } = [];

    public Task EnviarAsync(MensagemDeEmail mensagem, CancellationToken ct)
    {
        Recebidos.Add(mensagem);
        return Task.CompletedTask;
    }
}

public class RelogioDeTeste(DateTimeOffset inicio) : TimeProvider
{
    public DateTimeOffset Agora { get; set; } = inicio;

    public override DateTimeOffset GetUtcNow() => Agora;
}
