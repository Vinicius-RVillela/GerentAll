using System.Globalization;
using System.Text.Json.Serialization;
using GerentAll.Domain.Entities;
using GerentAll.Domain.Estoque;
using GerentAll.Domain.Precos;

namespace GerentAll.Domain.Vendas;

/// <summary>Como o cliente pagou. Os nomes do ENUM da tabela pagamento.</summary>
[JsonConverter(typeof(JsonStringEnumConverter<FormaDePagamento>))]
public enum FormaDePagamento
{
    Dinheiro,
    Pix,
    Debito,
    Credito,
    Vale,
    /// <summary>Fica devendo: vira uma conta a receber do cliente (só com cliente identificado).</summary>
    Fiado,
}

/// <summary>Situação da venda na tabela venda (ABERTA, FINALIZADA, CANCELADA).</summary>
public enum StatusDaVenda
{
    Aberta,
    Finalizada,
    Cancelada,
}

/// <summary>Valores em dinheiro do caixa: nunca negativos, no máximo dois centavos de casas.</summary>
internal static class ValoresDoCaixa
{
    public const decimal Maximo = 1_000_000m;

    public static void Conferir(decimal valor, string campo, string nome)
    {
        if (valor < 0)
            throw new ArgumentException($"O {nome} não pode ser negativo.", campo);
        if (valor > Maximo)
            throw new ArgumentException($"O {nome} passa do máximo (R$ 1.000.000,00).", campo);
        if (decimal.Round(valor, 2) != valor)
            throw new ArgumentException($"Use no máximo dois centavos de casas no {nome}.", campo);
    }

    public static void ConferirPositivo(decimal valor, string campo, string nome)
    {
        if (valor <= 0)
            throw new ArgumentException($"O {nome} precisa ser maior que zero.", campo);
        Conferir(valor, campo, nome);
    }
}

/// <summary>
/// Turno do caixa: abre com o troco inicial e fecha com o dinheiro contado na
/// gaveta. Espelha a tabela <c>sessao_caixa</c>; o banco não deixa duas
/// sessões abertas no mesmo caixa (uq_sessao_um_caixa_aberto).
/// </summary>
public class SessaoDeCaixa
{
    private static readonly CultureInfo Br = CultureInfo.GetCultureInfo("pt-BR");

    public Guid Id { get; private set; } = Guid.CreateVersion7();
    public byte CaixaId { get; private set; }
    public Guid AbertaPor { get; private set; }
    public DateTime AbertaEm { get; private set; }
    public decimal ValorAbertura { get; private set; }
    public Guid? FechadaPor { get; private set; }
    public DateTime? FechadaEm { get; private set; }

    /// <summary>O dinheiro que o operador contou na gaveta ao fechar.</summary>
    public decimal? ValorFechamentoInformado { get; private set; }

    public const int TamanhoMaximoDaJustificativa = 300;

    /// <summary>Por que a gaveta não bateu, quando a diferença passou da tolerância da empresa.</summary>
    public string? JustificativaDaDiferenca { get; private set; }

    public bool Aberta => FechadaEm is null;

    private SessaoDeCaixa() { }

    public SessaoDeCaixa(byte caixaId, decimal valorAbertura, Guid usuarioId, DateTime quando)
    {
        ValoresDoCaixa.Conferir(valorAbertura, nameof(valorAbertura), "troco inicial");
        CaixaId = caixaId;
        ValorAbertura = valorAbertura;
        AbertaPor = usuarioId;
        AbertaEm = quando;
    }

