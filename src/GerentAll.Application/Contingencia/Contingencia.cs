using GerentAll.Application.Auditoria;
using GerentAll.Application.Comum;
using GerentAll.Application.Vendas;
using GerentAll.Domain.Auditoria;

namespace GerentAll.Application.Contingencia;

/// <summary>Esta API é a reserva com banco próprio (modo B)? Vem da configuração <c>Reserva:BancoProprio</c>.</summary>
public interface IModoDaApi
{
    bool BancoProprio { get; }
}

// ------------------------------------------------------------------ o pacote da reserva

public record SessaoExportada(
    Guid Id, byte CaixaId, Guid AbertaPor, DateTime AbertaEm, decimal ValorAbertura,
    Guid? FechadaPor, DateTime? FechadaEm, decimal? ValorFechamentoInformado, string? Justificativa);

public record ItemExportado(
    Guid ProdutoId, Guid? LoteId, decimal Quantidade, decimal PrecoUnitario, decimal Desconto, Guid? DescontoAutorizadoPor);

public record PagamentoExportado(string Forma, decimal Valor, decimal Troco, DateTime RecebidoEm);

public record VendaExportada(
    Guid Id, long Numero, Guid SessaoId, Guid UsuarioId, Guid? ClienteId, decimal Subtotal, decimal Desconto,
    decimal DescontoNaVenda, Guid? DescontoAutorizadoPor, Guid Chave, string ChaveConteudo, DateTime IniciadaEm,
    DateTime FinalizadaEm, List<ItemExportado> Itens, List<PagamentoExportado> Pagamentos);

/// <summary>Sangria ou suprimento.</summary>
public record MovimentoExportado(Guid Id, Guid SessaoId, Guid UsuarioId, decimal Valor, string Motivo, DateTime OcorridaEm, Guid Chave);

public record TrocaExportada(DateTime Quando, string? Antes, string? Depois);

/// <summary>Tudo o que a reserva gravou desde que entrou em contingência. As trocas de API vêm junto, para a auditoria da principal.</summary>
public record PacoteDaContingencia(
    int Versao, Guid ContingenciaId, DateTime IniciadaEm, DateTime GeradoEm, List<SessaoExportada> Sessoes,
    List<VendaExportada> Vendas, List<MovimentoExportado> Sangrias, List<MovimentoExportado> Suprimentos,
    List<TrocaExportada> Trocas);

public record SituacaoDaContingenciaDto(bool BancoProprio, bool Ativa, DateTime? IniciadaEm);

// ------------------------------------------------------------------ a conferência na principal

public static class TipoDePendencia
{
    public const string Estoque = "ESTOQUE";
    public const string Preco = "PRECO";
    public const string ChaveConflitante = "CHAVE_CONFLITANTE";
    public const string NaoImportada = "NAO_IMPORTADA";
    public const string TurnoFechado = "TURNO_FECHADO";
    public const string FechamentoNaReserva = "FECHAMENTO_NA_RESERVA";
    public const string NumeroRepetido = "NUMERO_REPETIDO";
}

public static class GravidadeDaPendencia
{
    public const string Info = "INFO";
    public const string Atencao = "ATENCAO";
    public const string Critica = "CRITICA";
}

public record NovaPendencia(
    Guid ConferenciaId, string Tipo, string Gravidade, Guid? VendaId, long? Numero, Guid? Chave, string Descricao,
    string? Detalhes);

public record PendenciaDto(
    long Id, Guid ConferenciaId, DateTime CriadaEm, string Tipo, string Gravidade, Guid? VendaId, long? Numero,
    Guid? Chave, string Descricao, string? Detalhes, DateTime? ResolvidaEm, string? ResolvidaPor, string? Observacao);

public record ResolverPendenciaRequest(string? Observacao);

public record SessaoNaPrincipal(Guid Id, byte CaixaId, bool Aberta);

public record VendaJaGravada(Guid Id, long Numero, string? ChaveConteudo);

public record FaltaDeEstoque(Guid ProdutoId, string Produto, decimal Pedido, decimal Baixado, string Motivo);

public record PrecoDiferente(Guid ProdutoId, string Produto, decimal Praticado, decimal Atual);

public enum SituacaoDaGravacao { Gravada, JaExistia, Recusada }

public record ResultadoDaGravacao(
    SituacaoDaGravacao Situacao, string? Motivo = null, Guid? VendaId = null, long? Numero = null,
    bool NumeroRepetido = false, IReadOnlyList<FaltaDeEstoque>? Faltas = null, IReadOnlyList<PrecoDiferente>? Precos = null);

public record ResultadoDoMovimento(SituacaoDaGravacao Situacao, string? Motivo = null);

public record ContagemDaConferencia(
    int VendasImportadas, int VendasJaExistiam, int VendasRecusadas, int SangriasImportadas, int SuprimentosImportados,
    int Pendencias);

