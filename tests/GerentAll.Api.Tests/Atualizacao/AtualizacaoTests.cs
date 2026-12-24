using System.Formats.Tar;
using System.IO.Compression;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using GerentAll.Api.Atualizacao;
using GerentAll.Application.Comum;
using Microsoft.Extensions.Logging.Abstractions;

namespace GerentAll.Api.Tests.Atualizacao;

/// <summary>Uma "versão publicada" de mentira numa pasta, assinada com uma chave de teste.</summary>
public sealed class VersaoDeTeste : IDisposable
{
    private readonly ECDsa _chave = ECDsa.Create(ECCurve.NamedCurves.nistP256);

    public string Origem { get; } = Directory.CreateTempSubdirectory("gerentall-versao-").FullName;
    public string Instalacao { get; } = Directory.CreateTempSubdirectory("gerentall-base-").FullName;
    public string ChavePublica => _chave.ExportSubjectPublicKeyInfoPem();

    public VersaoDeTeste(string versaoApi = "2.5.1", string versaoApp = "2.5.1", bool instalado = true,
        string? entradaMaliciosa = null, bool comWindows = true)
    {
        if (instalado)
        {
            File.WriteAllText(Path.Combine(Instalacao, "atualizador.sh"), "#!/bin/bash\n");
            File.WriteAllText(Path.Combine(Instalacao, "atualizador.ps1"), "# teste\n");
        }
        var api = Pacote($"gerentall-api-{versaoApi}-linux-x64.tar.gz",
            ("api/GerentAll.Api.dll", "api nova"), (entradaMaliciosa ?? "api/appsettings.json", "{}"));
        var app = Pacote($"gerentall-app-{versaoApp}-linux-x64.tar.gz", ("app/gerentall_app", "programa novo"));
        var sistema = Pacote("gerentall-sistema-2.5.1.tar.gz",
            ("sistema/atualizador.sh", "#!/bin/bash\n"), ("sistema/banco/2026-12-01_teste.sql", "SELECT 1;"));
        var windows = Pacote("gerentall-2.5.1-windows-x64.zip", ("LEIA-ME.txt", "tudo"));
        var pdv = Pacote($"gerentall-pdv-{versaoApp}-linux-x64.tar.gz", ("pdv/gerentall_pdv", "caixa novo"));
        var pdvWindows = Pacote($"gerentall-pdv-{versaoApp}-windows-x64.zip", ("pdv/gerentall_pdv.exe", "caixa novo"));
        object Componente(string versao, (string Nome, string Sha, long Tamanho) p) =>
            new { versao, arquivo = p.Nome, sha256 = p.Sha, tamanho = p.Tamanho };
        var manifesto = new
        {
            windows = comWindows ? Componente("2.5.1", windows) : null,
            pdv = Componente(versaoApp, pdv),
            pdvWindows = comWindows ? Componente(versaoApp, pdvWindows) : null,
            versao = "2.5.1",
            publicadaEm = DateTimeOffset.UtcNow,
            notas = "Correções.",
            api = new { versao = versaoApi, arquivo = api.Nome, sha256 = api.Sha, tamanho = api.Tamanho },
            app = new { versao = versaoApp, arquivo = app.Nome, sha256 = app.Sha, tamanho = app.Tamanho },
            sistema = new { arquivo = sistema.Nome, sha256 = sistema.Sha, tamanho = sistema.Tamanho },
            // O zip para instalar do zero também vai no manifesto assinado; a API não usa, só tolera.
            zip = new { arquivo = "gerentall-2.5.1-linux-x64.zip", sha256 = new string('a', 64), tamanho = 1L },
        };
        var bytes = JsonSerializer.SerializeToUtf8Bytes(manifesto);
        File.WriteAllBytes(Path.Combine(Origem, "manifesto.json"), bytes);
        File.WriteAllBytes(Path.Combine(Origem, "manifesto.json.sig"),
            _chave.SignData(bytes, HashAlgorithmName.SHA256, DSASignatureFormat.Rfc3279DerSequence));
    }

