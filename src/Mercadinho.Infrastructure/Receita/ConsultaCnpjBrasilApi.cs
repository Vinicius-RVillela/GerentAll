using System.Net;
using System.Net.Http.Json;
using System.Text.Json.Serialization;
using Mercadinho.Application.Comum;
using Mercadinho.Application.Fornecedores;
using Mercadinho.Domain.Enums;
using Mercadinho.Domain.ValueObjects;
using Microsoft.Extensions.Logging;

namespace Mercadinho.Infrastructure.Receita;

/// <summary>
/// Consulta o CNPJ na BrasilAPI, que repassa os dados abertos da Receita
/// Federal. Grátis e sem chave, mas os dados podem ter até uns 30 dias de atraso.
/// </summary>
public class ConsultaCnpjBrasilApi(HttpClient http, TimeProvider relogio, ILogger<ConsultaCnpjBrasilApi> log)
    : IConsultaCnpj
{
    public const string Endereco = "https://brasilapi.com.br/";

    public async Task<DadosDaReceita?> ConsultarAsync(Cnpj cnpj, CancellationToken ct)
    {
        HttpResponseMessage resposta;
        try
        {
            resposta = await http.GetAsync($"api/cnpj/v1/{cnpj.Valor}", ct);
        }
        catch (Exception e) when (e is HttpRequestException or TaskCanceledException && !ct.IsCancellationRequested)
        {
            log.LogWarning(e, "Consulta de CNPJ sem resposta.");
            throw new ServicoIndisponivelException("A consulta de CNPJ não respondeu. Tente de novo ou preencha à mão.");
        }

        using (resposta)
        {
            // 404: não existe. 400: a BrasilAPI ainda não aceita o formato (ex.: alfanumérico).
            if (resposta.StatusCode is HttpStatusCode.NotFound or HttpStatusCode.BadRequest)
                return null;
            if (!resposta.IsSuccessStatusCode)
            {
                log.LogWarning("Consulta de CNPJ respondeu {Status}.", (int)resposta.StatusCode);
                throw new ServicoIndisponivelException("A consulta de CNPJ está fora do ar. Tente de novo ou preencha à mão.");
            }

            var dados = await resposta.Content.ReadFromJsonAsync<RespostaBrasilApi>(ct)
                ?? throw new ServicoIndisponivelException("A consulta de CNPJ respondeu vazio.");
            return Converter(cnpj, dados, DateOnly.FromDateTime(relogio.GetLocalNow().DateTime));
        }
    }

    public static DadosDaReceita Converter(Cnpj cnpj, RespostaBrasilApi d, DateOnly hoje)
    {
        var regime = d.OpcaoPeloMei == true ? RegimeTributario.Mei
            : d.OpcaoPeloSimples == true ? RegimeTributario.SimplesNacional
            : RegimeDaEscrituracao(d.RegimeTributario);

        return new DadosDaReceita(
            Cnpj: cnpj.Valor,
            RazaoSocial: d.RazaoSocial?.Trim() ?? "",
            NomeFantasia: Vazio(d.NomeFantasia),
            Tipo: regime == RegimeTributario.Mei ? TipoDeFornecedor.Mei : TipoDeFornecedor.Empresa,
            Situacao: d.SituacaoCadastral is { } s && Enum.IsDefined((SituacaoCadastral)s) ? (SituacaoCadastral)s : null,
            DataDaSituacao: DateOnly.TryParse(d.DataSituacaoCadastral, out var data) ? data : null,
            Regime: regime,
            Uf: Vazio(d.Uf)?.ToUpperInvariant(),
            Municipio: Municipio(d.Municipio),
            CodigoMunicipio: d.CodigoMunicipioIbge is > 0 ? d.CodigoMunicipioIbge.Value.ToString("0000000") : null,
            Telefone: Telefone(d.DddTelefone1),
            Email: Vazio(d.Email)?.ToLowerInvariant(),
            AtividadePrincipal: d.CnaeFiscal is null ? null : $"{d.CnaeFiscal} - {d.CnaeFiscalDescricao}",
            ConsultadoEm: hoje);
    }

    // Para quem não é do Simples, a Receita só tem o regime declarado na ECF,
    // que sai com atraso: usa o do ano mais recente.
    private static RegimeTributario? RegimeDaEscrituracao(List<RegimeDoAno>? anos) =>
        anos?.OrderByDescending(a => a.Ano).FirstOrDefault()?.FormaDeTributacao?.ToUpperInvariant() switch
        {
            { } f when f.Contains("REAL") => RegimeTributario.LucroReal,
            { } f when f.Contains("PRESUMIDO") => RegimeTributario.LucroPresumido,
            _ => null,
        };

    // "BELO HORIZONTE" vira "Belo Horizonte"; "de", "da", "do" ficam minúsculos.
    private static string? Municipio(string? nome)
    {
        if (Vazio(nome) is not { } limpo)
            return null;
        var palavras = limpo.ToLowerInvariant().Split(' ', StringSplitOptions.RemoveEmptyEntries)
            .Select((p, i) => i > 0 && p is "de" or "da" or "do" or "das" or "dos" or "e"
                ? p
                : char.ToUpperInvariant(p[0]) + p[1..]);
        return string.Join(' ', palavras);
    }

    private static string? Telefone(string? numeros)
    {
        var digitos = new string((numeros ?? "").Where(char.IsAsciiDigit).ToArray());
        return digitos.Length switch
        {
            10 => $"({digitos[..2]}) {digitos[2..6]}-{digitos[6..]}",
            11 => $"({digitos[..2]}) {digitos[2..7]}-{digitos[7..]}",
            _ => null,
        };
    }

    private static string? Vazio(string? texto) => string.IsNullOrWhiteSpace(texto) ? null : texto.Trim();

    public sealed record RegimeDoAno(
        [property: JsonPropertyName("ano")] int Ano,
        [property: JsonPropertyName("forma_de_tributacao")] string? FormaDeTributacao);

    public sealed record RespostaBrasilApi(
        [property: JsonPropertyName("razao_social")] string? RazaoSocial,
        [property: JsonPropertyName("nome_fantasia")] string? NomeFantasia,
        [property: JsonPropertyName("situacao_cadastral")] int? SituacaoCadastral,
        [property: JsonPropertyName("data_situacao_cadastral")] string? DataSituacaoCadastral,
        [property: JsonPropertyName("opcao_pelo_simples")] bool? OpcaoPeloSimples,
        [property: JsonPropertyName("opcao_pelo_mei")] bool? OpcaoPeloMei,
        [property: JsonPropertyName("regime_tributario")] List<RegimeDoAno>? RegimeTributario,
        [property: JsonPropertyName("uf")] string? Uf,
        [property: JsonPropertyName("municipio")] string? Municipio,
        [property: JsonPropertyName("codigo_municipio_ibge")] int? CodigoMunicipioIbge,
        [property: JsonPropertyName("ddd_telefone_1")] string? DddTelefone1,
        [property: JsonPropertyName("email")] string? Email,
        [property: JsonPropertyName("cnae_fiscal")] int? CnaeFiscal,
        [property: JsonPropertyName("cnae_fiscal_descricao")] string? CnaeFiscalDescricao);
}