    /// <summary>
    /// Fecha o turno com o dinheiro contado. Com o <paramref name="esperado"/>, uma
    /// diferença (para mais ou para menos) acima da <paramref name="tolerancia"/>
    /// só fecha com a justificativa do operador.
    /// </summary>
    public void Fechar(decimal valorContado, Guid usuarioId, DateTime quando, decimal? esperado = null,
        decimal tolerancia = 0m, string? justificativa = null)
    {
        if (!Aberta)
            throw new InvalidOperationException("O caixa já está fechado.");
        ValoresDoCaixa.Conferir(valorContado, nameof(valorContado), "dinheiro contado");

        var limpa = string.IsNullOrWhiteSpace(justificativa) ? null : justificativa.Trim();
        if (limpa is { Length: > TamanhoMaximoDaJustificativa })
            throw new ArgumentException(
                $"A justificativa pode ter no máximo {TamanhoMaximoDaJustificativa} caracteres.", nameof(justificativa));
        if (esperado is { } e && Math.Abs(valorContado - e) > tolerancia && limpa is null)
            throw new ArgumentException(string.Create(Br,
                $"A gaveta tem R$ {Math.Abs(valorContado - e):N2} a {(valorContado < e ? "menos" : "mais")} e passa da tolerância (R$ {tolerancia:N2}): escreva uma justificativa."),
                nameof(justificativa));
        JustificativaDaDiferenca = limpa;

        ValorFechamentoInformado = valorContado;
        FechadaPor = usuarioId;
        // O banco exige fechada_em >= aberta_em (relógio que voltou não quebra o fechamento).
        FechadaEm = quando < AbertaEm ? AbertaEm : quando;
    }
}

/// <summary>
/// Retirada de dinheiro da gaveta durante o turno aberto (ex.: depósito, pagamento
/// de entrega). Espelha a tabela <c>sangria_caixa</c> (imutável após gravar).
/// </summary>
public class SangriaDeCaixa
{
    private static readonly CultureInfo Br = CultureInfo.GetCultureInfo("pt-BR");

    public const int TamanhoMaximoDoMotivo = 200;

    public Guid Id { get; private set; } = Guid.CreateVersion7();
    public Guid SessaoDeCaixaId { get; private set; }
    public Guid UsuarioId { get; private set; }
    public decimal Valor { get; private set; }
    public string Motivo { get; private set; } = "";
    public DateTime OcorridaEm { get; private set; }

    /// <summary>Gerada no PDV: reenviar a mesma sangria (a API caiu no meio) não registra duas vezes.</summary>
    public Guid? ChaveDeIdempotencia { get; private set; }

    public void RegistrarChave(Guid chave) =>
        ChaveDeIdempotencia = chave == Guid.Empty ? throw new ArgumentException("Chave inválida.", nameof(chave)) : chave;

    /// <summary>A devolução de cliente que este dinheiro pagou (só quando a sangria nasceu de uma).</summary>
    public Guid? DevolucaoDeClienteId { get; private set; }

    public void LigarADevolucao(Guid devolucaoId) =>
        DevolucaoDeClienteId = devolucaoId == Guid.Empty
            ? throw new ArgumentException("Devolução inválida.", nameof(devolucaoId))
            : devolucaoId;

    private SangriaDeCaixa() { }

    public SangriaDeCaixa(
        SessaoDeCaixa sessao,
        decimal valor,
        string motivo,
        decimal dinheiroDisponivel,
        Guid usuarioId,
        DateTime quando)
    {
        if (!sessao.Aberta)
            throw new InvalidOperationException("O caixa já está fechado.");
        ValoresDoCaixa.ConferirPositivo(valor, nameof(valor), "valor da sangria");

        var limpo = (motivo ?? "").Trim();
        if (limpo.Length == 0)
            throw new ArgumentException("Informe o motivo da sangria.", nameof(motivo));
        if (limpo.Length > TamanhoMaximoDoMotivo)
            throw new ArgumentException(
                $"O motivo da sangria pode ter no máximo {TamanhoMaximoDoMotivo} caracteres.",
                nameof(motivo));

        if (valor > dinheiroDisponivel)
            throw new ArgumentException(
                string.Create(Br, $"Só há R$ {Math.Max(dinheiroDisponivel, 0):N2} em dinheiro na gaveta."),
                nameof(valor));

        SessaoDeCaixaId = sessao.Id;
        UsuarioId = usuarioId;
        Valor = valor;
        Motivo = limpo;
        OcorridaEm = quando < sessao.AbertaEm ? sessao.AbertaEm : quando;
    }
}

