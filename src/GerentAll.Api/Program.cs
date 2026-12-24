using GerentAll.Api;
using GerentAll.Api.Atualizacao;
using GerentAll.Api.Autenticacao;
using GerentAll.Api.Rede;
using GerentAll.Application.Auditoria;
using GerentAll.Application.Autenticacao;
using GerentAll.Application.Comum;
using GerentAll.Application.Terminais;
using GerentAll.Application.Empresa;
using GerentAll.Application.Categorias;
using GerentAll.Application.Clientes;
using GerentAll.Api.Banco;
using GerentAll.Application.Compras;
using GerentAll.Application.Estoque;
using GerentAll.Application.Financeiro;
using GerentAll.Application.Fornecedores;
using GerentAll.Application.Lojas;
using GerentAll.Application.Notas;
using GerentAll.Application.Produtos;
using GerentAll.Application.Relatorios;
using GerentAll.Application.Unidades;
using GerentAll.Application.Usuarios;
using GerentAll.Application.Vendas;
using GerentAll.Infrastructure;
using GerentAll.Infrastructure.Email;
using GerentAll.Infrastructure.Notas;
using GerentAll.Infrastructure.Persistence;
using GerentAll.Infrastructure.Receita;
using GerentAll.Infrastructure.Seguranca;
using Microsoft.AspNetCore.Authentication.JwtBearer;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Diagnostics.HealthChecks;
using Microsoft.IdentityModel.Tokens;

var builder = WebApplication.CreateBuilder(args);

// Windows: a API roda como serviço (no Linux e fora do serviço isto não faz nada) e lê os segredos de
// <GERENTALL_CONFIG>\api.json, que só o serviço e os administradores abrem. No Linux os segredos vêm do
// api.env, pelas variáveis de ambiente, e esse arquivo não existe.
builder.Host.UseWindowsService();
// Fonte do Visualizador de Eventos (o instalador a registra); sem isto o nome seria o do programa.
if (OperatingSystem.IsWindows())
    builder.Services.Configure<Microsoft.Extensions.Logging.EventLog.EventLogSettings>(o => o.SourceName = "GerentAllApi");
if (Environment.GetEnvironmentVariable("GERENTALL_CONFIG") is { Length: > 0 } pastaDaConfiguracao
    && File.Exists(Path.Combine(pastaDaConfiguracao, "api.json")))
    builder.Configuration.AddJsonFile(Path.Combine(pastaDaConfiguracao, "api.json"), optional: false, reloadOnChange: false);

// A conexão NÃO fica no appsettings.json (teria a senha dentro do Git).
// Desenvolvimento: dotnet user-secrets (veja o README). Docker: variável ConnectionStrings__Default.
var connectionString = builder.Configuration.GetConnectionString("Default")
    ?? throw new InvalidOperationException(
        "ConnectionStrings:Default não configurada. Em desenvolvimento, rode: " +
        "dotnet user-secrets set \"ConnectionStrings:Default\" \"Server=localhost;Port=3306;Database=gerentall;...\" --project src/GerentAll.Api " +
        "(veja o README). No Docker, ela vem do docker-compose.yml.");

var opcoesJwt = builder.Configuration.GetSection("Jwt").Get<OpcoesJwt>() ?? new OpcoesJwt();
var chaveJwt = opcoesJwt.ChaveDeAssinatura();   // falha cedo se a chave não estiver configurada
var opcoesEmail = builder.Configuration.GetSection("Email").Get<OpcoesEmail>() ?? new OpcoesEmail();

builder.Services.AddInfrastructure(connectionString, opcoesEmail, builder.Environment.IsDevelopment());
builder.Services.AddSingleton(TimeProvider.System);
// Registro de acesso (login digitado e IP) guardado só pelo prazo; os testes não têm banco.
if (!builder.Environment.IsEnvironment("Testing"))
{
    var diasDoRegistro = builder.Configuration.GetValue("Seguranca:DiasDoRegistroDeAcesso", LimpezaDoRegistroDeAcesso.DiasPadrao);
    builder.Services.AddHostedService(s => ActivatorUtilities.CreateInstance<LimpezaDoRegistroDeAcesso>(s, diasDoRegistro));
}
builder.Services.AddHttpContextAccessor();
builder.Services.AddScoped<IUsuarioAtual, UsuarioAtualHttp>();
builder.Services.AddSingleton(opcoesJwt);
builder.Services.AddSingleton<IGeradorDeToken, GeradorDeTokenJwt>();
builder.Services.AddSingleton<CodigosDeRedefinicao>();
builder.Services.AddScoped<AutenticacaoService>();
builder.Services.AddScoped<FornecedorService>();
builder.Services.AddScoped<ClienteService>();
builder.Services.AddScoped<ExtratoDoClienteService>();
builder.Services.AddScoped<CategoriaService>();
builder.Services.AddScoped<LojaService>();
builder.Services.AddSingleton<CacheDeModulos>();
builder.Services.AddScoped<ModulosAtivos>();
builder.Services.AddScoped<ModulosService>();
builder.Services.AddScoped<UnidadeService>();
// Unidades criadas pela empresa: carregadas ao subir e a cada 30 s (os testes não têm banco).
if (!builder.Environment.IsEnvironment("Testing"))
    builder.Services.AddHostedService<CarregadorDeUnidades>();