    private (string Nome, string Sha, long Tamanho) Pacote(string nome, params (string Caminho, string Conteudo)[] arquivos)
    {
        var caminho = Path.Combine(Origem, nome);
        using (var saida = File.Create(caminho))
        using (var gz = new GZipStream(saida, CompressionLevel.Fastest))
        using (var tar = new TarWriter(gz, TarEntryFormat.Pax))
            foreach (var (c, conteudo) in arquivos)
                tar.WriteEntry(new PaxTarEntry(TarEntryType.RegularFile, c)
                {
                    DataStream = new MemoryStream(Encoding.UTF8.GetBytes(conteudo)),
                });
        return (nome, Convert.ToHexStringLower(SHA256.HashData(File.ReadAllBytes(caminho))), new FileInfo(caminho).Length);
    }

    public ServicoDeAtualizacao Servico(string? chavePublica = null, bool noWindows = false)
    {
        var opcoes = new OpcoesDeAtualizacao
        {
            Origem = "Pasta", Pasta = Origem, PastaDeInstalacao = Instalacao, ChavePublica = chavePublica ?? ChavePublica,
            NoWindows = noWindows,
        };
        return new ServicoDeAtualizacao(new OrigemPasta(opcoes), opcoes, NullLogger<ServicoDeAtualizacao>.Instance);
    }

    public void Dispose()
    {
        _chave.Dispose();
        Directory.Delete(Origem, true);
        Directory.Delete(Instalacao, true);
    }
}

public class AtualizacaoTests
{
    [Theory]
    [InlineData("1.0.1", "1.0.0", true)]
    [InlineData("1.10.0", "1.9.0", true)]   // compara número, não texto
    [InlineData("1.0.0", "1.0.0", false)]
    [InlineData("0.9.0", "1.0.0", false)]
    [InlineData("abc", "1.0.0", false)]
    public void Compara_versoes(string publicada, string atual, bool maisNova) =>
        Assert.Equal(maisNova, ServicoDeAtualizacao.MaisNova(publicada, atual));

    [Fact]
    public async Task Acha_a_versao_nova_e_diz_o_que_muda()
    {
        using var v = new VersaoDeTeste();

        var a = await v.Servico().VerificarAsync("1.0.0", default);

        Assert.True(a.Disponivel);
        Assert.Equal("2.5.1", a.VersaoNova);
        Assert.True(a.AtualizaApi);   // a API dos testes é a 2.5.0
        Assert.True(a.AtualizaApp);
        Assert.True(a.Instalado);
        Assert.Equal("Correções.", a.Notas);
    }

    [Fact]
    public async Task So_o_programa_mudou()
    {
        using var v = new VersaoDeTeste(versaoApi: "2.5.0");

        var a = await v.Servico().VerificarAsync("1.0.0", default);

        Assert.False(a.AtualizaApi);
        Assert.True(a.AtualizaApp);
    }

    [Fact]
    public async Task Manifesto_alterado_ou_de_outra_chave_e_recusado()
    {
        using var v = new VersaoDeTeste();
        var manifesto = Path.Combine(v.Origem, "manifesto.json");

        using var outra = ECDsa.Create(ECCurve.NamedCurves.nistP256);
        await Assert.ThrowsAsync<ServicoIndisponivelException>(
            () => v.Servico(outra.ExportSubjectPublicKeyInfoPem()).VerificarAsync("1.0.0", default));

        var original = File.ReadAllText(manifesto);
        File.WriteAllText(manifesto, original.Replace("\"versao\":\"2.5.1\"", "\"versao\":\"9.9.9\""));
        Assert.NotEqual(original, File.ReadAllText(manifesto));
        var erro = await Assert.ThrowsAsync<ServicoIndisponivelException>(() => v.Servico().VerificarAsync("1.0.0", default));
        Assert.Contains("assinatura válida", erro.Message);
    }

    [Fact]
    public async Task Sem_versao_publicada()
    {
        using var v = new VersaoDeTeste();
        File.Delete(Path.Combine(v.Origem, "manifesto.json"));

        var a = await v.Servico().VerificarAsync("1.0.0", default);

        Assert.False(a.Disponivel);
        Assert.Equal("Nenhuma versão publicada ainda.", a.Mensagem);
    }

