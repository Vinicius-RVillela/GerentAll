using Mercadinho.Application.Autenticacao;
using Mercadinho.Application.Categorias;
using Mercadinho.Application.Clientes;
using Mercadinho.Application.Compras;
using Mercadinho.Application.Estoque;
using Mercadinho.Application.Financeiro;
using Mercadinho.Application.Fornecedores;
using Mercadinho.Application.Lojas;
using Mercadinho.Application.Notas;
using Mercadinho.Application.Produtos;
using Mercadinho.Application.Relatorios;
using Mercadinho.Application.Vendas;
using Mercadinho.Infrastructure.Email;
using Mercadinho.Infrastructure.Persistence;
using Mercadinho.Infrastructure.Persistence.Repositorios;
using Mercadinho.Infrastructure.Seguranca;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;

namespace Mercadinho.Infrastructure;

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
        services.AddDbContext<AppDbContext>(options => options.UseMySQL(conexao.ConnectionString));

        services.AddScoped<IFornecedorRepositorio, FornecedorRepositorio>();
        services.AddScoped<IClienteRepositorio, ClienteRepositorio>();
        services.AddScoped<ICategoriaRepositorio, CategoriaRepositorio>();
        services.AddScoped<ILojaRepositorio, LojaRepositorio>();
        services.AddScoped<IProdutoRepositorio, ProdutoRepositorio>();
        services.AddScoped<IEstoqueRepositorio, EstoqueRepositorio>();
        services.AddScoped<IPdvRepositorio, PdvRepositorio>();
        services.AddScoped<INotaRepositorio, NotaRepositorio>();
        services.AddScoped<IContaAPagarRepositorio, ContaAPagarRepositorio>();
        services.AddScoped<IDevolucaoRepositorio, DevolucaoRepositorio>();
        services.AddScoped<IPedidoDeCompraRepositorio, PedidoDeCompraRepositorio>();
        services.AddScoped<IRelatorioRepositorio, RelatorioRepositorio>();
        services.AddScoped<IUsuarioRepositorio, UsuarioRepositorio>();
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
