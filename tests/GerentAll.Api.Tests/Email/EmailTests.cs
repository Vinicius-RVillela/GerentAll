using GerentAll.Application.Autenticacao;
using GerentAll.Infrastructure.Email;
using Microsoft.AspNetCore.Hosting;
using Microsoft.Extensions.Logging.Abstractions;

namespace GerentAll.Api.Tests.Email;

public class EscolhaDoProvedorTests
{
    private static OpcoesEmail Smtp() => new()
    {
        Host = "smtp-relay.brevo.com", Usuario = "login@smtp-brevo.com",
        Senha = "chave", Remetente = "nao-responda@exemplo.com",
    };

    [Fact]
    public void Smtp_completo_usa_smtp_em_qualquer_ambiente()
    {
        Assert.Equal(ProvedorDeEmail.Smtp, Smtp().Escolher(desenvolvimento: false));
        Assert.Equal(ProvedorDeEmail.Smtp, Smtp().Escolher(desenvolvimento: true));
    }

    [Fact]
    public void Sem_smtp_em_desenvolvimento_grava_em_arquivo()
    {
        Assert.Equal(ProvedorDeEmail.Arquivo, new OpcoesEmail().Escolher(desenvolvimento: true));
    }

    [Fact]
    public void Sem_smtp_fora_do_desenvolvimento_nao_deixa_subir()
    {
        var erro = Assert.Throws<InvalidOperationException>(
            () => new OpcoesEmail().Escolher(desenvolvimento: false));
        Assert.Contains("E-mail não configurado", erro.Message);
    }

    [Fact]
    public void Arquivo_pedido_explicitamente_vale_em_producao()
    {
        Assert.Equal(ProvedorDeEmail.Arquivo,
            new OpcoesEmail { Provedor = "arquivo" }.Escolher(desenvolvimento: false));
    }

    [Fact]
    public void Smtp_pedido_sem_senha_nao_deixa_subir()
    {
        var incompleto = Smtp();
        incompleto.Senha = null;
        incompleto.Provedor = "Smtp";

        Assert.Throws<InvalidOperationException>(() => incompleto.Escolher(desenvolvimento: true));
    }

    [Fact]
    public void Provedor_desconhecido_nao_deixa_subir()
    {
        Assert.Throws<InvalidOperationException>(
            () => new OpcoesEmail { Provedor = "Pombo" }.Escolher(desenvolvimento: true));
    }

    [Fact]
    public void API_em_producao_sem_email_configurado_nao_sobe()
    {
        using var factory = new ApiFactory().WithWebHostBuilder(b => b.UseSetting("Email:Provedor", ""));

        Assert.ThrowsAny<Exception>(() => factory.CreateClient());
    }
}

public class ModeloDoEmailTests
{
    [Fact]
    public void Codigo_vai_no_texto_e_no_html()
    {
        var m = ModelosDeEmail.CodigoParaTrocarSenha("ana@teste.local", "Ana", "123456", 15);

        Assert.Equal("ana@teste.local", m.Para);
        Assert.Contains("123456", m.Texto);
        Assert.Contains("123456", m.Html);
        Assert.Contains("15 minutos", m.Html);
    }

    [Fact]
    public void Nome_e_escapado_no_html()
    {
        var m = ModelosDeEmail.CodigoParaTrocarSenha("x@teste.local", "<b>Ana</b>", "123456", 15);

        Assert.DoesNotContain("<b>Ana</b>", m.Html);
        Assert.Contains("&lt;b&gt;Ana&lt;/b&gt;", m.Html);
    }

    [Fact]
    public void Smtp_monta_remetente_com_nome_e_as_duas_versoes()
    {
        var opcoes = new OpcoesEmail { Usuario = "login", Remetente = "nao-responda@exemplo.com" };
        var m = ModelosDeEmail.CodigoParaTrocarSenha("ana@teste.local", "Ana", "123456", 15);

        using var email = TransporteSmtp.Montar(m, opcoes);

        Assert.Equal("GerentAll", email.From!.DisplayName);
        Assert.Equal("nao-responda@exemplo.com", email.From.Address);
        Assert.Equal(["text/plain", "text/html"], email.AlternateViews.Select(v => v.ContentType.MediaType));
    }
}

[CollectionDefinition(nameof(TransporteEmArquivoTests), DisableParallelization = true)]
public class ColecaoQueMudaVariavelDeAmbiente;