/// <summary>
/// Reforço de troco: dinheiro que entra na gaveta durante o turno aberto (sem
/// ser venda). Espelha a tabela <c>suprimento_caixa</c> (imutável após gravar).
/// </summary>
public class SuprimentoDeCaixa
{
    public const int TamanhoMaximoDoMotivo = 200;

    public Guid Id { get; private set; } = Guid.CreateVersion7();
    public Guid SessaoDeCaixaId { get; private set; }
    public Guid UsuarioId { get; private set; }
    public decimal Valor { get; private set; }
    public string Motivo { get; private set; } = "";
    public DateTime OcorridaEm { get; private set; }

    /// <summary>Gerada no PDV: reenviar o mesmo suprimento (a API caiu no meio) não registra duas vezes.</summary>
    public Guid? ChaveDeIdempotencia { get; private set; }

    public void RegistrarChave(Guid chave) =>
        ChaveDeIdempotencia = chave == Guid.Empty ? throw new ArgumentException("Chave inválida.", nameof(chave)) : chave;

    private SuprimentoDeCaixa() { }

    public SuprimentoDeCaixa(SessaoDeCaixa sessao, decimal valor, string motivo, Guid usuarioId, DateTime quando)
    {
        if (!sessao.Aberta)
            throw new InvalidOperationException("O caixa já está fechado.");
        ValoresDoCaixa.ConferirPositivo(valor, nameof(valor), "valor do suprimento");

        var limpo = (motivo ?? "").Trim();
        if (limpo.Length == 0)
            throw new ArgumentException("Informe o motivo do suprimento.", nameof(motivo));
        if (limpo.Length > TamanhoMaximoDoMotivo)
            throw new ArgumentException(
                $"O motivo do suprimento pode ter no máximo {TamanhoMaximoDoMotivo} caracteres.",
                nameof(motivo));

        SessaoDeCaixaId = sessao.Id;
        UsuarioId = usuarioId;
        Valor = valor;
        Motivo = limpo;
        OcorridaEm = quando < sessao.AbertaEm ? sessao.AbertaEm : quando;
    }
}

/// <summary>Um produto da venda, com o preço copiado na hora. Espelha a tabela <c>venda_item</c>.</summary>
public class ItemDaVenda
{
    public long Id { get; private set; }
    public Guid VendaId { get; private set; }
    public Guid ProdutoId { get; private set; }
    public Guid? LoteId { get; private set; }
    public decimal Quantidade { get; private set; }
    public decimal PrecoUnitario { get; private set; }

    /// <summary>Desconto no item (F7 no caixa), em reais. Só com a senha do gerente.</summary>
    public decimal Desconto { get; private set; }

    /// <summary>O gerente (ou Admin) que autorizou o desconto no item.</summary>
    public Guid? DescontoAutorizadoPor { get; private set; }

    /// <summary>Quantidade × preço, antes do desconto do item.</summary>
    public decimal Bruto => Arredondar.Centavos(Quantidade * PrecoUnitario);

    /// <summary>O mesmo cálculo da coluna total do banco: ROUND(quantidade × preço - desconto, 2).</summary>
    public decimal Total => Bruto - Desconto;

    private ItemDaVenda() { }

    internal ItemDaVenda(Guid vendaId, Guid produtoId, Guid? loteId, decimal quantidade, decimal preco)
    {
        VendaId = vendaId;
        ProdutoId = produtoId;
        LoteId = loteId;
        Quantidade = quantidade;
        PrecoUnitario = preco;
    }

    internal void AplicarDesconto(decimal desconto, Guid autorizadoPor)
    {
        Desconto = desconto;
        DescontoAutorizadoPor = autorizadoPor;
    }
}

/// <summary>Um pagamento da venda. Só o dinheiro tem troco. Espelha a tabela <c>pagamento</c>.</summary>
public class PagamentoDaVenda
{
    public long Id { get; private set; }
    public Guid VendaId { get; private set; }
    public FormaDePagamento Forma { get; private set; }

    /// <summary>O que o cliente entregou (no dinheiro, pode passar do que faltava).</summary>
    public decimal Valor { get; private set; }

