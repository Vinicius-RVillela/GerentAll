using System.Text.Json;
using GerentAll.Application.Comum;
using GerentAll.Application.Relatorios;
using GerentAll.Domain.Auditoria;

namespace GerentAll.Application.Auditoria;

/// <summary>Uma linha nova, do jeito que a aplicação manda (o banco põe a hora e o hash).</summary>
public record NovoRegistroDeAuditoria(
    Guid? UsuarioId, string Origem, string Grupo, string Acao, string Entidade,
    string? EntidadeId, string? Antes, string? Depois, string? Ip);

public record FiltroDaAuditoria(
    DateTime? DeUtc, DateTime? AteUtc, Guid? UsuarioId, string? Grupo, string? Texto,
    IReadOnlyList<string> AcoesPelaDescricao, int Pular, int Tamanho);

public interface IAuditoriaRepositorio
{
    Task RegistrarAsync(NovoRegistroDeAuditoria registro, CancellationToken ct);
    Task<bool> ExisteAsync(string acao, string entidadeId, CancellationToken ct);
    Task<(IReadOnlyList<RegistroDeAuditoria> Itens, int Total)> BuscarAsync(FiltroDaAuditoria filtro, CancellationToken ct);
    /// <summary>Todas as linhas, da mais velha para a mais nova (pelo id).</summary>
    IAsyncEnumerable<RegistroDeAuditoria> EmOrdemAsync(CancellationToken ct);
    /// <summary>O último hash guardado em auditoria_cadeia.</summary>
    Task<string?> UltimoHashDaCadeiaAsync(CancellationToken ct);
    /// <summary>Quantas linhas são anteriores ao limite e o hash da mais nova delas.</summary>
    Task<(int Quantas, string? UltimoHash)> AntesDeAsync(DateTime limiteUtc, CancellationToken ct);
    Task<int> ApagarAntesDeAsync(DateTime limiteUtc, CancellationToken ct);
    /// <summary>Nome atual de usuários, clientes e produtos (RN-5.3: a auditoria guarda só o id).</summary>
    Task<Dictionary<Guid, string>> NomesAsync(IReadOnlyCollection<Guid> ids, CancellationToken ct);
}

public record LinhaDaAuditoriaDto(
    long Id, DateTime Quando, Guid? UsuarioId, string? Usuario, string Origem, string Grupo, string Acao,
    string Descricao, string Entidade, string? EntidadeId, string? Referente, string? Antes, string? Depois,
    string? Ip);

public record PaginaDaAuditoriaDto(int Pagina, int Tamanho, int Total, List<LinhaDaAuditoriaDto> Itens);

/// <summary>
/// Resultado da conferência da cadeia (RN-5.2). <see cref="Integra"/> false
/// aponta a primeira linha com problema e o que foi achado.
/// </summary>
public record ConferenciaDaAuditoriaDto(
    DateTime Em, long Conferidas, bool Integra, long? PrimeiraLinhaComProblema, DateTime? Quando, string? Problema);

/// <summary>Auditoria: o que a aplicação registra, a consulta (só Admin) e a conferência.</summary>
public class AuditoriaService(IAuditoriaRepositorio repositorio, IUsuarioAtual usuario, TimeProvider relogio)
{
    public const int TamanhoPadrao = 50;
    public const int TamanhoMaximo = 100;
    public const int TamanhoMaximoDoTexto = 100;

    // Sem escapar acentos (\u00e3): o texto gravado é o mesmo que os gatilhos do banco geram,
    // e a busca por "depósito" acha o que foi gravado.
    private static readonly JsonSerializerOptions Json = new(JsonSerializerDefaults.Web)
    {
        Encoder = System.Text.Encodings.Web.JavaScriptEncoder.UnsafeRelaxedJsonEscaping,
    };

