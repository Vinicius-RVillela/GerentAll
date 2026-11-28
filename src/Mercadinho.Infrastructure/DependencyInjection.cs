using Mercadinho.Application.Autenticacao;
using Mercadinho.Application.Categorias;
using Mercadinho.Application.Fornecedores;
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
        this IServiceCollection services, string connectionString, OpcoesEmail email)
    {
        // MariaDB/MySQL pelo provedor oficial da Oracle (MySql.EntityFrameworkCore).
        services.AddDbContext<AppDbContext>(options => options.UseMySQL(connectionString));

        services.AddScoped<IFornecedorRepositorio, FornecedorRepositorio>();
        services.AddScoped<ICategoriaRepositorio, CategoriaRepositorio>();
        services.AddScoped<IUsuarioRepositorio, UsuarioRepositorio>();
        services.AddSingleton<IHasherDeSenha, HasherPbkdf2>();

        if (email.SmtpConfigurado)
            services.AddSingleton<IEnviadorDeEmail>(new EnviadorSmtp(email));
        else
            services.AddSingleton<IEnviadorDeEmail, EnviadorEmArquivo>();

        return services;
    }
}