    public decimal Troco { get; private set; }
    public DateTime RecebidoEm { get; private set; }

    private PagamentoDaVenda() { }

    internal PagamentoDaVenda(Guid vendaId, FormaDePagamento forma, decimal valor, decimal troco, DateTime quando)
    {
        VendaId = vendaId;
        Forma = forma;
        Valor = valor;
        Troco = troco;
        RecebidoEm = quando;
    }
}

/// <summary>
/// Venda do caixa (PDV). Espelha a tabela <c>venda</c>. Nesta versão a venda
/// nasce e fecha numa requisição só: o caixa manda os produtos e os
/// pagamentos, e a API lança tudo (itens, pagamentos e as saídas do estoque
/// pelos lotes que vencem primeiro). O preço é o do cadastro, nunca o que o
/// caixa mandou, e o desconto é o do cliente identificado.
/// </summary>
public class Venda
{
    public const int MaximoDeProdutos = 500;
    public const decimal QuantidadeMaxima = 9_999m;

    // Mensagens com valores sempre no jeito brasileiro (5,00), seja qual for a cultura do servidor.
    private static readonly CultureInfo Br = CultureInfo.GetCultureInfo("pt-BR");

    public Guid Id { get; private set; } = Guid.CreateVersion7();

    /// <summary>
    /// Número para as pessoas (Venda nº 1532). Vem de uma sequência do banco, pedida pelo
    /// serviço com o turno travado: de 1 a 899.999 normal, a partir de 900.000 em contingência.
    /// </summary>
    public long Numero { get; private set; }

    /// <summary>O número que o banco deu para esta venda (<see cref="NumeroDaContingencia"/> ou o normal).</summary>
    public void AtribuirNumero(long numero)
    {
        if (numero <= 0)
            throw new ArgumentException("Número de venda inválido.", nameof(numero));
        Numero = numero;
    }

    /// <summary>Primeiro número da faixa da contingência (API reserva com banco próprio).</summary>
    public const long PrimeiroNumeroDaContingencia = 900_000;

    public bool EhDaContingencia => Numero >= PrimeiroNumeroDaContingencia;

    public Guid SessaoDeCaixaId { get; private set; }

    /// <summary>O operador que fez a venda.</summary>
    public Guid UsuarioId { get; private set; }

    /// <summary>O cliente identificado no caixa (opcional). Some se o cadastro for apagado.</summary>
    public Guid? ClienteId { get; private set; }

    public StatusDaVenda Status { get; private set; } = StatusDaVenda.Aberta;

    /// <summary>A soma dos itens.</summary>
    public decimal Subtotal { get; private set; }

    /// <summary>Todo o desconto da venda: o do cliente mais o dado na venda toda (sem os dos itens).</summary>
    public decimal Desconto { get; private set; }

    /// <summary>Desconto na venda toda (Ctrl+D no caixa), em reais, já dentro de <see cref="Desconto"/>.</summary>
    public decimal DescontoNaVenda { get; private set; }

    /// <summary>O gerente (ou Admin) que autorizou o desconto na venda toda.</summary>
    public Guid? DescontoAutorizadoPor { get; private set; }

    /// <summary>
    /// Gerada no PDV (RN-6.6): se a API cair durante o envio, o PDV reenvia à
    /// reserva com a mesma chave e a venda nunca fica duplicada.
    /// </summary>
    public Guid? ChaveDeIdempotencia { get; private set; }

    /// <summary>SHA-256 do que foi pedido com a chave: a mesma chave com outro conteúdo é recusada.</summary>
    public string? ChaveConteudo { get; private set; }

    public void RegistrarChave(Guid chave, string conteudo)
    {
        if (chave == Guid.Empty)
            throw new ArgumentException("Chave inválida.", nameof(chave));
        ChaveDeIdempotencia = chave;
        ChaveConteudo = conteudo;
    }

    public decimal Total => Subtotal - Desconto;
    public DateTime IniciadaEm { get; private set; }
    public DateTime? FinalizadaEm { get; private set; }

    private decimal _descontoPercentual;

