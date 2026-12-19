using GerentAll.Application.Comum;
using GerentAll.Application.Nfce;
using GerentAll.Domain.Enums;
using GerentAll.Domain.Fiscal;

namespace GerentAll.Api.Tests.Nfce;

/// <summary>A fila da NFC-e sem banco. Os contadores fazem o papel da tabela numeracao_nfce.</summary>
public class NfceRepositorioEmMemoria : INfceRepositorio
{
    private readonly object _trava = new();
    public readonly List<DocumentoFiscal> Dados = [];
    public readonly Dictionary<(AmbienteDaNfce, int), int> Contadores = [];
    public int ProdutosSemNcm { get; set; }

    /// <summary>Quantas vezes alguém pediu número: com o transmissor "não configurado" tem de ficar em zero.</summary>
    public int NumerosPedidos { get; private set; }

    /// <summary>Faz a gravação da fila estourar, para provar que a venda não depende dela.</summary>
    public bool FalharAoSalvar { get; set; }

    public Task<DocumentoFiscal?> BuscarAsync(Guid id, CancellationToken ct) =>
        Task.FromResult(Dados.FirstOrDefault(d => d.Id == id));

    public Task<DocumentoFiscal?> BuscarPorVendaAsync(Guid vendaId, CancellationToken ct) =>
        Task.FromResult(Dados.FirstOrDefault(d => d.VendaId == vendaId));

    public Task<DocumentoFiscal?> BuscarPorNumeroDaVendaAsync(long numeroDaVenda, CancellationToken ct) =>
        Task.FromResult(Dados.FirstOrDefault(d => d.NumeroDaVenda == numeroDaVenda));

    public Task<(List<DocumentoFiscal> Itens, int Total)> ListarAsync(SituacaoDoDocumentoFiscal? situacao, int pagina,
        int tamanho, CancellationToken ct)
    {
        var todos = Dados.Where(d => situacao is null || d.Situacao == situacao).OrderByDescending(d => d.NumeroDaVenda).ToList();
        return Task.FromResult((todos.Skip((pagina - 1) * tamanho).Take(tamanho).ToList(), todos.Count));
    }

    public Task<Dictionary<SituacaoDoDocumentoFiscal, int>> ContarPorSituacaoAsync(CancellationToken ct) =>
        Task.FromResult(Dados.GroupBy(d => d.Situacao).ToDictionary(g => g.Key, g => g.Count()));

    public Task<int> ContarProdutosSemNcmAsync(CancellationToken ct) => Task.FromResult(ProdutosSemNcm);

    public Task<T> ComDocumentoTravadoAsync<T>(Guid id, Func<DocumentoFiscal?, Task<T>> acao, CancellationToken ct)
    {
        // Um de cada vez, como a trava FOR UPDATE do banco.
        lock (_trava)
            return Task.FromResult(acao(Dados.FirstOrDefault(d => d.Id == id)).GetAwaiter().GetResult());
    }

    public Task<int> ProximoNumeroAsync(AmbienteDaNfce ambiente, int serie, CancellationToken ct)
    {
        NumerosPedidos++;
        var chave = (ambiente, serie);
        Contadores[chave] = Contadores.GetValueOrDefault(chave) + 1;
        return Task.FromResult(Contadores[chave]);
    }

    private readonly List<DocumentoFiscal> _novos = [];

    public void Adicionar(DocumentoFiscal documento) => _novos.Add(documento);

    public Task SalvarAsync(CancellationToken ct)
    {
        if (FalharAoSalvar)
        {
            _novos.Clear();
            throw new InvalidOperationException("A fila da NFC-e caiu (de mentira).");
        }
        foreach (var novo in _novos)
        {
            // O índice único da venda, como no banco.
            if (Dados.Any(d => d.VendaId == novo.VendaId))
                throw new ConflitoException("Esta venda já está na fila da NFC-e.");
            Dados.Add(novo);
        }
        _novos.Clear();
        return Task.CompletedTask;
    }
}

/// <summary>Um transmissor que o teste controla. Desligado, faz o que o de verdade faz hoje: diz que não está configurado.</summary>
public class TransmissorDeTeste : ITransmissorFiscal
{
    public bool Configurado { get; set; }
    public string Nome => Configurado ? "Transmissor de teste" : "Não configurado";
    public string? Motivo => Configurado ? null : TransmissorNaoConfigurado.Explicacao;
    public readonly List<PedidoDeEmissao> Pedidos = [];

    /// <summary>A resposta da "SEFAZ" de mentira (por padrão, autoriza com um protocolo).</summary>
    public Func<PedidoDeEmissao, ResultadoDaTransmissao> Resposta { get; set; } =
        p => new ResultadoDaTransmissao.Autorizada($"13526{p.Numero:0000000000}", new DateTime(2026, 12, 20, 15, 0, 5, DateTimeKind.Utc));

    public Task<ResultadoDaTransmissao> TransmitirAsync(PedidoDeEmissao pedido, CancellationToken ct)
    {
        Pedidos.Add(pedido);
        return Task.FromResult<ResultadoDaTransmissao>(Configurado
            ? Resposta(pedido)
            : new ResultadoDaTransmissao.NaoConfigurado(TransmissorNaoConfigurado.Explicacao));
    }
}

public class CertificadoDeTeste : ICertificadoFiscal
{
    public CertificadoDto Atual { get; set; } = new(false, null, null);
    public CertificadoDto Situacao() => Atual;
}
