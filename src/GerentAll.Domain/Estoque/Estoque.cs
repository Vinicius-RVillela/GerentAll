using System.Text.Json.Serialization;
using GerentAll.Domain.Entities;
using GerentAll.Domain.Enums;

namespace GerentAll.Domain.Estoque;

/// <summary>
/// Tipos de lançamento do livro-razão do estoque.
/// Não mude a ordem nem remova itens: só acrescente novos no final.
/// </summary>
[JsonConverter(typeof(JsonStringEnumConverter<TipoDeMovimentacao>))]
public enum TipoDeMovimentacao
{
    /// <summary>Mercadoria que chegou (compra, nota de entrada). Quantidade positiva.</summary>
    Entrada,

    /// <summary>Saída por venda lançada à mão. Quantidade negativa.</summary>
    Venda,

    /// <summary>Produto que estragou, venceu ou quebrou. Quantidade negativa.</summary>
    Avaria,

    /// <summary>Mercadoria devolvida ao fornecedor. Quantidade negativa.</summary>
    DevolucaoFornecedor,

    /// <summary>Cliente devolveu o produto. Quantidade positiva.</summary>
    DevolucaoCliente,

    /// <summary>Correção de inventário. Pode ser positiva ou negativa.</summary>
    Ajuste,
}

public static class Unidades
{
    /// <summary>KG e L podem ter 0,350; UN, CX e FD só inteiros.</summary>
}

/// <summary>Pequenas ajudas de texto usadas pelas classes deste arquivo.</summary>
internal static class Textos
{
    /// <summary>Tira os espaços das pontas. Texto vazio (ou só espaços) vira null.</summary>
    public static string? LimparOuNulo(string? texto) =>
        string.IsNullOrWhiteSpace(texto) ? null : texto.Trim();
}

/// <summary>Lote de um produto, com o código do fabricante e a validade (se tiver).</summary>
public class Lote
{
    public const int TamanhoMaximoCodigo = 40;

    public Guid Id { get; private set; } = Guid.CreateVersion7();
    public Guid ProdutoId { get; private set; }
    public string? Codigo { get; private set; }
    public DateOnly? Validade { get; private set; }

    private Lote() { }

    public Lote(Guid produtoId, string? codigo, DateOnly? validade)
    {
        var codigoLimpo = Textos.LimparOuNulo(codigo);

        if (codigoLimpo?.Length > TamanhoMaximoCodigo)
            throw new ArgumentException($"O código do lote pode ter no máximo {TamanhoMaximoCodigo} caracteres.", nameof(codigo));
        if (codigoLimpo is null && validade is null)
            throw new ArgumentException("Lote precisa de código ou de validade.", nameof(codigo));

        ProdutoId = produtoId;
        Codigo = codigoLimpo;
        Validade = validade;
    }
}

/// <summary>
/// Uma linha do livro-razão do estoque. Nunca é alterada nem apagada: o
/// saldo é a soma das quantidades (entrada positiva, saída negativa).
/// O banco confere tudo de novo no trigger tg_mov_valida e nos CHECKs da tabela.
///
/// Para criar uma movimentação, use os métodos estáticos (Entrada, Venda,
/// Avaria, DevolucaoDeCliente, Ajuste). O construtor é privado de propósito:
/// assim não existe movimentação inválida.
/// </summary>
public class MovimentacaoDeEstoque
{
    public const int TamanhoMaximoMotivo = 200;

    public long Id { get; private set; }
    public Guid ProdutoId { get; private set; }
    public Guid? LoteId { get; private set; }
    public Lote? Lote { get; private set; }
    public TipoDeMovimentacao Tipo { get; private set; }
    public decimal Quantidade { get; private set; }
    public decimal? CustoUnitario { get; private set; }
    public string? Motivo { get; private set; }
    public Guid? NotaEntradaId { get; private set; }

    /// <summary>Venda do caixa que originou a movimentação. Obrigatória na devolução de cliente.</summary>
    public Guid? VendaId { get; private set; }

    /// <summary>A <see cref="DevolucaoDeCliente"/> desta linha (as devoluções antigas não têm).</summary>
    public Guid? DevolucaoDeClienteId { get; private set; }

    public Guid UsuarioId { get; private set; }
    public DateTime OcorridoEm { get; private set; }

    /// <summary>Usado só pelo EF Core para ler do banco.</summary>
    private MovimentacaoDeEstoque() { }