builder.Services.AddScoped<ProdutoService>();
builder.Services.AddScoped<EstoqueService>();
builder.Services.AddScoped<InventarioService>();
builder.Services.AddScoped<GerentAll.Application.Importacao.ImportacaoDeProdutosService>();
builder.Services.AddScoped<GerentAll.Application.Importacao.ImportacaoDeClientesService>();
builder.Services.AddScoped<CaixasService>();
// NFC-e: a fila e a prévia existem; a transmissão para a SEFAZ (paga) não. O certificado A1 só é lido
// do arquivo de configuração do servidor: Nfce:Certificado:Caminho e Nfce:Certificado:Senha.
builder.Services.AddScoped<GerentAll.Application.Nfce.NfceService>();
builder.Services.AddSingleton<GerentAll.Application.Nfce.ITransmissorFiscal, GerentAll.Application.Nfce.TransmissorNaoConfigurado>();
builder.Services.AddSingleton<GerentAll.Application.Nfce.ICertificadoFiscal>(s => new GerentAll.Infrastructure.Nfce.CertificadoFiscalDoServidor(
    builder.Configuration["Nfce:Certificado:Caminho"], builder.Configuration["Nfce:Certificado:Senha"], s.GetRequiredService<TimeProvider>()));
builder.Services.AddScoped<PdvService>();
builder.Services.AddSingleton<LeitorDoCelular>();
// A chave é a do JWT: a API reserva usa a mesma, então a autorização do gerente vale nas duas.
builder.Services.AddSingleton(s => new AutorizacoesDeDesconto(s.GetRequiredService<TimeProvider>(), chaveJwt.Key));
builder.Services.AddScoped<NotaFiscalService>();
builder.Services.AddScoped<ContaAPagarService>();
builder.Services.AddScoped<ContaAReceberService>();
builder.Services.AddScoped<IImpedimentoDeDesligar, ImpedimentoDeDesligarOFiado>();
builder.Services.AddScoped<DevolucaoService>();
builder.Services.AddScoped<PedidoDeCompraService>();
builder.Services.AddScoped<RelatorioService>();
builder.Services.AddScoped<ResultadoService>();
builder.Services.AddScoped<CondicoesDasFormas>();
builder.Services.AddScoped<PainelService>();
builder.Services.AddScoped<DesperdicioService>();
builder.Services.AddScoped<ComprasService>();
builder.Services.AddScoped<UsuarioService>();
builder.Services.AddScoped<AuditoriaService>();
builder.Services.AddScoped<TerminaisService>();
// Contingência (fase 6b): a reserva com banco próprio e a conferência na principal.
var reserva = builder.Configuration.GetSection("Reserva").Get<GerentAll.Api.Reserva.OpcoesDaReserva>() ?? new();
builder.Services.AddSingleton(reserva);
builder.Services.AddSingleton<GerentAll.Application.Contingencia.IModoDaApi>(reserva);
builder.Services.AddSingleton<GerentAll.Application.Contingencia.EstadoDaContingencia>();
builder.Services.AddScoped<GerentAll.Application.Contingencia.ContingenciaService>();
builder.Services.AddScoped<GerentAll.Application.Contingencia.ConferidorDaContingencia>();
builder.Services.AddScoped<ITerminalAtual, TerminalAtualHttp>();
builder.Services.AddSingleton(builder.Configuration.GetSection("Pdv").Get<OpcoesDoPdv>() ?? new OpcoesDoPdv());
// Certificados da ICP-Brasil para conferir a assinatura da NF-e (veja o README).
var pastaIcpBrasil = builder.Configuration["Nfe:CertificadosIcpBrasil"]
    ?? Path.Combine(builder.Environment.ContentRootPath, "certificados-icp-brasil");
