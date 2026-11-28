using Mercadinho.Application.Autenticacao;
using Mercadinho.Application.Categorias;
using Mercadinho.Application.Fornecedores;
using Mercadinho.Application.Lojas;
using Mercadinho.Application.Produtos;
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
        services.AddDbContext<AppDbContext>(options => options.UseMySQL(connectionString));

        services.AddScoped<IFornecedorRepositorio, FornecedorRepositorio>();
        services.AddScoped<ICategoriaRepositorio, CategoriaRepositorio>();
        services.AddScoped<ILojaRepositorio, LojaRepositorio>();
        services.AddScoped<IProdutoRepositorio, ProdutoRepositorio>();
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
