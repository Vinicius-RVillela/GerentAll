using GerentAll.Domain.Enums;
using GerentAll.Domain.Vendas;

namespace GerentAll.Application.Vendas;

/// <summary>O turno aberto do caixa, com o que já foi vendido e retirado nele.</summary>
public record SessaoDeCaixaDto(
    Guid Id,
    string Caixa,
    DateTime AbertaEm,
    decimal ValorAbertura,
    int Vendas,
    decimal TotalVendido,
    decimal TotalSangrias = 0m,
    decimal DinheiroDisponivel = 0m,
    decimal TotalSuprimentos = 0m);

public record AbrirCaixaRequest(decimal ValorAbertura);

/// <summary>O dinheiro contado na gaveta ao fechar o caixa.</summary>
public record FecharCaixaRequest(decimal ValorContado, string? Justificativa = null);

/// <summary>Retirada de dinheiro da gaveta durante o turno aberto.</summary>
/// <param name="ChaveDeIdempotencia">Gerada no PDV: reenviar a mesma sangria não registra duas vezes.</param>
public record RegistrarSangriaRequest(decimal Valor, string Motivo, Guid? ChaveDeIdempotencia = null);

/// <summary>Uma sangria registrada no turno.</summary>
public record SangriaDto(
    Guid Id,
    decimal Valor,
    string Motivo,
    string Usuario,
    DateTime OcorridaEm);

/// <summary>Reforço de troco: dinheiro que entra na gaveta no turno aberto.</summary>
/// <param name="ChaveDeIdempotencia">Gerada no PDV: reenviar o mesmo suprimento não registra duas vezes.</param>
public record RegistrarSuprimentoRequest(decimal Valor, string Motivo, Guid? ChaveDeIdempotencia = null);

/// <summary>Um suprimento registrado no turno.</summary>
public record SuprimentoDto(
    Guid Id,
    decimal Valor,
    string Motivo,
    string Usuario,
    DateTime OcorridaEm);

/// <summary>Login e senha de um Gerente ou Admin para autorizar o desconto no item (F7).</summary>
public record AutorizarDescontoRequest(string Login, string Senha);

/// <summary>A autorização do gerente: o caixa manda o token junto com a venda.</summary>
public record AutorizacaoDeDescontoDto(string Token, string Gerente, DateTime ExpiraEm);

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
    // Troco inicial + o dinheiro das vendas (sem o troco dado) + suprimentos - sangrias.
    decimal DinheiroEsperado,
    decimal ValorContado,
    // Contado - esperado: negativo é falta na gaveta.
    decimal Diferenca,
    decimal TotalSangrias = 0m,
    decimal TotalSuprimentos = 0m,
    string Operador = "",
    // Todos os descontos do turno: itens, cliente e venda.
    decimal Descontos = 0m,
    string? Justificativa = null,
    // O relatório em 40 colunas, linha a linha, para a impressora do cupom.
    List<string>? Impressao = null,
    // Fiado que os clientes pagaram em dinheiro neste turno (entra no esperado).
    decimal RecebimentosEmDinheiro = 0m);

/// <summary>
/// A 2ª via do fechamento: a fotografia gravada ao fechar, o hash dela e se ainda
/// bate (Integro). Fechamento é null se o conteúdo guardado não puder ser lido.
/// </summary>
public record ReimpressaoDoFechamentoDto(
    FechamentoDeCaixaDto? Fechamento,
    DateTime GeradoEm,
    string Hash,
    bool Integro,
    DateTime ReimpressoEm,
    List<string> Impressao);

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
    decimal DescontoPercentual,
    // Fiado: quanto ainda cabe no limite (null = não pode comprar no fiado) e, se não pode, por quê.
    decimal? FiadoDisponivel = null,
    string? MotivoSemFiado = null);

/// <summary>Um produto da venda. Desconto: em reais, no produto inteiro (F7, com a autorização do gerente).</summary>
public record ItemDaVendaRequest(Guid ProdutoId, decimal Quantidade, decimal Desconto = 0m);

public record PagamentoRequest(FormaDePagamento Forma, decimal Valor);

/// <summary>
/// A venda inteira, mandada pelo caixa ao finalizar. Os preços e o desconto
/// quem calcula é a API; o caixa manda só o que passou e como o cliente pagou.
/// Com desconto no item ou na venda toda (em reais, depois do desconto do
/// cliente), manda também o token da autorização do gerente.
/// A chave de idempotência (UUID gerado no PDV, RN-6.6) faz o reenvio da mesma
/// venda, depois de uma queda da API, devolver a venda que já foi gravada.
/// </summary>
public record NovaVendaRequest(
    Guid? ClienteId,
    List<ItemDaVendaRequest> Itens,
    List<PagamentoRequest> Pagamentos,
    string? AutorizacaoDeDesconto = null,
    decimal DescontoNaVenda = 0m,
    Guid? ChaveDeIdempotencia = null,
    // Fiado acima do limite (RN-3.5): o token do gerente, emitido por /pdv/autorizacao-de-fiado.
    string? AutorizacaoDeFiado = null,
    // CPF do consumidor na NFC-e, se ele pediu. Só vale com o módulo NFC-e ligado; senão é ignorado.
    string? CpfNaNota = null);

