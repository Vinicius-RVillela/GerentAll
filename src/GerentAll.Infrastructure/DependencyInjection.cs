using GerentAll.Application.Autenticacao;
using GerentAll.Application.Categorias;
using GerentAll.Application.Clientes;
using GerentAll.Application.Compras;
using GerentAll.Application.Empresa;
using GerentAll.Application.Estoque;
using GerentAll.Application.Financeiro;
using GerentAll.Application.Fornecedores;
using GerentAll.Application.Lojas;
using GerentAll.Application.Notas;
using GerentAll.Application.Produtos;
using GerentAll.Application.Relatorios;
using GerentAll.Application.Unidades;
using GerentAll.Application.Vendas;
using GerentAll.Infrastructure.Email;
using GerentAll.Infrastructure.Persistence;
using GerentAll.Infrastructure.Persistence.Repositorios;
using GerentAll.Infrastructure.Seguranca;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;

namespace GerentAll.Infrastructure;

public static class DependencyInjection
{
    /// <summary>Registra banco de dados e serviços de infraestrutura.</summary>
    public static IServiceCollection AddInfrastructure(
        this IServiceCollection services, string connectionString, OpcoesEmail email,
        bool desenvolvimento)
    {
        // MariaDB/MySQL pelo provedor oficial da Oracle (MySql.EntityFrameworkCore).
        // Variáveis do MySQL (@usuario_id) no SQL precisam desta opção no MySql.Data.
        var conexao = new MySql.Data.MySqlClient.MySqlConnectionStringBuilder(connectionString) { AllowUserVariables = true };
        services.AddDbContext<AppDbContext>(options => options.UseMySQL(conexao.ConnectionString).AddInterceptors(new Persistence.ConexaoComQuem()));

        services.AddScoped<IFornecedorRepositorio, FornecedorRepositorio>();
        services.AddScoped<IClienteRepositorio, ClienteRepositorio>();
        services.AddScoped<ICategoriaRepositorio, CategoriaRepositorio>();
        services.AddScoped<ILojaRepositorio, LojaRepositorio>();
        services.AddScoped<IModuloRepositorio, ModuloRepositorio>();
        services.AddScoped<IUnidadeRepositorio, UnidadeRepositorio>();
        services.AddScoped<IProdutoRepositorio, ProdutoRepositorio>();
        services.AddScoped<IEstoqueRepositorio, EstoqueRepositorio>();
        services.AddScoped<IPdvRepositorio, PdvRepositorio>();
        services.AddScoped<INotaRepositorio, NotaRepositorio>();
        services.AddScoped<IContaAPagarRepositorio, ContaAPagarRepositorio>();
        services.AddScoped<IContaAReceberRepositorio, ContaAReceberRepositorio>();
        services.AddScoped<IDevolucaoRepositorio, DevolucaoRepositorio>();
        services.AddScoped<IPedidoDeCompraRepositorio, PedidoDeCompraRepositorio>();
        services.AddScoped<IRelatorioRepositorio, RelatorioRepositorio>();
        services.AddScoped<IResultadoRepositorio, ResultadoRepositorio>();
        services.AddScoped<IExtratoRepositorio, ExtratoRepositorio>();
        services.AddScoped<IInventarioRepositorio, InventarioRepositorio>();
        services.AddScoped<Application.Nfce.INfceRepositorio, NfceRepositorio>();
        services.AddScoped<Application.Terminais.ICaixaRepositorio, CaixaRepositorio>();
        services.AddScoped<ICondicaoDaFormaRepositorio, CondicaoDaFormaRepositorio>();
        services.AddScoped<IUsuarioRepositorio, UsuarioRepositorio>();
        services.AddScoped<Application.Auditoria.IAuditoriaRepositorio, AuditoriaRepositorio>();
        services.AddScoped<Application.Terminais.ITerminalRepositorio, TerminalRepositorio>();
        services.AddScoped<Application.Contingencia.IContingenciaRepositorio, ContingenciaRepositorio>();
        services.AddSingleton<IHasherDeSenha, HasherPbkdf2>();

        // Falha ao subir se o e-mail não estiver configurado fora do desenvolvimento.
        if (email.Escolher(desenvolvimento) == ProvedorDeEmail.Smtp)
            services.AddSingleton<ITransporteDeEmail>(new TransporteSmtp(email));
        else
            services.AddSingleton<ITransporteDeEmail, TransporteEmArquivo>();

        services.AddSingleton<FilaDeEmail>();
        services.AddSingleton<IEnviadorDeEmail>(s => s.GetRequiredService<FilaDeEmail>());
        services.AddHostedService<ProcessadorDaFilaDeEmail>();

        return services;
    }
}
