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

    public void Adicionar(Usuario usuario) => Usuarios.Add(usuario);

    public void RegistrarAcesso(RegistroDeAcesso registro) => Acessos.Add(registro);

    public Task SalvarAsync(CancellationToken ct) => Task.CompletedTask;
}

/// <summary>Guarda os e-mails em vez de enviar.</summary>
public class CaixaDeEntradaFalsa : IEnviadorDeEmail
{
    public List<(string Para, string Assunto, string Corpo)> Recebidos { get; } = [];

    public Task EnviarAsync(string para, string assunto, string corpo, CancellationToken ct)
    {
        Recebidos.Add((para, assunto, corpo));
        return Task.CompletedTask;
    }
}

public class RelogioDeTeste(DateTimeOffset inicio) : TimeProvider
{
    public DateTimeOffset Agora { get; set; } = inicio;

    public override DateTimeOffset GetUtcNow() => Agora;
}