/// <summary>Subtotal: antes de qualquer desconto. Desconto: os dos itens (F7) mais o do cliente.</summary>
public record VendaFinalizadaDto(
    Guid Id,
    long Numero,
    decimal Subtotal,
    decimal Desconto,
    decimal Total,
    decimal Troco,
    string? Cliente,
    DateTime FinalizadaEm);

/// <summary>Um produto no cupom: os pedaços de lotes diferentes já somados.</summary>
public record ItemDoCupomDto(string Nome, decimal Quantidade, Unidade Unidade, decimal Preco, decimal Bruto, decimal Desconto);

/// <summary>O que o cliente entregou numa forma de pagamento (no dinheiro, com o troco dentro).</summary>
public record PagamentoDoCupomDto(FormaDePagamento Forma, decimal Valor);

/// <summary>
/// O cupom (não fiscal) de uma venda já fechada, para reimprimir. Subtotal antes
/// de qualquer desconto; Desconto = itens + cliente + venda toda.
/// </summary>
public record CupomDaVendaDto(
    long Numero,
    DateTime FinalizadaEm,
    string Operador,
    string? Cliente,
    string? Loja,
    string? Cnpj,
    List<ItemDoCupomDto> Itens,
    decimal Subtotal,
    decimal Desconto,
    decimal Total,
    List<PagamentoDoCupomDto> Pagamentos,
    decimal Troco,
    // Só com o módulo NFC-e ligado: o que se sabe da nota desta venda.
    global::GerentAll.Application.Nfce.NfceDoCupomDto? Nfce = null);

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

/// <summary>O relatório de vendas do turno aberto: resumo, sangrias, suprimentos e cada venda (a mais nova primeiro).</summary>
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
    List<SangriaDto>? Sangrias = null,
    decimal TotalSuprimentos = 0m,
    List<SuprimentoDto>? Suprimentos = null,
    decimal RecebimentosEmDinheiro = 0m);

/// <summary>O que entrou num turno do caixa (só vendas finalizadas).</summary>
/// <summary>RecebimentosEmDinheiro: o fiado que os clientes pagaram na gaveta neste turno (entra no dinheiro esperado).</summary>
public record ResumoDaSessao(int Vendas, decimal Total, Dictionary<FormaDePagamento, decimal> LiquidoPorForma,
    decimal RecebimentosEmDinheiro = 0m);

public interface IPdvRepositorio
{
    /// <summary>O caixa do PDV (o primeiro ativo). Se a loja ainda não tem nenhum, cria o "Caixa 1".</summary>
    Task<(byte Id, string Nome)> CaixaAsync(CancellationToken ct);

    Task<SessaoDeCaixa?> SessaoAbertaAsync(byte caixaId, CancellationToken ct);

    /// <summary>Um turno pelo id, aberto ou fechado.</summary>
    Task<SessaoDeCaixa?> SessaoAsync(Guid sessaoId, CancellationToken ct);

    /// <summary>O turno pelo id, já para alterar (fechar), ou null se não existe.</summary>
    Task<SessaoDeCaixa?> SessaoParaAlterarAsync(Guid sessaoId, CancellationToken ct);

    Task<string> NomeDoCaixaAsync(byte caixaId, CancellationToken ct);

    /// <summary>A fotografia do fechamento do turno (null se o turno fechou antes da 2.0).</summary>
    Task<RelatorioDeFechamento?> FotografiaAsync(Guid sessaoId, CancellationToken ct);

    Task<ResumoDaSessao> ResumoAsync(Guid sessaoId, CancellationToken ct);

    /// <summary>Soma das sangrias registradas no turno.</summary>
    Task<decimal> TotalSangriasAsync(Guid sessaoId, CancellationToken ct);

    /// <summary>As sangrias do turno, da mais nova para a mais antiga.</summary>
    Task<List<SangriaDto>> SangriasAsync(Guid sessaoId, CancellationToken ct);

    /// <summary>Soma dos suprimentos (reforço de troco) registrados no turno.</summary>
    Task<decimal> TotalSuprimentosAsync(Guid sessaoId, CancellationToken ct);

    /// <summary>Os suprimentos do turno, do mais novo para o mais antigo.</summary>
    Task<List<SuprimentoDto>> SuprimentosAsync(Guid sessaoId, CancellationToken ct);

    /// <summary>Nome do usuário para compor o retorno da sangria recém-registrada.</summary>
    Task<string> NomeDoUsuarioAsync(Guid usuarioId, CancellationToken ct);

