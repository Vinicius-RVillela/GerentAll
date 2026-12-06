using System.Net;
using System.Net.Http.Json;
using Mercadinho.Api.Controllers;
using Mercadinho.Api.Rede;
using Mercadinho.Api.Tests.Autenticacao;
using Mercadinho.Domain.Entities;
using Mercadinho.Domain.Enums;
using Microsoft.AspNetCore.TestHost;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Logging.Abstractions;

namespace Mercadinho.Api.Tests;

/// <summary>A API na rede da loja, para o celular coletor (https com certificado próprio).</summary>
public class RedeDaLojaTests(ApiFactory factory) : IClassFixture<ApiFactory>
{
    private static readonly DateTimeOffset Hoje = new(2026, 12, 4, 10, 0, 0, TimeSpan.Zero);

    private static InterfaceDeRede Placa(string nome, string ip) => new(nome, IPAddress.Parse(ip));

    [Fact]
    public void Escolhe_rede_local_primeiro_e_tailscale_por_ultimo()
    {
        var escolhidos = EnderecosDaLoja.Escolher([
            Placa("tailscale0", "100.76.1.2"),
            Placa("wlp2s0", "192.168.0.10"),
            Placa("enp3s0", "10.0.0.5"),
        ]).Select(ip => ip.ToString());

        Assert.Equal(["192.168.0.10", "10.0.0.5", "100.76.1.2"], escolhidos);
    }

    [Fact]
    public void Deixa_de_fora_docker_maquina_virtual_e_endereco_publico()
    {
        var escolhidos = EnderecosDaLoja.Escolher([
            Placa("docker0", "172.17.0.1"),
            Placa("br-1a2b3c", "172.18.0.1"),
            Placa("virbr0", "192.168.122.1"),
            Placa("enp3s0", "200.100.50.25"),   // público
            Placa("enp3s0", "169.254.10.1"),    // sem DHCP
            Placa("wlp2s0", "172.20.1.9"),
        ]).Select(ip => ip.ToString());

        Assert.Equal(["172.20.1.9"], escolhidos);
    }

    [Fact]
    public void Certificado_novo_tem_chave_serve_so_para_servidor_e_vale_5_anos()
    {
        using var cert = CertificadoDaLoja.Criar(Hoje);

        Assert.True(cert.HasPrivateKey);
        Assert.Equal(Hoje.AddDays(-1).UtcDateTime, cert.NotBefore.ToUniversalTime(), TimeSpan.FromSeconds(1));
        Assert.Equal((Hoje + CertificadoDaLoja.Validade).UtcDateTime, cert.NotAfter.ToUniversalTime(), TimeSpan.FromSeconds(1));
        Assert.Matches("^[0-9a-f]{64}$", CertificadoDaLoja.ImpressaoDigital(cert));
    }

    [Fact]
    public void Guarda_o_certificado_so_para_o_dono_e_reaproveita()
    {
        var pasta = Path.Combine(Path.GetTempPath(), "gerentall-rede-" + Guid.NewGuid());
        try
        {
            using var primeiro = CertificadoDaLoja.CarregarOuCriar(pasta, new RelogioDeTeste(Hoje), NullLogger.Instance);
            using var segundo = CertificadoDaLoja.CarregarOuCriar(pasta, new RelogioDeTeste(Hoje.AddDays(10)), NullLogger.Instance);

            Assert.Equal(CertificadoDaLoja.ImpressaoDigital(primeiro), CertificadoDaLoja.ImpressaoDigital(segundo));
            Assert.True(segundo.HasPrivateKey);
            if (!OperatingSystem.IsWindows())
                Assert.Equal(UnixFileMode.UserRead | UnixFileMode.UserWrite,
                    File.GetUnixFileMode(Path.Combine(pasta, CertificadoDaLoja.Arquivo)));
        }
        finally
        {
            Directory.Delete(pasta, recursive: true);
        }
    }

    [Fact]
    public void Arquivo_estragado_nao_derruba_a_api_e_cria_outro()
    {
        var pasta = Path.Combine(Path.GetTempPath(), "gerentall-rede-" + Guid.NewGuid());
        try
        {
            Directory.CreateDirectory(pasta);
            File.WriteAllText(Path.Combine(pasta, CertificadoDaLoja.Arquivo), "isto não é um pfx");

            using var cert = CertificadoDaLoja.CarregarOuCriar(pasta, new RelogioDeTeste(Hoje), NullLogger.Instance);

            Assert.True(cert.HasPrivateKey);
        }
        finally
        {
            Directory.Delete(pasta, recursive: true);
        }
    }

    [Fact]
    public void Perto_de_vencer_cria_outro()
    {
        var pasta = Path.Combine(Path.GetTempPath(), "gerentall-rede-" + Guid.NewGuid());
        try
        {
            using var antigo = CertificadoDaLoja.CarregarOuCriar(pasta, new RelogioDeTeste(Hoje), NullLogger.Instance);
            var quaseVencendo = Hoje + CertificadoDaLoja.Validade - TimeSpan.FromDays(10);
            using var novo = CertificadoDaLoja.CarregarOuCriar(pasta, new RelogioDeTeste(quaseVencendo), NullLogger.Instance);

            Assert.NotEqual(CertificadoDaLoja.ImpressaoDigital(antigo), CertificadoDaLoja.ImpressaoDigital(novo));
        }
        finally
        {
            Directory.Delete(pasta, recursive: true);
        }
    }

    [Fact]
    public async Task Operador_nao_ve_os_dados_de_conexao()
    {
        var client = factory.CreateClient();
        client.DefaultRequestHeaders.Authorization = ApiFactory.Cabecalho(factory.Services,
            new Usuario("Operador de teste", "operador-rede@teste.local", "hash-qualquer", Perfil.Operador));

        var resposta = await client.GetAsync("/api/sistema/celular");

        Assert.Equal(HttpStatusCode.Forbidden, resposta.StatusCode);
    }

    [Fact]
    public async Task Desligada_avisa_que_nao_esta_ativa()
    {
        var client = factory.CreateClient();
        client.DefaultRequestHeaders.Authorization = ApiFactory.CabecalhoDeAdmin(factory.Services);

        var conexao = await client.GetFromJsonAsync<SistemaController.ConexaoDoCelularDto>("/api/sistema/celular");

        Assert.False(conexao!.Ativa);
        Assert.Empty(conexao.Enderecos);
        Assert.Null(conexao.Certificado);
    }

    [Fact]
    public async Task Ligada_devolve_enderecos_https_e_a_impressao_do_certificado()
    {
        var rede = new RedeDaLoja(true, 5281, new string('a', 64),
            () => [Placa("docker0", "172.17.0.1"), Placa("wlp2s0", "192.168.0.10")]);
        var app = factory.WithWebHostBuilder(b => b.ConfigureTestServices(s => s.AddSingleton(rede)));
        var client = app.CreateClient();
        client.DefaultRequestHeaders.Authorization = ApiFactory.CabecalhoDeAdmin(app.Services);

        var conexao = await client.GetFromJsonAsync<SistemaController.ConexaoDoCelularDto>("/api/sistema/celular");

        Assert.True(conexao!.Ativa);
        Assert.Equal(["https://192.168.0.10:5281"], conexao.Enderecos);
        Assert.Equal(new string('a', 64), conexao.Certificado);
    }
}
