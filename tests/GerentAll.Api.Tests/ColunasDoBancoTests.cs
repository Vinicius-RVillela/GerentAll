using System.Text.RegularExpressions;
using GerentAll.Domain.Entities;
using GerentAll.Domain.Vendas;
using GerentAll.Infrastructure.Persistence;
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata;

namespace GerentAll.Api.Tests;

/// <summary>
/// Confere que toda coluna que o EF usa em produto, loja_config e nas tabelas do PDV existe no
/// 01_estrutura.sql. Pega coluna esquecida no SQL antes de dar erro no banco.
/// Só monta o modelo: não abre conexão com o banco.
/// </summary>
public partial class ColunasDoBancoTests
{
    private static IModel Modelo()
    {
        var opcoes = new DbContextOptionsBuilder<AppDbContext>()
            .UseMySQL("Server=localhost;Database=gerentall_teste;Uid=teste")
            .Options;
        using var contexto = new AppDbContext(opcoes);
        return contexto.Model;
    }

    private static string Estrutura()
    {
        var pasta = new DirectoryInfo(AppContext.BaseDirectory);
        while (pasta is not null && !File.Exists(Path.Combine(pasta.FullName, "database", "mariadb", "01_estrutura.sql")))
            pasta = pasta.Parent;
        Assert.NotNull(pasta);
        return File.ReadAllText(Path.Combine(pasta.FullName, "database", "mariadb", "01_estrutura.sql"));
    }

    private static HashSet<string> ColunasNoSql(string tabela)
    {
        var sql = Estrutura();
        var inicio = sql.IndexOf($"CREATE TABLE {tabela} (", StringComparison.Ordinal);
        Assert.True(inicio >= 0, $"Tabela {tabela} não está no 01_estrutura.sql.");
        var fim = sql.IndexOf(") ENGINE", inicio, StringComparison.Ordinal);
        return Coluna().Matches(sql[inicio..fim]).Select(m => m.Groups[1].Value).ToHashSet(StringComparer.OrdinalIgnoreCase);
    }

    private static IEnumerable<string> ColunasNoEf(Type entidade)
    {
        var tipo = Modelo().FindEntityType(entidade)!;
        return tipo.GetProperties().Select(p => p.GetColumnName())
            .Concat(tipo.GetComplexProperties().SelectMany(c => c.ComplexType.GetProperties().Select(p => p.GetColumnName())));
    }

    [Theory]
    [InlineData(typeof(Produto), "produto")]
    [InlineData(typeof(Loja), "loja_config")]
    [InlineData(typeof(GerentAll.Domain.Empresa.ModuloDaEmpresa), "modulo")]
    [InlineData(typeof(SessaoDeCaixa), "sessao_caixa")]
    [InlineData(typeof(SangriaDeCaixa), "sangria_caixa")]
    [InlineData(typeof(SuprimentoDeCaixa), "suprimento_caixa")]
    [InlineData(typeof(RelatorioDeFechamento), "relatorio_fechamento")]
    [InlineData(typeof(GerentAll.Domain.Auditoria.RegistroDeAuditoria), "auditoria")]
    [InlineData(typeof(TerminalDoPdv), "terminal_pdv")]
    [InlineData(typeof(CondicaoDaForma), "condicao_forma_pagamento")]
    [InlineData(typeof(Venda), "venda")]
    [InlineData(typeof(ItemDaVenda), "venda_item")]
    [InlineData(typeof(PagamentoDaVenda), "pagamento")]
    [InlineData(typeof(GerentAll.Domain.Fiscal.DocumentoFiscal), "documento_fiscal")]
    public void Toda_coluna_do_ef_existe_na_tabela(Type entidade, string tabela)
    {
        var noSql = ColunasNoSql(tabela);
        var faltando = ColunasNoEf(entidade).Where(c => !noSql.Contains(c)).ToList();

        Assert.True(faltando.Count == 0, $"Faltam no {tabela} do 01_estrutura.sql: {string.Join(", ", faltando)}");
    }

    [Fact]
    public void Dados_fiscais_do_produto_tem_as_colunas_novas()
    {
        var colunas = ColunasNoEf(typeof(Produto)).ToHashSet();

        Assert.Superset(new HashSet<string> { "ncm", "cest", "origem", "tributacao_icms", "aliquota_icms", "tributacao_pis_cofins" }, colunas);
    }

    // Linha de coluna: começa com o nome (minúsculas e _) seguido do tipo.
    [GeneratedRegex(@"^\s{4}([a-z_]+)\s+(?:UUID|CHAR|VARCHAR|INT|BIGINT|SMALLINT|TINYINT|DECIMAL|BOOLEAN|DATETIME|DATE|ENUM|LONGTEXT|MEDIUMTEXT|TEXT)", RegexOptions.Multiline)]
    private static partial Regex Coluna();
}
