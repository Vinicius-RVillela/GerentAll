using Mercadinho.Application.Categorias;
using Mercadinho.Application.Comum;
using Mercadinho.Application.Fornecedores;
using Mercadinho.Application.Lojas;
using Mercadinho.Domain.Entities;
using Mercadinho.Domain.Precos;
using Mercadinho.Domain.ValueObjects;

namespace Mercadinho.Application.Produtos;

/// <summary>
/// Cadastro de produtos. As regras de cada campo ficam na entidade
/// <see cref="Produto"/>; aqui ficam as que dependem de outros registros:
/// código de barras sem repetir, categoria e fornecedor existentes.
/// </summary>
public class ProdutoService(
    IProdutoRepositorio repositorio,
    ICategoriaRepositorio categorias,
    IFornecedorRepositorio fornecedores,
    ILojaRepositorio lojas)
{
    public async Task<List<ProdutoDto>> ListarAsync(FiltroDeProdutos filtro, CancellationToken ct)
    {
        var despesas = await Despesas(ct);
        return (await repositorio.ListarAsync(filtro, ct)).Select(p => ProdutoDto.De(p, despesas)).ToList();
    }

    public async Task<ProdutoDto> BuscarAsync(Guid id, CancellationToken ct) =>
        ProdutoDto.De(await Carregar(id, ct), await Despesas(ct));

    /// <summary>Acha pelo código interno (o 1, 2, 3... que as pessoas usam).</summary>
    public async Task<ProdutoDto> BuscarPorCodigoAsync(int codigo, CancellationToken ct) =>
        ProdutoDto.De(
            await repositorio.BuscarPorCodigoAsync(codigo, ct)
            ?? throw new RecursoNaoEncontradoException($"Nenhum produto com o código {codigo}."),
            await Despesas(ct));

    /// <summary>Põe o produto na tabela do fornecedor; null tira de qualquer tabela.</summary>
    public async Task<ProdutoDto> TrocarFornecedorAsync(Guid id, Guid? fornecedorId, CancellationToken ct)
    {
        var produto = await Carregar(id, ct);
        produto.DefinirFornecedor(await LerFornecedor(produto, fornecedorId, ct));
        await repositorio.SalvarAsync(ct);
        return ProdutoDto.De(produto, await Despesas(ct));
    }

    public async Task<ProdutoDto> CriarAsync(SalvarProdutoRequest dados, CancellationToken ct)
    {
        var produto = new Produto(dados.Nome, dados.Unidade, dados.PrecoCusto, dados.PrecoVenda,
            LerCodigoBarras(dados.CodigoBarras), dados.Descricao, dados.EstoqueMinimo);
        produto.DefinirPerda(dados.PerdaPercentual);
        await AplicarVinculos(produto, dados, ct);
        await GarantirCodigoBarrasLivre(produto, ct);

        repositorio.Adicionar(produto);
        await repositorio.SalvarAsync(ct);
        return ProdutoDto.De(produto, await Despesas(ct));
    }

    public async Task<ProdutoDto> AtualizarAsync(Guid id, SalvarProdutoRequest dados, CancellationToken ct)
    {
        var produto = await Carregar(id, ct);
        produto.Renomear(dados.Nome);
        produto.AlterarDescricao(dados.Descricao);
        produto.DefinirUnidade(dados.Unidade);
        produto.DefinirPrecos(dados.PrecoCusto, dados.PrecoVenda);
        produto.DefinirEstoqueMinimo(dados.EstoqueMinimo);
        produto.DefinirPerda(dados.PerdaPercentual);
        produto.DefinirCodigoBarras(LerCodigoBarras(dados.CodigoBarras));
        await AplicarVinculos(produto, dados, ct);
        await GarantirCodigoBarrasLivre(produto, ct);

        await repositorio.SalvarAsync(ct);
        return ProdutoDto.De(produto, await Despesas(ct));
    }

    public async Task DesativarAsync(Guid id, CancellationToken ct)
    {
        (await Carregar(id, ct)).Desativar();
        await repositorio.SalvarAsync(ct);
    }

    public async Task AtivarAsync(Guid id, CancellationToken ct)
    {
        (await Carregar(id, ct)).Ativar();
        await repositorio.SalvarAsync(ct);
    }

    private async Task<ParametrosDeVenda> Despesas(CancellationToken ct) =>
        (await lojas.BuscarAsync(ct))?.Despesas ?? ParametrosDeVenda.Nenhuma;

    private async Task<Produto> Carregar(Guid id, CancellationToken ct) =>
        await repositorio.BuscarAsync(id, ct)
        ?? throw new RecursoNaoEncontradoException($"Produto {id} não encontrado.");

    private static CodigoBarras? LerCodigoBarras(string? texto)
    {
        if (string.IsNullOrWhiteSpace(texto))
            return null;
        return CodigoBarras.TentarCriar(texto, out var codigo)
            ? codigo
            : throw new ArgumentException(
                "Código de barras inválido: o EAN-13 tem 13 números e o último confere os outros.", "codigoBarras");
    }

    private async Task GarantirCodigoBarrasLivre(Produto p, CancellationToken ct)
    {
        if (p.CodigoBarras is { } codigo && await repositorio.CodigoBarrasEmUsoAsync(codigo, p.Id, ct))
            throw new ConflitoException($"Já existe um produto com o código de barras {codigo}.");
    }

    // Categoria e fornecedor desativados não entram em produto novo, mas um
    // produto que já estava ligado a eles pode ser salvo sem trocar.
    private async Task AplicarVinculos(Produto p, SalvarProdutoRequest dados, CancellationToken ct)
    {
        Categoria? categoria = null;
        if (dados.CategoriaId is { } categoriaId)
        {
            categoria = await categorias.BuscarAsync(categoriaId, ct)
                ?? throw new ArgumentException("Categoria não encontrada.", "categoriaId");
            if (!categoria.Ativo && p.CategoriaId != categoriaId)
                throw new ArgumentException($"A categoria {categoria.Nome} está desativada.", "categoriaId");
        }

        var fornecedor = await LerFornecedor(p, dados.FornecedorId, ct);
        p.DefinirCategoria(categoria);
        p.DefinirFornecedor(fornecedor);
    }

    private async Task<Fornecedor?> LerFornecedor(Produto p, Guid? fornecedorId, CancellationToken ct)
    {
        if (fornecedorId is not { } id)
            return null;
        var fornecedor = await fornecedores.BuscarAsync(id, ct)
            ?? throw new ArgumentException("Fornecedor não encontrado.", "fornecedorId");
        if (!fornecedor.Ativo && p.FornecedorId != id)
            throw new ArgumentException($"O fornecedor {fornecedor.RazaoSocial} está desativado.", "fornecedorId");
        return fornecedor;
    }
}