    private readonly List<ItemDaVenda> _itens = [];
    public IReadOnlyList<ItemDaVenda> Itens => _itens;

    private readonly List<PagamentoDaVenda> _pagamentos = [];
    public IReadOnlyList<PagamentoDaVenda> Pagamentos => _pagamentos;

    // As saídas do livro-razão desta venda: gravam junto com ela.
    private readonly List<MovimentacaoDeEstoque> _saidas = [];
    public IReadOnlyList<MovimentacaoDeEstoque> Saidas => _saidas;

    public decimal Troco => _pagamentos.Sum(p => p.Troco);

    private Venda() { }

    public Venda(Guid sessaoDeCaixaId, Guid usuarioId, DateTime quando)
    {
        if (sessaoDeCaixaId == Guid.Empty)
            throw new ArgumentException("Abra o caixa antes de vender.", nameof(sessaoDeCaixaId));
        SessaoDeCaixaId = sessaoDeCaixaId;
        UsuarioId = usuarioId;
        IniciadaEm = quando;
    }

    /// <summary>O cliente da venda e o desconto dele (0 a 99,99%), aplicado sobre o subtotal ao finalizar.</summary>
    public void IdentificarCliente(Guid clienteId, decimal descontoPercentual)
    {
        ExigirAberta();
        if (clienteId == Guid.Empty)
            throw new ArgumentException("Cliente inválido.", nameof(clienteId));
        if (descontoPercentual is < 0 or >= 100)
            throw new ArgumentException("O desconto do cliente tem que ficar entre 0 e 99,99%.", nameof(descontoPercentual));
        ClienteId = clienteId;
        _descontoPercentual = descontoPercentual;
    }

    /// <summary>
    /// Desconto na venda toda, em reais, com a autorização do gerente. Entra
    /// depois do desconto do cliente e é conferido ao finalizar (não zera a venda).
    /// </summary>
    public void DarDescontoNaVenda(decimal valor, Guid autorizadoPor)
    {
        ExigirAberta();
        if (valor < 0)
            throw new ArgumentException("O desconto na venda não pode ser negativo.", "descontoNaVenda");
        if (decimal.Round(valor, 2) != valor)
            throw new ArgumentException("Use no máximo dois centavos de casas no desconto na venda.", "descontoNaVenda");
        if (valor > 0 && autorizadoPor == Guid.Empty)
            throw new ArgumentException("O desconto na venda precisa da senha do gerente.", "descontoNaVenda");
        DescontoNaVenda = valor;
        DescontoAutorizadoPor = valor > 0 ? autorizadoPor : null;
    }

