using System.Net.Http.Headers;
using Mercadinho.Application.Autenticacao;
using Mercadinho.Domain.Entities;
using Mercadinho.Domain.Enums;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.Extensions.DependencyInjection;

namespace Mercadinho.Api.Tests;

/// <summary>
/// Sobe a API em memória para os testes. Como o repositório não guarda nenhuma
/// conexão com o banco, aqui entra uma de mentira (sem senha): os testes de
/// /health/live não chegam a abrir conexão com o MariaDB.
/// O ambiente "Testing" não lê o user-secrets nem cria o administrador inicial.
/// </summary>
public class ApiFactory : WebApplicationFactory<Program>
{
    protected override void ConfigureWebHost(IWebHostBuilder builder)
    {
        builder.UseEnvironment("Testing");
        builder.UseSetting("ConnectionStrings:Default",
            "Server=localhost;Port=3306;Database=gerentall_teste;Uid=teste");
        builder.UseSetting("Jwt:Chave", "chave-so-para-os-testes-0123456789-abcdef");
        builder.UseSetting("Email:Provedor", "Arquivo");
        // Sem as raízes da ICP-Brasil: o resultado não depende do que está instalado na máquina.
        builder.UseSetting("Nfe:CertificadosIcpBrasil", Path.Combine(Path.GetTempPath(), "gerentall-sem-icp"));
    }

    /// <summary>Cabeçalho Authorization com um token válido de um Admin de mentira.</summary>
    public static AuthenticationHeaderValue CabecalhoDeAdmin(IServiceProvider servicos)
    {
        var admin = new Usuario("Admin de teste", "admin@teste.local", "hash-qualquer", Perfil.Admin);
        var token = servicos.GetRequiredService<IGeradorDeToken>().Gerar(admin);
        return new AuthenticationHeaderValue("Bearer", token.Token);
    }
}
