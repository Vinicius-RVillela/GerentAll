using System.IO.Compression;
using System.Net;
using System.Net.Http.Json;
using System.Text;
using GerentAll.Api.Atualizacao;
using GerentAll.Api.Banco;
using GerentAll.Application.Comum;
using GerentAll.Domain.Entities;
using GerentAll.Domain.Enums;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.AspNetCore.TestHost;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Logging.Abstractions;
using GerentAll.Domain.Auditoria;

namespace GerentAll.Api.Tests.Banco;

/// <summary>O MariaDB de mentira: devolve um dump pronto, sem rodar programa nenhum.</summary>
public class ComandosDeMentira : IComandosDoBanco
{
    public string? Motivo { get; set; }
    public List<string> Scripts { get; set; } = ["2026-11-28_fornecedor_fiscal.sql", "2026-12-01_venda_lancada_no_estoque.sql"];
    public bool DumpCompleto { get; set; } = true;
    public List<string> ProblemasNasTabelas { get; set; } = [];

    public string? Indisponivel() => Motivo;

    public Task<IReadOnlyList<string>> ScriptsAplicadosAsync(CancellationToken ct) =>
        Task.FromResult<IReadOnlyList<string>>([.. Scripts]);

    public async Task GerarDumpAsync(Stream destino, CancellationToken ct)
    {
        var sql = "-- MariaDB dump\nINSERT INTO categoria VALUES ('x','Bebidas');\n" +
                  (DumpCompleto ? "-- Dump completed on 2026-12-05 23:00:00\n" : "");
        await destino.WriteAsync(Encoding.UTF8.GetBytes(sql), ct);
    }

    public Task<(int Tabelas, IReadOnlyList<string> Problemas)> ConferirTabelasAsync(CancellationToken ct) =>
        Task.FromResult<(int, IReadOnlyList<string>)>((19, [.. ProblemasNasTabelas]));
}

public class RelogioDeTeste(DateTimeOffset agora) : TimeProvider
{
    public DateTimeOffset Agora { get; set; } = agora;
    public override DateTimeOffset GetUtcNow() => Agora.ToUniversalTime();
    public override TimeZoneInfo LocalTimeZone => TimeZoneInfo.Utc;
}

/// <summary>Uma "instalação" numa pasta temporária, com a pasta de backups dentro.</summary>
public sealed class InstalacaoDeTeste : IDisposable
{
    public string Base { get; } = Directory.CreateTempSubdirectory("gerentall-banco-").FullName;
    public ComandosDeMentira Comandos { get; } = new();
    public RelogioDeTeste Relogio { get; } = new(new DateTimeOffset(2026, 12, 5, 23, 0, 0, TimeSpan.Zero));
    public OpcoesDeBackup Opcoes { get; }
    public OpcoesDeAtualizacao Atualizacao { get; }
    public string Pasta => Opcoes.Pasta;

    public InstalacaoDeTeste(bool instalado = true)
    {
        if (instalado)
        {
            Directory.CreateDirectory(Path.Combine(Base, "api"));
            File.WriteAllText(Path.Combine(Base, "atualizador.sh"), "#!/bin/bash\n");
            File.WriteAllText(Path.Combine(Base, "api", "restaurador.sh"), "#!/bin/bash\n");
        }
        Atualizacao = new OpcoesDeAtualizacao { PastaDeInstalacao = instalado ? Base : null };
        Opcoes = new OpcoesDeBackup
        {
            Pasta = Path.Combine(Base, "backups"),
            Credenciais = Path.Combine(Base, "migracao.cnf"),
            GuardarManuais = 2,
        }.Completar(Atualizacao.PastaDeInstalacao);
    }

    public ServicoDeBackup Servico() =>
        new(Comandos, Opcoes, Atualizacao, Relogio, NullLogger<ServicoDeBackup>.Instance);

    public void Dispose() => Directory.Delete(Base, recursive: true);
}

public class BackupTests
{
    [Fact]
    public async Task Backup_grava_o_dump_compactado_e_o_json_so_para_o_dono()
    {
        using var inst = new InstalacaoDeTeste();

        var b = await inst.Servico().FazerAsync(TiposDeBackup.Manual, CancellationToken.None);

        Assert.Equal("gerentall-2026-12-05_230000-manual.sql.gz", b.Nome);
        Assert.True(b.Compativel);
        var arquivo = Path.Combine(inst.Pasta, b.Nome);
        await using (var gz = new GZipStream(File.OpenRead(arquivo), CompressionMode.Decompress))
        using (var leitor = new StreamReader(gz))
            Assert.Contains("INSERT INTO categoria", await leitor.ReadToEndAsync());
        Assert.True(File.Exists(Path.Combine(inst.Pasta, "gerentall-2026-12-05_230000-manual.json")));
        if (!OperatingSystem.IsWindows())
        {
            Assert.Equal(ServicoDeBackup.SoODono, File.GetUnixFileMode(arquivo));
            Assert.Equal(ServicoDeBackup.SoODono | UnixFileMode.UserExecute, File.GetUnixFileMode(inst.Pasta));
        }
    }

