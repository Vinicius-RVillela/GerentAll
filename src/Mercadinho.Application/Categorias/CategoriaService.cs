using Mercadinho.Application.Comum;
using Mercadinho.Domain.Entities;

namespace Mercadinho.Application.Categorias;

/// <summary>
/// Casos de uso do cadastro de categorias. As regras do nome (vazio,
/// tamanho, espaços) ficam na entidade <see cref="Categoria"/>; aqui fica
/// a regra que depende das outras categorias: o nome não pode se repetir.
/// </summary>
public class CategoriaService(ICategoriaRepositorio repositorio)
{
    public async Task<List<CategoriaDto>> ListarAsync(
        string? busca, bool incluirInativas, CancellationToken ct)
    {
        var categorias = await repositorio.ListarAsync(busca, incluirInativas, ct);
        return categorias.Select(CategoriaDto.De).ToList();
    }

    public async Task<CategoriaDto> BuscarAsync(Guid id, CancellationToken ct) =>
        CategoriaDto.De(await Carregar(id, ct));

    public async Task<CategoriaDto> CriarAsync(
        SalvarCategoriaRequest dados, CancellationToken ct)
    {
        // 1) A entidade valida e limpa o nome ("  Bebidas " vira "Bebidas").
        var categoria = new Categoria(dados.Nome);

        // 2) Só depois confere se o nome LIMPO já existe.
        await GarantirNomeLivre(categoria.Nome, ignorarId: null, ct);

        repositorio.Adicionar(categoria);
        await repositorio.SalvarAsync(ct);
        return CategoriaDto.De(categoria);
    }

    public async Task<CategoriaDto> RenomearAsync(
        Guid id, SalvarCategoriaRequest dados, CancellationToken ct)
    {
        var categoria = await Carregar(id, ct);
        categoria.Renomear(dados.Nome);

        // Ignora a própria categoria: renomear "Bebidas" para "bebidas"
        // não pode conflitar consigo mesma.
        await GarantirNomeLivre(categoria.Nome, ignorarId: id, ct);

        await repositorio.SalvarAsync(ct);
        return CategoriaDto.De(categoria);
    }

    public async Task DesativarAsync(Guid id, CancellationToken ct)
    {
        var categoria = await Carregar(id, ct);
        categoria.Desativar();
        await repositorio.SalvarAsync(ct);
    }

    public async Task AtivarAsync(Guid id, CancellationToken ct)
    {
        var categoria = await Carregar(id, ct);
        categoria.Ativar();
        await repositorio.SalvarAsync(ct);
    }

    private async Task<Categoria> Carregar(Guid id, CancellationToken ct) =>
        await repositorio.BuscarAsync(id, ct)
        ?? throw new RecursoNaoEncontradoException($"Categoria {id} não encontrada.");

    private async Task GarantirNomeLivre(string nome, Guid? ignorarId, CancellationToken ct)
    {
        if (await repositorio.NomeEmUsoAsync(nome, ignorarId, ct))
            throw new ConflitoException($"Já existe uma categoria chamada \"{nome}\".");
    }
}