    private MovimentacaoDeEstoque(Produto produto, TipoDeMovimentacao tipo, decimal quantidade, Guid usuarioId,
        DateTime quando, string? motivo = null, decimal? custo = null, Lote? lote = null, Guid? notaId = null,
        Guid? vendaId = null, Guid? devolucaoId = null)
    {
        var motivoLimpo = Textos.LimparOuNulo(motivo);

        // A ordem importa só para qual erro aparece primeiro quando há mais de um problema.
        if (produto.EhServico)
            throw new ArgumentException($"{produto.Nome} é serviço: não tem estoque.", nameof(produto));
        ValidarQuantidade(produto, quantidade);
        ValidarSinalDaQuantidade(tipo, quantidade);
        ValidarLote(produto, lote);
        ValidarMotivo(tipo, motivoLimpo);
        ValidarCusto(custo);

        ProdutoId = produto.Id;
        Tipo = tipo;
        Quantidade = quantidade;
        UsuarioId = usuarioId;
        OcorridoEm = quando;
        Motivo = motivoLimpo;
        CustoUnitario = custo is null ? null : decimal.Round(custo.Value, 4);
        Lote = lote;
        LoteId = lote?.Id;
        NotaEntradaId = notaId;
        VendaId = vendaId;
        DevolucaoDeClienteId = devolucaoId;
    }

    // ------------------------------------------------------------------
    // Criação de movimentações (a quantidade sempre chega POSITIVA)
    // ------------------------------------------------------------------

    /// <summary>Mercadoria que chegou. A quantidade entra no estoque.</summary>
    public static MovimentacaoDeEstoque Entrada(Produto produto, decimal quantidade, decimal? custoUnitario,
        Guid usuarioId, DateTime quando, Lote? lote = null, Guid? notaId = null, string? motivo = null)
    {
        ExigirQuantidadePositiva("entrada", quantidade);
        return new(produto, TipoDeMovimentacao.Entrada, quantidade, usuarioId, quando, motivo, custoUnitario, lote, notaId);
    }

    /// <summary>Produto que estragou, venceu ou quebrou. A quantidade vem positiva e sai do estoque.</summary>
    public static MovimentacaoDeEstoque Avaria(Produto produto, decimal quantidade, string motivo,
        decimal saldoAtual, Guid usuarioId, DateTime quando, Lote? lote = null, decimal? saldoDoLote = null)
    {
        ExigirQuantidadePositiva("avaria", quantidade);
        ExigirSaldoSuficiente(quantidade, saldoAtual, lote, saldoDoLote);
        return new(produto, TipoDeMovimentacao.Avaria, -quantidade, usuarioId, quando, motivo, lote: lote);
    }

    /// <summary>
    /// Saída por venda. A quantidade vem positiva e sai do estoque. Sem
    /// <paramref name="vendaId"/> é a venda lançada à mão (não entra no
    /// faturamento); com ele, é a saída de uma venda do caixa.
    /// </summary>
    public static MovimentacaoDeEstoque Venda(Produto produto, decimal quantidade, decimal saldoAtual,
        Guid usuarioId, DateTime quando, Lote? lote = null, decimal? saldoDoLote = null, string? motivo = null,
        Guid? vendaId = null)
    {
        if (!produto.Ativo)
            throw new ArgumentException("Produto desativado não pode ser vendido.", nameof(produto));

        ExigirQuantidadePositiva("venda", quantidade);
        ExigirSaldoSuficiente(quantidade, saldoAtual, lote, saldoDoLote);
        return new(produto, TipoDeMovimentacao.Venda, -quantidade, usuarioId, quando, motivo, lote: lote,
            vendaId: vendaId);
    }

    /// <summary>
    /// Cliente devolveu o produto de uma venda do caixa. A quantidade vem positiva e
    /// volta para o estoque. O banco exige a venda de origem (venda_id) e a nossa
    /// regra exige o motivo. Se o produto voltou estragado, registre também uma
    /// Avaria em seguida (assim o histórico mostra as duas coisas).
    /// </summary>
    public static MovimentacaoDeEstoque DevolucaoDeCliente(Produto produto, Guid vendaId, decimal quantidade,
        string motivo, Guid usuarioId, DateTime quando, Lote? lote = null, Guid? devolucaoId = null)
    {
        if (vendaId == Guid.Empty)
            throw new ArgumentException("Informe a venda de origem da devolução.", nameof(vendaId));

        ExigirQuantidadePositiva("devolução", quantidade);
        return new(produto, TipoDeMovimentacao.DevolucaoCliente, quantidade, usuarioId, quando, motivo,
            lote: lote, vendaId: vendaId, devolucaoId: devolucaoId);
    }

    /// <summary>
    /// Inventário: a pessoa conta o que tem na prateleira e o ajuste é a
    /// diferença para o saldo do sistema (pode ser para mais ou para menos).
    /// </summary>
    public static MovimentacaoDeEstoque Ajuste(Produto produto, decimal saldoContado, decimal saldoAtual,
        string motivo, Guid usuarioId, DateTime quando)
    {
        if (saldoContado < 0)
            throw new ArgumentException("O saldo contado não pode ser negativo.", nameof(saldoContado));

        var diferenca = saldoContado - saldoAtual;
        if (diferenca == 0)
            throw new ArgumentException("O saldo do sistema já é esse: não há o que ajustar.", nameof(saldoContado));

        return new(produto, TipoDeMovimentacao.Ajuste, diferenca, usuarioId, quando, motivo);
    }