public record ResultadoDaConferenciaDto(
    Guid ConferenciaId, Guid ContingenciaId, int VendasNoPacote, int VendasImportadas, int VendasJaExistiam,
    int VendasRecusadas, int SangriasImportadas, int SuprimentosImportados, int TurnosFechados, int Pendencias,
    int PendenciasCriticas, string? BackupAntes, long ProximoNumeroDaContingencia);

public record DadosDaContingencia(Guid Id, DateTime IniciadaEm);

public interface IContingenciaRepositorio
{
    // ---- reserva
    Task<DadosDaContingencia?> AtualAsync(CancellationToken ct);
    Task<DadosDaContingencia> IniciarAsync(Guid? terminalId, CancellationToken ct);
    Task<PacoteDaContingencia> MontarPacoteAsync(DadosDaContingencia contingencia, DateTime agora, CancellationToken ct);

    // ---- principal
    Task<bool> TemConferenciaAsync(Guid contingenciaId, CancellationToken ct);
    Task<Guid> AbrirConferenciaAsync(Guid contingenciaId, DateTime inicio, Guid usuarioId, string? backup, CancellationToken ct);
    Task FecharConferenciaAsync(Guid conferenciaId, ContagemDaConferencia contagem, CancellationToken ct);
    Task<SessaoNaPrincipal?> SessaoAsync(Guid sessaoId, CancellationToken ct);
    Task<bool> CaixaTemTurnoAbertoAsync(byte caixaId, CancellationToken ct);
    Task GravarSessaoAsync(SessaoExportada sessao, bool aberta, CancellationToken ct);
    Task<VendaJaGravada?> VendaPorChaveAsync(Guid chave, CancellationToken ct);
    Task<ResultadoDaGravacao> GravarVendaAsync(VendaExportada venda, CancellationToken ct);
    Task<ResultadoDoMovimento> GravarSangriaAsync(MovimentoExportado sangria, CancellationToken ct);
    Task<ResultadoDoMovimento> GravarSuprimentoAsync(MovimentoExportado suprimento, CancellationToken ct);

    /// <summary>Põe a faixa da contingência acima de <paramref name="ultimoNumero"/>: a próxima réplica não repete números.</summary>
    Task<long> AvancarNumeracaoAsync(long ultimoNumero, CancellationToken ct);

    /// <summary>false se esta pendência (mesma chave e tipo) já estava aberta de uma conferência anterior.</summary>
    Task<bool> AbrirPendenciaAsync(NovaPendencia pendencia, CancellationToken ct);
    Task<List<PendenciaDto>> PendenciasAsync(bool soAbertas, CancellationToken ct);
    Task<bool> ResolverPendenciaAsync(long id, Guid usuarioId, string? observacao, DateTime quando, CancellationToken ct);
}

/// <summary>
/// A reserva com banco próprio (modo B): marca o ponto de partida quando entra em uso e monta o pacote
/// do que gravou. Só existe aqui o que a API consegue fazer sozinha; a cópia horária da réplica fica com
/// o instalador (fase 8).
/// </summary>
/// <summary>O que a reserva lembra enquanto está no ar (um só para a API): já marcou o início da contingência?</summary>
public class EstadoDaContingencia
{
    public volatile bool Ativa;
    public readonly SemaphoreSlim Iniciando = new(1, 1);
}

public class ContingenciaService(IContingenciaRepositorio repositorio, IModoDaApi modo, AuditoriaService auditoria,
    TimeProvider relogio, EstadoDaContingencia estado)
{
    public const int VersaoDoPacote = 1;

    public async Task<SituacaoDaContingenciaDto> SituacaoAsync(CancellationToken ct)
    {
        if (!modo.BancoProprio)
            return new(false, false, null);
        var atual = await repositorio.AtualAsync(ct);
        return new(true, atual is not null, atual?.IniciadaEm);
    }

    /// <summary>A primeira operação de caixa na reserva marca o ponto de partida. Depois disso é só uma conferida na memória.</summary>
    public async Task GarantirIniciadaAsync(Guid? terminalId, CancellationToken ct)
    {
        if (!modo.BancoProprio || estado.Ativa)
            return;
        await estado.Iniciando.WaitAsync(ct);
        try
        {
            if (await repositorio.AtualAsync(ct) is null)
            {
                var nova = await repositorio.IniciarAsync(terminalId, ct);
                await auditoria.RegistrarAsync(AcaoDaAuditoria.ContingenciaIniciada, "contingencia", nova.Id.ToString(), null,
                    new { iniciadaEm = nova.IniciadaEm, terminal = terminalId }, ct);
            }
            estado.Ativa = true;
        }
        finally
        {
            estado.Iniciando.Release();
        }
    }

    public async Task<PacoteDaContingencia> PacoteAsync(CancellationToken ct)
    {
        if (!modo.BancoProprio)
            throw new ConflitoException("Esta API não é a reserva com banco próprio: não há contingência para exportar.");
        var atual = await repositorio.AtualAsync(ct)
            ?? throw new ConflitoException("A reserva ainda não entrou em contingência: nada a exportar.");
        return await repositorio.MontarPacoteAsync(atual, relogio.GetUtcNow().UtcDateTime, ct);
    }
}
