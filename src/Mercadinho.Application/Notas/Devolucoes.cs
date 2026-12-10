using Mercadinho.Application.Comum;
using Mercadinho.Application.Financeiro;
using Mercadinho.Domain.Entities;
using Mercadinho.Domain.Notas;
using Mercadinho.Domain.ValueObjects;

namespace Mercadinho.Application.Notas;

/// <summary>Quanto de um item chegou, na unidade da loja (a mesma da conferência no coletor).</summary>
public record ItemRecebido(int NumeroItem, decimal QuantidadeNaLoja);

/// <summary>
/// Recebimento da nota. Sem itens: chegou tudo. Com itens: só o contado entra
/// no estoque, e o que faltou vira uma devolução ao fornecedor. Item que não
/// vem na lista chegou inteiro.
/// </summary>
public record ReceberNotaRequest(IReadOnlyList<ItemRecebido>? Itens = null, string? MotivoDaDevolucao = null);

public record ItemDaDevolucaoDto(
    int NumeroItem,
    string CodigoFornecedor,
    string Descricao,
    string? Gtin,
    string? UnidadeComercial,
    /// <summary>Na unidade do fornecedor (a da NF-e de devolução).</summary>
    decimal Quantidade,
    /// <summary>Na unidade da loja (o que faltou na contagem).</summary>
    decimal QuantidadeNaLoja,
    decimal ValorUnitario,
    decimal ValorTotal);

public record DevolucaoDto(
    Guid Id,
    Guid NotaEntradaId,
    int NotaNumero,
    int NotaSerie,
    string NotaChave,
    DateTime NotaEmissao,
    Guid FornecedorId,
    string Fornecedor,
    string FornecedorDocumento,
    StatusDaDevolucao Status,
    string Motivo,
    decimal ValorTotal,
    /// <summary>Quanto abateu das contas a pagar da nota.</summary>
    decimal ValorAbatido,
    /// <summary>O que não coube nas contas (já estavam pagas): crédito a receber do fornecedor.</summary>
    decimal CreditoComFornecedor,
    int? NumeroNota,
    string? ChaveAcesso,
    DateTime CriadaEm,
    DateTime? EmitidaEm,
    IReadOnlyList<ItemDaDevolucaoDto>? Itens);

public record RegistrarEmissaoRequest(int Numero, string? Chave = null);

public record CancelarDevolucaoRequest(string? Motivo = null);

/// <summary>A devolução com a nota e o fornecedor (para mostrar sem buscar de novo).</summary>
public record DevolucaoCompleta(Devolucao Devolucao, NotaDeEntrada Nota, Fornecedor Fornecedor);

public interface IDevolucaoRepositorio
{
    /// <summary>Com os itens, a nota e o fornecedor, rastreada.</summary>
    Task<DevolucaoCompleta?> BuscarAsync(Guid id, CancellationToken ct);

    Task<List<DevolucaoCompleta>> ListarAsync(StatusDaDevolucao? status, Guid? notaEntradaId, CancellationToken ct);

    void Adicionar(Devolucao devolucao);
    Task SalvarAsync(CancellationToken ct);
}

