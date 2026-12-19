using System.Security.Cryptography;
using System.Security.Cryptography.X509Certificates;
using GerentAll.Infrastructure.Nfce;

namespace GerentAll.Api.Tests.Nfce;

public class CertificadoFiscalDoServidorTests : IDisposable
{
    private const string Senha = "senha-de-teste";
    private static readonly DateTimeOffset Hoje = new(2026, 12, 20, 12, 0, 0, TimeSpan.Zero);

    private readonly string _pasta = Path.Combine(Path.GetTempPath(), "gerentall-cert-" + Guid.NewGuid().ToString("N"));
    private readonly TimeProvider _relogio = new RelogioFixo(Hoje);

    public CertificadoFiscalDoServidorTests() => Directory.CreateDirectory(_pasta);

    public void Dispose() => Directory.Delete(_pasta, true);

    private sealed class RelogioFixo(DateTimeOffset agora) : TimeProvider
    {
        public override DateTimeOffset GetUtcNow() => agora;
    }

    /// <summary>Um .pfx de mentira (autoassinado), com a chave privada, válido neste intervalo.</summary>
    private string Pfx(DateTimeOffset de, DateTimeOffset ate, string senha = Senha)
    {
        using var chave = RSA.Create(2048);
        var pedido = new CertificateRequest("CN=Loja de teste", chave, HashAlgorithmName.SHA256, RSASignaturePadding.Pkcs1);
        using var certificado = pedido.CreateSelfSigned(de, ate);
        var caminho = Path.Combine(_pasta, Guid.NewGuid().ToString("N") + ".pfx");
        File.WriteAllBytes(caminho, certificado.Export(X509ContentType.Pfx, senha));
        return caminho;
    }

    [Theory]
    [InlineData(null)]
    [InlineData("")]
    [InlineData("   ")]
    public void Sem_caminho_na_configuracao_nao_ha_certificado(string? caminho)
    {
        var s = new CertificadoFiscalDoServidor(caminho, Senha, _relogio).Situacao();

        Assert.Equal((false, (DateTime?)null, (string?)null), (s.Configurado, s.ValidoAte, s.Problema));
    }

    [Fact]
    public void Sem_a_senha_ou_sem_o_arquivo_diz_o_que_falta_sem_mostrar_o_caminho()
    {
        var caminho = Path.Combine(_pasta, "nao-existe.pfx");

        var semSenha = new CertificadoFiscalDoServidor(caminho, null, _relogio).Situacao();
        var semArquivo = new CertificadoFiscalDoServidor(caminho, Senha, _relogio).Situacao();

        Assert.True(semSenha.Configurado);
        Assert.Contains("Falta a senha", semSenha.Problema);
        Assert.True(semArquivo.Configurado);
        Assert.Contains("não foi encontrado", semArquivo.Problema);
        Assert.DoesNotContain(_pasta, semArquivo.Problema);
        Assert.DoesNotContain(Senha, semArquivo.Problema);
    }

    [Fact]
    public void Certificado_valido_diz_ate_quando_vale()
    {
        var caminho = Pfx(Hoje.AddDays(-30), Hoje.AddDays(300));

        var s = new CertificadoFiscalDoServidor(caminho, Senha, _relogio).Situacao();

        Assert.True(s.Configurado);
        Assert.Null(s.Problema);
        Assert.InRange((s.ValidoAte!.Value - Hoje.UtcDateTime).TotalDays, 299, 301);
    }

    [Fact]
    public void Senha_errada_nao_abre_e_o_texto_nao_vaza_a_senha_nem_o_caminho()
    {
        var caminho = Pfx(Hoje.AddDays(-30), Hoje.AddDays(300));

        var s = new CertificadoFiscalDoServidor(caminho, "outra-senha", _relogio).Situacao();

        Assert.True(s.Configurado);
        Assert.Equal("O certificado digital não abriu: confira o arquivo e a senha.", s.Problema);
        Assert.DoesNotContain("outra-senha", s.Problema);
        Assert.DoesNotContain(_pasta, s.Problema);
    }

    [Fact]
    public void Arquivo_que_nao_e_certificado_nao_abre()
    {
        var caminho = Path.Combine(_pasta, "lixo.pfx");
        File.WriteAllText(caminho, "isto não é um certificado");

        var s = new CertificadoFiscalDoServidor(caminho, Senha, _relogio).Situacao();

        Assert.Equal("O certificado digital não abriu: confira o arquivo e a senha.", s.Problema);
    }

    [Fact]
    public void Certificado_vencido_e_um_problema()
    {
        var caminho = Pfx(Hoje.AddDays(-400), Hoje.AddDays(-10));

        var s = new CertificadoFiscalDoServidor(caminho, Senha, _relogio).Situacao();

        Assert.True(s.Configurado);
        Assert.Contains("venceu em", s.Problema);
    }
}
