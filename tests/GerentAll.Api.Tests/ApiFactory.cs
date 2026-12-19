using System.Net.Http.Headers;
using GerentAll.Application.Autenticacao;
using GerentAll.Application.Empresa;
using GerentAll.Api.Tests.Empresa;
using GerentAll.Domain.Entities;
using GerentAll.Domain.Enums;
using GerentAll.Api.Tests.Autenticacao;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.AspNetCore.TestHost;
using Microsoft.Extensions.DependencyInjection;

namespace GerentAll.Api.Tests;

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
        // Os testes do caixa não registram terminal; os de terminal ligam isto de novo.
        builder.UseSetting("Pdv:ExigirTerminal", "false");
        // Sem as raízes da ICP-Brasil: o resultado não depende do que está instalado na máquina.
        builder.UseSetting("Nfe:CertificadosIcpBrasil", Path.Combine(Path.GetTempPath(), "gerentall-sem-icp"));
        // Cada requisição confere o carimbo do token no cadastro de usuários:
        // os usuários de mentira dos testes ficam aqui.
        builder.ConfigureTestServices(s =>
        {
            s.AddSingleton<IUsuarioRepositorio, UsuarioRepositorioEmMemoria>();
            // Módulos: sem banco nos testes; vazio = tudo ligado.
            s.AddSingleton<IModuloRepositorio, ModuloRepositorioEmMemoria>();
            // Contas a receber (fiado): sem banco nos testes; cada teste que precisa troca pela sua.
            s.AddSingleton<Application.Financeiro.IContaAReceberRepositorio, Financeiro.ContaAReceberRepositorioEmMemoria>();
            // Auditoria: sem banco nos testes; cada fábrica tem a sua.
            s.AddSingleton<Application.Auditoria.IAuditoriaRepositorio, Auditoria.AuditoriaRepositorioEmMemoria>();
            s.AddSingleton<Application.Terminais.ITerminalRepositorio, Terminais.TerminalRepositorioEmMemoria>();
            s.AddSingleton<Application.Contingencia.IContingenciaRepositorio, Contingencia.ContingenciaRepositorioEmMemoria>();
            // Inventário: sem banco nos testes.
            s.AddSingleton<Application.Estoque.IInventarioRepositorio, Estoque.InventarioRepositorioEmMemoria>();
            // Caixas: sem banco nos testes; começa com o Caixa 1.
            s.AddSingleton<Application.Terminais.ICaixaRepositorio, Terminais.CaixaRepositorioEmMemoria>();
            // NFC-e: sem banco nos testes.
            s.AddSingleton<Application.Nfce.INfceRepositorio, Nfce.NfceRepositorioEmMemoria>();
        });
    }

    /// <summary>Cabeçalho Authorization com um token válido de um Admin de mentira.</summary>
    public static AuthenticationHeaderValue CabecalhoDeAdmin(IServiceProvider servicos) =>
        Cabecalho(servicos, new Usuario("Admin de teste", "admin@teste.local", "hash-qualquer", Perfil.Admin));

    /// <summary>Cadastra o usuário no repositório de mentira e devolve o cabeçalho com o token dele.</summary>
    public static AuthenticationHeaderValue Cabecalho(IServiceProvider servicos, Usuario usuario)
    {
        if (servicos.GetRequiredService<IUsuarioRepositorio>() is UsuarioRepositorioEmMemoria repositorio)
            repositorio.Adicionar(usuario);
        var token = servicos.GetRequiredService<IGeradorDeToken>().Gerar(usuario);
        return new AuthenticationHeaderValue("Bearer", token.Token);
    }
}