var opcoesAtualizacao = builder.Configuration.GetSection("Atualizacao").Get<OpcoesDeAtualizacao>() ?? new OpcoesDeAtualizacao();
opcoesAtualizacao.PastaDeInstalacao ??= Environment.GetEnvironmentVariable("GERENTALL_BASE");
builder.Services.AddSingleton(opcoesAtualizacao);
if (opcoesAtualizacao.Origem.Equals("Pasta", StringComparison.OrdinalIgnoreCase))
    builder.Services.AddSingleton<IOrigemDasVersoes, OrigemPasta>();
else
    builder.Services.AddHttpClient<IOrigemDasVersoes, OrigemGitHub>(c =>
    {
        c.BaseAddress = new Uri("https://api.github.com/");
        c.Timeout = TimeSpan.FromMinutes(5);
        c.DefaultRequestHeaders.UserAgent.ParseAdd("GerentAll-Atualizador");
        c.DefaultRequestHeaders.Accept.ParseAdd("application/vnd.github+json");
    });
builder.Services.AddScoped<ServicoDeAtualizacao>();
ConfigurarRedeDaLoja(builder);
// Backup do banco (tela Banco de dados) e o backup automático de todo dia.
var opcoesBackup = (builder.Configuration.GetSection("Backup").Get<OpcoesDeBackup>() ?? new OpcoesDeBackup())
    .Completar(opcoesAtualizacao.PastaDeInstalacao);
builder.Services.AddSingleton(opcoesBackup);
builder.Services.AddSingleton<IComandosDoBanco, ComandosMariaDb>();
builder.Services.AddSingleton<ServicoDeBackup>();
if (!builder.Environment.IsEnvironment("Testing"))
{
    builder.Services.AddHostedService<BackupAutomatico>();
    builder.Services.AddHostedService<RotinasDaAuditoria>();
}
builder.Services.AddSingleton<IConferenciaDeAssinatura>(s => new ConferenciaDeAssinaturaXml(
    pastaIcpBrasil, s.GetRequiredService<ILogger<ConferenciaDeAssinaturaXml>>()));
builder.Services.AddHttpClient<IConsultaCnpj, ConsultaCnpjBrasilApi>(c =>
{
    c.BaseAddress = new Uri(ConsultaCnpjBrasilApi.Endereco);
    c.Timeout = TimeSpan.FromSeconds(10);
    c.DefaultRequestHeaders.UserAgent.ParseAdd("GerentAll/1.0");
});
builder.Services.AddControllers(o => o.Filters.Add<GerentAll.Api.Reserva.FiltroDaContingencia>());
// Erro inesperado (500) também sai em português, sem contar o que quebrou: o detalhe fica só no log.
builder.Services.AddProblemDetails(o => o.CustomizeProblemDetails = contexto =>
{
    if (contexto.ProblemDetails.Status != StatusCodes.Status500InternalServerError) return;
    contexto.ProblemDetails.Title = "Erro interno";
    contexto.ProblemDetails.Detail = "Algo deu errado no servidor. Tente de novo; se continuar, veja o log da API.";
});
builder.Services.AddExceptionHandler<TratadorDeErros>();
builder.Services.AddLimiteDeTentativas();
builder.Services.AddOpenApi(opcoes => opcoes.AddDocumentTransformer((documento, _, _) =>
{
    documento.Info.Title = "GerentAll API";
    documento.Info.Description = "Gestão de estoque, vendas e caixa para pequenas e médias empresas.";
    return Task.CompletedTask;
}));

builder.Services.AddAuthentication(JwtBearerDefaults.AuthenticationScheme)
    .AddJwtBearer(o =>
    {
        o.MapInboundClaims = false;
        o.TokenValidationParameters = new TokenValidationParameters
        {
            ValidIssuer = OpcoesJwt.Emissor,
            ValidAudience = OpcoesJwt.Publico,
            IssuerSigningKey = chaveJwt,
            ClockSkew = TimeSpan.FromMinutes(1),
            NameClaimType = "name",
            RoleClaimType = "perfil",
        };
        o.Events = new JwtBearerEvents { OnTokenValidated = ConferenciaDoCarimbo.AoValidarToken };
    });

// Toda rota exige login, a não ser que diga [AllowAnonymous].
// Assim uma rota nova já nasce protegida.
builder.Services.AddAuthorizationBuilder()
    .SetFallbackPolicy(new AuthorizationPolicyBuilder().RequireAuthenticatedUser().Build());

builder.Services.AddHealthChecks()
    .AddDbContextCheck<AppDbContext>("banco", tags: ["ready"]);

var app = builder.Build();

app.UseExceptionHandler();