    [Fact]
    public async Task Preparar_baixa_confere_e_extrai_so_o_que_muda()
    {
        using var v = new VersaoDeTeste(versaoApp: "1.0.0");

        var p = await v.Servico().PrepararAsync("1.0.0", default);

        Assert.True(p.AtualizaApi);
        Assert.False(p.AtualizaApp);
        Assert.Equal("api nova", File.ReadAllText(Path.Combine(p.Pasta, "api", "GerentAll.Api.dll")));
        Assert.False(Directory.Exists(Path.Combine(p.Pasta, "app")));
        Assert.True(File.Exists(Path.Combine(p.Pasta, "sistema", "banco", "2026-12-01_teste.sql")));
        Assert.False(Directory.Exists(Path.Combine(p.Pasta, "download")));
        var plano = JsonDocument.Parse(File.ReadAllText(Path.Combine(p.Pasta, "plano.json"))).RootElement;
        Assert.True(plano.GetProperty("atualizaApi").GetBoolean());
        Assert.Equal(Path.Combine(v.Instalacao, "atualizador.sh"), p.Atualizador);
    }

    [Fact]
    public async Task No_Windows_prepara_o_zip_inteiro_com_o_manifesto_assinado()
    {
        using var v = new VersaoDeTeste(versaoApp: "1.0.0");

        var p = await v.Servico(noWindows: true).PrepararAsync("1.0.0", default);

        Assert.Equal(Path.Combine(v.Instalacao, "atualizador.ps1"), p.Atualizador);
        // O atualizador.ps1 confere de novo: recebe exatamente o que foi assinado, sem nada extraído.
        Assert.Equal(["gerentall-2.5.1-windows-x64.zip", "manifesto.json", "manifesto.json.sig"],
            Directory.GetFileSystemEntries(p.Pasta).Select(Path.GetFileName).Order());
        Assert.Equal(File.ReadAllBytes(Path.Combine(v.Origem, "manifesto.json")),
            File.ReadAllBytes(Path.Combine(p.Pasta, "manifesto.json")));
    }

    [Fact]
    public async Task No_Windows_versao_sem_pacote_do_Windows_nao_e_oferecida()
    {
        using var v = new VersaoDeTeste(comWindows: false);

        var a = await v.Servico(noWindows: true).VerificarAsync("1.0.0", default);

        Assert.False(a.Disponivel);
        Assert.Contains("ainda não tem pacote para Windows", a.Mensagem);
        await Assert.ThrowsAsync<ConflitoException>(() => v.Servico(noWindows: true).PrepararAsync("1.0.0", default));
    }

    [Theory]
    [InlineData(false, "gerentall-pdv-2.5.0-linux-x64.tar.gz")]
    [InlineData(true, "gerentall-pdv-2.5.0-windows-x64.zip")]
    public async Task O_PDV_recebe_o_pacote_do_sistema_dele(bool windows, string pacote)
    {
        using var v = new VersaoDeTeste(versaoApi: "2.5.0", versaoApp: "2.5.0");
        var servico = v.Servico();

        var info = await servico.VerificarPdvAsync("1.0.0", windows, default);
        var p = await servico.PrepararPdvAsync("1.0.0", windows, default);
        // Segunda vez: reaproveita o que já está conferido na pasta.
        await servico.PrepararPdvAsync("1.0.0", windows, default);

        Assert.True(info.Disponivel);
        Assert.Equal(["manifesto.json", "manifesto.json.sig", pacote], p.Arquivos);
        Assert.All(p.Arquivos, nome => Assert.True(File.Exists(servico.ArquivoDoPdv("2.5.0", windows, nome))));
    }

    [Theory]
    [InlineData("../../atualizador.sh")]
    [InlineData("..\\..\\atualizador.sh")]
    [InlineData("..")]
    [InlineData("nao-existe")]
    public async Task O_PDV_nao_le_arquivo_fora_da_pasta_preparada(string nome)
    {
        using var v = new VersaoDeTeste(versaoApi: "2.5.0", versaoApp: "2.5.0");
        var servico = v.Servico();
        await servico.PrepararPdvAsync("1.0.0", false, default);

        Assert.Null(servico.ArquivoDoPdv("2.5.0", false, nome));
        Assert.Null(servico.ArquivoDoPdv("..", false, "atualizador.sh"));
    }

