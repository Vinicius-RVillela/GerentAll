using GerentAll.Application.Contingencia;

namespace GerentAll.Api.Tests.Contingencia;

/// <summary>
/// Falso da contingência: guarda o que a "principal" já tem (turnos, vendas por chave) e responde ao
/// conferidor. O SQL de verdade (estoque, gatilhos, sequências) é conferido no MariaDB, não aqui.
/// </summary>
public class ContingenciaRepositorioEmMemoria : IContingenciaRepositorio
{
    // reserva
    public DadosDaContingencia? Contingencia { get; set; }
    public PacoteDaContingencia? Pacote { get; set; }

    // principal
    public Dictionary<Guid, SessaoNaPrincipal> Sessoes { get; } = [];
    public Dictionary<Guid, VendaJaGravada> Vendas { get; } = [];
    public HashSet<Guid> Movimentos { get; } = [];
    public HashSet<Guid> ChavesRecusadas { get; } = [];
    public Dictionary<Guid, List<FaltaDeEstoque>> Faltas { get; } = [];
    public List<(Guid Id, ContagemDaConferencia? Contagem)> Conferencias { get; } = [];
    public List<(long Id, NovaPendencia Dados, DateTime? ResolvidaEm)> Pendencias { get; } = [];
    public List<SessaoExportada> SessoesGravadas { get; } = [];
    public long UltimoNumeroAvancado { get; private set; }
    public long Proximo { get; set; } = 900_000;

    public Task<DadosDaContingencia?> AtualAsync(CancellationToken ct) => Task.FromResult(Contingencia);

    public Task<DadosDaContingencia> IniciarAsync(Guid? terminalId, CancellationToken ct) =>
        Task.FromResult(Contingencia = new DadosDaContingencia(Guid.NewGuid(), DateTime.UtcNow));

    public Task<PacoteDaContingencia> MontarPacoteAsync(DadosDaContingencia c, DateTime agora, CancellationToken ct) =>
        Task.FromResult(Pacote ?? new PacoteDaContingencia(1, c.Id, c.IniciadaEm, agora, [], [], [], [], []));

    public Task<bool> TemConferenciaAsync(Guid contingenciaId, CancellationToken ct) => Task.FromResult(Conferencias.Count > 0);

    public Task<Guid> AbrirConferenciaAsync(Guid contingenciaId, DateTime inicio, Guid usuarioId, string? backup, CancellationToken ct)
    {
        var id = Guid.NewGuid();
        Conferencias.Add((id, null));
        return Task.FromResult(id);
    }

    public Task FecharConferenciaAsync(Guid conferenciaId, ContagemDaConferencia contagem, CancellationToken ct)
    {
        var i = Conferencias.FindIndex(c => c.Id == conferenciaId);
        Conferencias[i] = (conferenciaId, contagem);
        return Task.CompletedTask;
    }

    public Task<SessaoNaPrincipal?> SessaoAsync(Guid sessaoId, CancellationToken ct) =>
        Task.FromResult(Sessoes.GetValueOrDefault(sessaoId));

    public Task<bool> CaixaTemTurnoAbertoAsync(byte caixaId, CancellationToken ct) =>
        Task.FromResult(Sessoes.Values.Any(s => s.CaixaId == caixaId && s.Aberta));

    /// <summary>Para o teste ligar este falso ao do caixa (na vida real os dois são o mesmo banco).</summary>
    public Action<SessaoExportada, bool>? AoGravarSessao { get; set; }

    public Task GravarSessaoAsync(SessaoExportada sessao, bool aberta, CancellationToken ct)
    {
        AoGravarSessao?.Invoke(sessao, aberta);
        Sessoes[sessao.Id] = new SessaoNaPrincipal(sessao.Id, sessao.CaixaId, aberta);
        SessoesGravadas.Add(sessao);
        return Task.CompletedTask;
    }

    public Task<VendaJaGravada?> VendaPorChaveAsync(Guid chave, CancellationToken ct) =>
        Task.FromResult(Vendas.GetValueOrDefault(chave));

    public Task<ResultadoDaGravacao> GravarVendaAsync(VendaExportada v, CancellationToken ct)
    {
        if (ChavesRecusadas.Contains(v.Chave))
            return Task.FromResult(new ResultadoDaGravacao(SituacaoDaGravacao.Recusada, "um produto da venda não existe na principal."));
        Vendas[v.Chave] = new VendaJaGravada(v.Id, v.Numero, v.ChaveConteudo);
        return Task.FromResult(new ResultadoDaGravacao(SituacaoDaGravacao.Gravada, null, v.Id, v.Numero, false,
            Faltas.GetValueOrDefault(v.Chave), null));
    }

    public Task<ResultadoDoMovimento> GravarSangriaAsync(MovimentoExportado m, CancellationToken ct) => Mov(m);

    public Task<ResultadoDoMovimento> GravarSuprimentoAsync(MovimentoExportado m, CancellationToken ct) => Mov(m);

    private Task<ResultadoDoMovimento> Mov(MovimentoExportado m) =>
        Task.FromResult(new ResultadoDoMovimento(Movimentos.Add(m.Chave) ? SituacaoDaGravacao.Gravada : SituacaoDaGravacao.JaExistia));

    public Task<long> AvancarNumeracaoAsync(long ultimoNumero, CancellationToken ct)
    {
        UltimoNumeroAvancado = Math.Max(UltimoNumeroAvancado, ultimoNumero);
        Proximo = Math.Max(Proximo, ultimoNumero + 1);
        return Task.FromResult(Proximo);
    }

    public Task<bool> AbrirPendenciaAsync(NovaPendencia p, CancellationToken ct)
    {
        if (p.Chave is not null && Pendencias.Any(x => x.Dados.Chave == p.Chave && x.Dados.Tipo == p.Tipo))
            return Task.FromResult(false);
        Pendencias.Add((Pendencias.Count + 1, p, null));
        return Task.FromResult(true);
    }

    public Task<List<PendenciaDto>> PendenciasAsync(bool soAbertas, CancellationToken ct) =>
        Task.FromResult(Pendencias.Where(p => !soAbertas || p.ResolvidaEm is null).Select(p => new PendenciaDto(p.Id,
            p.Dados.ConferenciaId, DateTime.UtcNow, p.Dados.Tipo, p.Dados.Gravidade, p.Dados.VendaId, p.Dados.Numero, p.Dados.Chave,
            p.Dados.Descricao, p.Dados.Detalhes, p.ResolvidaEm, null, null)).ToList());

    public Task<bool> ResolverPendenciaAsync(long id, Guid usuarioId, string? observacao, DateTime quando, CancellationToken ct)
    {
        var i = Pendencias.FindIndex(p => p.Id == id && p.ResolvidaEm is null);
        if (i < 0)
            return Task.FromResult(false);
        Pendencias[i] = (id, Pendencias[i].Dados, quando);
        return Task.FromResult(true);
    }
}