    /// <summary>
    /// Registra uma ação da aplicação (backup, restauração, atualização...).
    /// Quem, de onde e o IP vêm da requisição atual; fora dela, SISTEMA.
    /// </summary>
    public Task RegistrarAsync(string acao, string entidade, string? entidadeId = null,
        object? antes = null, object? depois = null, CancellationToken ct = default)
    {
        if (!AcaoDaAuditoria.Todas.TryGetValue(acao, out var conhecida))
            throw new InvalidOperationException($"Ação de auditoria desconhecida: {acao}.");
        if (entidadeId is { Length: > RegistroDeAuditoria.TamanhoMaximoEntidadeId })
            entidadeId = entidadeId[..(RegistroDeAuditoria.TamanhoMaximoEntidadeId - 1)] + "…";  
        return repositorio.RegistrarAsync(new NovoRegistroDeAuditoria(
            usuario.Id, usuario.Origem, conhecida.Grupo, acao, entidade, entidadeId,
            antes is null ? null : JsonSerializer.Serialize(antes, Json),
            depois is null ? null : JsonSerializer.Serialize(depois, Json),
            usuario.Ip), ct);
    }

    /// <summary>
    /// Registra só se ainda não há esta ação para este id (a versão em uso, uma
    /// restauração já anotada). Devolve true se registrou.
    /// </summary>
    public async Task<bool> RegistrarUmaVezAsync(string acao, string entidade, string entidadeId,
        object? depois, CancellationToken ct)
    {
        if (await repositorio.ExisteAsync(acao, entidadeId, ct))
            return false;
        await RegistrarAsync(acao, entidade, entidadeId, null, depois, ct);
        return true;
    }

    public async Task<PaginaDaAuditoriaDto> ListarAsync(DateOnly? de, DateOnly? ate, Guid? usuarioId, string? grupo,
        string? texto, int? pagina, int? tamanho, CancellationToken ct)
    {
        if (de is not null && ate is not null && de > ate)
            throw new ArgumentException("A data inicial vem depois da final.", nameof(de));
        var grupoPedido = string.IsNullOrWhiteSpace(grupo) ? null : grupo.Trim().ToUpperInvariant();
        if (grupoPedido is not null && !GrupoDaAuditoria.Todos.Contains(grupoPedido))
            throw new ArgumentException(
                $"Grupo inválido. Use um destes: {string.Join(", ", GrupoDaAuditoria.Todos)}.", nameof(grupo));
        var textoPedido = string.IsNullOrWhiteSpace(texto) ? null : texto.Trim();
        if (textoPedido is { Length: > TamanhoMaximoDoTexto })
            throw new ArgumentException($"Procure com até {TamanhoMaximoDoTexto} letras.", nameof(texto));
        var numero = pagina ?? 1;
        if (numero < 1)
            throw new ArgumentException("A página começa em 1.", nameof(pagina));
        var quantos = tamanho ?? TamanhoPadrao;
        if (quantos is < 1 or > TamanhoMaximo)
            throw new ArgumentException($"Mostre de 1 a {TamanhoMaximo} linhas por página.", nameof(tamanho));

        // "preço" acha as ações cuja descrição fala de preço, além do texto gravado.
        var acoes = textoPedido is null
            ? []
            : AcaoDaAuditoria.Todas.Where(a => a.Value.Descricao.Contains(textoPedido, StringComparison.OrdinalIgnoreCase))
                .Select(a => a.Key).ToList();
        var filtro = new FiltroDaAuditoria(
            de is { } d ? relogio.InicioEmUtc(d) : null,
            ate is { } a ? relogio.InicioEmUtc(a.AddDays(1)) : null,
            usuarioId, grupoPedido, textoPedido, acoes, (numero - 1) * quantos, quantos);
        var (itens, total) = await repositorio.BuscarAsync(filtro, ct);

        var ids = itens.Select(i => i.UsuarioId).OfType<Guid>()
            .Concat(itens.Where(i => i.Entidade is "cliente" or "produto" or "usuario" or "terminal_pdv")
                .Select(i => Guid.TryParse(i.EntidadeId, out var g) ? g : (Guid?)null).OfType<Guid>())
            .Distinct().ToList();
        var nomes = ids.Count == 0 ? [] : await repositorio.NomesAsync(ids, ct);
        string? Nome(Guid? id) => id is { } g && nomes.TryGetValue(g, out var n) ? n : null;

        return new PaginaDaAuditoriaDto(numero, quantos, total, itens.Select(i => new LinhaDaAuditoriaDto(
            i.Id, DateTime.SpecifyKind(i.Quando, DateTimeKind.Utc), i.UsuarioId, Nome(i.UsuarioId), i.Origem,
            i.Grupo, i.Acao, AcaoDaAuditoria.Descricao(i.Acao), i.Entidade, i.EntidadeId,
            i.Entidade is "cliente" or "produto" or "usuario" or "terminal_pdv" && Guid.TryParse(i.EntidadeId, out var e) ? Nome(e) : null,
            i.Antes, i.Depois, i.Ip)).ToList());
    }