if (app.Environment.IsDevelopment())
{
    app.MapOpenApi().AllowAnonymous();      // /openapi/v1.json
    app.UseSwaggerUI(o => o.SwaggerEndpoint("/openapi/v1.json", "GerentAll API v1"));
}

await CriarAdministradorInicial(app);

app.UseAuthentication();
app.UseOperadorSoNoPdv();
app.UseTerminalDoPdv();
GerentAll.Api.Reserva.PortaoDaReservaMiddleware.UsePortaoDaReserva(app);
app.UseRateLimiter();
app.UseAuthorization();

// /health/live: a API está de pé (não consulta o banco).
app.MapHealthChecks("/health/live", new HealthCheckOptions { Predicate = _ => false })
    .AllowAnonymous();
// /health/ready: a API consegue falar com o MariaDB.
app.MapHealthChecks("/health/ready", new HealthCheckOptions { Predicate = c => c.Tags.Contains("ready") })
    .AllowAnonymous();

app.MapControllers();

app.Run();

// Rede da loja (RedeDaLoja:Ativa): além dos endereços de sempre (ASPNETCORE_URLS,
// normalmente só este computador), a API atende em https://*:Porta para o
// celular coletor, com um certificado próprio que o celular fixa pelo QR code.
static void ConfigurarRedeDaLoja(WebApplicationBuilder builder)
{
    var opcoes = builder.Configuration.GetSection("RedeDaLoja").Get<OpcoesDaRedeDaLoja>() ?? new OpcoesDaRedeDaLoja();
    if (!opcoes.Ativa || builder.Environment.IsEnvironment("Testing"))
    {
        builder.Services.AddSingleton(RedeDaLoja.Desligada);
        return;
    }

    using var fabricaDeLog = LoggerFactory.Create(l => l.AddConsole());
    var certificado = CertificadoDaLoja.CarregarOuCriar(
        opcoes.PastaEfetiva(), TimeProvider.System, fabricaDeLog.CreateLogger("RedeDaLoja"));

    // Endereços passados em UseUrls não substituem os de ASPNETCORE_URLS: então
    // junta os dois. (Listen() no Kestrel faria o ASPNETCORE_URLS ser ignorado.)
    // Sem ASPNETCORE_URLS, vale ASPNETCORE_HTTP_PORTS (padrão das imagens Docker) ou o localhost:5000.
    var atuais = builder.WebHost.GetSetting(WebHostDefaults.ServerUrlsKey);
    if (string.IsNullOrWhiteSpace(atuais))
    {
        var portas = builder.WebHost.GetSetting(WebHostDefaults.HttpPortsKey);
        atuais = string.IsNullOrWhiteSpace(portas)
            ? "http://localhost:5000"
            : string.Join(';', portas.Split(';', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries)
                .Select(p => $"http://*:{p}"));
    }
    var enderecos = atuais
        .Split(';', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries)
        .Append($"https://*:{opcoes.Porta}")
        .Distinct()
        .ToArray();
    builder.WebHost.UseUrls(enderecos);
    builder.WebHost.ConfigureKestrel(k => k.ConfigureHttpsDefaults(h => h.ServerCertificate = certificado));

    builder.Services.AddSingleton(new RedeDaLoja(
        true, opcoes.Porta, CertificadoDaLoja.ImpressaoDigital(certificado), RedeDaLoja.InterfacesDaMaquina));
}

// Cria o primeiro Admin a partir da configuração AdminInicial:Nome, :Email
// e :Senha (user-secrets no desenvolvimento, variáveis de ambiente no servidor).
// Se ele já existe, nada muda: a senha trocada pelo app continua valendo.
// Sem essa configuração, não faz nada.
static async Task CriarAdministradorInicial(WebApplication app)
{
    var config = app.Configuration.GetSection("AdminInicial");
    string? nome = config["Nome"], email = config["Email"], senha = config["Senha"];
    if (string.IsNullOrWhiteSpace(nome) || string.IsNullOrWhiteSpace(email) || string.IsNullOrWhiteSpace(senha))
        return;

    try
    {
        using var escopo = app.Services.CreateScope();
        var servico = escopo.ServiceProvider.GetRequiredService<AutenticacaoService>();
        if (await servico.CriarAdministradorAsync(nome, email, senha, CancellationToken.None))
            app.Logger.LogInformation("Administrador inicial {Nome} criado.", nome);
    }
    catch (Exception e)
    {
        app.Logger.LogError(e, "Não deu para criar o administrador inicial.");
    }
}

// Permite que os testes de integração usem WebApplicationFactory<Program>.
public partial class Program;
