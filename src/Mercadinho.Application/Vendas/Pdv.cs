using Mercadinho.Domain.Enums;
using Mercadinho.Domain.Vendas;

namespace Mercadinho.Application.Vendas;

/// <summary>O turno aberto do caixa, com o que já foi vendido e retirado nele.</summary>
public record SessaoDeCaixaDto(
    Guid Id,
    string Caixa,
    DateTime AbertaEm,
    decimal ValorAbertura,
    int Vendas,
    decimal TotalVendido,
    decimal TotalSangrias = 0m,
    decimal DinheiroDisponivel = 0m);

public record AbrirCaixaRequest(decimal ValorAbertura);

/// <summary>O dinheiro contado na gaveta ao fechar o caixa.</summary>
public record FecharCaixaRequest(decimal ValorContado);

/// <summary>Retirada de dinheiro da gaveta durante o turno aberto.</summary>
public record RegistrarSangriaRequest(decimal Valor, string Motivo);

/// <summary>Uma sangria registrada no turno.</summary>
public record SangriaDto(
    Guid Id,
    decimal Valor,
    string Motivo,
    string Usuario,
    DateTime OcorridaEm);

/// <summary>Quanto entrou em cada forma de pagamento (no dinheiro, já sem o troco).</summary>
public record TotalPorFormaDto(FormaDePagamento Forma, decimal Valor);

/// <summary>O resumo do turno que acabou de fechar.</summary>
public record FechamentoDeCaixaDto(
    Guid SessaoId,
    string Caixa,
    DateTime AbertaEm,
    DateTime FechadaEm,
    decimal ValorAbertura,
    int Vendas,
    decimal TotalVendido,
    List<TotalPorFormaDto> PorForma,
    // Troco inicial + o dinheiro das vendas (sem o troco dado) - sangrias.
    decimal DinheiroEsperado,
    decimal ValorContado,
    // Contado - esperado: negativo é falta na gaveta.
    decimal Diferenca,
    decimal TotalSangrias = 0m);

/// <summary>Um produto achado pelo caixa: o preço é o do cadastro e o saldo é o de agora.</summary>
public record ProdutoDoPdvDto(
    Guid Id,
    int Codigo,
    string? CodigoBarras,
    string Nome,
    Unidade Unidade,
    decimal Preco,
    decimal Saldo);

/// <summary>Achar o cliente no caixa pelo código (K7QM) ou pelo CPF. Um dos dois.</summary>
public record ClienteDoPdvRequest(string? Codigo, string? Cpf);

/// <summary>
/// O que o caixa precisa do cliente: nome, desconto e se está bloqueado. Sem
/// endereço nem motivo do bloqueio e com o CPF mascarado (LGPD, art. 6º, III).
/// </summary>
public record ClienteDoPdvDto(
    Guid Id,
    string Codigo,
    string Nome,
    string? Cpf,
    bool Bloqueado,
    decimal DescontoPercentual);

public record ItemDaVendaRequest(Guid ProdutoId, decimal Quantidade);

public record PagamentoRequest(FormaDePagamento Forma, decimal Valor);

/// <summary>
/// A venda inteira, mandada pelo caixa ao finalizar. Os preços e o desconto
/// quem calcula é a API; o caixa manda só o que passou e como o cliente pagou.
/// </summary>
public record NovaVendaRequest(Guid? ClienteId, List<ItemDaVendaRequest> Itens, List<PagamentoRequest> Pagamentos);

public record VendaFinalizadaDto(
    Guid Id,
    long Numero,
    decimal Subtotal,
    decimal Desconto,
    decimal Total,
    decimal Troco,
    string? Cliente,
    DateTime FinalizadaEm);

/// <summary>Uma venda do turno, para o relatório de vendas do caixa.</summary>
public record VendaDoTurnoDto(
    long Numero,
    DateTime FinalizadaEm,
    string? Cliente,
    int Produtos,
    decimal Subtotal,
    decimal Desconto,
    decimal Total,
    // "Dinheiro, Pix"
    string Formas);

