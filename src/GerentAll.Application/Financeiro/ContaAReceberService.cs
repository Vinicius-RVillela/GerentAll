using GerentAll.Application.Clientes;
using GerentAll.Application.Comum;
using GerentAll.Application.Lojas;
using GerentAll.Application.Relatorios;
using GerentAll.Domain.Entities;
using GerentAll.Domain.Financeiro;

namespace GerentAll.Application.Financeiro;

/// <summary>
/// Contas a receber do fiado: consulta de crédito, recebimento (parcial ou total) com multa e juros,
/// estorno e lançamento manual. A venda no fiado nasce no <c>PdvService</c>, na mesma transação da venda.
/// </summary>
public class ContaAReceberService(
    IContaAReceberRepositorio contas,
    IClienteRepositorio clientes,
    ILojaRepositorio lojas,
    TimeProvider relogio)
{
    public async Task<CreditoDoClienteDto> CreditoAsync(Guid clienteId, CancellationToken ct)
    {
        var cliente = await clientes.BuscarAsync(clienteId, ct)
            ?? throw new RecursoNaoEncontradoException("Cliente não encontrado.");
        var loja = await lojas.BuscarAsync(ct) ?? new Loja("Loja");
        var credito = RegrasDoFiado.Avaliar(cliente, await contas.EmAbertoDoClienteAsync(clienteId, ct), loja,
            relogio.Hoje(), Agora());
        // O carimbo de suspensão acompanha o cálculo.
        await contas.SalvarAsync(ct);
        return credito;
    }

    public async Task<List<ContaAReceberDto>> ListarAsync(FiltroDeContaAReceber filtro, Guid? clienteId, string? busca,
        CancellationToken ct)
    {
        if (!Enum.IsDefined(filtro))
            throw new ArgumentException("Filtro inválido.", nameof(filtro));
        var hoje = relogio.Hoje();
        var lista = await contas.ListarAsync(clienteId, ct);
        var nomes = await NomesAsync(lista.Select(c => c.ClienteId).Distinct(), ct);
        var texto = busca?.Trim();
        return lista
            .Where(c => filtro switch
            {
                FiltroDeContaAReceber.EmAberto => c.Saldo > 0,
                FiltroDeContaAReceber.Vencidas => c.Vencida(hoje),
                FiltroDeContaAReceber.Pagas => c.Situacao == SituacaoDaContaAReceber.Paga,
                _ => true,
            })
            .Where(c => string.IsNullOrEmpty(texto)
                        || c.Descricao.Contains(texto, StringComparison.CurrentCultureIgnoreCase)
                        || nomes[c.ClienteId].Contains(texto, StringComparison.CurrentCultureIgnoreCase)
                        || c.Numero.ToString() == texto)
            .OrderBy(c => c.Situacao == SituacaoDaContaAReceber.Paga ? -c.Vencimento.DayNumber : c.Vencimento.DayNumber)
            .Select(c => Dto(c, nomes[c.ClienteId], hoje, comRecebimentos: false))
            .ToList();
    }

    public async Task<ContaAReceberDto> BuscarAsync(Guid id, CancellationToken ct)
    {
        var conta = await Achar(id, ct);
        var nome = (await NomesAsync([conta.ClienteId], ct))[conta.ClienteId];
        return Dto(conta, nome, relogio.Hoje(), comRecebimentos: true);
    }

    public async Task<ResumoDeContasAReceberDto> ResumoAsync(CancellationToken ct)
    {
        var hoje = relogio.Hoje();
        var abertas = (await contas.EmAbertoAsync(ct)).Where(c => c.Saldo > 0).ToList();
        var vencidas = abertas.Where(c => c.Vencida(hoje)).ToList();
        return new ResumoDeContasAReceberDto(abertas.Sum(c => c.Saldo), vencidas.Sum(c => c.Saldo), vencidas.Count,
            abertas.Select(c => c.ClienteId).Distinct().Count());
    }

    /// <summary>
    /// Quem está devendo com a conta vencida, do que deve mais para o que deve menos, com o texto de cobrança pronto.
    /// Só lê: o sistema não envia nada, a pessoa copia a mensagem e manda pelo meio que preferir.
    /// </summary>
    public async Task<CobrancaDoFiadoDto> CobrancaAsync(CancellationToken ct)
    {
        var hoje = relogio.Hoje();
        var loja = await lojas.BuscarAsync(ct) ?? new Loja("Loja");
        var vencidas = (await contas.EmAbertoAsync(ct)).Where(c => c.Vencida(hoje)).ToList();
        var lista = new List<ClienteParaCobrancaDto>();
        foreach (var grupo in vencidas.GroupBy(c => c.ClienteId))
        {
            var cliente = await clientes.BuscarAsync(grupo.Key, ct);
            var itens = grupo.OrderBy(c => c.Vencimento).Select(c =>
            {
                var e = ContaAReceber.CalcularEncargos(c.Saldo, c.Vencimento, hoje, loja.MultaDeAtrasoPercentual,
                    loja.JurosAoMesPercentual);
                return new ContaParaCobrancaDto(c.Numero, c.Descricao, c.Vencimento, e.DiasDeAtraso, c.Saldo, e.Multa, e.Juros);
            }).ToList();
            var saldo = itens.Sum(i => i.Saldo);
            var encargos = itens.Sum(i => i.Multa + i.Juros);
            var nome = cliente?.Nome ?? "(cliente apagado)";
            lista.Add(new ClienteParaCobrancaDto(grupo.Key, cliente?.Codigo.ToString() ?? "", nome, itens.Count,
                itens.Max(i => i.DiasDeAtraso), saldo, encargos, saldo + encargos,
                MensagemDeCobranca.Montar(loja.Nome, nome, itens, saldo + encargos), itens));
        }
        lista = lista.OrderByDescending(c => c.Total).ThenBy(c => c.Cliente, StringComparer.CurrentCultureIgnoreCase).ToList();
        return new CobrancaDoFiadoDto(lista.Count, lista.Sum(c => c.Total), lista);
    }

    /// <summary>RN-3.17: lançamento manual, só do Gerente (a rota já exige).</summary>
    public async Task<ContaAReceberDto> LancarAsync(LancarContaAReceberRequest dados, Guid usuarioId, CancellationToken ct)
    {
        var cliente = await clientes.BuscarAsync(dados.ClienteId, ct)
            ?? throw new ArgumentException("Escolha o cliente.", "clienteId");
        var conta = ContaAReceber.Manual(cliente.Id, dados.Descricao ?? "", dados.Valor, dados.Vencimento, usuarioId, Agora());
        contas.Adicionar(conta);
        await contas.SalvarAsync(ct);
        return await BuscarAsync(conta.Id, ct);
    }

    /// <summary>O que o cliente pagaria hoje por <paramref name="valor"/> da conta (multa e juros incluídos).</summary>
    public async Task<SimulacaoDeRecebimentoDto> SimularAsync(Guid id, decimal valor, CancellationToken ct)
    {
        var conta = await Achar(id, ct);
        var encargos = await EncargosAsync(conta, valor, ct);
        return new SimulacaoDeRecebimentoDto(valor, encargos.DiasDeAtraso, encargos.Multa, encargos.Juros,
            valor + encargos.Total);
    }

    public async Task<ContaAReceberDto> ReceberAsync(Guid id, ReceberRequest dados, Guid usuarioId, CancellationToken ct)
    {
        // Travada a conta, a leitura vem depois: o segundo recebimento já enxerga o saldo que o primeiro deixou.
        await contas.ComContaTravadaAsync(id, async () =>
        {
            var conta = await Achar(id, ct);
            // O dinheiro entra na gaveta de um caixa aberto; as outras formas não passam pela gaveta.
            Guid? sessao = dados.Forma == FormaDeRecebimento.Dinheiro ? await SessaoDoDinheiroAsync(dados.CaixaId, ct) : null;
            var encargos = await EncargosAsync(conta, dados.Valor, ct);
            conta.Receber(dados.Valor, encargos, dados.DispensarEncargos, dados.Forma, sessao, usuarioId, Agora());
            await contas.SalvarAsync(ct);
            return true;
        }, ct);
        return await BuscarAsync(id, ct);
    }

    /// <summary>Os caixas com turno aberto, para escolher em qual deles o dinheiro entrou.</summary>
    public Task<List<CaixaAbertoDto>> CaixasAbertosAsync(CancellationToken ct) => contas.SessoesAbertasAsync(ct);

    /// <summary>Um caixa aberto: o dele; vários: o pedido (sem pedido, o operador precisa dizer qual).</summary>
    private async Task<Guid> SessaoDoDinheiroAsync(byte? caixaId, CancellationToken ct)
    {
        var abertos = await contas.SessoesAbertasAsync(ct);
        if (abertos.Count == 0)
            throw new ConflitoException("Abra o caixa para receber em dinheiro.");
        if (caixaId is { } pedido)
            return abertos.FirstOrDefault(a => a.CaixaId == pedido)?.SessaoId
                ?? throw new ConflitoException("O caixa escolhido não está aberto.");
        if (abertos.Count == 1)
            return abertos[0].SessaoId;
        throw new ArgumentException(
            $"Há {abertos.Count} caixas abertos ({string.Join(", ", abertos.Select(a => a.Caixa))}): diga em qual o dinheiro entrou.",
            "caixaId");
    }

    public async Task<ContaAReceberDto> EstornarAsync(Guid id, Guid recebimentoId, EstornarRecebimentoRequest dados,
        Guid gerenteId, CancellationToken ct)
    {
        await contas.ComContaTravadaAsync(id, async () =>
        {
            var conta = await Achar(id, ct);
            var recebimento = conta.Recebimentos.FirstOrDefault(r => r.Id == recebimentoId)
                ?? throw new RecursoNaoEncontradoException("Recebimento não encontrado nesta conta.");
            try
            {
                conta.Estornar(recebimentoId, dados.Motivo, gerenteId, Agora(), relogio.Hoje(),
                    relogio.DiaDaLoja(recebimento.RecebidoEm));
            }
            catch (InvalidOperationException e)
            {
                throw new ConflitoException(e.Message);
            }
            await contas.SalvarAsync(ct);
            return true;
        }, ct);
        return await BuscarAsync(id, ct);
    }

    private async Task<Encargos> EncargosAsync(ContaAReceber conta, decimal valor, CancellationToken ct)
    {
        var loja = await lojas.BuscarAsync(ct) ?? new Loja("Loja");
        return ContaAReceber.CalcularEncargos(valor, conta.Vencimento, relogio.Hoje(), loja.MultaDeAtrasoPercentual,
            loja.JurosAoMesPercentual);
    }

    private async Task<ContaAReceber> Achar(Guid id, CancellationToken ct) =>
        await contas.BuscarAsync(id, ct) ?? throw new RecursoNaoEncontradoException("Conta a receber não encontrada.");

    private async Task<Dictionary<Guid, string>> NomesAsync(IEnumerable<Guid> ids, CancellationToken ct)
    {
        var nomes = new Dictionary<Guid, string>();
        foreach (var id in ids)
            nomes[id] = (await clientes.BuscarAsync(id, ct))?.Nome ?? "(cliente apagado)";
        return nomes;
    }

    private DateTime Agora() => relogio.GetUtcNow().UtcDateTime;

    private ContaAReceberDto Dto(ContaAReceber c, string cliente, DateOnly hoje, bool comRecebimentos) => new(
        c.Id, c.Numero, c.ClienteId, cliente, c.Origem, c.Descricao, c.Valor, c.Abatido, c.Saldo, c.Vencimento, c.Situacao,
        c.Vencida(hoje), c.Vencida(hoje) ? hoje.DayNumber - c.Vencimento.DayNumber : 0, c.AutorizadoPor is not null,
        c.CriadaEm,
        comRecebimentos
            ? c.Recebimentos.OrderBy(r => r.RecebidoEm).Select(r => new RecebimentoDto(r.Id, r.ValorPrincipal, r.Multa,
                r.Juros, r.Desconto, r.TotalCobrado, r.Forma, r.RecebidoEm, r.EstornadoEm is not null, r.EstornadoEm,
                r.MotivoDoEstorno)).ToList()
            : [], c.ValorDevolvido);
}