    [Fact]
    public async Task Dump_que_nao_chegou_ao_fim_nao_vira_backup()
    {
        using var inst = new InstalacaoDeTeste();
        inst.Comandos.DumpCompleto = false;

        await Assert.ThrowsAsync<ServicoIndisponivelException>(
            () => inst.Servico().FazerAsync(TiposDeBackup.Manual, CancellationToken.None));

        Assert.Empty(Directory.GetFiles(inst.Pasta));
    }

    [Fact]
    public async Task Sem_o_usuario_do_banco_o_backup_explica_o_motivo()
    {
        using var inst = new InstalacaoDeTeste();
        inst.Comandos.Motivo = "Falta o arquivo migracao.cnf.";

        var erro = await Assert.ThrowsAsync<ConflitoException>(
            () => inst.Servico().FazerAsync(TiposDeBackup.Manual, CancellationToken.None));
        Assert.Contains("migracao.cnf", erro.Message);

        var situacao = await inst.Servico().SituacaoAsync(CancellationToken.None);
        Assert.False(situacao.BackupDisponivel);
        Assert.False(situacao.RestauracaoDisponivel);
    }

    [Fact]
    public async Task Guarda_so_os_ultimos_de_cada_tipo()
    {
        using var inst = new InstalacaoDeTeste();   // GuardarManuais = 2
        var servico = inst.Servico();
        await servico.FazerAsync(TiposDeBackup.Automatico, CancellationToken.None);
        for (var i = 1; i <= 3; i++)
        {
            inst.Relogio.Agora = inst.Relogio.Agora.AddMinutes(1);
            await servico.FazerAsync(TiposDeBackup.Manual, CancellationToken.None);
        }

        var situacao = await servico.SituacaoAsync(CancellationToken.None);

        Assert.Equal(
            ["gerentall-2026-12-05_230300-manual.sql.gz", "gerentall-2026-12-05_230200-manual.sql.gz",
             "gerentall-2026-12-05_230000-automatico.sql.gz"],
            situacao.Backups.Select(b => b.Nome));
        Assert.Equal(6, Directory.GetFiles(inst.Pasta).Length);
    }

    [Fact]
    public async Task Verificacao_acha_backup_alterado_e_problema_nas_tabelas()
    {
        using var inst = new InstalacaoDeTeste();
        var servico = inst.Servico();
        var b = await servico.FazerAsync(TiposDeBackup.Manual, CancellationToken.None);

        var limpa = await servico.VerificarAsync(CancellationToken.None);
        Assert.True(limpa.TudoCerto, string.Join(" | ", limpa.Itens.Select(i => $"{i.Titulo}: {i.Detalhe}")));

        await File.AppendAllTextAsync(Path.Combine(inst.Pasta, b.Nome), "lixo");
        inst.Comandos.ProblemasNasTabelas = ["gerentall.produto: Table is marked as crashed"];
        var suja = await servico.VerificarAsync(CancellationToken.None);

        Assert.False(suja.TudoCerto);
        Assert.Equal("erro", suja.Itens.Single(i => i.Titulo == "Arquivos de backup").Situacao);
        Assert.Contains("crashed", suja.Itens.Single(i => i.Titulo == "Tabelas do banco").Detalhe);
    }

    [Fact]
    public async Task Verificacao_avisa_quando_nao_tem_backup_ou_ele_e_velho()
    {
        using var inst = new InstalacaoDeTeste();
        var servico = inst.Servico();

        var sem = await servico.VerificarAsync(CancellationToken.None);
        Assert.Equal("erro", sem.Itens.Single(i => i.Titulo == "Último backup").Situacao);

        await servico.FazerAsync(TiposDeBackup.Manual, CancellationToken.None);
        inst.Relogio.Agora = inst.Relogio.Agora.AddDays(3);
        var velho = await servico.VerificarAsync(CancellationToken.None);
        Assert.Equal("aviso", velho.Itens.Single(i => i.Titulo == "Último backup").Situacao);
    }