    /// <summary>
    /// Lança o produto e tira do estoque, primeiro dos lotes que vencem antes
    /// (os sem validade por último) e depois do saldo sem lote.
    /// </summary>
    /// <param name="saldo">O saldo do produto agora (com a linha dele travada).</param>
    /// <param name="lotes">Os lotes do produto com o saldo de cada um.</param>
    /// <param name="desconto">Desconto no produto inteiro, em reais (0 = sem desconto).</param>
    /// <param name="descontoAutorizadoPor">O gerente que autorizou o desconto (obrigatório com desconto).</param>
    public void Vender(Produto produto, decimal quantidade, decimal saldo, IReadOnlyCollection<(Lote Lote, decimal Saldo)> lotes,
        decimal desconto = 0, Guid? descontoAutorizadoPor = null)
    {
        ExigirAberta();
        if (desconto < 0)
            throw new ArgumentException($"{produto.Nome}: o desconto não pode ser negativo.", "itens");
        if (decimal.Round(desconto, 2) != desconto)
            throw new ArgumentException($"{produto.Nome}: use no máximo dois centavos de casas no desconto.", "itens");
        if (desconto > 0 && (descontoAutorizadoPor is null || descontoAutorizadoPor == Guid.Empty))
            throw new ArgumentException($"{produto.Nome}: o desconto no item precisa da senha do gerente.", "itens");
        if (!produto.Ativo)
            throw new ArgumentException($"{produto.Nome} está desativado e não pode ser vendido.", "itens");
        if (_itens.Any(i => i.ProdutoId == produto.Id))
            throw new ArgumentException($"{produto.Nome} aparece duas vezes na venda.", "itens");
        if (_itens.Select(i => i.ProdutoId).Distinct().Count() >= MaximoDeProdutos)
            throw new ArgumentException($"Uma venda pode ter no máximo {MaximoDeProdutos} produtos.", "itens");
        if (quantidade <= 0)
            throw new ArgumentException($"{produto.Nome}: a quantidade tem que ser maior que zero.", "itens");
        if (quantidade > QuantidadeMaxima)
            throw new ArgumentException($"{produto.Nome}: a quantidade passa do máximo ({QuantidadeMaxima:0}).", "itens");
        if (!produto.Unidade.Cabe(quantidade))
            throw new ArgumentException(produto.Unidade.AceitaFracao
                ? $"{produto.Nome}: use no máximo {produto.Unidade.CasasDecimais} casas decimais em {produto.Unidade}."
                : $"{produto.Nome} é vendido em {produto.Unidade}: a quantidade tem que ser inteira.", "itens");

        var partes = new List<(Lote? Lote, decimal Quantidade)>();
        if (produto.EhServico)
            partes.Add((null, quantidade));   // serviço não tem estoque: sem saldo, lote nem saída
        else
            SepararPorLote(produto, quantidade, saldo, lotes, partes);

        // Um item por lote. Com fração (KG, L) e mais de um lote, um item só sem
        // lote: arredondar cada pedaço podia mudar o total em um centavo e o
        // caixa cobraria diferente do que mostrou (as saídas guardam os lotes).
        var novos = new List<ItemDaVenda>();
        if (partes.Count > 1 && produto.Unidade.AceitaFracao)
            novos.Add(new ItemDaVenda(Id, produto.Id, null, quantidade, produto.PrecoVenda));
        else
            foreach (var (lote, parte) in partes)
                novos.Add(new ItemDaVenda(Id, produto.Id, lote?.Id, parte, produto.PrecoVenda));

        if (desconto > 0)
        {
            // O desconto vale para o produto inteiro e não pode zerá-lo: fica pelo menos 1 centavo.
            var bruto = novos.Sum(i => i.Bruto);
            if (desconto >= bruto)
                throw new ArgumentException(string.Create(Br,
                    $"{produto.Nome}: o desconto (R$ {desconto:N2}) tem que ser menor que o valor do item (R$ {bruto:N2})."),
                    "itens");
            // Dividido pelos lotes na ordem: cada pedaço leva até o valor dele.
            var resta = desconto;
            foreach (var item in novos)
            {
                var parte = Math.Min(resta, item.Bruto);
                if (parte > 0)
                    item.AplicarDesconto(parte, descontoAutorizadoPor!.Value);
                resta -= parte;
            }
        }
        _itens.AddRange(novos);
    }

    // Produto com estoque: confere o saldo e tira dos lotes que vencem primeiro.
    // Cada pedaço vira uma saída do livro-razão.
    private void SepararPorLote(Produto produto, decimal quantidade, decimal saldo,
        IReadOnlyCollection<(Lote Lote, decimal Saldo)> lotes, List<(Lote? Lote, decimal Quantidade)> partes)
    {
        if (saldo < quantidade)
            throw new ArgumentException(string.Create(Br,
                $"{produto.Nome}: só tem {Math.Max(saldo, 0):0.###} {produto.Unidade} no estoque. ") +
                "Confira a prateleira e acerte o estoque antes de vender.", "itens");

        var restante = quantidade;
        foreach (var (lote, saldoDoLote) in lotes.Where(l => l.Saldo > 0)
                     .OrderBy(l => l.Lote.Validade ?? DateOnly.MaxValue).ThenBy(l => l.Lote.Id))
        {
            var parte = Math.Min(restante, saldoDoLote);
            partes.Add((lote, parte));
            restante -= parte;
            if (restante == 0)
                break;
        }
        if (restante > 0)
            partes.Add((null, restante));

        var saldoAgora = saldo;
        foreach (var (lote, parte) in partes)
        {
            var saldoDoLote = lote is null ? (decimal?)null : lotes.First(l => l.Lote.Id == lote.Id).Saldo;
            _saidas.Add(MovimentacaoDeEstoque.Venda(produto, parte, saldoAgora, UsuarioId, IniciadaEm, lote,
                saldoDoLote, vendaId: Id));
            saldoAgora -= parte;
        }
    }

