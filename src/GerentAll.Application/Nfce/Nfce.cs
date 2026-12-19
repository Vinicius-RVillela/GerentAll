using System.Security.Cryptography;
using GerentAll.Application.Auditoria;
using GerentAll.Application.Comum;
using GerentAll.Application.Empresa;
using GerentAll.Application.Lojas;
using GerentAll.Application.Produtos;
using GerentAll.Application.Vendas;
using GerentAll.Domain.Auditoria;
using GerentAll.Domain.Empresa;
using GerentAll.Domain.Entities;
using GerentAll.Domain.Enums;
using GerentAll.Domain.Fiscal;
using GerentAll.Domain.ValueObjects;
using GerentAll.Domain.Vendas;

namespace GerentAll.Application.Nfce;

// ------------------------------------------------------------------ o que a SEFAZ responde

/// <summary>
/// O que a transmissão devolveu. Só <see cref="Autorizada"/> (com o protocolo da SEFAZ) leva uma nota a
/// autorizada. Nenhum outro caminho do programa autoriza nota.
/// </summary>
public abstract record ResultadoDaTransmissao
{
    /// <summary>A SEFAZ autorizou e devolveu o protocolo.</summary>
    public sealed record Autorizada(string Protocolo, DateTime AutorizadaEmUtc) : ResultadoDaTransmissao;

    /// <summary>A SEFAZ recusou: o motivo vai para a tela.</summary>
    public sealed record Rejeitada(string Motivo) : ResultadoDaTransmissao;

    /// <summary>A nota saiu em contingência (offline) e falta transmitir.</summary>
    public sealed record EmContingencia(string Motivo) : ResultadoDaTransmissao;

    /// <summary>A SEFAZ não respondeu (fora do ar, tempo esgotado): a nota continua na fila.</summary>
    public sealed record Indisponivel(string Motivo) : ResultadoDaTransmissao;

    /// <summary>Não há transmissor configurado: nada foi enviado.</summary>
    public sealed record NaoConfigurado(string Mensagem) : ResultadoDaTransmissao;
}

/// <summary>Um item como vai na nota, com os códigos fiscais já resolvidos.</summary>
public record ItemDaNfceDto(
    Guid ProdutoId,
    int ProdutoCodigo,
    string Nome,
    string? Ncm,
    string? Cest,
    string? Cfop,
    string? SituacaoIcms,
    string? SituacaoPisCofins,
    decimal Quantidade,
    string Unidade,
    decimal ValorUnitario,
    decimal Desconto,
    // Quantidade × valor unitário − desconto.
    decimal Valor,
    IReadOnlyList<string> Pendencias);

/// <summary>Tudo o que um transmissor precisa para montar e enviar a nota de uma venda.</summary>
public record PedidoDeEmissao(
    Guid DocumentoId,
    AmbienteDaNfce Ambiente,
    int Serie,
    int Numero,
    ChaveDeAcesso Chave,
    string? CpfDoConsumidor,
    Loja Loja,
    IReadOnlyList<ItemDaNfceDto> Itens,
    decimal Total);

/// <summary>
/// Quem fala com a SEFAZ. Hoje só existe <see cref="TransmissorNaoConfigurado"/>: montar o XML, assinar com
/// o certificado A1 e transmitir é a parte paga (homologação na SEFAZ) e fica para outra versão. Quando ela
/// vier, basta registrar outra implementação: a fila, a numeração e as telas já esperam por ela.
/// </summary>
public interface ITransmissorFiscal
{
    string Nome { get; }

    /// <summary>Se este transmissor consegue enviar nota. Falso: nada é numerado nem enviado.</summary>
    bool Configurado { get; }

    /// <summary>Por que não está configurado, em frase para o gerente.</summary>
    string? Motivo { get; }

    Task<ResultadoDaTransmissao> TransmitirAsync(PedidoDeEmissao pedido, CancellationToken ct);
}

/// <summary>O transmissor de hoje: sempre diz a verdade, que não há como transmitir.</summary>
public class TransmissorNaoConfigurado : ITransmissorFiscal
{
    public const string Explicacao =
        "A transmissão da NFC-e para a SEFAZ ainda não está disponível nesta versão. A nota fica na fila e a venda vale só como comprovante, sem valor fiscal.";

