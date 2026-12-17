using GerentAll.Application.Lojas;
using GerentAll.Domain.Vendas;

namespace GerentAll.Application.Relatorios;

/// <summary>
/// Taxa e prazo de repasse de cada forma de pagamento do caixa (Configurações ›
/// Formas de pagamento). Sem nada guardado vale o padrão de <see cref="CondicaoDaForma.Padrao"/>.
/// </summary>
public class CondicoesDasFormas(ICondicaoDaFormaRepositorio repositorio, ILojaRepositorio lojas, TimeProvider relogio)
{
    /// <summary>A condição de cada forma, guardada ou padrão.</summary>
    public async Task<Dictionary<FormaDePagamento, CondicaoDaForma>> TabelaAsync(CancellationToken ct)
    {
        var guardadas = await repositorio.ListarAsync(ct);
        var taxaDoCartao = (await lojas.BuscarAsync(ct))?.Despesas.TaxaCartaoPercentual ?? 0m;
        return Enum.GetValues<FormaDePagamento>().ToDictionary(f => f,
            f => guardadas.FirstOrDefault(c => c.Forma == f) ?? CondicaoDaForma.Padrao(f, taxaDoCartao));
    }

    public async Task<List<CondicaoDaFormaDto>> ListarAsync(CancellationToken ct) =>
        (await TabelaAsync(ct)).Values.OrderBy(c => c.Forma)
            .Select(c => new CondicaoDaFormaDto(c.Forma, c.TaxaPercentual, c.PrazoDias)).ToList();

    public async Task<List<CondicaoDaFormaDto>> AlterarAsync(AlterarCondicoesRequest dados, Guid usuarioId,
        CancellationToken ct)
    {
        if (dados.Formas is not { Count: > 0 })
            throw new ArgumentException("Diga quais formas mudam.", "formas");
        if (dados.Formas.Any(f => !Enum.IsDefined(f.Forma)))
            throw new ArgumentException("Forma de pagamento inválida.", "formas");
        if (dados.Formas.DistinctBy(f => f.Forma).Count() != dados.Formas.Count)
            throw new ArgumentException("Cada forma só pode aparecer uma vez.", "formas");

        var guardadas = await repositorio.ListarAsync(ct);
        var agora = relogio.GetUtcNow().UtcDateTime;
        foreach (var f in dados.Formas)
        {
            var condicao = guardadas.FirstOrDefault(c => c.Forma == f.Forma);
            if (condicao is null)
            {
                condicao = new CondicaoDaForma(f.Forma, f.TaxaPercentual, f.PrazoDias);
                repositorio.Adicionar(condicao);
            }
            condicao.Alterar(f.TaxaPercentual, f.PrazoDias, usuarioId, agora);
        }
        await repositorio.SalvarAsync(ct);
        return await ListarAsync(ct);
    }
}
