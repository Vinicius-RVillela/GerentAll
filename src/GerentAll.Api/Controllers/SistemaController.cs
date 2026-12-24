using GerentAll.Application.Auditoria;
using GerentAll.Application.Comum;
using GerentAll.Application.Terminais;
using GerentAll.Domain.Auditoria;
using GerentAll.Domain.Empresa;
using GerentAll.Api.Autenticacao;
using System.Reflection;
using GerentAll.Api.Atualizacao;
using GerentAll.Api.Rede;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;

namespace GerentAll.Api.Controllers;

/// <summary>Informações da API para a tela de Configurações. Exige login.</summary>
[ApiController]
[Route("api/sistema")]
public class SistemaController(IWebHostEnvironment ambiente, ServicoDeAtualizacao atualizacao, RedeDaLoja rede,
    AuditoriaService auditoria, OpcoesDoPdv pdv, CaixasService caixas, OpcoesDeAtualizacao instalacao) : ControllerBase
{
    /// <summary>VersaoMinimaDoPdv (RN-6.4): o PDV mais antigo que ela não abre caixa. null = sem mínimo.</summary>
    public record VersaoDto(string Versao, string Ambiente, string? VersaoMinimaDoPdv = null, string Sistema = "Linux");

    /// <summary>
    /// O que vai no QR code para o celular conectar: endereços https e a
    /// impressão digital do certificado. Nada aqui é segredo, mas só a gestão
    /// (quem usa o coletor) precisa.
    /// </summary>
    public record ConexaoDoCelularDto(bool Ativa, IReadOnlyList<string> Enderecos, string? Certificado);

    [HttpGet("celular")]
    [ExigeModulo(Modulo.Coletor)]
    [Authorize(Roles = Perfis.Gestao)]
    public ConexaoDoCelularDto ConexaoDoCelular() =>
        new(rede.Ativa, rede.Enderecos(), rede.ImpressaoDigital);

    [HttpGet("versao")]
    public VersaoDto Versao() => new(VersaoDaApi(), ambiente.EnvironmentName,
        string.IsNullOrWhiteSpace(pdv.VersaoMinima) ? null : pdv.VersaoMinima,
        // No Windows não há reserva nem contingência: as telas avisam em vez de oferecer o que não funciona.
        OperatingSystem.IsWindows() ? "Windows" : "Linux");

    /// <summary>
    /// A versão vem do &lt;Version&gt; do .csproj. O "+hash" que o build
    /// acrescenta (commit do Git) não interessa para quem usa.
    /// </summary>
    public static string VersaoDaApi() =>
        (typeof(SistemaController).Assembly
            .GetCustomAttribute<AssemblyInformationalVersionAttribute>()?.InformationalVersion ?? "?").Split('+')[0];

    /// <summary>Procura versão nova (programa e API). Só o Admin.</summary>
    [HttpGet("atualizacao")]
    [Authorize(Roles = Perfis.Admin)]
    public Task<AtualizacaoDto> ProcurarAtualizacao([FromQuery] string? versaoDoApp, CancellationToken ct) =>
        atualizacao.VerificarAsync(versaoDoApp, ct);

    /// <summary>
    /// Baixa e confere a atualização e deixa pronta para o atualizador,
    /// que o programa chama em seguida. Só o Admin.
    /// No Windows o serviço para inteiro durante a troca, então não pode ter caixa aberto.
    /// </summary>
    [HttpPost("atualizacao/preparar")]
    [Authorize(Roles = Perfis.Admin)]
    public async Task<PreparoDto> PrepararAtualizacao(PrepararAtualizacaoRequest dados, CancellationToken ct)
    {
        if (instalacao.NoWindows && (await caixas.ListarAsync(ct)).FirstOrDefault(c => c.Aberto) is { } aberto)
            throw new ConflitoException($"{aberto.Nome} está aberto: feche os caixas antes de atualizar.");
        var preparo = await atualizacao.PrepararAsync(dados.VersaoDoApp, ct);
        await auditoria.RegistrarAsync(AcaoDaAuditoria.AtualizacaoPreparada, "sistema", preparo.VersaoNova,
            new { versao = VersaoDaApi() }, new { versao = preparo.VersaoNova, preparo.AtualizaApi, preparo.AtualizaApp }, ct);
        return preparo;
    }
}
