using System.Globalization;
using GerentAll.Application.Comum;
using GerentAll.Application.Financeiro;
using GerentAll.Application.Lojas;
using GerentAll.Application.Produtos;
using GerentAll.Application.Vendas;
using GerentAll.Domain.Entities;
using GerentAll.Domain.Estoque;
using GerentAll.Domain.Precos;
using GerentAll.Domain.Vendas;

namespace GerentAll.Application.Estoque;

/// <summary>
/// Estoque: saldo por produto, extrato, lotes e as movimentações feitas à
/// mão (entrada sem nota, avaria, devolução de cliente e ajuste de inventário).
/// Entrada por nota fiscal fica no serviço de notas.
/// </summary>
public class EstoqueService(
    IEstoqueRepositorio estoque,
    IProdutoRepositorio produtos,
    ILojaRepositorio lojas,
    IInventarioRepositorio inventarios,
    IContaAReceberRepositorio contas,
    IPdvRepositorio pdv,
    TimeProvider relogio)
{
    public const int LimiteDoExtrato = 300;

    public async Task<List<SaldoDto>> ListarAsync(FiltroDeEstoque filtro, CancellationToken ct)
    {
        var lista = await produtos.ListarAsync(
            new FiltroDeProdutos(filtro.Busca, filtro.CategoriaId, filtro.FornecedorId, filtro.IncluirInativos), ct);
        var ids = lista.Select(p => p.Id).ToList();
        var saldos = await estoque.SaldosAsync(ids, ct);
        var lotes = await estoque.ValidadesComSaldoAsync(ids, ct);

        var hoje = Hoje();
        var dias = (await lojas.BuscarAsync(ct))?.DiasAlertaValidade ?? 7;

        var resultado = lista.Select(p =>
        {
            var saldo = saldos.GetValueOrDefault(p.Id);
            var validades = lotes.GetValueOrDefault(p.Id) ?? [];
            DateOnly? proxima = validades.Count == 0 ? null : validades.Min();
            return new SaldoDto(
                p.Id, p.Codigo, p.Nome, p.Unidade, p.Categoria?.Nome,
                p.Fornecedor?.Codigo, p.Fornecedor?.NomeFantasia ?? p.Fornecedor?.RazaoSocial,
                saldo, p.EstoqueMinimo, Situacao(saldo, p.EstoqueMinimo), p.PrecoCusto,
                saldo > 0 ? Arredondar.Centavos(saldo * p.PrecoCusto) : 0,
                proxima, proxima is { } d ? d.DayNumber - hoje.DayNumber : null,
                validades.Count(v => v.DayNumber - hoje.DayNumber <= dias),
                p.Ativo);
        });

        return filtro.Situacao switch
        {
            FiltroDeSituacao.AbaixoDoMinimo => resultado.Where(s => s.Situacao != SituacaoDoEstoque.Ok).ToList(),
            FiltroDeSituacao.Zerado => resultado.Where(s => s.Situacao == SituacaoDoEstoque.Zerado).ToList(),
            FiltroDeSituacao.Vencendo => resultado.Where(s => s.LotesVencendo > 0).ToList(),
            _ => resultado.ToList(),
        };
    }

    /// <summary>Extrato do produto, com o saldo depois de cada movimentação.</summary>
    public async Task<List<MovimentacaoDto>> MovimentacoesAsync(Guid produtoId, CancellationToken ct)
    {
        await Carregar(produtoId, ct);
        var saldo = await estoque.SaldoAsync(produtoId, ct);
        var lista = new List<MovimentacaoDto>();
        foreach (var (m, usuario) in await estoque.MovimentacoesAsync(produtoId, LimiteDoExtrato, ct))
        {
            lista.Add(new MovimentacaoDto(m.Id, m.Tipo, m.Quantidade, saldo, m.CustoUnitario, m.Motivo,
                m.Lote?.Codigo, m.Lote?.Validade, m.NotaEntradaId, usuario, m.OcorridoEm));
            saldo -= m.Quantidade;   // vai voltando no tempo
        }
        return lista;
    }

    public async Task<List<LoteDto>> LotesAsync(Guid produtoId, CancellationToken ct)
    {
        await Carregar(produtoId, ct);
        var hoje = Hoje();
        return (await estoque.LotesAsync(produtoId, soComSaldo: false, ct))
            .OrderBy(l => l.Lote.Validade ?? DateOnly.MaxValue)
            .Select(l => new LoteDto(l.Lote.Id, l.Lote.Codigo, l.Lote.Validade,
                l.Lote.Validade is { } v ? v.DayNumber - hoje.DayNumber : null, l.Saldo))
            .ToList();
    }

    public async Task<MovimentacaoDto> EntradaAsync(Guid produtoId, EntradaRequest dados, Guid usuarioId, CancellationToken ct)
    {
        var produto = await Carregar(produtoId, ct);
        var lote = await estoque.LoteParaEntradaAsync(produto.Id, dados.LoteCodigo, dados.Validade, ct);
        var mov = MovimentacaoDeEstoque.Entrada(produto, dados.Quantidade, dados.CustoUnitario, usuarioId, Agora(),
            lote, motivo: dados.Motivo);
        if (dados.AtualizarCusto && dados.CustoUnitario is { } custo)
            produto.DefinirPrecos(Arredondar.Centavos(custo), produto.PrecoVenda);

        estoque.Adicionar(mov);
        await estoque.SalvarAsync(ct);
        return await Depois(mov, ct);
    }

    public async Task<MovimentacaoDto> AvariaAsync(Guid produtoId, AvariaRequest dados, Guid usuarioId, CancellationToken ct)
    {
        var produto = await Carregar(produtoId, ct);
        var mov = await estoque.ComProdutoTravadoAsync(produtoId, async () =>
        {
            Lote? lote = null;
            decimal? saldoDoLote = null;
            if (dados.LoteId is { } loteId)
            {
                var doLote = (await estoque.LotesAsync(produtoId, false, ct)).FirstOrDefault(l => l.Lote.Id == loteId)
                    ?? throw new ArgumentException("Lote não encontrado neste produto.", "loteId");
                (lote, saldoDoLote) = (doLote.Lote, doLote.Saldo);
            }
            var m = MovimentacaoDeEstoque.Avaria(produto, dados.Quantidade, dados.Motivo,
                await estoque.SaldoAsync(produtoId, ct), usuarioId, Agora(), lote, saldoDoLote);
            estoque.Adicionar(m);
            await estoque.SalvarAsync(ct);
            return m;
        }, ct);
        return await Depois(mov, ct);
    }

    public async Task<MovimentacaoDto> VendaAsync(Guid produtoId, VendaRequest dados, Guid usuarioId, CancellationToken ct)
    {
        var produto = await Carregar(produtoId, ct);
        var mov = await estoque.ComProdutoTravadoAsync(produtoId, async () =>
        {
            Lote? lote = null;
            decimal? saldoDoLote = null;
            if (dados.LoteId is { } loteId)
            {
                var doLote = (await estoque.LotesAsync(produtoId, false, ct)).FirstOrDefault(l => l.Lote.Id == loteId)
                    ?? throw new ArgumentException("Lote não encontrado neste produto.", "loteId");
                (lote, saldoDoLote) = (doLote.Lote, doLote.Saldo);
            }
            var m = MovimentacaoDeEstoque.Venda(produto, dados.Quantidade,
                await estoque.SaldoAsync(produtoId, ct), usuarioId, Agora(), lote, saldoDoLote, dados.Motivo);
            estoque.Adicionar(m);
            await estoque.SalvarAsync(ct);
            return m;
        }, ct);
        return await Depois(mov, ct);
    }

    /// <summary>A venda pelo número que o cliente traz no cupom, com o que ainda dá para devolver.</summary>
    public async Task<VendaParaDevolucaoDto> VendaParaDevolucaoAsync(long numero, CancellationToken ct)
    {
        var venda = await estoque.VendaParaDevolucaoAsync(numero, ct)
            ?? throw new RecursoNaoEncontradoException($"Venda nº {numero} não encontrada.");
        return venda with { FiadoEmAberto = (await contas.DaVendaAsync(venda.Id, ct))?.Saldo ?? 0m };
    }

    /// <summary>Os caixas abertos, para a devolução em dinheiro dizer de qual deles o dinheiro sai.</summary>
    public Task<List<CaixaAbertoDto>> CaixasAbertosAsync(CancellationToken ct) => contas.SessoesAbertasAsync(ct);

    /// <summary>
    /// Devolução de cliente: cada produto volta ao estoque (no lote de onde saiu) e
    /// o valor ressarcido é o que o cliente pagou por aquela quantidade. Tudo numa
    /// transação, com a venda travada; o que volta em dinheiro sai da gaveta de um caixa aberto.
    /// </summary>
    public async Task<DevolucaoDeClienteDto> DevolverAsync(NovaDevolucaoRequest dados, Guid usuarioId, CancellationToken ct)
    {
        if (dados.Itens is not { Count: > 0 })
            throw new ArgumentException("Diga quanto voltou de pelo menos um produto.", "itens");

        var devolucao = new DevolucaoDeCliente(dados.VendaId, dados.Ressarcimento, dados.Motivo, usuarioId, Agora());
        var produtosDaDevolucao = new List<(Produto Produto, ItemDevolvidoRequest Item)>();
        foreach (var item in dados.Itens)
            produtosDaDevolucao.Add((await Carregar(item.ProdutoId, ct), item));

        string? saiuDoCaixa = null;
        var vendaNumero = await estoque.ComVendaTravadaAsync(dados.VendaId, async () =>
        {
            // Antes de qualquer leitura: daqui até gravar, ninguém recebe nem estorna nesta conta.
            var conta = await contas.TravarDaVendaAsync(dados.VendaId, ct);
            long numero = 0;
            foreach (var (produto, item) in produtosDaDevolucao)
            {
                var venda = await estoque.ObterDadosVendaParaDevolucaoAsync(dados.VendaId, produto.Id, ct)
                    ?? throw new RecursoNaoEncontradoException("Venda não encontrada.");
                numero = venda.VendaNumero;
                ConferirVenda(produto, item.Quantidade, venda);
                var lote = await LoteDaDevolucao(produto, item.LoteId, venda, ct);

                var valor = decimal.Round(item.Quantidade * venda.ValorPago / venda.QuantidadeVendida, 2,
                    MidpointRounding.AwayFromZero);
                devolucao.Devolver(produto, item.Quantidade, valor, lote);
            }

            // O que volta em dinheiro sai da gaveta. Tudo que pode recusar vem antes de mexer em qualquer coisa.
            var emDinheiro = dados.Ressarcimento == FormaDeRessarcimento.Dinheiro
                ? devolucao.Valor - (conta?.QuantoAbateria(devolucao.Valor) ?? 0m)
                : 0m;
            SangriaDeCaixa? saida = null;
            if (emDinheiro > 0)
                (saida, saiuDoCaixa) = await SaidaDaGavetaAsync(emDinheiro, numero, dados.CaixaId, usuarioId, ct);

            // RN-3.16: primeiro abate o que o cliente ainda deve desta venda; só o resto volta para ele.
            devolucao.AbaterDoFiado(conta);
            estoque.Adicionar(devolucao);
            if (saida is not null)
            {
                saida.LigarADevolucao(devolucao.Id);
                pdv.Adicionar(saida);
            }
            await estoque.SalvarAsync(ct);
            return numero;
        }, ct);

        return new DevolucaoDeClienteDto(
            devolucao.Id, devolucao.Numero, vendaNumero, devolucao.Ressarcimento, devolucao.Valor, devolucao.Motivo,
            null, devolucao.OcorridaEm,
            [.. produtosDaDevolucao.Select(p => new ItemDevolvidoDto(p.Produto.Codigo, p.Produto.Nome, p.Produto.Unidade,
                p.Item.Quantidade, devolucao.Itens.First(m => m.ProdutoId == p.Produto.Id).Lote?.Codigo))],
            devolucao.AbatidoNoFiado, saiuDoCaixa);
    }

    // O dinheiro que volta para o cliente vira uma sangria do caixa: o fechamento, o relatório dos operadores e o
    // PDV já a descontam. Roda dentro da transação da devolução.
    private async Task<(SangriaDeCaixa Saida, string Caixa)> SaidaDaGavetaAsync(decimal valor, long vendaNumero,
        byte? caixaId, Guid usuarioId, CancellationToken ct)
    {
        var escolhido = EscolhaDoCaixa.Escolher(await contas.SessoesAbertasAsync(ct), caixaId,
            "Abra o caixa para devolver em dinheiro: o que sai da gaveta precisa ficar registrado.",
            "diga de qual o dinheiro saiu");
        // O turno é travado depois da venda e da conta (a mesma ordem do recebimento de fiado): vender ou fechar o
        // caixa agora espera a devolução terminar.
        await pdv.TravarSessaoAsync(escolhido.SessaoId, ct);
        var sessao = await pdv.SessaoAbertaAsync(escolhido.CaixaId, ct);
        if (sessao is null || sessao.Id != escolhido.SessaoId)
            throw new ConflitoException($"O {escolhido.Caixa} foi fechado. Confira e tente de novo.");

        var disponivel = await Pdv.DinheiroNaGavetaAsync(pdv, sessao, ct);
        if (valor > disponivel)
            throw new ConflitoException(string.Create(CultureInfo.GetCultureInfo("pt-BR"),
                $"Só há R$ {Math.Max(disponivel, 0m):N2} em dinheiro no {escolhido.Caixa} e a devolução é de R$ {valor:N2}. Faça um suprimento no caixa ou ressarça por Pix."));

        return (new SangriaDeCaixa(sessao, valor, $"Devolução da venda nº {vendaNumero}", disponivel, usuarioId, Agora()),
            escolhido.Caixa);
    }

    /// <summary>As devoluções de cliente entre os dois dias (no horário da loja), da mais nova para a mais antiga.</summary>
    public Task<List<DevolucaoDeClienteDto>> DevolucoesAsync(DateOnly de, DateOnly ate, CancellationToken ct)
    {
        if (ate < de)
            throw new ArgumentException("A data final vem antes da inicial.", nameof(ate));
        if (ate.DayNumber - de.DayNumber > 366)
            throw new ArgumentException("Escolha um período de até um ano.", nameof(ate));

        var fuso = relogio.LocalTimeZone;
        DateTime Utc(DateOnly dia) => TimeZoneInfo.ConvertTimeToUtc(dia.ToDateTime(TimeOnly.MinValue), fuso);
        return estoque.DevolucoesAsync(Utc(de), Utc(ate.AddDays(1)), ct);
    }

    // A venda precisa estar fechada e ter o produto. Pode ser devolvida em partes,
    // mas nunca mais do que saiu nela.
    private static void ConferirVenda(Produto produto, decimal quantidade, DadosVendaParaDevolucao venda)
    {
        if (!venda.Finalizada)
            throw new ArgumentException("Só é possível devolver itens de uma venda finalizada.", "vendaId");
        if (!venda.ProdutoEstaNaVenda)
            throw new ArgumentException($"{produto.Nome} não consta na venda informada.", "itens");

        var disponivel = venda.QuantidadeVendida - venda.QuantidadeJaDevolvida;
        if (quantidade > disponivel)
            throw new ArgumentException(
                $"{produto.Nome}: só dá para devolver {disponivel:0.###} (vendido: {venda.QuantidadeVendida:0.###}, " +
                $"já devolvido: {venda.QuantidadeJaDevolvida:0.###}).", "itens");
    }

    private async Task<Lote?> LoteDaDevolucao(Produto produto, Guid? loteId, DadosVendaParaDevolucao venda,
        CancellationToken ct)
    {
        if (loteId is not { } id)
            return null;

        var lote = (await estoque.LotesAsync(produto.Id, false, ct)).FirstOrDefault(l => l.Lote.Id == id)?.Lote
            ?? throw new ArgumentException("Lote não encontrado neste produto.", "loteId");
        // O produto volta para o lote de onde saiu, não para outro de outra validade.
        // Venda sem lote nos itens: devolve sem lote.
        if (venda.LotesDaVenda is not { } lotesDaVenda || !lotesDaVenda.Contains(lote.Id))
            throw new ArgumentException($"{produto.Nome} não saiu deste lote nesta venda.", "loteId");
        return lote;
    }

    public async Task<MovimentacaoDto> AjusteAsync(Guid produtoId, AjusteRequest dados, Guid usuarioId, CancellationToken ct)
    {
        var produto = await Carregar(produtoId, ct);
        // O ajuste solto entraria em dobro: a contagem aberta ainda vai somar a diferença dela.
        if (await inventarios.NumeroDoAbertoComProdutoAsync(produtoId, ct) is { } numero)
            throw new ConflitoException(
                $"{produto.Nome} está na contagem do inventário nº {numero}: confira por lá ou tire o produto da contagem.");
        // Travado: dois inventários ao mesmo tempo não calculam a diferença sobre o mesmo saldo antigo.
        var mov = await estoque.ComProdutoTravadoAsync(produtoId, async () =>
        {
            var m = MovimentacaoDeEstoque.Ajuste(produto, dados.SaldoContado,
                await estoque.SaldoAsync(produtoId, ct), dados.Motivo, usuarioId, Agora());
            estoque.Adicionar(m);
            await estoque.SalvarAsync(ct);
            return m;
        }, ct);
        return await Depois(mov, ct);
    }

    private async Task<MovimentacaoDto> Depois(MovimentacaoDeEstoque m, CancellationToken ct) =>
        new(m.Id, m.Tipo, m.Quantidade, await estoque.SaldoAsync(m.ProdutoId, ct), m.CustoUnitario, m.Motivo,
            m.Lote?.Codigo, m.Lote?.Validade, m.NotaEntradaId, null, m.OcorridoEm);

    private static SituacaoDoEstoque Situacao(decimal saldo, decimal minimo) =>
        saldo <= 0 ? SituacaoDoEstoque.Zerado
        : saldo < minimo ? SituacaoDoEstoque.AbaixoDoMinimo
        : SituacaoDoEstoque.Ok;

    private async Task<Produto> Carregar(Guid id, CancellationToken ct) =>
        await produtos.BuscarAsync(id, ct)
        ?? throw new RecursoNaoEncontradoException($"Produto {id} não encontrado.");

    private DateOnly Hoje() => DateOnly.FromDateTime(relogio.GetLocalNow().DateTime);
    private DateTime Agora() => relogio.GetUtcNow().UtcDateTime;
}