    [Fact]
    public async Task Restauracao_devolve_o_arquivo_e_o_restaurador_da_instalacao()
    {
        using var inst = new InstalacaoDeTeste();
        var servico = inst.Servico();
        var b = await servico.FazerAsync(TiposDeBackup.Manual, CancellationToken.None);

        var preparada = await servico.PrepararRestauracaoAsync(b.Nome, CancellationToken.None);

        Assert.Equal(Path.Combine(inst.Base, "backups", b.Nome), preparada.Arquivo);
        Assert.Equal(Path.Combine(inst.Base, "api", "restaurador.sh"), preparada.Restaurador);
    }

    [Fact]
    public async Task Restauracao_recusa_backup_de_outra_versao_do_banco()
    {
        using var inst = new InstalacaoDeTeste();
        var servico = inst.Servico();
        var b = await servico.FazerAsync(TiposDeBackup.Manual, CancellationToken.None);
        inst.Comandos.Scripts.Add("2026-12-10_coluna_nova.sql");   // o sistema foi atualizado depois do backup

        var erro = await Assert.ThrowsAsync<ConflitoException>(
            () => servico.PrepararRestauracaoAsync(b.Nome, CancellationToken.None));
        Assert.Contains("outra versão do banco", erro.Message);
        Assert.False((await servico.SituacaoAsync(CancellationToken.None)).Backups.Single().Compativel);
    }

    [Fact]
    public async Task Restauracao_recusa_backup_alterado()
    {
        using var inst = new InstalacaoDeTeste();
        var servico = inst.Servico();
        var b = await servico.FazerAsync(TiposDeBackup.Manual, CancellationToken.None);
        await File.WriteAllBytesAsync(Path.Combine(inst.Pasta, b.Nome), [1, 2, 3]);

        await Assert.ThrowsAsync<ConflitoException>(
            () => servico.PrepararRestauracaoAsync(b.Nome, CancellationToken.None));
    }

    [Fact]
    public async Task Rodando_pelo_codigo_fonte_nao_restaura()
    {
        using var inst = new InstalacaoDeTeste(instalado: false);
        var servico = inst.Servico();
        var b = await servico.FazerAsync(TiposDeBackup.Manual, CancellationToken.None);

        var erro = await Assert.ThrowsAsync<ConflitoException>(
            () => servico.PrepararRestauracaoAsync(b.Nome, CancellationToken.None));
        // No Windows a mensagem é outra: lá a restauração pela tela não existe nem na instalação.
        Assert.Contains(OperatingSystem.IsWindows() ? "No Windows" : "instalado", erro.Message);
    }

    [Theory]
    [InlineData("../migracao.cnf")]
    [InlineData("gerentall-2026-12-05_230000-manual.json")]
    [InlineData("/etc/passwd")]
    [InlineData("gerentall-2026-12-05_230000-manual.sql.gz/../../x")]
    public async Task So_aceita_nomes_de_backup_da_lista(string nome)
    {
        using var inst = new InstalacaoDeTeste();
        var servico = inst.Servico();
        await servico.FazerAsync(TiposDeBackup.Manual, CancellationToken.None);

        Assert.Throws<RecursoNaoEncontradoException>(() => servico.CaminhoParaBaixar(nome));
        await Assert.ThrowsAsync<RecursoNaoEncontradoException>(
            () => servico.PrepararRestauracaoAsync(nome, CancellationToken.None));
    }

    [Fact]
    public async Task Mostra_o_resultado_da_ultima_restauracao()
    {
        using var inst = new InstalacaoDeTeste();
        Directory.CreateDirectory(Path.Combine(inst.Base, "restauracao"));
        await File.WriteAllTextAsync(Path.Combine(inst.Base, "restauracao", "ultimo-resultado.json.lido"),
            """{"sucesso": false, "mensagem": "A API não subiu.", "backup": "x.sql.gz", "em": "2026-12-05T10:00:00-03:00"}""");

        var r = (await inst.Servico().SituacaoAsync(CancellationToken.None)).UltimaRestauracao;

        Assert.NotNull(r);
        Assert.False(r.Sucesso);
        Assert.Equal("A API não subiu.", r.Mensagem);
    }

    [Theory]
    [InlineData(null, "2026-12-05 10:00", true)]               // nunca fez: faz logo
    [InlineData("2026-12-04 23:00", "2026-12-05 10:00", false)] // o de ontem às 23h vale até hoje às 23h
    [InlineData("2026-12-04 23:00", "2026-12-05 23:05", true)]  // deu a hora de hoje
    [InlineData("2026-12-03 23:00", "2026-12-05 08:00", true)]  // computador desligado ontem às 23h
    [InlineData("2026-12-05 23:01", "2026-12-05 23:20", false)]
    public void Automatico_roda_uma_vez_por_dia_depois_da_hora(string? ultimo, string agora, bool precisa)
    {
        DateTime? u = ultimo is null ? null : DateTime.Parse(ultimo);
        Assert.Equal(precisa, BackupAutomatico.Precisa(u, DateTime.Parse(agora), 23));
    }

