using System.Text.Json.Serialization;
using GerentAll.Domain.Entities;

namespace GerentAll.Domain.Estoque;

[JsonConverter(typeof(JsonStringEnumConverter<SituacaoDoInventario>))]
public enum SituacaoDoInventario
{
    /// <summary>Contando: ainda não mexeu no estoque.</summary>
    Aberto,

    /// <summary>As diferenças viraram ajustes no livro-razão do estoque.</summary>
    Aplicado,

    /// <summary>Contagem descartada: o estoque não mudou.</summary>
    Cancelado,
}

/// <summary>
/// O que foi contado de um produto e quanto o sistema dizia que tinha NA HORA DA CONTAGEM.
/// A diferença (contado − saldo na contagem) é o que vira ajuste: as vendas feitas depois da
/// contagem não são desfeitas nem contadas duas vezes.
/// </summary>
public class ItemDoInventario
{
    public Guid InventarioId { get; private set; }
    public Guid ProdutoId { get; private set; }
    public decimal Contado { get; private set; }
    public decimal SaldoNaContagem { get; private set; }
    public Guid UsuarioId { get; private set; }
    public DateTime ContadoEm { get; private set; }

    /// <summary>Positiva: sobrou; negativa: faltou.</summary>
    public decimal Diferenca => Contado - SaldoNaContagem;

    private ItemDoInventario() { }

    internal ItemDoInventario(Guid inventarioId, Guid produtoId, decimal contado, decimal saldoNaContagem,
        Guid usuarioId, DateTime quando)
    {
        InventarioId = inventarioId;
        ProdutoId = produtoId;
        Atualizar(contado, saldoNaContagem, usuarioId, quando);
    }

    internal void Atualizar(decimal contado, decimal saldoNaContagem, Guid usuarioId, DateTime quando)
    {
        Contado = contado;
        SaldoNaContagem = saldoNaContagem;
        UsuarioId = usuarioId;
        ContadoEm = quando;
    }
}

/// <summary>
/// Uma contagem do estoque: abre, conta produto por produto (podendo recontar), e só no fim
/// "aplica" — aí cada diferença vira um ajuste no livro-razão. Enquanto está aberto, o estoque
/// não muda. Espelha a tabela <c>inventario</c>.
/// </summary>
public class Inventario
{
    public const int TamanhoMaximoObservacao = 200;

    public Guid Id { get; private set; } = Guid.CreateVersion7();

    /// <summary>Número para as pessoas (Inventário nº 3). Quem dá é o banco, ao gravar.</summary>
    public int Numero { get; private set; }

    public SituacaoDoInventario Situacao { get; private set; }
    public string? Observacao { get; private set; }
    public Guid AbertoPor { get; private set; }
    public DateTime AbertoEm { get; private set; }
    public Guid? EncerradoPor { get; private set; }
    public DateTime? EncerradoEm { get; private set; }

    private readonly List<ItemDoInventario> _itens = [];
    public IReadOnlyList<ItemDoInventario> Itens => _itens;

    private Inventario() { }

    public static Inventario Abrir(Guid usuarioId, DateTime quando, string? observacao = null)
    {
        var limpa = Textos.LimparOuNulo(observacao);
        if (limpa?.Length > TamanhoMaximoObservacao)
            throw new ArgumentException($"A observação pode ter no máximo {TamanhoMaximoObservacao} caracteres.", nameof(observacao));
        return new Inventario { Situacao = SituacaoDoInventario.Aberto, Observacao = limpa, AbertoPor = usuarioId, AbertoEm = quando };
    }

    /// <summary>
    /// Anota o que foi contado de um produto (recontar troca o número). <paramref name="saldoAtual"/> é o
    /// que o sistema tem agora: fica guardado para saber o que mudou desde a contagem.
    /// </summary>
    public ItemDoInventario Contar(Produto produto, decimal contado, decimal saldoAtual, Guid usuarioId, DateTime quando)
    {
        ExigirAberto();
        if (produto.EhServico)
            throw new ArgumentException($"{produto.Nome} é serviço: não tem estoque para contar.", nameof(produto));
        if (contado < 0)
            throw new ArgumentException("A quantidade contada não pode ser negativa.", nameof(contado));
        if (!produto.Unidade.Cabe(contado))
            throw new ArgumentException(produto.Unidade.AceitaFracao
                ? $"{produto.Nome} é vendido em {produto.Unidade}: use no máximo {produto.Unidade.CasasDecimais} casas decimais."
                : $"{produto.Nome} é vendido em {produto.Unidade}: a quantidade tem que ser inteira.", nameof(contado));
        if (decimal.Round(contado, 3) != contado)
            throw new ArgumentException("Use no máximo 3 casas decimais na quantidade.", nameof(contado));

        var existente = _itens.FirstOrDefault(i => i.ProdutoId == produto.Id);
        if (existente is null)
        {
            existente = new ItemDoInventario(Id, produto.Id, contado, saldoAtual, usuarioId, quando);
            _itens.Add(existente);
        }
        else
        {
            existente.Atualizar(contado, saldoAtual, usuarioId, quando);
        }
        return existente;
    }

    /// <summary>Tira o produto da contagem (contou o produto errado). Devolve false se ele não estava.</summary>
    public bool Remover(Guid produtoId)
    {
        ExigirAberto();
        var item = _itens.FirstOrDefault(i => i.ProdutoId == produtoId);
        return item is not null && _itens.Remove(item);
    }

    public void Aplicar(Guid usuarioId, DateTime quando)
    {
        ExigirAberto();
        Situacao = SituacaoDoInventario.Aplicado;
        EncerradoPor = usuarioId;
        EncerradoEm = quando;
    }

    public void Cancelar(Guid usuarioId, DateTime quando)
    {
        ExigirAberto();
        Situacao = SituacaoDoInventario.Cancelado;
        EncerradoPor = usuarioId;
        EncerradoEm = quando;
    }

    private void ExigirAberto()
    {
        if (Situacao != SituacaoDoInventario.Aberto)
            throw new InvalidOperationException("Este inventário já foi encerrado.");
    }
}
