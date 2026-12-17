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
public class SistemaController(IWebHostEnvironment ambiente, ServicoDeAtualizacao atualizacao, RedeDaLoja rede) : ControllerBase
{
    public record VersaoDto(string Versao, string Ambiente);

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
    public VersaoDto Versao()
    {
        // A versão vem do <Version> do .csproj. O "+hash" que o build
        // acrescenta (commit do Git) não interessa para quem usa.
        var informacional = typeof(SistemaController).Assembly
            .GetCustomAttribute<AssemblyInformationalVersionAttribute>()?.InformationalVersion ?? "?";
        return new VersaoDto(informacional.Split('+')[0], ambiente.EnvironmentName);
    }

    /// <summary>Procura versão nova (programa e API). Só o Admin.</summary>
    [HttpGet("atualizacao")]
    [Authorize(Roles = Perfis.Admin)]
    public Task<AtualizacaoDto> ProcurarAtualizacao([FromQuery] string? versaoDoApp, CancellationToken ct) =>
        atualizacao.VerificarAsync(versaoDoApp, ct);

    /// <summary>
    /// Baixa e confere a atualização e deixa pronta para o atualizador.sh,
    /// que o programa chama em seguida. Só o Admin.
    /// </summary>
    [HttpPost("atualizacao/preparar")]
    [Authorize(Roles = Perfis.Admin)]
    public Task<PreparoDto> PrepararAtualizacao(PrepararAtualizacaoRequest dados, CancellationToken ct) =>
        atualizacao.PrepararAsync(dados.VersaoDoApp, ct);
}
