using Mercadinho.Application.Clientes;
using Mercadinho.Application.Comum;
using Mercadinho.Application.Estoque;
using Mercadinho.Application.Produtos;
using Mercadinho.Domain.Clientes;
using Mercadinho.Domain.Entities;
using Mercadinho.Domain.ValueObjects;
using Mercadinho.Domain.Vendas;

namespace Mercadinho.Application.Vendas;

/// <summary>
/// Frente de caixa (PDV): abrir e fechar o turno, achar produto e cliente e
/// finalizar a venda. Qualquer perfil usa (o Operador é quem fica no caixa).
/// </summary>
public class PdvService(
    IPdvRepositorio pdv,
    IProdutoRepositorio produtos,
    IClienteRepositorio clientes,
    IEstoqueRepositorio estoque,
    LeitorDoCelular leitor,
    TimeProvider relogio)
{
    public const int LimiteDaBusca = 30;

    /// <summary>Quanto o caixa espera por uma leitura do celular antes de perguntar de novo.</summary>
    public static readonly TimeSpan EsperaDoLeitor = TimeSpan.FromSeconds(10);

    /// <summary>
    /// O celular leu um código: confere se o produto existe e se o caixa está
    /// aberto, e manda para o PDV. Código errado volta para o celular, não para o caixa.
    /// </summary>
    public async Task<LeituraEnviadaDto> EnviarDoCelularAsync(LeituraDoCelularRequest dados, CancellationToken ct)
    {
        var produto = await ProdutoAsync(dados.Codigo ?? "", ct);
        var caixa = await pdv.CaixaAsync(ct);
        _ = await pdv.SessaoAbertaAsync(caixa.Id, ct)
            ?? throw new ConflitoException($"Abra o {caixa.Nome} no computador antes de ler pelo celular.");
        leitor.Enviar((dados.Codigo ?? "").Trim());
        return new LeituraEnviadaDto(caixa.Nome, produto.Nome, produto.Preco);
    }

    /// <summary>O PDV pergunta se o celular leu algo depois da leitura <paramref name="depois"/>.</summary>
    public Task<LeiturasDoCelularDto> LeiturasDoCelularAsync(long depois, CancellationToken ct) =>
        leitor.EsperarAsync(depois, EsperaDoLeitor, ct);

    /// <summary>O turno aberto do caixa, ou null se o caixa está fechado.</summary>
    public async Task<SessaoDeCaixaDto?> SessaoAtualAsync(CancellationToken ct)
    {
        var caixa = await pdv.CaixaAsync(ct);
        return await pdv.SessaoAbertaAsync(caixa.Id, ct) is { } sessao ? await Dto(sessao, caixa.Nome, ct) : null;
    }

    public async Task<SessaoDeCaixaDto> AbrirCaixaAsync(AbrirCaixaRequest dados, Guid usuarioId, CancellationToken ct)
    {
        var caixa = await pdv.CaixaAsync(ct);
        if (await pdv.SessaoAbertaAsync(caixa.Id, ct) is not null)
            throw new ConflitoException($"O {caixa.Nome} já está aberto.");

        var sessao = new SessaoDeCaixa(caixa.Id, dados.ValorAbertura, usuarioId, Agora());
        pdv.Adicionar(sessao);
        await pdv.SalvarAsync(ct);
        return await Dto(sessao, caixa.Nome, ct);
    }

    public async Task<FechamentoDeCaixaDto> FecharCaixaAsync(FecharCaixaRequest dados, Guid usuarioId, CancellationToken ct)
    {
        var caixa = await pdv.CaixaAsync(ct);
        var sessao = await pdv.SessaoAbertaAsync(caixa.Id, ct)
            ?? throw new ConflitoException($"O {caixa.Nome} não está aberto.");

        sessao.Fechar(dados.ValorContado, usuarioId, Agora());
        await pdv.SalvarAsync(ct);

        var resumo = await pdv.ResumoAsync(sessao.Id, ct);
        var esperado = sessao.ValorAbertura + resumo.LiquidoPorForma.GetValueOrDefault(FormaDePagamento.Dinheiro);
        return new FechamentoDeCaixaDto(sessao.Id, caixa.Nome, sessao.AbertaEm, sessao.FechadaEm!.Value,
            sessao.ValorAbertura, resumo.Vendas, resumo.Total,
            resumo.LiquidoPorForma.OrderBy(p => p.Key).Select(p => new TotalPorFormaDto(p.Key, p.Value)).ToList(),
            esperado, dados.ValorContado, dados.ValorContado - esperado);
    }

    /// <summary>O relatório de vendas do turno aberto (o caixa continua aberto).</summary>
    public async Task<RelatorioDoTurnoDto> RelatorioDoTurnoAsync(CancellationToken ct)
    {
        var caixa = await pdv.CaixaAsync(ct);
        var sessao = await pdv.SessaoAbertaAsync(caixa.Id, ct)
            ?? throw new ConflitoException($"O {caixa.Nome} não está aberto.");
        var resumo = await pdv.ResumoAsync(sessao.Id, ct);
        var vendas = await pdv.VendasAsync(sessao.Id, ct);
        return new RelatorioDoTurnoDto(caixa.Nome, sessao.AbertaEm, sessao.ValorAbertura, resumo.Vendas, resumo.Total,
            vendas.Sum(v => v.Desconto),
            resumo.LiquidoPorForma.OrderBy(p => p.Key).Select(p => new TotalPorFormaDto(p.Key, p.Value)).ToList(),
            sessao.ValorAbertura + resumo.LiquidoPorForma.GetValueOrDefault(FormaDePagamento.Dinheiro), vendas);
    }

    /// <summary>Pelo código de barras (EAN-13) ou pelo código interno do produto (1, 2, 3...).</summary>
    public async Task<ProdutoDoPdvDto> ProdutoAsync(string codigo, CancellationToken ct)
    {
        var limpo = codigo?.Trim() ?? "";
        Produto? produto;
        if (CodigoBarras.TentarCriar(limpo, out var ean))
            produto = await produtos.BuscarPorCodigoBarrasAsync(ean, ct);
        else if (limpo.Length is > 0 and <= 9 && limpo.All(char.IsAsciiDigit))
            produto = await produtos.BuscarPorCodigoAsync(int.Parse(limpo), ct);
        else
            throw new ArgumentException(limpo.Length == 13
                ? "Código de barras inválido: confira os números."
                : "Digite o código de barras (13 números) ou o código do produto.", nameof(codigo));

        if (produto is null)
            throw new RecursoNaoEncontradoException($"Nenhum produto com o código {limpo}.");
        if (!produto.Ativo)
            throw new ArgumentException($"{produto.Nome} está desativado e não pode ser vendido.", nameof(codigo));
        return Dto(produto, await estoque.SaldoAsync(produto.Id, ct));
    }

    /// <summary>Busca pelo nome (ou código) para quem não tem o código de barras na mão.</summary>
    public async Task<List<ProdutoDoPdvDto>> BuscarProdutosAsync(string? busca, CancellationToken ct)
    {
        if (string.IsNullOrWhiteSpace(busca) || busca.Trim().Length < 2)
            throw new ArgumentException("Digite pelo menos 2 letras do nome.", nameof(busca));

        var lista = (await produtos.ListarAsync(new FiltroDeProdutos(busca.Trim()), ct))
            .Where(p => p.Ativo).Take(LimiteDaBusca).ToList();
        var saldos = await estoque.SaldosAsync(lista.Select(p => p.Id).ToList(), ct);
        return lista.Select(p => Dto(p, saldos.GetValueOrDefault(p.Id))).ToList();
    }

    /// <summary>O cliente pelo código que ele fala no balcão ou pelo CPF.</summary>
    public async Task<ClienteDoPdvDto> ClienteAsync(ClienteDoPdvRequest dados, CancellationToken ct)
    {
        Cliente? cliente;
        if (!string.IsNullOrWhiteSpace(dados.Codigo))
        {
            var texto = dados.Codigo.Trim().ToUpperInvariant();
            cliente = CodigoDeCliente.TentarCriar(texto, out var codigo)
                ? await clientes.BuscarPorCodigoAsync(codigo, ct)
                : throw new ArgumentException("O código do cliente tem 4 letras e números (ex.: K7QM).", "codigo");
            if (cliente is null)
                throw new RecursoNaoEncontradoException($"Nenhum cliente com o código {texto}.");
        }
        else if (!string.IsNullOrWhiteSpace(dados.Cpf))
        {
            if (!Cpf.TentarCriar(dados.Cpf, out var cpf))
                throw new ArgumentException("CPF inválido: confira os números.", "cpf");
            cliente = (await clientes.ListarAsync(cpf.Valor, FiltroDeCliente.Todos, ct)).FirstOrDefault(c => c.Cpf == cpf)
                ?? throw new RecursoNaoEncontradoException("Nenhum cliente com este CPF.");
        }
        else
            throw new ArgumentException("Digite o código ou o CPF do cliente.", "codigo");

        return Dto(cliente);
    }

    public async Task<VendaFinalizadaDto> FinalizarAsync(NovaVendaRequest dados, Guid usuarioId, CancellationToken ct)
    {
        var caixa = await pdv.CaixaAsync(ct);
        var sessao = await pdv.SessaoAbertaAsync(caixa.Id, ct)
            ?? throw new ConflitoException($"Abra o {caixa.Nome} antes de vender.");

        if (dados.Itens is not { Count: > 0 })
            throw new ArgumentException("Passe pelo menos um produto antes de finalizar.", "itens");
        // Passou o mesmo produto duas vezes: é um item só, com as quantidades somadas.
        var quantidades = dados.Itens.GroupBy(i => i.ProdutoId).ToDictionary(g => g.Key, g => g.Sum(i => i.Quantidade));
        if (quantidades.Count > Venda.MaximoDeProdutos)
            throw new ArgumentException($"Uma venda pode ter no máximo {Venda.MaximoDeProdutos} produtos.", "itens");

        Cliente? cliente = null;
        if (dados.ClienteId is { } clienteId)
            cliente = await clientes.BuscarAsync(clienteId, ct)
                ?? throw new RecursoNaoEncontradoException("O cliente da venda não foi encontrado.");

        var lidos = new List<Produto>();
        foreach (var id in quantidades.Keys)
            lidos.Add(await produtos.BuscarAsync(id, ct)
                ?? throw new ArgumentException("Um dos produtos da venda não existe mais.", "itens"));

        var venda = new Venda(sessao.Id, usuarioId, Agora());
        if (cliente is not null)
            venda.IdentificarCliente(cliente.Id, cliente.DescontoPercentual);

        return await pdv.ComProdutosTravadosAsync(sessao.Id, quantidades.Keys, async () =>
        {
            // O caixa pode ter sido fechado em outro computador enquanto a venda era montada.
            if (await pdv.SessaoAbertaAsync(caixa.Id, ct) is not { } aindaAberta || aindaAberta.Id != sessao.Id)
                throw new ConflitoException($"O {caixa.Nome} foi fechado. Abra de novo para vender.");
            foreach (var produto in lidos)
            {
                var lotes = await estoque.LotesAsync(produto.Id, soComSaldo: true, ct);
                venda.Vender(produto, quantidades[produto.Id], await estoque.SaldoAsync(produto.Id, ct),
                    lotes.Select(l => (l.Lote, l.Saldo)).ToList());
            }
            venda.Finalizar((dados.Pagamentos ?? []).Select(p => (p.Forma, p.Valor)).ToList(), Agora());

            pdv.Adicionar(venda);
            await pdv.SalvarAsync(ct);
            return new VendaFinalizadaDto(venda.Id, venda.Numero, venda.Subtotal, venda.Desconto, venda.Total,
                venda.Troco, cliente?.Nome, venda.FinalizadaEm!.Value);
        }, ct);
    }

    private async Task<SessaoDeCaixaDto> Dto(SessaoDeCaixa sessao, string caixa, CancellationToken ct)
    {
        var resumo = await pdv.ResumoAsync(sessao.Id, ct);
        return new SessaoDeCaixaDto(sessao.Id, caixa, sessao.AbertaEm, sessao.ValorAbertura, resumo.Vendas, resumo.Total);
    }

    private static ProdutoDoPdvDto Dto(Produto p, decimal saldo) =>
        new(p.Id, p.Codigo, p.CodigoBarras?.Valor, p.Nome, p.Unidade, p.PrecoVenda, saldo);

    // O caixa vê o mesmo que o Operador vê no cadastro: CPF mascarado, sem endereço nem motivo.
    private static ClienteDoPdvDto Dto(Cliente c)
    {
        var consulta = ClienteDto.De(c).ParaConsulta();
        return new ClienteDoPdvDto(c.Id, consulta.Codigo, consulta.Nome, consulta.Cpf, c.Bloqueado, c.DescontoPercentual);
    }

    private DateTime Agora() => relogio.GetUtcNow().UtcDateTime;
}
