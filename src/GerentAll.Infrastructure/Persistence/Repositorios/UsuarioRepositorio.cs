using GerentAll.Application.Autenticacao;
using GerentAll.Domain.Entities;
using Microsoft.EntityFrameworkCore;

namespace GerentAll.Infrastructure.Persistence.Repositorios;

public class UsuarioRepositorio(AppDbContext db) : IUsuarioRepositorio
{
    public async Task<Usuario?> BuscarPorLoginAsync(string login, CancellationToken ct)
    {
        var texto = (login ?? "").Trim();
        if (texto.Length == 0)
            return null;

        var email = Usuario.NormalizarEmail(texto);
        var porEmail = await db.Usuarios.FirstOrDefaultAsync(u => u.Email == email, ct);
        if (porEmail is not null)
            return porEmail;

        // A coluna nome não é única: só aceita o nome se houver um usuário só.
        var porNome = await db.Usuarios.Where(u => u.Nome == texto).OrderBy(u => u.Id).Take(2).ToListAsync(ct);
        return porNome.Count == 1 ? porNome[0] : null;
    }

    public async Task<(Guid Carimbo, bool Ativo)?> SituacaoDoLoginAsync(Guid usuarioId, CancellationToken ct)
    {
        var u = await db.Usuarios.AsNoTracking().Where(x => x.Id == usuarioId)
            .Select(x => new { x.CarimboSeguranca, x.Ativo }).FirstOrDefaultAsync(ct);
        return u is null ? null : (u.CarimboSeguranca, u.Ativo);
    }

    public Task<List<Usuario>> ListarAsync(CancellationToken ct) =>
        db.Usuarios.OrderByDescending(u => u.Ativo).ThenBy(u => u.Nome).ToListAsync(ct);

    public Task<Usuario?> BuscarAsync(Guid id, CancellationToken ct) =>
        db.Usuarios.FirstOrDefaultAsync(u => u.Id == id, ct);

    public Task<Usuario?> BuscarPorCodigoPdvAsync(int codigo, CancellationToken ct) =>
        db.Usuarios.FirstOrDefaultAsync(u => u.CodigoPdv == codigo, ct);

    public async Task<int> MaiorCodigoPdvAsync(CancellationToken ct) =>
        await db.Usuarios.MaxAsync(u => u.CodigoPdv, ct) ?? 0;

    public void Adicionar(Usuario usuario) => db.Usuarios.Add(usuario);

    public void RegistrarAcesso(RegistroDeAcesso registro) => db.RegistrosDeAcesso.Add(registro);

    public Task SalvarAsync(CancellationToken ct) => db.SaveChangesAsync(ct);
}