    public string Nome => "Não configurado";
    public bool Configurado => false;
    public string? Motivo => Explicacao;

    public Task<ResultadoDaTransmissao> TransmitirAsync(PedidoDeEmissao pedido, CancellationToken ct) =>
        Task.FromResult<ResultadoDaTransmissao>(new ResultadoDaTransmissao.NaoConfigurado(Explicacao));
}

/// <summary>O certificado digital A1 da loja. O caminho e a senha ficam só no arquivo de configuração do servidor.</summary>
public interface ICertificadoFiscal
{
    CertificadoDto Situacao();
}

// ------------------------------------------------------------------ repositório

public interface INfceRepositorio
{
    Task<DocumentoFiscal?> BuscarAsync(Guid id, CancellationToken ct);

    Task<DocumentoFiscal?> BuscarPorVendaAsync(Guid vendaId, CancellationToken ct);

    Task<DocumentoFiscal?> BuscarPorNumeroDaVendaAsync(long numeroDaVenda, CancellationToken ct);

    /// <summary>Da mais nova para a mais antiga. Página a partir de 1.</summary>
    Task<(List<DocumentoFiscal> Itens, int Total)> ListarAsync(SituacaoDoDocumentoFiscal? situacao, int pagina,
        int tamanho, CancellationToken ct);

    Task<Dictionary<SituacaoDoDocumentoFiscal, int>> ContarPorSituacaoAsync(CancellationToken ct);

    /// <summary>Produtos ativos (não serviços) sem NCM: não saem em nota.</summary>
    Task<int> ContarProdutosSemNcmAsync(CancellationToken ct);

    /// <summary>
    /// Trava a nota (uma transação com FOR UPDATE), relê e roda a ação; o que a ação gravar fica junto.
    /// Duas tentativas ao mesmo tempo na mesma nota esperam uma pela outra.
    /// </summary>
    Task<T> ComDocumentoTravadoAsync<T>(Guid id, Func<DocumentoFiscal?, Task<T>> acao, CancellationToken ct);

    /// <summary>
    /// O próximo número da série. Um contador só por (ambiente, série), seja qual for o caixa. Vale dentro
    /// da transação de <see cref="ComDocumentoTravadoAsync{T}"/>: se a nota não for gravada, o número volta.
    /// </summary>
    Task<int> ProximoNumeroAsync(AmbienteDaNfce ambiente, int serie, CancellationToken ct);

    void Adicionar(DocumentoFiscal documento);

    Task SalvarAsync(CancellationToken ct);
}

// ------------------------------------------------------------------ DTOs

public record CertificadoDto(
    bool Configurado,
    // Fim da validade do certificado, para avisar antes de vencer.
    DateTime? ValidoAte,
    // Por que não dá para usar (arquivo sumiu, senha errada, vencido).
    string? Problema);

public record TransmissorDto(string Nome, bool Configurado, string? Motivo);

public record ContagemDeNfceDto(int Pendentes, int Autorizadas, int Rejeitadas, int Canceladas, int EmContingencia);

public record SituacaoDaNfceDto(
    AmbienteDaNfce Ambiente,
    int Serie,
    bool CscConfigurado,
    IReadOnlyList<string> PendenciasDaLoja,
    int ProdutosSemNcm,
    CertificadoDto Certificado,
    TransmissorDto Transmissor,
    // Falso até existir um transmissor de verdade: nada pode ser emitido hoje.
    bool ProntaParaEmitir,
    ContagemDeNfceDto Documentos);