    [Fact]
    public async Task O_PDV_nao_passa_na_frente_do_servidor()
    {
        using var v = new VersaoDeTeste(versaoApi: "9.9.9");

        var info = await v.Servico().VerificarPdvAsync("1.0.0", false, default);

        Assert.False(info.Disponivel);
        Assert.Contains("Atualize o servidor primeiro", info.Mensagem);
        await Assert.ThrowsAsync<ConflitoException>(() => v.Servico().PrepararPdvAsync("1.0.0", false, default));
    }

    [Fact]
    public async Task O_PDV_na_versao_nova_nao_tem_o_que_baixar()
    {
        using var v = new VersaoDeTeste(versaoApi: "2.5.0", versaoApp: "2.5.0");

        var info = await v.Servico().VerificarPdvAsync("2.5.0", false, default);

        Assert.False(info.Disponivel);
        Assert.Contains("mais nova", info.Mensagem);
    }

    [Fact]
    public async Task Downloads_de_versoes_antigas_sao_apagados_e_o_resto_fica()
    {
        using var v = new VersaoDeTeste(versaoApi: "2.5.0", versaoApp: "2.5.0");
        var atualizacao = Path.Combine(v.Instalacao, "atualizacao");
        foreach (var nome in new[] { "2.4.0", "pdv-linux-2.4.0", "outra-coisa" })
            Directory.CreateDirectory(Path.Combine(atualizacao, nome));
        File.WriteAllText(Path.Combine(atualizacao, "banco-antes-2.4.0.sql"), "-- backup");

        await v.Servico().PrepararAsync("1.0.0", default);
        await v.Servico().PrepararPdvAsync("1.0.0", false, default);

        Assert.Equal(["2.5.1", "banco-antes-2.4.0.sql", "outra-coisa", "pdv-linux-2.5.0"],
            Directory.GetFileSystemEntries(atualizacao).Select(Path.GetFileName).Order(StringComparer.Ordinal));
    }

    [Fact]
    public async Task Pacote_trocado_depois_de_assinado_e_recusado()
    {
        using var v = new VersaoDeTeste();
        var api = Directory.GetFiles(v.Origem, "gerentall-api-*").Single();
        File.AppendAllText(api, "lixo");

        var erro = await Assert.ThrowsAsync<ServicoIndisponivelException>(() => v.Servico().PrepararAsync("1.0.0", default));

        Assert.Contains("diferente do que a versão assinada diz", erro.Message);
    }

    [Fact]
    public async Task Pacote_que_tenta_gravar_fora_da_pasta_e_recusado()
    {
        using var v = new VersaoDeTeste(entradaMaliciosa: "../../fora.txt");

        await Assert.ThrowsAsync<ServicoIndisponivelException>(() => v.Servico().PrepararAsync("1.0.0", default));

        Assert.False(File.Exists(Path.Combine(v.Instalacao, "fora.txt")));
    }

    [Fact]
    public async Task Sem_instalacao_nao_prepara()
    {
        using var v = new VersaoDeTeste(instalado: false);

        var a = await v.Servico().VerificarAsync("1.0.0", default);
        Assert.False(a.Instalado);
        Assert.Contains("só funciona no GerentAll instalado", a.Mensagem);
        await Assert.ThrowsAsync<ConflitoException>(() => v.Servico().PrepararAsync("1.0.0", default));
    }

    [Fact]
    public void A_chave_publica_vem_junto_com_a_api()
    {
        using var recurso = typeof(ServicoDeAtualizacao).Assembly
            .GetManifestResourceStream("GerentAll.Api.Atualizacao.chave-publica.pem");
        Assert.NotNull(recurso);
        using var chave = ECDsa.Create();
        chave.ImportFromPem(new StreamReader(recurso).ReadToEnd());
        Assert.Equal(256, chave.KeySize);
    }
}
