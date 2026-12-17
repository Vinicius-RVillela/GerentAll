using System.Text.Json;
using GerentAll.Application.Auditoria;
using GerentAll.Application.Comum;
using GerentAll.Application.Vendas;
using GerentAll.Domain.Auditoria;
using GerentAll.Domain.Vendas;

namespace GerentAll.Application.Contingencia;

/// <summary>
/// O conferidor (9.6), na API principal: aplica o que a reserva gravou em contingência. Não copia linhas:
/// cada venda é refeita pelas regras do banco da principal (estoque, preço praticado, turno), e o que
/// não bate vira pendência para o Admin. Nada é sobrescrito em silêncio, e rodar de novo com o mesmo
/// pacote não importa nada duas vezes (a chave de idempotência decide).
/// </summary>
public class ConferidorDaContingencia(IContingenciaRepositorio repositorio, PdvService pdv, AuditoriaService auditoria,
    IModoDaApi modo, TimeProvider relogio)
{
    public const int MaximoDeVendas = 50_000;
    private static readonly JsonSerializerOptions Json = new(JsonSerializerDefaults.Web)
    {
        Encoder = System.Text.Encodings.Web.JavaScriptEncoder.UnsafeRelaxedJsonEscaping,
    };

    public async Task<ResultadoDaConferenciaDto> ConferirAsync(PacoteDaContingencia pacote, Guid usuarioId, string? backup,
        CancellationToken ct)
    {
        if (modo.BancoProprio)
            throw new ConflitoException("A conferência roda na API principal, não na reserva.");
        pacote = Validar(pacote);   // (o controlador já validou antes do backup; aqui vale para quem chama direto)

        // Antes de gravar qualquer coisa: turno aberto na reserva que a principal não conhece não dá para
        // conferir (os dois bancos teriam um turno aberto no mesmo caixa). O operador fecha lá e exporta de novo.
        var estadoAoComecar = new Dictionary<Guid, SessaoNaPrincipal?>();
        foreach (var s in pacote.Sessoes)
        {
            var naPrincipal = await repositorio.SessaoAsync(s.Id, ct);
            estadoAoComecar[s.Id] = naPrincipal;
            if (naPrincipal is null && s.FechadaEm is null)
                throw new ConflitoException(
                    "Há um turno de caixa ainda aberto na reserva. Feche o caixa na reserva e exporte de novo antes de conferir.");
        }

        var primeiraVez = !await repositorio.TemConferenciaAsync(pacote.ContingenciaId, ct);
        var conferenciaId = await repositorio.AbrirConferenciaAsync(pacote.ContingenciaId, pacote.IniciadaEm, usuarioId, backup, ct);
        if (primeiraVez)
            foreach (var troca in pacote.Trocas)
                await auditoria.RegistrarAsync(AcaoDaAuditoria.ApiTrocada, "contingencia", pacote.ContingenciaId.ToString(),
                    Texto(troca.Antes), Texto(troca.Depois, troca.Quando), ct);

        var pendencias = 0;
        var criticas = 0;
        async Task Pendencia(string tipo, string gravidade, Guid? vendaId, long? numero, Guid? chave, string descricao, object? detalhes)
        {
            var nova = new NovaPendencia(conferenciaId, tipo, gravidade, vendaId, numero, chave, descricao,
                detalhes is null ? null : JsonSerializer.Serialize(detalhes, Json));
            if (await repositorio.AbrirPendenciaAsync(nova, ct))
            {
                pendencias++;
                if (gravidade == GravidadeDaPendencia.Critica)
                    criticas++;
            }
        }

        // Turnos que nasceram na reserva: entram na principal (aberto, se o caixa estiver livre, para as
        // sangrias e os suprimentos passarem pelas regras do banco; senão já fechados).
        var abertosPorNos = new HashSet<Guid>();
        foreach (var s in pacote.Sessoes.Where(s => estadoAoComecar[s.Id] is null))
        {
            var livre = !await repositorio.CaixaTemTurnoAbertoAsync(s.CaixaId, ct);
            await repositorio.GravarSessaoAsync(s, aberta: livre, ct);
            if (livre)
                abertosPorNos.Add(s.Id);
            else
                await Pendencia(TipoDePendencia.TurnoFechado, GravidadeDaPendencia.Atencao, null, null, s.Id,
                    "Um turno aberto na reserva foi importado já fechado, porque a principal tem outro turno aberto neste caixa. " +
                    "O relatório de fechamento dele não foi gerado e sangrias ou suprimentos dele podem ter ficado de fora.",
                    new { turno = s.Id, caixa = s.CaixaId, valorContado = s.ValorFechamentoInformado });
        }

        int importadas = 0, jaExistiam = 0, recusadas = 0, sangrias = 0, suprimentos = 0;
        var recebemEventos = new HashSet<Guid>();

        // Na ordem em que aconteceu: a sangria confere o dinheiro que já estava na gaveta (RN do banco).
        var eventos = pacote.Vendas.Select(v => (Quando: v.FinalizadaEm, Ordem: 1, Venda: (VendaExportada?)v, Movimento: (MovimentoExportado?)null, Sangria: false))
            .Concat(pacote.Sangrias.Select(m => (Quando: m.OcorridaEm, Ordem: 2, Venda: (VendaExportada?)null, Movimento: (MovimentoExportado?)m, Sangria: true)))
            .Concat(pacote.Suprimentos.Select(m => (Quando: m.OcorridaEm, Ordem: 0, Venda: (VendaExportada?)null, Movimento: (MovimentoExportado?)m, Sangria: false)))
            .OrderBy(e => e.Quando).ThenBy(e => e.Ordem);

        foreach (var e in eventos)
        {
            ct.ThrowIfCancellationRequested();
            if (e.Venda is { } v)
            {
                var existente = await repositorio.VendaPorChaveAsync(v.Chave, ct);
                if (existente is not null)
                {
                    if (existente.ChaveConteudo == v.ChaveConteudo)
                    {
                        jaExistiam++;
                        continue;
                    }
                    recusadas++;
                    await Pendencia(TipoDePendencia.ChaveConflitante, GravidadeDaPendencia.Critica, existente.Id, v.Numero, v.Chave,
                        $"A venda {v.Numero} da contingência usa a mesma chave de uma venda que já existe aqui, com outro conteúdo. Não foi importada.",
                        new { chave = v.Chave, numeroNaContingencia = v.Numero, numeroNaPrincipal = existente.Numero, total = v.Subtotal - v.Desconto });
                    continue;
                }

                var r = await repositorio.GravarVendaAsync(v, ct);
                switch (r.Situacao)
                {
                    case SituacaoDaGravacao.JaExistia:
                        jaExistiam++;
                        break;
                    case SituacaoDaGravacao.Recusada:
                        recusadas++;
                        await Pendencia(TipoDePendencia.NaoImportada, GravidadeDaPendencia.Critica, null, v.Numero, v.Chave,
                            $"A venda {v.Numero} da contingência não pôde ser importada: {r.Motivo}",
                            new { chave = v.Chave, numero = v.Numero, total = v.Subtotal - v.Desconto, itens = v.Itens.Count });
                        break;
                    default:
                        importadas++;
                        recebemEventos.Add(v.SessaoId);
                        if (r.Faltas is { Count: > 0 })
                            await Pendencia(TipoDePendencia.Estoque, GravidadeDaPendencia.Atencao, r.VendaId, v.Numero, v.Chave,
                                $"A venda {v.Numero} deixaria o estoque negativo (ou tem produto desativado): foi importada, e só o que existia saiu do estoque. Ajuste o estoque.",
                                new { faltas = r.Faltas });
                        if (r.Precos is { Count: > 0 })
                            await Pendencia(TipoDePendencia.Preco, GravidadeDaPendencia.Info, r.VendaId, v.Numero, v.Chave,
                                $"A venda {v.Numero} foi feita com preço diferente do atual. Ficou o preço praticado (o que o cliente pagou).",
                                new { precos = r.Precos });
                        if (r.NumeroRepetido)
                            await Pendencia(TipoDePendencia.NumeroRepetido, GravidadeDaPendencia.Atencao, r.VendaId, v.Numero, v.Chave,
                                $"O número {v.Numero} da contingência já era de outra venda aqui. A venda foi importada com um número normal.",
                                new { numeroNaContingencia = v.Numero, numeroGravado = r.Numero });
                        break;
                }
            }
            else
            {
                var m = e.Movimento!;
                var r = e.Sangria ? await repositorio.GravarSangriaAsync(m, ct) : await repositorio.GravarSuprimentoAsync(m, ct);
                var nome = e.Sangria ? "sangria" : "suprimento";
                switch (r.Situacao)
                {
                    case SituacaoDaGravacao.Gravada:
                        recebemEventos.Add(m.SessaoId);
                        if (e.Sangria) sangrias++; else suprimentos++;
                        break;
                    case SituacaoDaGravacao.Recusada:
                        await Pendencia(TipoDePendencia.NaoImportada, GravidadeDaPendencia.Critica, null, null, m.Chave,
                            $"A {nome} de R$ {m.Valor:0.00} ({m.Motivo}) feita na reserva não pôde ser importada: {r.Motivo}",
                            new { tipo = nome, m.Chave, m.Valor, m.Motivo, m.OcorridaEm, turno = m.SessaoId });
                        break;
                }
            }
        }

        // Os turnos que a reserva fechou: a principal fecha com o valor contado de lá e o esperado daqui.
        var turnosFechados = 0;
        foreach (var s in pacote.Sessoes.Where(s => s.FechadaEm is not null))
        {
            var agora = await repositorio.SessaoAsync(s.Id, ct);
            if (agora is null)
                continue;
            if (agora.Aberta)
            {
                try
                {
                    await pdv.FecharTurnoDaContingenciaAsync(s.Id, new FecharCaixaRequest(s.ValorFechamentoInformado!.Value, s.Justificativa),
                        s.FechadaPor!.Value, s.FechadaEm!.Value, ct);
                    turnosFechados++;
                }
                catch (Exception erro) when (erro is ArgumentException or ConflitoException or InvalidOperationException or RecursoNaoEncontradoException)
                {
                    await Pendencia(TipoDePendencia.FechamentoNaReserva, GravidadeDaPendencia.Atencao, null, null, s.Id,
                        "O caixa foi fechado na reserva, mas a principal não pôde fechar o turno sozinha. " +
                        $"Feche o turno aqui com o valor contado na reserva (R$ {s.ValorFechamentoInformado:0.00}). Motivo: {erro.Message}",
                        new { turno = s.Id, valorContadoNaReserva = s.ValorFechamentoInformado, justificativa = s.Justificativa });
                }
            }
            else if (estadoAoComecar[s.Id] is { Aberta: false } && recebemEventos.Contains(s.Id))
            {
                await Pendencia(TipoDePendencia.TurnoFechado, GravidadeDaPendencia.Atencao, null, null, s.Id,
                    "Vendas da contingência entraram num turno que a principal já tinha fechado. O relatório de fechamento dele não inclui essas vendas.",
                    new { turno = s.Id });
            }
        }

        var ultimo = pacote.Vendas.Count == 0 ? 0 : pacote.Vendas.Max(v => v.Numero);
        var proximo = await repositorio.AvancarNumeracaoAsync(ultimo, ct);

        await repositorio.FecharConferenciaAsync(conferenciaId,
            new ContagemDaConferencia(importadas, jaExistiam, recusadas, sangrias, suprimentos, pendencias), ct);
        var resultado = new ResultadoDaConferenciaDto(conferenciaId, pacote.ContingenciaId, pacote.Vendas.Count, importadas, jaExistiam,
            recusadas, sangrias, suprimentos, turnosFechados, pendencias, criticas, backup, proximo);
        await auditoria.RegistrarAsync(AcaoDaAuditoria.ContingenciaConferida, "conferencia", conferenciaId.ToString(), null,
            new { pacote.ContingenciaId, importadas, jaExistiam, recusadas, sangrias, suprimentos, turnosFechados, pendencias, criticas, backup }, ct);
        return resultado;
    }

    public Task<List<PendenciaDto>> PendenciasAsync(bool soAbertas, CancellationToken ct) =>
        repositorio.PendenciasAsync(soAbertas, ct);

    public async Task ResolverAsync(long id, ResolverPendenciaRequest dados, Guid usuarioId, CancellationToken ct)
    {
        var observacao = string.IsNullOrWhiteSpace(dados.Observacao) ? null : dados.Observacao.Trim();
        if (observacao is { Length: > 200 })
            throw new ArgumentException("A observação pode ter até 200 letras.", "observacao");
        if (!await repositorio.ResolverPendenciaAsync(id, usuarioId, observacao, relogio.GetUtcNow().UtcDateTime, ct))
        {
            var existe = (await repositorio.PendenciasAsync(soAbertas: false, ct)).Any(p => p.Id == id);
            throw existe ? new ConflitoException("Esta pendência já foi resolvida.")
                : new RecursoNaoEncontradoException("Pendência não encontrada.");
        }
        await auditoria.RegistrarAsync(AcaoDaAuditoria.PendenciaResolvida, "pendencia", id.ToString(), null,
            new { observacao }, ct);
    }

    private static object? Texto(string? json, DateTime? quando = null)
    {
        if (string.IsNullOrWhiteSpace(json))
            return quando is null ? null : new { quando };
        try
        {
            using var doc = JsonDocument.Parse(json);
            var corpo = doc.RootElement.Clone();
            return quando is null ? corpo : new { quando, dados = corpo, origem = "reserva em contingência" };
        }
        catch (JsonException)
        {
            return null;
        }
    }

    /// <summary>Confere o pacote (e troca as listas que vieram vazias por listas vazias). Roda antes do backup de segurança.</summary>
    public static PacoteDaContingencia Validar(PacoteDaContingencia p)
    {
        if (p is null || p.Versao != ContingenciaService.VersaoDoPacote)
            throw new ArgumentException("O pacote da contingência não é desta versão do sistema.", "versao");
        if (p.ContingenciaId == Guid.Empty)
            throw new ArgumentException("O pacote não diz de qual contingência ele é.", "contingenciaId");
        p = p with
        {
            Sessoes = p.Sessoes ?? [], Vendas = p.Vendas ?? [], Sangrias = p.Sangrias ?? [],
            Suprimentos = p.Suprimentos ?? [], Trocas = p.Trocas ?? [],
        };
        if (p.Vendas.Count > MaximoDeVendas || p.Sangrias.Count > MaximoDeVendas || p.Suprimentos.Count > MaximoDeVendas)
            throw new ArgumentException("O pacote é grande demais para uma conferência só.", "vendas");
        var turnos = p.Sessoes.Select(s => s.Id).ToHashSet();
        foreach (var s in p.Sessoes)
            if (s.Id == Guid.Empty || (s.FechadaEm is null) != (s.FechadaPor is null) || (s.FechadaEm is null) != (s.ValorFechamentoInformado is null))
                throw new ArgumentException("Um turno do pacote está incompleto.", "sessoes");
        foreach (var v in p.Vendas)
        {
            if (v.Chave == Guid.Empty || string.IsNullOrWhiteSpace(v.ChaveConteudo) || v.Numero < Venda.PrimeiroNumeroDaContingencia
                || v.Itens is not { Count: > 0 } || v.Pagamentos is not { Count: > 0 } || v.SessaoId == Guid.Empty
                || v.Subtotal < 0 || v.Desconto < 0 || v.DescontoNaVenda < 0
                || v.Itens.Any(i => i.Quantidade <= 0 || i.PrecoUnitario < 0 || i.Desconto < 0)
                || v.Pagamentos.Any(x => x.Valor < 0 || x.Troco < 0))
                throw new ArgumentException($"A venda {v.Numero} do pacote está incompleta ou fora da faixa da contingência.", "vendas");
        }
        foreach (var m in p.Sangrias.Concat(p.Suprimentos))
            if (m.Chave == Guid.Empty || m.Valor <= 0 || string.IsNullOrWhiteSpace(m.Motivo))
                throw new ArgumentException("Uma sangria ou suprimento do pacote está incompleto.", "sangrias");
        if (p.Vendas.Select(v => v.Chave).Distinct().Count() != p.Vendas.Count
            || p.Vendas.Select(v => v.Numero).Distinct().Count() != p.Vendas.Count)
            throw new ArgumentException("O pacote repete uma venda.", "vendas");
        return p;
    }
}