public record DocumentoFiscalDto(
    Guid Id,
    long NumeroDaVenda,
    SituacaoDoDocumentoFiscal Situacao,
    AmbienteDaNfce? Ambiente,
    int? Serie,
    int? Numero,
    string? Chave,
    string? Protocolo,
    string? Mensagem,
    // Mascarado: ***.456.789-**
    string? Cpf,
    int Tentativas,
    DateTime CriadoEm,
    DateTime? AutorizadoEm)
{
    public static DocumentoFiscalDto De(DocumentoFiscal d) =>
        new(d.Id, d.NumeroDaVenda, d.Situacao, d.Ambiente, d.Serie, d.Numero, d.Chave, d.Protocolo, d.Mensagem,
            DocumentoFiscal.Mascarar(d.CpfDoConsumidor), d.Tentativas, d.CriadoEm, d.AutorizadoEm);
}

public record PaginaDeNfceDto(int Pagina, int Tamanho, int Total, List<DocumentoFiscalDto> Itens);

public record PreviaDaNfceDto(
    long NumeroDaVenda,
    DateTime FinalizadaEm,
    decimal Total,
    List<ItemDaNfceDto> Itens,
    // O que impede a nota (empresa, certificado, itens). Vazio: os dados estão completos.
    IReadOnlyList<string> Pendencias,
    bool Completa,
    DocumentoFiscalDto? Documento);

/// <summary>O que o cupom do caixa mostra da nota da venda. Sem CPF, sem chave inteira.</summary>
public record NfceDoCupomDto(SituacaoDoDocumentoFiscal Situacao, string Texto, string? Protocolo);

// ------------------------------------------------------------------ serviço

