using System.Text.Json;
using GerentAll.Application.Autenticacao;
using GerentAll.Application.Clientes;
using GerentAll.Application.Comum;
using GerentAll.Application.Empresa;
using GerentAll.Application.Estoque;
using GerentAll.Application.Financeiro;
using GerentAll.Application.Lojas;
using GerentAll.Application.Produtos;
using GerentAll.Domain.Clientes;
using GerentAll.Domain.Empresa;
using GerentAll.Domain.Entities;
using GerentAll.Domain.Financeiro;
using GerentAll.Application.Relatorios;
using FormaDePagamento = GerentAll.Domain.Vendas.FormaDePagamento;
using GerentAll.Domain.ValueObjects;
using GerentAll.Domain.Vendas;

namespace GerentAll.Application.Vendas;

/// <summary>
/// Frente de caixa (PDV): abrir e fechar o turno, sangria e suprimento, achar
/// produto e cliente, autorizar desconto no item e finalizar a venda. Qualquer perfil usa (o Operador é quem fica no caixa).
/// </summary>
public class PdvService(
    IPdvRepositorio pdv,
    IProdutoRepositorio produtos,
    IClienteRepositorio clientes,
    IEstoqueRepositorio estoque,
    ILojaRepositorio lojas,
    IContaAReceberRepositorio contas,
    ModulosAtivos modulos,
    LeitorDoCelular leitor,
    AutenticacaoService autenticacao,
    AutorizacoesDeDesconto autorizacoes,
    Contingencia.IModoDaApi modo,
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

    /// <summary>Retira dinheiro da gaveta no turno aberto, validando o saldo físico disponível.</summary>
    public async Task<SangriaDto> RegistrarSangriaAsync(RegistrarSangriaRequest dados, Guid usuarioId, CancellationToken ct)
    {
        ExigirChaveEmContingencia(dados.ChaveDeIdempotencia, "a sangria");
        // Reenvio (a API caiu no meio): a chave vem antes de tudo, o caixa pode até já ter fechado.
        if (dados.ChaveDeIdempotencia is { } chave && await SangriaJaGravadaAsync(chave, dados, usuarioId, ct) is { } jaFeita)
            return jaFeita;
        var caixa = await pdv.CaixaAsync(ct);
        var sessao = await pdv.SessaoAbertaAsync(caixa.Id, ct)
            ?? throw new ConflitoException($"Abra o {caixa.Nome} antes de fazer sangria.");

        return await pdv.ComProdutosTravadosAsync(sessao.Id, [], async () =>
        {
            var atual = await pdv.SessaoAbertaAsync(caixa.Id, ct);
            if (atual is null || atual.Id != sessao.Id)
                throw new ConflitoException($"O {caixa.Nome} foi fechado. Abra de novo para fazer sangria.");
            // Com o turno travado: um reenvio ao mesmo tempo que o original já o encontra gravado.
            if (dados.ChaveDeIdempotencia is { } chave && await SangriaJaGravadaAsync(chave, dados, usuarioId, ct) is { } jaFeita)
                return jaFeita;

            var disponivel = await DinheiroNaGavetaAsync(atual, ct);

            var sangria = new SangriaDeCaixa(atual, dados.Valor, dados.Motivo, disponivel, usuarioId, Agora());
            if (dados.ChaveDeIdempotencia is { } nova)
                sangria.RegistrarChave(nova);
            pdv.Adicionar(sangria);
            await pdv.SalvarAsync(ct);

            var nomeUsuario = await pdv.NomeDoUsuarioAsync(usuarioId, ct);
            return new SangriaDto(sangria.Id, sangria.Valor, sangria.Motivo, nomeUsuario, sangria.OcorridaEm);
        }, ct);
    }

    private async Task<SangriaDto?> SangriaJaGravadaAsync(Guid chave, RegistrarSangriaRequest dados, Guid usuarioId,
        CancellationToken ct)
    {
        if (await pdv.SangriaPorChaveAsync(chave, ct) is not { } feita)
            return null;
        if (feita.UsuarioId != usuarioId || feita.Valor != dados.Valor || feita.Motivo != (dados.Motivo ?? "").Trim())
            throw new ConflitoException("Esta chave já foi usada em outra sangria. Gere uma chave nova.");
        return new SangriaDto(feita.Id, feita.Valor, feita.Motivo, await pdv.NomeDoUsuarioAsync(usuarioId, ct), feita.OcorridaEm);
    }

    /// <summary>Reforço de troco: dinheiro que entra na gaveta no turno aberto.</summary>
    public async Task<SuprimentoDto> RegistrarSuprimentoAsync(RegistrarSuprimentoRequest dados, Guid usuarioId,
        CancellationToken ct)
    {
        ExigirChaveEmContingencia(dados.ChaveDeIdempotencia, "o suprimento");
        if (dados.ChaveDeIdempotencia is { } chave && await SuprimentoJaGravadoAsync(chave, dados, usuarioId, ct) is { } jaFeito)
            return jaFeito;
        var caixa = await pdv.CaixaAsync(ct);
        var sessao = await pdv.SessaoAbertaAsync(caixa.Id, ct)
            ?? throw new ConflitoException($"Abra o {caixa.Nome} antes de fazer suprimento.");

        return await pdv.ComProdutosTravadosAsync(sessao.Id, [], async () =>
        {
            var atual = await pdv.SessaoAbertaAsync(caixa.Id, ct);
            if (atual is null || atual.Id != sessao.Id)
                throw new ConflitoException($"O {caixa.Nome} foi fechado. Abra de novo para fazer suprimento.");
            if (dados.ChaveDeIdempotencia is { } chave && await SuprimentoJaGravadoAsync(chave, dados, usuarioId, ct) is { } jaFeito)
                return jaFeito;

            var suprimento = new SuprimentoDeCaixa(atual, dados.Valor, dados.Motivo, usuarioId, Agora());
            if (dados.ChaveDeIdempotencia is { } nova)
                suprimento.RegistrarChave(nova);
            pdv.Adicionar(suprimento);
            await pdv.SalvarAsync(ct);

            var nomeUsuario = await pdv.NomeDoUsuarioAsync(usuarioId, ct);
            return new SuprimentoDto(suprimento.Id, suprimento.Valor, suprimento.Motivo, nomeUsuario, suprimento.OcorridaEm);
        }, ct);
    }

    private async Task<SuprimentoDto?> SuprimentoJaGravadoAsync(Guid chave, RegistrarSuprimentoRequest dados,
        Guid usuarioId, CancellationToken ct)
    {
        if (await pdv.SuprimentoPorChaveAsync(chave, ct) is not { } feito)
            return null;
        if (feito.UsuarioId != usuarioId || feito.Valor != dados.Valor || feito.Motivo != (dados.Motivo ?? "").Trim())
            throw new ConflitoException("Esta chave já foi usada em outro suprimento. Gere uma chave nova.");
        return new SuprimentoDto(feito.Id, feito.Valor, feito.Motivo, await pdv.NomeDoUsuarioAsync(usuarioId, ct), feito.OcorridaEm);
    }

    /// <summary>Lista os suprimentos registrados no turno aberto.</summary>
    public async Task<List<SuprimentoDto>> SuprimentosDoTurnoAsync(CancellationToken ct)
    {
        var caixa = await pdv.CaixaAsync(ct);
        var sessao = await pdv.SessaoAbertaAsync(caixa.Id, ct)
            ?? throw new ConflitoException($"O {caixa.Nome} não está aberto.");
        return await pdv.SuprimentosAsync(sessao.Id, ct);
    }

    /// <summary>
    /// O gerente digita login e senha no caixa para o desconto no item (F7). Devolve
    /// o token que o caixa manda junto com a venda (vale 15 minutos).
    /// </summary>
    public async Task<AutorizacaoDeDescontoDto> AutorizarDescontoAsync(AutorizarDescontoRequest dados, string? ip,
        CancellationToken ct)
    {
        var gerente = await autenticacao.ConferirGerenteAsync(dados.Login, dados.Senha, ip, ct);
        var (token, expira) = autorizacoes.Emitir(gerente.Id);
        return new AutorizacaoDeDescontoDto(token, gerente.Nome, expira.UtcDateTime);
    }

    /// <summary>
    /// O gerente digita login e senha para deixar um cliente passar do limite do fiado (RN-3.5). O token vale 15
    /// minutos e só serve para o fiado: o do desconto não libera limite, nem o contrário.
    /// </summary>
    public async Task<AutorizacaoDeDescontoDto> AutorizarFiadoAsync(AutorizarDescontoRequest dados, string? ip,
        CancellationToken ct)
    {
        var gerente = await autenticacao.ConferirGerenteAsync(dados.Login, dados.Senha, ip, ct);
        var (token, expira) = autorizacoes.Emitir(gerente.Id, paraFiado: true);
        return new AutorizacaoDeDescontoDto(token, gerente.Nome, expira.UtcDateTime);
    }

    /// <summary>Lista as sangrias registradas no turno aberto.</summary>
    public async Task<List<SangriaDto>> SangriasDoTurnoAsync(CancellationToken ct)
    {
        var caixa = await pdv.CaixaAsync(ct);
        var sessao = await pdv.SessaoAbertaAsync(caixa.Id, ct)
            ?? throw new ConflitoException($"O {caixa.Nome} não está aberto.");
        return await pdv.SangriasAsync(sessao.Id, ct);
    }

    public async Task<FechamentoDeCaixaDto> FecharCaixaAsync(FecharCaixaRequest dados, Guid usuarioId, CancellationToken ct)
    {
        var caixa = await pdv.CaixaAsync(ct);
        var sessao = await pdv.SessaoAbertaAsync(caixa.Id, ct)
            ?? throw new ConflitoException($"O {caixa.Nome} não está aberto.");
        return await FecharTurnoAsync(sessao.Id, caixa.Id, caixa.Nome, dados, usuarioId, null, ct);
    }

    /// <summary>
    /// Fecha, na API principal, um turno que a reserva fechou em contingência (9.6): o valor contado é o
    /// da reserva, mas o esperado é recalculado aqui com tudo o que o turno tem (inclusive as vendas que a
    /// reserva não viu). Sem justificativa e fora da tolerância, o fechamento não sai (ArgumentException).
    /// </summary>
    public async Task<FechamentoDeCaixaDto> FecharTurnoDaContingenciaAsync(Guid sessaoId, FecharCaixaRequest dados,
        Guid usuarioId, DateTime quando, CancellationToken ct)
    {
        var sessao = await pdv.SessaoAsync(sessaoId, ct)
            ?? throw new RecursoNaoEncontradoException("Turno de caixa não encontrado.");
        return await FecharTurnoAsync(sessaoId, sessao.CaixaId, await pdv.NomeDoCaixaAsync(sessao.CaixaId, ct),
            dados, usuarioId, quando, ct);
    }

    private async Task<FechamentoDeCaixaDto> FecharTurnoAsync(Guid sessaoId, byte caixaId, string nomeDoCaixa,
        FecharCaixaRequest dados, Guid usuarioId, DateTime? quando, CancellationToken ct)
    {
        var caixa = (Id: caixaId, Nome: nomeDoCaixa);
        var tolerancia = (await lojas.BuscarAsync(ct))?.ToleranciaDiferencaCaixa ?? Loja.ToleranciaPadrao;

        return await pdv.ComProdutosTravadosAsync(sessaoId, [], async () =>
        {
            var atual = await pdv.SessaoParaAlterarAsync(sessaoId, ct);
            if (atual is null || !atual.Aberta)
                throw new ConflitoException($"O {caixa.Nome} não está aberto.");

            var resumo = await pdv.ResumoAsync(atual.Id, ct);
            var totalSangrias = await pdv.TotalSangriasAsync(atual.Id, ct);
            var totalSuprimentos = await pdv.TotalSuprimentosAsync(atual.Id, ct);
            var esperado = Pdv.DinheiroDisponivel(atual, resumo, totalSangrias, totalSuprimentos);
            atual.Fechar(dados.ValorContado, usuarioId, quando ?? Agora(), esperado, tolerancia, dados.Justificativa);

            var descontos = (await pdv.VendasAsync(atual.Id, ct)).Sum(v => v.Desconto);
            var fechamento = new FechamentoDeCaixaDto(atual.Id, caixa.Nome, atual.AbertaEm, atual.FechadaEm!.Value,
                atual.ValorAbertura, resumo.Vendas, resumo.Total,
                resumo.LiquidoPorForma.OrderBy(p => p.Key).Select(p => new TotalPorFormaDto(p.Key, p.Value)).ToList(),
                esperado, dados.ValorContado, dados.ValorContado - esperado, totalSangrias, totalSuprimentos,
                await pdv.NomeDoUsuarioAsync(atual.AbertaPor, ct), descontos, atual.JustificativaDaDiferenca,
                RecebimentosEmDinheiro: resumo.RecebimentosEmDinheiro);
            fechamento = fechamento with { Impressao = ImpressaoDoFechamento.Linhas(fechamento, relogio.LocalTimeZone) };

            // A fotografia grava junto com o fechamento: ou os dois ficam, ou nenhum (RN-4.8): é a mesma
            // transação. O fechamento vai primeiro porque o banco só aceita o relatório de um turno já
            // fechado, e o EF não garante a ordem entre um UPDATE e um INSERT sem chave em comum.
            await pdv.SalvarAsync(ct);
            pdv.Adicionar(new RelatorioDeFechamento(atual.Id, JsonSerializer.Serialize(fechamento, Json), Agora()));
            await pdv.SalvarAsync(ct);
            return fechamento;
        }, ct);
    }

    /// <summary>
    /// A 2ª via do fechamento de um turno: a fotografia gravada ao fechar, nunca
    /// recalculada. Gerente e Admin veem todos; o operador, só os turnos dele.
    /// </summary>
    public async Task<ReimpressaoDoFechamentoDto> SegundaViaAsync(Guid sessaoId, Guid usuarioId, bool ehGestao,
        CancellationToken ct)
    {
        var sessao = await pdv.SessaoAsync(sessaoId, ct)
            ?? throw new RecursoNaoEncontradoException("Turno de caixa não encontrado.");
        if (!ehGestao && sessao.AbertaPor != usuarioId && sessao.FechadaPor != usuarioId)
            throw new AcessoNegadoException("Só a gerência ou quem trabalhou neste caixa vê o fechamento dele.");
        if (sessao.Aberta)
            throw new ConflitoException("Este caixa ainda está aberto: o fechamento sai quando ele fechar.");
        var foto = await pdv.FotografiaAsync(sessaoId, ct)
            ?? throw new RecursoNaoEncontradoException("Este caixa fechou antes da versão 2.0 e não tem o relatório guardado.");

        FechamentoDeCaixaDto? fechamento;
        try
        {
            fechamento = JsonSerializer.Deserialize<FechamentoDeCaixaDto>(foto.Conteudo, Json);
        }
        catch (JsonException)
        {
            fechamento = null;
        }
        var integro = foto.Integro && fechamento is not null;
        var agora = Agora();
        return new ReimpressaoDoFechamentoDto(fechamento, foto.GeradoEm, foto.Hash, integro, agora,
            ImpressaoDoFechamento.SegundaVia(fechamento?.Impressao ?? [], agora, relogio.LocalTimeZone, integro));
    }

    /// <summary>O relatório de vendas, sangrias e suprimentos do turno aberto (o caixa continua aberto).</summary>
    public async Task<RelatorioDoTurnoDto> RelatorioDoTurnoAsync(CancellationToken ct)
    {
        var caixa = await pdv.CaixaAsync(ct);
        var sessao = await pdv.SessaoAbertaAsync(caixa.Id, ct)
            ?? throw new ConflitoException($"O {caixa.Nome} não está aberto.");
        var resumo = await pdv.ResumoAsync(sessao.Id, ct);
        var vendas = await pdv.VendasAsync(sessao.Id, ct);
        var sangrias = await pdv.SangriasAsync(sessao.Id, ct);
        var suprimentos = await pdv.SuprimentosAsync(sessao.Id, ct);
        var totalSangrias = sangrias.Sum(s => s.Valor);
        var totalSuprimentos = suprimentos.Sum(s => s.Valor);
        return new RelatorioDoTurnoDto(caixa.Nome, sessao.AbertaEm, sessao.ValorAbertura, resumo.Vendas, resumo.Total,
            vendas.Sum(v => v.Desconto),
            resumo.LiquidoPorForma.OrderBy(p => p.Key).Select(p => new TotalPorFormaDto(p.Key, p.Value)).ToList(),
            Pdv.DinheiroDisponivel(sessao, resumo, totalSangrias, totalSuprimentos), vendas, totalSangrias, sangrias,
            totalSuprimentos, suprimentos, resumo.RecebimentosEmDinheiro);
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

        return await DtoComFiadoAsync(cliente, ct);
    }

    public async Task<VendaFinalizadaDto> FinalizarAsync(NovaVendaRequest dados, Guid usuarioId, CancellationToken ct)
    {
        ExigirChaveEmContingencia(dados.ChaveDeIdempotencia, "a venda");
        // RN-6.6: a chave vem antes de tudo. O reenvio pode chegar depois de a autorização do
        // desconto vencer ou de o caixa fechar; a resposta é a venda que já foi gravada, não um erro.
        var impressao = dados.ChaveDeIdempotencia is null ? null : ImpressaoDaVenda(dados, usuarioId);
        if (dados.ChaveDeIdempotencia is { } chave && await VendaJaGravadaAsync(chave, impressao!, ct) is { } jaGravada)
            return jaGravada;
        try
        {
            return await FinalizarNovaAsync(dados, usuarioId, impressao, ct);
        }
        catch (ChaveDeIdempotenciaRepetidaException) when (dados.ChaveDeIdempotencia is { } repetida)
        {
            // Duas requisições com a mesma chave ao mesmo tempo: a outra gravou primeiro.
            return await VendaJaGravadaAsync(repetida, impressao!, ct)
                ?? throw new ConflitoException("Esta chave de venda já foi usada. Tente de novo.");
        }
    }

    private async Task<VendaFinalizadaDto> FinalizarNovaAsync(NovaVendaRequest dados, Guid usuarioId, string? impressao,
        CancellationToken ct)
    {
        var caixa = await pdv.CaixaAsync(ct);
        var sessao = await pdv.SessaoAbertaAsync(caixa.Id, ct)
            ?? throw new ConflitoException($"Abra o {caixa.Nome} antes de vender.");

        if (dados.Itens is not { Count: > 0 })
            throw new ArgumentException("Passe pelo menos um produto antes de finalizar.", "itens");
        // Passou o mesmo produto duas vezes: é um item só, com as quantidades (e os descontos) somados.
        var quantidades = dados.Itens.GroupBy(i => i.ProdutoId).ToDictionary(g => g.Key, g => g.Sum(i => i.Quantidade));
        var descontos = dados.Itens.GroupBy(i => i.ProdutoId).ToDictionary(g => g.Key, g => g.Sum(i => i.Desconto));

        // Desconto no item (F7) ou na venda toda (Ctrl+D) só com a autorização do gerente, ainda dentro da validade.
        Guid? gerente = null;
        if (descontos.Values.Any(d => d != 0) || dados.DescontoNaVenda != 0)
            gerente = autorizacoes.Conferir(dados.AutorizacaoDeDesconto)
                ?? throw new ArgumentException(
                    "A autorização do gerente para o desconto venceu ou não vale. Dê F7 no item e peça a senha de novo.",
                    "autorizacaoDeDesconto");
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

        var fiado = (dados.Pagamentos ?? []).Where(p => p.Forma == FormaDePagamento.Fiado).Sum(p => p.Valor);
        if (fiado > 0)
        {
            if (modo.BancoProprio)
                throw new ConflitoException("O fiado não funciona na API reserva (contingência). Use outra forma de pagamento.");
            if (cliente is null)
                throw new ArgumentException("O fiado só vale com o cliente identificado na venda.", "pagamentos");
            if (!await modulos.EstaAtivoAsync(Modulo.Fiado, ct))
                throw new ConflitoException("O módulo Fiado está desligado nas configurações da empresa.");
        }

        var venda = new Venda(sessao.Id, usuarioId, Agora());
        if (dados.ChaveDeIdempotencia is { } chaveNova)
            venda.RegistrarChave(chaveNova, impressao!);
        if (cliente is not null)
            venda.IdentificarCliente(cliente.Id, cliente.DescontoPercentual);
        if (dados.DescontoNaVenda != 0)
            venda.DarDescontoNaVenda(dados.DescontoNaVenda, gerente!.Value);

        return await pdv.ComProdutosTravadosAsync(sessao.Id, quantidades.Keys, async () =>
        {
            // O caixa pode ter sido fechado em outro computador enquanto a venda era montada.
            if (await pdv.SessaoAbertaAsync(caixa.Id, ct) is not { } aindaAberta || aindaAberta.Id != sessao.Id)
                throw new ConflitoException($"O {caixa.Nome} foi fechado. Abra de novo para vender.");
            // Com o turno travado: um reenvio ao mesmo tempo que o original já o encontra gravado.
            if (dados.ChaveDeIdempotencia is { } chave && await VendaJaGravadaAsync(chave, impressao!, ct) is { } jaGravada)
                return jaGravada;
            foreach (var produto in lidos)
            {
                var lotes = await estoque.LotesAsync(produto.Id, soComSaldo: true, ct);
                venda.Vender(produto, quantidades[produto.Id], await estoque.SaldoAsync(produto.Id, ct),
                    lotes.Select(l => (l.Lote, l.Saldo)).ToList(), descontos[produto.Id],
                    descontos[produto.Id] != 0 ? gerente : null);
            }
            venda.Finalizar((dados.Pagamentos ?? []).Select(p => (p.Forma, p.Valor)).ToList(), Agora());
            venda.AtribuirNumero(await pdv.ProximoNumeroDeVendaAsync(modo.BancoProprio, ct));

            // Fiado: o cliente está travado, então o saldo em aberto lido aqui não muda até a venda gravar.
            if (fiado > 0)
                contas.Adicionar(await ContaDoFiadoAsync(venda, cliente!, fiado, dados.AutorizacaoDeFiado, usuarioId, ct));

            pdv.Adicionar(venda);
            await pdv.SalvarAsync(ct);
            return new VendaFinalizadaDto(venda.Id, venda.Numero, venda.Subtotal + venda.DescontoNosItens,
                venda.Desconto + venda.DescontoNosItens, venda.Total, venda.Troco, cliente?.Nome,
                venda.FinalizadaEm!.Value);
        }, ct, fiado > 0 ? cliente!.Id : null);
    }

    /// <summary>
    /// RN-3.2 a RN-3.7: o cliente precisa estar liberado, sem bloqueio nem suspensão, e o fiado tem que caber no
    /// limite; passando dele, só com o token do gerente (RN-3.5). A venda e a conta gravam juntas.
    /// </summary>
    private async Task<ContaAReceber> ContaDoFiadoAsync(Venda venda, Cliente cliente, decimal fiado, string? token,
        Guid usuarioId, CancellationToken ct)
    {
        var loja = await lojas.BuscarAsync(ct) ?? new Loja("Loja");
        var credito = RegrasDoFiado.Avaliar(cliente, await contas.EmAbertoDoClienteAsync(cliente.Id, ct), loja,
            relogio.Hoje(), Agora());
        if (credito.Motivo is { } motivo)
            throw new ConflitoException(motivo);
        Guid? autorizadoPor = null;
        if (fiado > credito.Disponivel)
        {
            autorizadoPor = autorizacoes.Conferir(token, paraFiado: true)
                ?? throw new ConflitoException(string.Create(System.Globalization.CultureInfo.GetCultureInfo("pt-BR"),
                    $"Passa do limite do fiado: ainda cabem R$ {credito.Disponivel:N2}. Peça a autorização do gerente."));
        }
        return ContaAReceber.DeVendaFiado(cliente.Id, venda.Id, venda.Numero, fiado, relogio.Hoje(), cliente.PrazoDias,
            usuarioId, Agora(), autorizadoPor);
    }

    /// <summary>Na reserva com banco próprio a chave é obrigatória: é ela que impede a duplicação na conferência.</summary>
    private void ExigirChaveEmContingencia(Guid? chave, string oQue)
    {
        if (modo.BancoProprio && chave is null)
            throw new ArgumentException(
                $"Na API reserva {oQue} precisa da chave de idempotência (a conferência depende dela). Atualize o PDV.",
                "chaveDeIdempotencia");
    }

    /// <summary>
    /// A venda que já foi gravada com esta chave, como foi respondida da primeira vez.
    /// A mesma chave com outro conteúdo (outro operador, outros itens, outros pagamentos): 409.
    /// </summary>
    private async Task<VendaFinalizadaDto?> VendaJaGravadaAsync(Guid chave, string impressao, CancellationToken ct)
    {
        if (await pdv.VendaPorChaveAsync(chave, ct) is not { } venda)
            return null;
        if (venda.ChaveConteudo != impressao)
            throw new ConflitoException("Esta chave já foi usada em outra venda. Gere uma chave nova para a venda.");
        var cliente = venda.ClienteId is { } id ? await clientes.BuscarAsync(id, ct) : null;
        return new VendaFinalizadaDto(venda.Id, venda.Numero, venda.Subtotal + venda.DescontoNosItens,
            venda.Desconto + venda.DescontoNosItens, venda.Total, venda.Troco, cliente?.Nome, venda.FinalizadaEm!.Value);
    }

    /// <summary>
    /// O que a venda pede, em SHA-256: operador, cliente, itens (somados por produto),
    /// descontos e pagamentos. O token da autorização fica de fora, porque muda a cada senha digitada.
    /// </summary>
    internal static string ImpressaoDaVenda(NovaVendaRequest dados, Guid usuarioId)
    {
        static string N(decimal v) => Math.Round(v, 4).ToString("0.0000", System.Globalization.CultureInfo.InvariantCulture);
        var itens = (dados.Itens ?? []).GroupBy(i => i.ProdutoId).OrderBy(g => g.Key)
            .Select(g => $"{g.Key:N}:{N(g.Sum(i => i.Quantidade))}:{N(g.Sum(i => i.Desconto))}");
        var pagamentos = (dados.Pagamentos ?? []).OrderBy(p => (int)p.Forma).ThenBy(p => p.Valor)
            .Select(p => $"{(int)p.Forma}:{N(p.Valor)}");
        var texto = string.Join('|', $"{usuarioId:N}", dados.ClienteId is { } c ? $"{c:N}" : "", N(dados.DescontoNaVenda),
            string.Join(',', itens), string.Join(',', pagamentos));
        return Convert.ToHexStringLower(System.Security.Cryptography.SHA256.HashData(System.Text.Encoding.UTF8.GetBytes(texto)));
    }

    /// <summary>O cupom de uma venda já fechada, pelo número, para reimprimir (Ctrl+R no caixa).</summary>
    public async Task<CupomDaVendaDto> CupomAsync(long numero, CancellationToken ct)
    {
        var venda = await pdv.VendaFinalizadaAsync(numero, ct)
            ?? throw new RecursoNaoEncontradoException($"Nenhuma venda finalizada com o número {numero}.");

        var itens = new List<ItemDoCupomDto>();
        // Na ordem em que foram gravados; os pedaços de lotes diferentes do mesmo produto viram uma linha.
        foreach (var grupo in venda.Itens.OrderBy(i => i.Id).GroupBy(i => i.ProdutoId))
        {
            var produto = await produtos.BuscarAsync(grupo.Key, ct);
            itens.Add(new ItemDoCupomDto(produto?.Nome ?? "Produto apagado", grupo.Sum(i => i.Quantidade),
                produto?.Unidade ?? Domain.Enums.Unidade.UN, grupo.First().PrecoUnitario,
                grupo.Sum(i => i.Bruto), grupo.Sum(i => i.Desconto)));
        }

        var cliente = venda.ClienteId is { } id ? await clientes.BuscarAsync(id, ct) : null;
        var loja = await lojas.BuscarAsync(ct);
        return new CupomDaVendaDto(venda.Numero, venda.FinalizadaEm ?? venda.IniciadaEm,
            await pdv.NomeDoUsuarioAsync(venda.UsuarioId, ct), cliente?.Nome, loja?.Nome,
            loja?.Cnpj is { EstaPreenchido: true } cnpj ? cnpj.Formatado : null, itens,
            venda.Subtotal + venda.DescontoNosItens, venda.Desconto + venda.DescontoNosItens, venda.Total,
            venda.Pagamentos.OrderBy(p => p.Forma).Select(p => new PagamentoDoCupomDto(p.Forma, p.Valor)).ToList(),
            venda.Troco);
    }

    private async Task<SessaoDeCaixaDto> Dto(SessaoDeCaixa sessao, string caixa, CancellationToken ct)
    {
        var resumo = await pdv.ResumoAsync(sessao.Id, ct);
        var totalSangrias = await pdv.TotalSangriasAsync(sessao.Id, ct);
        var totalSuprimentos = await pdv.TotalSuprimentosAsync(sessao.Id, ct);
        return new SessaoDeCaixaDto(sessao.Id, caixa, sessao.AbertaEm, sessao.ValorAbertura, resumo.Vendas,
            resumo.Total, totalSangrias, Pdv.DinheiroDisponivel(sessao, resumo, totalSangrias, totalSuprimentos),
            totalSuprimentos);
    }

    /// <summary>O dinheiro que deve estar na gaveta agora (abertura + dinheiro das vendas + suprimentos - sangrias).</summary>
    private async Task<decimal> DinheiroNaGavetaAsync(SessaoDeCaixa sessao, CancellationToken ct)
    {
        var resumo = await pdv.ResumoAsync(sessao.Id, ct);
        var totalSangrias = await pdv.TotalSangriasAsync(sessao.Id, ct);
        var totalSuprimentos = await pdv.TotalSuprimentosAsync(sessao.Id, ct);
        return Pdv.DinheiroDisponivel(sessao, resumo, totalSangrias, totalSuprimentos);
    }

    private static ProdutoDoPdvDto Dto(Produto p, decimal saldo) =>
        new(p.Id, p.Codigo, p.CodigoBarras?.Valor, p.Nome, p.Unidade, p.PrecoVenda, saldo);

    // O caixa vê o mesmo que o Operador vê no cadastro: CPF mascarado, sem endereço nem motivo.
    private static ClienteDoPdvDto Dto(Cliente c, decimal? fiadoDisponivel = null, string? motivoSemFiado = null)
    {
        var consulta = ClienteDto.De(c).ParaConsulta();
        return new ClienteDoPdvDto(c.Id, consulta.Codigo, consulta.Nome, consulta.Cpf, c.Bloqueado, c.DescontoPercentual,
            fiadoDisponivel, motivoSemFiado);
    }

    /// <summary>O cliente do caixa com quanto ainda cabe no fiado (ou por que não pode comprar nele).</summary>
    private async Task<ClienteDoPdvDto> DtoComFiadoAsync(Cliente c, CancellationToken ct)
    {
        if (modo.BancoProprio)
            return Dto(c, null, "O fiado não funciona na API reserva (contingência).");
        if (!await modulos.EstaAtivoAsync(Modulo.Fiado, ct))
            return Dto(c, null, "O módulo Fiado está desligado.");
        var loja = await lojas.BuscarAsync(ct) ?? new Loja("Loja");
        var credito = RegrasDoFiado.Avaliar(c, await contas.EmAbertoDoClienteAsync(c.Id, ct), loja, relogio.Hoje(), Agora());
        return credito.PodeComprar ? Dto(c, credito.Disponivel) : Dto(c, null, credito.Motivo);
    }

    private DateTime Agora() => relogio.GetUtcNow().UtcDateTime;

    private static readonly JsonSerializerOptions Json = new(JsonSerializerDefaults.Web);
}