/// <summary>
/// Devoluções ao fornecedor (geradas no recebimento da nota). Aqui: listar,
/// registrar o número da NF-e de devolução emitida e cancelar.
/// </summary>
public class DevolucaoService(
    IDevolucaoRepositorio devolucoes,
    IContaAPagarRepositorio contas,
    TimeProvider relogio)
{
    public async Task<List<DevolucaoDto>> ListarAsync(StatusDaDevolucao? status, Guid? notaEntradaId, CancellationToken ct)
    {
        var lista = await devolucoes.ListarAsync(status, notaEntradaId, ct);
        // Uma consulta por nota, não por devolução (a mesma nota pode ter várias).
        var pagamentosPorNota = new Dictionary<Guid, List<Domain.Financeiro.PagamentoDaConta>>();
        var resultado = new List<DevolucaoDto>();
        foreach (var d in lista)
        {
            if (!pagamentosPorNota.TryGetValue(d.Nota.Id, out var pagamentos))
                pagamentosPorNota[d.Nota.Id] = pagamentos =
                    (await contas.DaNotaAsync(d.Nota.Id, ct)).SelectMany(c => c.Pagamentos).ToList();
            resultado.Add(Dto(d, pagamentos.Where(p => p.DevolucaoId == d.Devolucao.Id).Sum(p => p.Valor), comItens: false));
        }
        return resultado;
    }

    public async Task<DevolucaoDto> BuscarAsync(Guid id, CancellationToken ct)
    {
        var d = await Achar(id, ct);
        return Dto(d, await Abatido(d.Devolucao, ct), comItens: true);
    }

    public async Task<DevolucaoDto> RegistrarEmissaoAsync(Guid id, RegistrarEmissaoRequest dados, Guid usuarioId, CancellationToken ct)
    {
        ChaveDeAcesso? chave = null;
        if (!string.IsNullOrWhiteSpace(dados.Chave))
        {
            if (!ChaveDeAcesso.TentarCriar(dados.Chave, out var c))
                throw new ArgumentException("A chave de acesso da nota de devolução é inválida (o dígito não confere).", "chave");
            chave = c;
        }
        var d = await Achar(id, ct);
        d.Devolucao.RegistrarEmissao(dados.Numero, chave, usuarioId, relogio.GetUtcNow().UtcDateTime);
        await devolucoes.SalvarAsync(ct);
        return Dto(d, await Abatido(d.Devolucao, ct), comItens: true);
    }

    /// <summary>Cancela a devolução ainda não emitida e tira o abatimento das contas da nota.</summary>
    public async Task<DevolucaoDto> CancelarAsync(Guid id, CancellationToken ct)
    {
        var d = await Achar(id, ct);
        d.Devolucao.Cancelar();
        foreach (var conta in await contas.DaNotaAsync(d.Nota.Id, ct))
            conta.RemoverAbatimentos(d.Devolucao.Id);
        await devolucoes.SalvarAsync(ct);
        return Dto(d, 0, comItens: true);
    }

    private async Task<DevolucaoCompleta> Achar(Guid id, CancellationToken ct) =>
        await devolucoes.BuscarAsync(id, ct) ?? throw new RecursoNaoEncontradoException("Devolução não encontrada.");

    private async Task<decimal> Abatido(Devolucao d, CancellationToken ct) =>
        (await contas.DaNotaAsync(d.NotaEntradaId, ct))
            .SelectMany(c => c.Pagamentos).Where(p => p.DevolucaoId == d.Id).Sum(p => p.Valor);

    public static DevolucaoDto Dto(DevolucaoCompleta x, decimal abatido, bool comItens)
    {
        var (d, n, f) = x;
        var credito = d.Status == StatusDaDevolucao.Cancelada ? 0 : Math.Max(0, d.ValorTotal - abatido);
        return new DevolucaoDto(d.Id, n.Id, n.Numero, n.Serie, n.ChaveAcesso.Valor, n.DataEmissao, f.Id,
            f.NomeFantasia ?? f.RazaoSocial, f.DocumentoFormatado, d.Status, d.Motivo, d.ValorTotal, abatido, credito,
            d.NumeroNota, d.ChaveAcesso?.Valor, d.CriadaEm, d.EmitidaEm,
            comItens
                ? d.Itens.OrderBy(i => i.NumeroItem).Select(i => new ItemDaDevolucaoDto(i.NumeroItem, i.CodigoFornecedor,
                    i.Descricao, i.Gtin, i.UnidadeComercial, i.Quantidade, i.QuantidadeNaLoja, i.ValorUnitario, i.ValorTotal)).ToList()
                : null);
    }
}