/// <summary>
/// A fila de NFC-e: com o módulo ligado, cada venda entra na fila como "pendente". A prévia mostra o que
/// iria na nota e o que falta no cadastro. Transmitir exige um transmissor configurado, que hoje não existe.
/// </summary>
public class NfceService(
    INfceRepositorio repositorio,
    IPdvRepositorio pdv,
    IProdutoRepositorio produtos,
    ILojaRepositorio lojas,
    ModulosAtivos modulos,
    ITransmissorFiscal transmissor,
    ICertificadoFiscal certificado,
    AuditoriaService auditoria,
    TimeProvider relogio)
{
    public const int TamanhoDaPagina = 30;
    public const int TamanhoMaximoDaPagina = 100;

    /// <summary>
    /// O CPF da nota, conferido antes da venda fechar (um CPF errado volta para o caixa corrigir, e não
    /// some depois). Com o módulo desligado o CPF não é usado nem guardado: devolve null.
    /// </summary>
    public async Task<string?> ConferirCpfNaNotaAsync(string? cpf, CancellationToken ct) =>
        string.IsNullOrWhiteSpace(cpf) || !await modulos.EstaAtivoAsync(Modulo.Nfce, ct)
            ? null
            : DocumentoFiscal.ConferirCpf(cpf);

    /// <summary>
    /// Põe a venda na fila de NFC-e. Sem o módulo ligado, não grava nada. Chamar de novo para a mesma
    /// venda não faz nada (o reenvio da venda pelo caixa cai aqui). Vendas da contingência não entram.
    /// </summary>
    public async Task<DocumentoFiscalDto?> RegistrarDaVendaAsync(Guid vendaId, long numeroDaVenda, string? cpfNaNota,
        CancellationToken ct)
    {
        if (!await modulos.EstaAtivoAsync(Modulo.Nfce, ct) || numeroDaVenda >= Venda.PrimeiroNumeroDaContingencia)
            return null;
        if (await repositorio.BuscarPorVendaAsync(vendaId, ct) is { } existente)
            return DocumentoFiscalDto.De(existente);

        var documento = DocumentoFiscal.Criar(vendaId, numeroDaVenda, cpfNaNota, relogio.GetUtcNow().UtcDateTime);
        repositorio.Adicionar(documento);
        try
        {
            await repositorio.SalvarAsync(ct);
        }
        catch (ConflitoException)
        {
            // Duas requisições da mesma venda ao mesmo tempo: a outra entrou na fila primeiro.
            if (await repositorio.BuscarPorVendaAsync(vendaId, ct) is { } outro)
                return DocumentoFiscalDto.De(outro);
            throw;
        }
        return DocumentoFiscalDto.De(documento);
    }

    /// <summary>O que o cupom da venda diz da NFC-e (null: módulo desligado ou venda fora da fila).</summary>
    public async Task<NfceDoCupomDto?> DoCupomAsync(long numeroDaVenda, CancellationToken ct)
    {
        if (!await modulos.EstaAtivoAsync(Modulo.Nfce, ct)
            || await repositorio.BuscarPorNumeroDaVendaAsync(numeroDaVenda, ct) is not { } d)
            return null;
        var texto = d.Situacao switch
        {
            SituacaoDoDocumentoFiscal.Autorizada => "NFC-e autorizada",
            SituacaoDoDocumentoFiscal.Cancelada => "NFC-e cancelada",
            SituacaoDoDocumentoFiscal.Contingencia => "NFC-e em contingência: ainda sem autorização da SEFAZ",
            SituacaoDoDocumentoFiscal.Rejeitada => "NFC-e rejeitada pela SEFAZ",
            _ => "NFC-e pendente: esta venda ainda não tem nota autorizada",
        };
        return new NfceDoCupomDto(d.Situacao, texto, d.Protocolo);
    }

    public async Task<SituacaoDaNfceDto> SituacaoAsync(CancellationToken ct)
    {
        var loja = await lojas.BuscarAsync(ct);
        var cert = certificado.Situacao();
        var contagem = await repositorio.ContarPorSituacaoAsync(ct);
        int Quantas(SituacaoDoDocumentoFiscal s) => contagem.GetValueOrDefault(s);
        var pendencias = loja?.PendenciasDaNfce() ?? ["Cadastre os dados da empresa."];
        var transmissorDto = new TransmissorDto(transmissor.Nome, transmissor.Configurado, transmissor.Motivo);
        return new SituacaoDaNfceDto(
            loja?.AmbienteNfce ?? AmbienteDaNfce.Homologacao,
            loja?.SerieNfce ?? 1,
            loja?.Csc is not null,
            pendencias,
            await repositorio.ContarProdutosSemNcmAsync(ct),
            cert,
            transmissorDto,
            pendencias.Count == 0 && cert is { Configurado: true, Problema: null } && transmissor.Configurado,
            new ContagemDeNfceDto(Quantas(SituacaoDoDocumentoFiscal.Pendente), Quantas(SituacaoDoDocumentoFiscal.Autorizada),
                Quantas(SituacaoDoDocumentoFiscal.Rejeitada), Quantas(SituacaoDoDocumentoFiscal.Cancelada),
                Quantas(SituacaoDoDocumentoFiscal.Contingencia)));
    }

    public async Task<PaginaDeNfceDto> ListarAsync(SituacaoDoDocumentoFiscal? situacao, int? pagina, int? tamanho,
        CancellationToken ct)
    {
        if (situacao is { } s && !Enum.IsDefined(s))
            throw new ArgumentException("Situação inválida.", nameof(situacao));
        var p = Math.Max(pagina ?? 1, 1);
        var t = Math.Clamp(tamanho ?? TamanhoDaPagina, 1, TamanhoMaximoDaPagina);
        var (itens, total) = await repositorio.ListarAsync(situacao, p, t, ct);
        return new PaginaDeNfceDto(p, t, total, itens.Select(DocumentoFiscalDto.De).ToList());
    }

    /// <summary>O que iria na nota da venda, item por item, e o que falta para ela poder sair.</summary>
    public async Task<PreviaDaNfceDto> PreviaAsync(long numeroDaVenda, CancellationToken ct)
    {
        var venda = await pdv.VendaFinalizadaAsync(numeroDaVenda, ct)
            ?? throw new RecursoNaoEncontradoException($"Nenhuma venda finalizada com o número {numeroDaVenda}.");
        var loja = await lojas.BuscarAsync(ct);
        var itens = await ItensAsync(venda, loja, ct);
        var pendencias = Pendencias(loja, itens);
        var documento = await repositorio.BuscarPorVendaAsync(venda.Id, ct);
        return new PreviaDaNfceDto(venda.Numero, venda.FinalizadaEm ?? venda.IniciadaEm, venda.Total, itens, pendencias,
            pendencias.Count == 0, documento is null ? null : DocumentoFiscalDto.De(documento));
    }

    /// <summary>
    /// Tenta transmitir a nota. Sem transmissor configurado, responde o motivo (409) sem numerar nem
    /// mudar nada: número gasto à toa teria de ser inutilizado na SEFAZ depois.
    /// </summary>
    public async Task<DocumentoFiscalDto> TentarEmitirAsync(Guid id, CancellationToken ct)
    {
        var documento = await repositorio.BuscarAsync(id, ct)
            ?? throw new RecursoNaoEncontradoException("A nota não foi encontrada.");
        if (!documento.PodeTransmitir)
            throw new ConflitoException(documento.Situacao == SituacaoDoDocumentoFiscal.Autorizada
                ? "Esta nota já foi autorizada."
                : "Esta nota foi cancelada.");
        if (!transmissor.Configurado)
            throw new ConflitoException(transmissor.Motivo ?? TransmissorNaoConfigurado.Explicacao);

        var loja = await lojas.BuscarAsync(ct) ?? throw new ConflitoException("Cadastre os dados da empresa antes de emitir.");
        var venda = await pdv.VendaFinalizadaAsync(documento.NumeroDaVenda, ct)
            ?? throw new RecursoNaoEncontradoException("A venda desta nota não foi encontrada.");
        var itens = await ItensAsync(venda, loja, ct);
        var pendencias = Pendencias(loja, itens);
        if (pendencias.Count > 0)
            throw new ConflitoException("Falta corrigir antes de emitir: " + string.Join(" ", pendencias));

        // 1) Numera (uma vez só por nota), junto com o contador da série, na mesma transação.
        var numerada = await repositorio.ComDocumentoTravadoAsync<DocumentoFiscal>(id, async travado =>
        {
            if (travado is null)
                throw new RecursoNaoEncontradoException("A nota não foi encontrada.");
            if (!travado.PodeTransmitir)
                throw new ConflitoException("Esta nota não pode mais ser transmitida.");
            if (!travado.Numerado)
            {
                var numero = await repositorio.ProximoNumeroAsync(loja.AmbienteNfce, loja.SerieNfce, ct);
                var chave = MontarChave(loja, loja.SerieNfce, numero);
                travado.Numerar(loja.AmbienteNfce, loja.SerieNfce, numero, chave, relogio.GetUtcNow().UtcDateTime);
                await repositorio.SalvarAsync(ct);
            }
            return travado;
        }, ct);

        // 2) Transmite, fora da trava (a SEFAZ pode demorar).
        var pedido = new PedidoDeEmissao(numerada.Id, numerada.Ambiente!.Value, numerada.Serie!.Value,
            numerada.Numero!.Value, ChaveDeAcesso.Criar(numerada.Chave!), numerada.CpfDoConsumidor, loja, itens, venda.Total);
        var resultado = await transmissor.TransmitirAsync(pedido, ct);

        // 3) Guarda o que a SEFAZ respondeu.
        var final = await repositorio.ComDocumentoTravadoAsync<DocumentoFiscal>(id, async travado =>
        {
            if (travado is null)
                throw new RecursoNaoEncontradoException("A nota não foi encontrada.");
            // Outra chamada para a mesma nota já gravou o resultado (autorizou, por exemplo): não sobrescreve.
            if (!travado.PodeTransmitir)
                return travado;
            Aplicar(travado, resultado);
            await repositorio.SalvarAsync(ct);
            return travado;
        }, ct);

        await auditoria.RegistrarAsync(AcaoDaAuditoria.NfceTransmissao, "documento_fiscal", final.Id.ToString(), null,
            new { vendaNumero = final.NumeroDaVenda, situacao = final.Situacao.ToString(), final.Serie, final.Numero }, ct);
        return DocumentoFiscalDto.De(final);
    }

    private void Aplicar(DocumentoFiscal documento, ResultadoDaTransmissao resultado)
    {
        var agora = relogio.GetUtcNow().UtcDateTime;
        switch (resultado)
        {
            case ResultadoDaTransmissao.Autorizada a:
                documento.RegistrarTentativa(null, agora);
                documento.Autorizar(a.Protocolo, a.AutorizadaEmUtc, agora);
                break;
            case ResultadoDaTransmissao.Rejeitada r:
                documento.RegistrarTentativa(r.Motivo, agora);
                documento.Rejeitar(r.Motivo, agora);
                break;
            case ResultadoDaTransmissao.EmContingencia c:
                documento.RegistrarTentativa(c.Motivo, agora);
                documento.EntrarEmContingencia(c.Motivo, agora);
                break;
            case ResultadoDaTransmissao.Indisponivel i:
                documento.RegistrarTentativa(i.Motivo, agora);
                break;
            case ResultadoDaTransmissao.NaoConfigurado n:
                throw new ConflitoException(n.Mensagem);
            default:
                throw new InvalidOperationException("Resposta de transmissão desconhecida.");
        }
    }

    private ChaveDeAcesso MontarChave(Loja loja, int serie, int numero)
    {
        var cnpj = loja.Cnpj?.Valor ?? throw new ConflitoException("Falta o CNPJ da empresa.");
        if (loja.CodigoMunicipio is not { Length: >= 2 } ibge || !int.TryParse(ibge[..2], out var uf))
            throw new ConflitoException("Falta o código IBGE do município da empresa.");
        var hoje = DateOnly.FromDateTime(TimeZoneInfo.ConvertTime(relogio.GetUtcNow(), relogio.LocalTimeZone).DateTime);
        // cNF: sorteado, nunca igual ao número da nota.
        int codigo;
        do
            codigo = RandomNumberGenerator.GetInt32(1, 100_000_000);
        while (codigo == numero);
        return ChaveDeAcesso.Montar(uf, hoje, cnpj, ChaveDeAcesso.ModeloNfce, serie, numero, ChaveDeAcesso.EmissaoNormal, codigo);
    }

    private async Task<List<ItemDaNfceDto>> ItensAsync(Venda venda, Loja? loja, CancellationToken ct)
    {
        var itens = new List<ItemDaNfceDto>();
        foreach (var grupo in venda.Itens.OrderBy(i => i.Id).GroupBy(i => i.ProdutoId))
        {
            var produto = await produtos.BuscarAsync(grupo.Key, ct);
            var quantidade = grupo.Sum(i => i.Quantidade);
            var bruto = grupo.Sum(i => i.Bruto);
            var desconto = grupo.Sum(i => i.Desconto);
            var unitario = grupo.First().PrecoUnitario;
            if (produto is null)
            {
                itens.Add(new ItemDaNfceDto(grupo.Key, 0, "Produto apagado", null, null, null, null, null, quantidade, "UN",
                    unitario, desconto, bruto - desconto, ["O produto foi apagado: a nota precisa dos dados dele."]));
                continue;
            }
            var codigos = produto.Fiscal.Codigos(loja?.Regime);
            var pendencias = produto.EhServico
                ? ["É um serviço: sai em nota de serviço (NFS-e), não na NFC-e."]
                : produto.Fiscal.Pendencias(loja?.Regime);
            itens.Add(new ItemDaNfceDto(produto.Id, produto.Codigo, produto.Nome, produto.Fiscal.Ncm, produto.Fiscal.Cest,
                codigos?.Cfop, codigos?.SituacaoIcms, codigos?.SituacaoPisCofins, quantidade, produto.Unidade.ToString(),
                unitario, desconto, bruto - desconto, pendencias));
        }
        return itens;
    }

    private List<string> Pendencias(Loja? loja, List<ItemDaNfceDto> itens)
    {
        var lista = new List<string>();
        if (loja is null)
            lista.Add("Cadastre os dados da empresa.");
        else
            lista.AddRange(loja.PendenciasDaNfce());
        var cert = certificado.Situacao();
        if (!cert.Configurado)
            lista.Add("Falta o certificado digital A1 da empresa.");
        else if (cert.Problema is { } problema)
            lista.Add(problema);
        foreach (var item in itens)
            foreach (var p in item.Pendencias)
                lista.Add($"{item.Nome}: {p}");
        return lista;
    }
}