/// <summary>O relatório de vendas do turno aberto: resumo, sangrias e cada venda (a mais nova primeiro).</summary>
public record RelatorioDoTurnoDto(
    string Caixa,
    DateTime AbertaEm,
    decimal ValorAbertura,
    int Vendas,
    decimal TotalVendido,
    decimal TotalDeDescontos,
    List<TotalPorFormaDto> PorForma,
    decimal DinheiroEsperado,
    List<VendaDoTurnoDto> Lista,
    decimal TotalSangrias = 0m,
    List<SangriaDto>? Sangrias = null);

/// <summary>O que entrou num turno do caixa (só vendas finalizadas).</summary>
public record ResumoDaSessao(int Vendas, decimal Total, Dictionary<FormaDePagamento, decimal> LiquidoPorForma);

public interface IPdvRepositorio
{
    /// <summary>O caixa do PDV (o primeiro ativo). Se a loja ainda não tem nenhum, cria o "Caixa 1".</summary>
    Task<(byte Id, string Nome)> CaixaAsync(CancellationToken ct);

    Task<SessaoDeCaixa?> SessaoAbertaAsync(byte caixaId, CancellationToken ct);

    Task<ResumoDaSessao> ResumoAsync(Guid sessaoId, CancellationToken ct);

    /// <summary>Soma das sangrias registradas no turno.</summary>
    Task<decimal> TotalSangriasAsync(Guid sessaoId, CancellationToken ct);

    /// <summary>As sangrias do turno, da mais nova para a mais antiga.</summary>
    Task<List<SangriaDto>> SangriasAsync(Guid sessaoId, CancellationToken ct);

    /// <summary>Nome do usuário para compor o retorno da sangria recém-registrada.</summary>
    Task<string> NomeDoUsuarioAsync(Guid usuarioId, CancellationToken ct);

    /// <summary>As vendas finalizadas do turno, da mais nova para a mais antiga.</summary>
    Task<List<VendaDoTurnoDto>> VendasAsync(Guid sessaoId, CancellationToken ct);

    void Adicionar(SessaoDeCaixa sessao);

    void Adicionar(SangriaDeCaixa sangria);

    /// <summary>Grava a venda com os itens, os pagamentos e as saídas do estoque.</summary>
    void Adicionar(Venda venda);

    /// <summary>
    /// Roda a ação numa transação com a linha do turno e as dos produtos
    /// travadas (sempre na mesma ordem, para duas vendas não travarem uma à
    /// outra). Com o turno travado, fechar o caixa ou fazer sangria espera a operação terminar.
    /// </summary>
    Task<T> ComProdutosTravadosAsync<T>(Guid sessaoId, IReadOnlyCollection<Guid> produtos, Func<Task<T>> acao,
        CancellationToken ct);

    /// <summary>Grava; se o banco recusar por regra (trigger), lança RegraDoBancoException.</summary>
    Task SalvarAsync(CancellationToken ct);
}

public static class Pdv
{
    /// <summary>Dinheiro físico esperado na gaveta: abertura + vendas em dinheiro (sem troco) - sangrias.</summary>
    public static decimal DinheiroDisponivel(SessaoDeCaixa sessao, ResumoDaSessao resumo, decimal totalSangrias) =>
        sessao.ValorAbertura + resumo.LiquidoPorForma.GetValueOrDefault(FormaDePagamento.Dinheiro) - totalSangrias;

    /// <summary>A linha do relatório do turno a partir da venda gravada.</summary>
    public static VendaDoTurnoDto VendaDoTurno(Venda v, string? cliente) => new(
        v.Numero,
        v.FinalizadaEm ?? v.IniciadaEm,
        cliente,
        v.Itens.Select(i => i.ProdutoId).Distinct().Count(),
        v.Subtotal,
        v.Desconto,
        v.Subtotal - v.Desconto,
        string.Join(", ", v.Pagamentos.OrderBy(p => p.Forma).Select(p => p.Forma switch
        {
            FormaDePagamento.Debito => "Débito",
            FormaDePagamento.Credito => "Crédito",
            _ => p.Forma.ToString(),
        })));
}