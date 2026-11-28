using Mercadinho.Domain.Entities;
using Mercadinho.Infrastructure.Persistence;
using Microsoft.EntityFrameworkCore;

namespace Mercadinho.Api.Tests;

/// <summary>
/// Confere o mapeamento do EF contra a tabela fornecedor do 01_estrutura.sql.
/// Só monta o modelo: não abre conexão com o banco.
/// </summary>
public class FornecedorMapeamentoTests
{
    private static Microsoft.EntityFrameworkCore.Metadata.IEntityType Fornecedor()
    {
        var opcoes = new DbContextOptionsBuilder<AppDbContext>()
            .UseMySQL("Server=localhost;Database=gerentall_teste;Uid=teste")
            .Options;

        using var contexto = new AppDbContext(opcoes);
        return contexto.Model.FindEntityType(typeof(Fornecedor))!;
    }

    [Theory]
    [InlineData(nameof(Domain.Entities.Fornecedor.Cnpj))]   // pessoa física não tem
    [InlineData(nameof(Domain.Entities.Fornecedor.Cpf))]
    [InlineData(nameof(Domain.Entities.Fornecedor.NomeFantasia))]
    [InlineData(nameof(Domain.Entities.Fornecedor.Telefone))]
    [InlineData(nameof(Domain.Entities.Fornecedor.Email))]
    public void Campos_opcionais_aceitam_null(string propriedade)
    {
        Assert.True(Fornecedor().FindProperty(propriedade)!.IsNullable);
    }

    [Theory]
    [InlineData(nameof(Domain.Entities.Fornecedor.Tipo))]
    [InlineData(nameof(Domain.Entities.Fornecedor.RazaoSocial))]
    public void Campos_obrigatorios_nao_aceitam_null(string propriedade)
    {
        Assert.False(Fornecedor().FindProperty(propriedade)!.IsNullable);
    }

    [Fact]
    public void Dados_fiscais_ficam_em_colunas_da_propria_tabela()
    {
        var fiscal = Fornecedor().FindComplexProperty(nameof(Domain.Entities.Fornecedor.Fiscal))!.ComplexType;
        var colunas = fiscal.GetProperties().Select(p => p.GetColumnName()).ToHashSet();

        Assert.Contains("contribuinte_icms", colunas);
        Assert.Contains("codigo_servico", colunas);
        Assert.Contains("retem_inss", colunas);
        Assert.Equal(15, colunas.Count);
    }

    [Fact]
    public void Codigos_vem_do_auto_increment_e_produto_aponta_para_o_fornecedor()
    {
        var opcoes = new DbContextOptionsBuilder<AppDbContext>()
            .UseMySQL("Server=localhost;Database=gerentall_teste;Uid=teste")
            .Options;
        using var contexto = new AppDbContext(opcoes);
        var produto = contexto.Model.FindEntityType(typeof(Produto))!;

        Assert.Equal(Microsoft.EntityFrameworkCore.Metadata.ValueGenerated.OnAdd,
            Fornecedor().FindProperty("Codigo")!.ValueGenerated);
        Assert.Equal("codigo", produto.FindProperty("Codigo")!.GetColumnName());
        Assert.Equal("unidade_id", produto.FindProperty("Unidade")!.GetColumnName());
        var fk = Assert.Single(produto.GetForeignKeys(), f => f.PrincipalEntityType.ClrType == typeof(Domain.Entities.Fornecedor));
        Assert.Equal("fornecedor_id", fk.Properties.Single().GetColumnName());
    }
}