/// <summary>Muda XDG_DATA_HOME do processo: não roda junto com os outros testes.</summary>
[Collection(nameof(TransporteEmArquivoTests))]
public class TransporteEmArquivoTests
{
    [Fact]
    public async Task Cria_a_pasta_de_dados_quando_ela_ainda_nao_existe()
    {
        // No Windows a pasta vem do perfil do usuário (SHGetKnownFolderPath), não do XDG_DATA_HOME, então
        // não há como simular "a pasta ainda não existe" por variável de ambiente. O caso é do Linux.
        if (OperatingSystem.IsWindows()) return;

        // Como no container novo: ~/.local/share não existe na hora do primeiro e-mail
        var raiz = Path.Combine(Path.GetTempPath(), "gerentall-teste-" + Guid.NewGuid().ToString("N"));
        var dados = Path.Combine(raiz, "share-que-nao-existe");
        var antes = Environment.GetEnvironmentVariable("XDG_DATA_HOME");
        Environment.SetEnvironmentVariable("XDG_DATA_HOME", dados);
        try
        {
            var transporte = new TransporteEmArquivo(NullLogger<TransporteEmArquivo>.Instance);

            await transporte.EnviarAsync(
                ModelosDeEmail.CodigoParaTrocarSenha("ana@teste.local", "Ana", "123456", 15), default);

            var pasta = Path.Combine(dados, "GerentAll", "emails");
            var texto = Assert.Single(Directory.GetFiles(pasta, "*.txt"));
            Assert.Contains("123456", await File.ReadAllTextAsync(texto));
            Assert.Single(Directory.GetFiles(pasta, "*.html"));
        }
        finally
        {
            Environment.SetEnvironmentVariable("XDG_DATA_HOME", antes);
            if (Directory.Exists(raiz)) Directory.Delete(raiz, recursive: true);
        }
    }
}

public class FilaDeEmailTests
{
    private sealed class TransporteQueFalha(int falhas) : ITransporteDeEmail
    {
        public int Tentativas;
        public readonly TaskCompletionSource Terminou = new(TaskCreationOptions.RunContinuationsAsynchronously);

        public Task EnviarAsync(MensagemDeEmail mensagem, CancellationToken ct)
        {
            Tentativas++;
            if (Tentativas <= falhas)
            {
                if (Tentativas == 3) Terminou.TrySetResult();   // última tentativa
                throw new InvalidOperationException("provedor fora do ar");
            }
            Terminou.TrySetResult();
            return Task.CompletedTask;
        }
    }

    private static async Task<int> Processar(int falhas)
    {
        var fila = new FilaDeEmail(NullLogger<FilaDeEmail>.Instance);
        var transporte = new TransporteQueFalha(falhas);
        using var processador = new ProcessadorDaFilaDeEmail(
            fila, transporte, NullLogger<ProcessadorDaFilaDeEmail>.Instance)
        {
            Esperas = [TimeSpan.FromMilliseconds(5), TimeSpan.FromMilliseconds(5)],
        };

        await processador.StartAsync(CancellationToken.None);
        await fila.EnviarAsync(ModelosDeEmail.CodigoParaTrocarSenha("a@b.com", "A", "123456", 15), default);
        await transporte.Terminou.Task.WaitAsync(TimeSpan.FromSeconds(5));
        await processador.StopAsync(CancellationToken.None);
        return transporte.Tentativas;
    }

    [Fact]
    public async Task Enviar_nao_espera_o_provedor()
    {
        var fila = new FilaDeEmail(NullLogger<FilaDeEmail>.Instance);

        var envio = fila.EnviarAsync(ModelosDeEmail.CodigoParaTrocarSenha("a@b.com", "A", "1", 15), default);

        Assert.True(envio.IsCompletedSuccessfully);
        Assert.Equal(1, fila.Leitor.Count);
    }

    [Fact]
    public async Task Tenta_de_novo_quando_o_provedor_falha() =>
        Assert.Equal(2, await Processar(falhas: 1));

    [Fact]
    public async Task Desiste_depois_de_tres_tentativas() =>
        Assert.Equal(3, await Processar(falhas: 10));

    [Theory]
    [InlineData("ana.souza@gmail.com", "a***@gmail.com")]
    [InlineData("a@b.com", "a***@b.com")]
    [InlineData("sem-arroba", "***")]
    public void Mascara_o_email_nos_logs(string email, string esperado) =>
        Assert.Equal(esperado, FilaDeEmail.Mascarar(email));
}