    /// <summary>As vendas finalizadas do turno, da mais nova para a mais antiga.</summary>
    Task<List<VendaDoTurnoDto>> VendasAsync(Guid sessaoId, CancellationToken ct);

    /// <summary>A venda finalizada pelo número, com os itens e os pagamentos (null se não existe).</summary>
    Task<Venda?> VendaFinalizadaAsync(long numero, CancellationToken ct);

    /// <summary>
    /// O próximo número de venda: da faixa normal (1 a 899.999) ou, em contingência, da faixa
    /// que começa em 900.000. Chamado com o turno travado, logo antes de gravar a venda.
    /// </summary>
    Task<long> ProximoNumeroDeVendaAsync(bool contingencia, CancellationToken ct);

    /// <summary>A venda gravada com esta chave de idempotência, com itens e pagamentos (null se não há).</summary>
    Task<Venda?> VendaPorChaveAsync(Guid chave, CancellationToken ct);

    Task<SangriaDeCaixa?> SangriaPorChaveAsync(Guid chave, CancellationToken ct);

    Task<SuprimentoDeCaixa?> SuprimentoPorChaveAsync(Guid chave, CancellationToken ct);

    void Adicionar(SessaoDeCaixa sessao);

    void Adicionar(SangriaDeCaixa sangria);

    void Adicionar(SuprimentoDeCaixa suprimento);

    /// <summary>Grava a venda com os itens, os pagamentos e as saídas do estoque.</summary>
    void Adicionar(Venda venda);

    void Adicionar(RelatorioDeFechamento fotografia);

    /// <summary>Trava só a linha do turno, na transação já aberta (a devolução em dinheiro a usa).</summary>
    Task TravarSessaoAsync(Guid sessaoId, CancellationToken ct);

    /// <summary>
    /// Roda a ação numa transação com a linha do turno e as dos produtos
    /// travadas (sempre na mesma ordem, para duas vendas não travarem uma à
    /// outra). Com o turno travado, fechar o caixa, sangria e suprimento esperam a operação terminar.
    /// </summary>
    Task<T> ComProdutosTravadosAsync<T>(Guid sessaoId, IReadOnlyCollection<Guid> produtos, Func<Task<T>> acao,
        CancellationToken ct, Guid? clienteId = null);

    /// <summary>Grava; se o banco recusar por regra (trigger), lança RegraDoBancoException.</summary>
    Task SalvarAsync(CancellationToken ct);
}

public static class Pdv
{
    /// <summary>Dinheiro físico esperado na gaveta: abertura + vendas em dinheiro (sem troco) + fiado recebido em dinheiro + suprimentos - sangrias.</summary>
    public static decimal DinheiroDisponivel(SessaoDeCaixa sessao, ResumoDaSessao resumo, decimal totalSangrias,
        decimal totalSuprimentos = 0m) =>
        sessao.ValorAbertura + resumo.LiquidoPorForma.GetValueOrDefault(FormaDePagamento.Dinheiro)
        + resumo.RecebimentosEmDinheiro + totalSuprimentos - totalSangrias;

    /// <summary>O dinheiro que deve estar na gaveta deste turno agora.</summary>
    public static async Task<decimal> DinheiroNaGavetaAsync(IPdvRepositorio pdv, SessaoDeCaixa sessao, CancellationToken ct)
    {
        var resumo = await pdv.ResumoAsync(sessao.Id, ct);
        var totalSangrias = await pdv.TotalSangriasAsync(sessao.Id, ct);
        var totalSuprimentos = await pdv.TotalSuprimentosAsync(sessao.Id, ct);
        return DinheiroDisponivel(sessao, resumo, totalSangrias, totalSuprimentos);
    }

    /// <summary>
    /// A linha do relatório do turno a partir da venda gravada (com os itens).
    /// Subtotal antes de qualquer desconto; desconto = itens (F7) + cliente.
    /// </summary>
    public static VendaDoTurnoDto VendaDoTurno(Venda v, string? cliente) => new(
        v.Numero,
        v.FinalizadaEm ?? v.IniciadaEm,
        cliente,
        v.Itens.Select(i => i.ProdutoId).Distinct().Count(),
        v.Subtotal + v.DescontoNosItens,
        v.Desconto + v.DescontoNosItens,
        v.Subtotal - v.Desconto,
        string.Join(", ", v.Pagamentos.OrderBy(p => p.Forma).Select(p => NomeDaForma(p.Forma))));

    /// <summary>O nome da forma para as pessoas: Dinheiro, Pix, Débito, Crédito, Vale.</summary>
    public static string NomeDaForma(FormaDePagamento forma) => forma switch
    {
        FormaDePagamento.Debito => "Débito",
        FormaDePagamento.Credito => "Crédito",
        _ => forma.ToString(),
    };
}