    /// <summary>
    /// RN-5.2: refaz o hash de cada linha e confere o encadeamento. A primeira
    /// linha começa do hash inicial ou do último que a limpeza de 5 anos apagou
    /// (anotado no registro da limpeza); a última tem de ser a da cadeia.
    /// </summary>
    public async Task<ConferenciaDaAuditoriaDto> ConferirAsync(CancellationToken ct)
    {
        var agora = relogio.GetUtcNow().UtcDateTime;
        long conferidas = 0;
        RegistroDeAuditoria? anterior = null;
        string? inicioDaCadeia = null;
        long? primeiraId = null;
        DateTime? primeiraQuando = null;
        var hashesDasLimpezas = new HashSet<string>(StringComparer.Ordinal);

        await foreach (var linha in repositorio.EmOrdemAsync(ct))
        {
            if (!linha.Confere)
                return Problema(linha, "O conteúdo desta linha foi alterado no banco: o hash não confere.");
            if (anterior is null)
            {
                inicioDaCadeia = linha.HashAnterior;
                primeiraId = linha.Id;
                primeiraQuando = linha.Quando;
            }
            else if (linha.HashAnterior != anterior.Hash)
                return Problema(linha, $"Falta registro entre esta linha e a {anterior.Id}: a cadeia foi cortada.");
            if (linha.Acao == AcaoDaAuditoria.Limpeza && UltimoHashDaLimpeza(linha.Depois) is { } h)
                hashesDasLimpezas.Add(h);
            anterior = linha;
            conferidas++;
        }

        if (inicioDaCadeia is not null && inicioDaCadeia != RegistroDeAuditoria.HashInicial
                                       && !hashesDasLimpezas.Contains(inicioDaCadeia))
            return new(agora, conferidas, false, primeiraId, Utc(primeiraQuando),
                "Os primeiros registros foram apagados sem passar pela limpeza de 5 anos.");

        var cadeia = await repositorio.UltimoHashDaCadeiaAsync(ct);
        var esperado = anterior?.Hash ?? RegistroDeAuditoria.HashInicial;
        if (cadeia != esperado)
            return new(agora, conferidas, false, anterior?.Id, Utc(anterior?.Quando),
                "O último hash guardado não é o da última linha: registros do fim foram apagados.");
        return new(agora, conferidas, true, null, null, null);

        ConferenciaDaAuditoriaDto Problema(RegistroDeAuditoria linha, string motivo) =>
            new(agora, conferidas, false, linha.Id, Utc(linha.Quando), motivo);
    }

    /// <summary>
    /// RN-5.4: apaga o que passou de 5 anos e registra a limpeza, com o hash da
    /// última linha apagada (a conferência começa dele). Devolve quantas saíram.
    /// </summary>
    public async Task<int> LimparAsync(CancellationToken ct)
    {
        // Um dia de folga: o gatilho do banco confere os 5 anos pelo relógio dele.
        var limite = relogio.GetUtcNow().UtcDateTime.AddYears(-RegistroDeAuditoria.AnosGuardados).AddDays(-1);
        var (quantas, ultimoHash) = await repositorio.AntesDeAsync(limite, ct);
        if (quantas == 0 || ultimoHash is null)
            return 0;
        // Primeiro o registro: se apagar falhar depois, a cadeia continua inteira.
        await RegistrarAsync(AcaoDaAuditoria.Limpeza, "auditoria", null, null,
            new { apagadas = quantas, anterioresA = limite, ultimoHash }, ct);
        return await repositorio.ApagarAntesDeAsync(limite, ct);
    }

    private static string? UltimoHashDaLimpeza(string? depois)
    {
        if (depois is null)
            return null;
        try
        {
            using var doc = JsonDocument.Parse(depois);
            return doc.RootElement.TryGetProperty("ultimoHash", out var h) ? h.GetString() : null;
        }
        catch (JsonException)
        {
            return null;
        }
    }

    private static DateTime? Utc(DateTime? quando) =>
        quando is { } q ? DateTime.SpecifyKind(q, DateTimeKind.Utc) : null;
}
