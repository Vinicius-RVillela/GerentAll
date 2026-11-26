using Mercadinho.Application.Comum;
using Mercadinho.Domain.Entities;
using Mercadinho.Domain.ValueObjects;

namespace Mercadinho.Application.Fornecedores;

/// <summary>
/// Casos de uso do cadastro de fornecedores. As regras de cada campo
/// ficam na entidade <see cref="Fornecedor"/>; aqui ficam as regras que
/// dependem de outros registros, como o CNPJ não poder se repetir.
/// </summary>
public class FornecedorService(IFornecedorRepositorio repositorio)
{
    public async Task<List<FornecedorDto>> ListarAsync(
        string? busca, bool incluirInativos, CancellationToken ct)
    {
        var fornecedores = await repositorio.ListarAsync(busca, incluirInativos, ct);
        return fornecedores.Select(FornecedorDto.De).ToList();
    }

    public async Task<FornecedorDto> BuscarAsync(Guid id, CancellationToken ct) =>
        FornecedorDto.De(await Carregar(id, ct));

    public async Task<FornecedorDto> CriarAsync(
        SalvarFornecedorRequest dados, CancellationToken ct)
    {
        var cnpj = LerCnpj(dados.Cnpj);
        await GarantirCnpjLivre(cnpj, ignorarId: null, ct);

        var fornecedor = new Fornecedor(cnpj, dados.RazaoSocial);
        AplicarOpcionais(fornecedor, dados);

        repositorio.Adicionar(fornecedor);
        await repositorio.SalvarAsync(ct);
        return FornecedorDto.De(fornecedor);
    }

    public async Task<FornecedorDto> AtualizarAsync(
        Guid id, SalvarFornecedorRequest dados, CancellationToken ct)
    {
        var fornecedor = await Carregar(id, ct);
        var cnpj = LerCnpj(dados.Cnpj);
        await GarantirCnpjLivre(cnpj, ignorarId: id, ct);

        fornecedor.DefinirCnpj(cnpj);
        fornecedor.AlterarRazaoSocial(dados.RazaoSocial);
        AplicarOpcionais(fornecedor, dados);

        await repositorio.SalvarAsync(ct);
        return FornecedorDto.De(fornecedor);
    }

    public async Task DesativarAsync(Guid id, CancellationToken ct)
    {
        var fornecedor = await Carregar(id, ct);
        fornecedor.Desativar();
        await repositorio.SalvarAsync(ct);
    }

    public async Task AtivarAsync(Guid id, CancellationToken ct)
    {
        var fornecedor = await Carregar(id, ct);
        fornecedor.Ativar();
        await repositorio.SalvarAsync(ct);
    }

    private async Task<Fornecedor> Carregar(Guid id, CancellationToken ct) =>
        await repositorio.BuscarAsync(id, ct)
        ?? throw new RecursoNaoEncontradoException($"Fornecedor {id} não encontrado.");

    private static Cnpj LerCnpj(string? texto) =>
        Cnpj.TentarCriar(texto, out var cnpj)
            ? cnpj
            : throw new ArgumentException("CNPJ inválido.", "cnpj");

    private async Task GarantirCnpjLivre(Cnpj cnpj, Guid? ignorarId, CancellationToken ct)
    {
        if (await repositorio.CnpjEmUsoAsync(cnpj, ignorarId, ct))
            throw new ConflitoException(
                $"Já existe um fornecedor com o CNPJ {cnpj.Formatado}.");
    }

    // Todos os métodos aceitam null ou texto em branco e limpam o campo.
    private static void AplicarOpcionais(Fornecedor f, SalvarFornecedorRequest dados)
    {
        f.AlterarNomeFantasia(dados.NomeFantasia);
        f.AlterarTelefone(dados.Telefone);
        f.AlterarEmail(dados.Email);
    }
}