    // ------------------------------------------------------------------
    // Regras que dependem do TIPO da movimentação (por isso usam switch)
    // ------------------------------------------------------------------

    /// <summary>
    /// Quais tipos exigem motivo escrito. Para exigir motivo em outro tipo,
    /// acrescente uma linha aqui.
    /// </summary>
    private static bool ExigeMotivo(TipoDeMovimentacao tipo) => tipo switch
    {
        TipoDeMovimentacao.Avaria => true,
        TipoDeMovimentacao.Ajuste => true,
        TipoDeMovimentacao.DevolucaoCliente => true,
        _ => false,
    };

    /// <summary>
    /// O sinal da quantidade tem que combinar com o tipo: o que ENTRA no
    /// estoque é positivo, o que SAI é negativo. Só o Ajuste pode ser os dois.
    /// É uma rede de segurança: os métodos acima já mandam o sinal certo,
    /// e o banco confere de novo no ck_mov_sinal.
    /// </summary>
    private static bool SinalCoerente(TipoDeMovimentacao tipo, decimal quantidade) => tipo switch
    {
        TipoDeMovimentacao.Entrada or TipoDeMovimentacao.DevolucaoCliente => quantidade > 0,
        TipoDeMovimentacao.Venda or TipoDeMovimentacao.Avaria or TipoDeMovimentacao.DevolucaoFornecedor => quantidade < 0,
        _ => true, // Ajuste
    };

    // ------------------------------------------------------------------
    // Validações do construtor (cada método cuida de uma coisa só)
    // ------------------------------------------------------------------

    private static void ValidarQuantidade(Produto produto, decimal quantidade)
    {
        if (quantidade == 0)
            throw new ArgumentException("A quantidade não pode ser zero.", nameof(quantidade));

        // Cada unidade tem as suas casas: UN só inteiro, M até 2, KG até 3.
        if (!produto.Unidade.Cabe(quantidade))
            throw new ArgumentException(produto.Unidade.AceitaFracao
                ? $"{produto.Nome} é vendido em {produto.Unidade}: use no máximo {produto.Unidade.CasasDecimais} casas decimais."
                : $"{produto.Nome} é vendido em {produto.Unidade}: a quantidade tem que ser inteira.", nameof(quantidade));

        if (decimal.Round(quantidade, 3) != quantidade)
            throw new ArgumentException("Use no máximo 3 casas decimais na quantidade.", nameof(quantidade));
    }

    private static void ValidarSinalDaQuantidade(TipoDeMovimentacao tipo, decimal quantidade)
    {
        if (!SinalCoerente(tipo, quantidade))
            throw new ArgumentException($"A quantidade {quantidade:0.###} não combina com o tipo {tipo}.", nameof(quantidade));
    }

    private static void ValidarLote(Produto produto, Lote? lote)
    {
        if (lote is not null && lote.ProdutoId != produto.Id)
            throw new ArgumentException("O lote é de outro produto.", nameof(lote));
    }

    private static void ValidarMotivo(TipoDeMovimentacao tipo, string? motivo)
    {
        if (motivo?.Length > TamanhoMaximoMotivo)
            throw new ArgumentException($"O motivo pode ter no máximo {TamanhoMaximoMotivo} caracteres.", nameof(motivo));

        if (ExigeMotivo(tipo) && motivo is null)
            throw new ArgumentException("Informe o motivo.", nameof(motivo));
    }

    private static void ValidarCusto(decimal? custo)
    {
        if (custo is < 0)
            throw new ArgumentException("O custo não pode ser negativo.", nameof(custo));
    }

    // ------------------------------------------------------------------
    // Validações compartilhadas pelos métodos de criação
    // ------------------------------------------------------------------

    /// <param name="operacao">Nome da operação para a mensagem: "entrada", "venda"...</param>
    private static void ExigirQuantidadePositiva(string operacao, decimal quantidade)
    {
        if (quantidade <= 0)
            throw new ArgumentException($"A {operacao} precisa de quantidade maior que zero.", nameof(quantidade));
    }

    /// <summary>
    /// Para quem tira do estoque (venda e avaria): não pode sair mais do que
    /// há no saldo geral e, se for de um lote, mais do que há no lote.
    /// </summary>
    private static void ExigirSaldoSuficiente(decimal quantidade, decimal saldoAtual, Lote? lote, decimal? saldoDoLote)
    {
        if (quantidade > saldoAtual)
            throw new ArgumentException($"Só há {saldoAtual:0.###} em estoque.", nameof(quantidade));

        if (lote is not null && saldoDoLote is { } saldo && quantidade > saldo)
            throw new ArgumentException($"Só há {saldo:0.###} neste lote.", nameof(quantidade));
    }
}