    /// <summary>A soma dos descontos dados nos itens (F7), sem o do cliente.</summary>
    public decimal DescontoNosItens => _itens.Sum(i => i.Desconto);

    /// <summary>
    /// Fecha a venda: calcula o desconto do cliente e confere os pagamentos.
    /// Cartão, Pix e vale não passam do total; o que o dinheiro passar volta de troco.
    /// </summary>
    public void Finalizar(IReadOnlyCollection<(FormaDePagamento Forma, decimal Valor)> pagamentos, DateTime quando)
    {
        ExigirAberta();
        if (_itens.Count == 0)
            throw new ArgumentException("Passe pelo menos um produto antes de finalizar.", "itens");
        if (pagamentos.Count == 0)
            throw new ArgumentException("Informe como o cliente pagou.", "pagamentos");
        foreach (var (forma, valor) in pagamentos)
        {
            if (!Enum.IsDefined(forma))
                throw new ArgumentException("Forma de pagamento inválida.", "pagamentos");
            if (valor <= 0)
                throw new ArgumentException("Cada pagamento tem que ser maior que zero.", "pagamentos");
            ValoresDoCaixa.Conferir(valor, "pagamentos", "pagamento");
        }

        Subtotal = _itens.Sum(i => i.Total);
        var doCliente = Arredondar.Centavos(Subtotal * _descontoPercentual / 100m);
        if (DescontoNaVenda > 0 && DescontoNaVenda >= Subtotal - doCliente)
            throw new ArgumentException(string.Create(Br,
                $"O desconto na venda (R$ {DescontoNaVenda:N2}) tem que ser menor que o total (R$ {Subtotal - doCliente:N2})."),
                "descontoNaVenda");
        Desconto = doCliente + DescontoNaVenda;

        // RN-3.1: sem cliente identificado não há de quem cobrar.
        if (ClienteId is null && pagamentos.Any(p => p.Forma == FormaDePagamento.Fiado))
            throw new ArgumentException("O fiado só vale com o cliente identificado na venda.", "pagamentos");

        // A mesma forma duas vezes vira um pagamento só.
        var porForma = pagamentos.GroupBy(p => p.Forma).ToDictionary(g => g.Key, g => g.Sum(p => p.Valor));
        var dinheiro = porForma.GetValueOrDefault(FormaDePagamento.Dinheiro);
        var outros = porForma.Where(p => p.Key != FormaDePagamento.Dinheiro).Sum(p => p.Value);

        if (outros > Total)
            throw new ArgumentException(string.Create(Br,
                $"Cartão, Pix e vale somam {outros:N2} e passam do total ({Total:N2}): não há troco nessas formas."),
                "pagamentos");
        var faltaNoDinheiro = Total - outros;
        if (dinheiro < faltaNoDinheiro)
            throw new ArgumentException(string.Create(Br, $"Falta receber R$ {faltaNoDinheiro - dinheiro:N2}."),
                "pagamentos");
        if (dinheiro > 0 && faltaNoDinheiro == 0)
            throw new ArgumentException("As outras formas já pagam tudo: tire o dinheiro do pagamento.", "pagamentos");

        foreach (var (forma, valor) in porForma)
        {
            var troco = forma == FormaDePagamento.Dinheiro ? dinheiro - faltaNoDinheiro : 0;
            _pagamentos.Add(new PagamentoDaVenda(Id, forma, valor, troco, quando));
        }

        Status = StatusDaVenda.Finalizada;
        FinalizadaEm = quando;
    }

    private void ExigirAberta()
    {
        if (Status != StatusDaVenda.Aberta)
            throw new InvalidOperationException("Esta venda já foi fechada.");
    }
}