    [Theory]
    [InlineData(TiposDeBackup.Manual)]
    [InlineData(TiposDeBackup.Automatico)]
    [InlineData(TiposDeBackup.AntesDeConferir)]
    [InlineData(TiposDeBackup.AntesDeRestaurar)]
    public async Task Nome_do_backup_cabe_em_entidade_id_da_auditoria(string tipo)
    {
        using var inst = new InstalacaoDeTeste();

        var b = await inst.Servico().FazerAsync(tipo, CancellationToken.None);

        Assert.True(
            b.Nome.Length <= RegistroDeAuditoria.TamanhoMaximoEntidadeId,
            $"{b.Nome} tem {b.Nome.Length} caracteres; o limite é {RegistroDeAuditoria.TamanhoMaximoEntidadeId}.");
        Assert.DoesNotContain('|', b.Nome);
        // Todo backup feito tem que aparecer na lista (e poder ser baixado, restaurado e apagado pela idade).
        Assert.Contains((await inst.Servico().SituacaoAsync(CancellationToken.None)).Backups, x => x.Nome == b.Nome);
    }
}

/// <summary>As rotas: só o Admin, e só arquivos da lista.</summary>
public class BancoApiTests : IDisposable
{
    private readonly ApiFactory _factory = new();
    private readonly InstalacaoDeTeste _inst = new();
    private readonly WebApplicationFactory<Program> _app;

    public BancoApiTests()
    {
        _app = _factory.WithWebHostBuilder(b => b.ConfigureTestServices(s =>
        {
            s.AddSingleton<IComandosDoBanco>(_inst.Comandos);
            s.AddSingleton(_inst.Opcoes);
            s.AddSingleton(_inst.Atualizacao);
        }));
    }

    private HttpClient Cliente(Perfil perfil)
    {
        var c = _app.CreateClient();
        c.DefaultRequestHeaders.Authorization = perfil == Perfil.Admin
            ? ApiFactory.CabecalhoDeAdmin(_app.Services)
            : ApiFactory.Cabecalho(_app.Services, new Usuario($"{perfil}", $"{perfil}@teste.local".ToLowerInvariant(), "hash-qualquer", perfil));
        return c;
    }

    public void Dispose()
    {
        _factory.Dispose();
        _inst.Dispose();
    }

    [Theory]
    [InlineData(Perfil.Gerente)]
    [InlineData(Perfil.Operador)]
    public async Task So_o_admin_entra(Perfil perfil)
    {
        using var c = Cliente(perfil);
        Assert.Equal(HttpStatusCode.Forbidden, (await c.GetAsync("/api/banco")).StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden, (await c.PostAsync("/api/banco/backups", null)).StatusCode);
    }

    [Fact]
    public async Task Admin_faz_backup_lista_e_baixa()
    {
        using var c = Cliente(Perfil.Admin);

        var feito = await c.PostAsync("/api/banco/backups", null);
        Assert.Equal(HttpStatusCode.OK, feito.StatusCode);
        var backup = (await feito.Content.ReadFromJsonAsync<BackupDto>())!;

        var situacao = (await c.GetFromJsonAsync<SituacaoDoBancoDto>("/api/banco"))!;
        Assert.True(situacao.BackupDisponivel);
        Assert.Equal(backup.Nome, situacao.Backups.Single().Nome);

        var arquivo = await c.GetAsync($"/api/banco/backups/{backup.Nome}");
        Assert.Equal(HttpStatusCode.OK, arquivo.StatusCode);
        Assert.Equal("application/gzip", arquivo.Content.Headers.ContentType?.MediaType);
        Assert.Equal(new FileInfo(Path.Combine(_inst.Pasta, backup.Nome)).Length,
            (await arquivo.Content.ReadAsByteArrayAsync()).Length);
    }

    [Fact]
    public async Task Nome_fora_da_lista_da_404()
    {
        using var c = Cliente(Perfil.Admin);
        await File.WriteAllTextAsync(Path.Combine(_inst.Base, "migracao.cnf"), "[client]\npassword=segredo\n");

        Assert.Equal(HttpStatusCode.NotFound, (await c.GetAsync("/api/banco/backups/..%2Fmigracao.cnf")).StatusCode);
        var r = await c.PostAsJsonAsync("/api/banco/restauracao/preparar", new PrepararRestauracaoRequest("../migracao.cnf"));
        Assert.Equal(HttpStatusCode.NotFound, r.StatusCode);
    }
}
