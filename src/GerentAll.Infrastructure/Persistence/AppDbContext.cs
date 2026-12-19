using System.Data;
using GerentAll.Application.Comum;
using GerentAll.Domain.Clientes;
using GerentAll.Domain.Compras;
using GerentAll.Domain.Entities;
using GerentAll.Domain.Estoque;
using GerentAll.Domain.Financeiro;
using GerentAll.Domain.Notas;
using GerentAll.Domain.Vendas;
using Microsoft.EntityFrameworkCore;

namespace GerentAll.Infrastructure.Persistence;

/// <summary>
/// Contexto do Entity Framework. Antes de gravar, diz ao banco quem está
/// logado (@usuario_id), de onde (@origem) e o IP (@ip): os triggers do
/// histórico do produto e da auditoria usam isso.
/// </summary>
public class AppDbContext(DbContextOptions<AppDbContext> options, IUsuarioAtual? usuario = null) : DbContext(options)
{
    public DbSet<Fornecedor> Fornecedores => Set<Fornecedor>();
    public DbSet<Cliente> Clientes => Set<Cliente>();
    public DbSet<Categoria> Categorias => Set<Categoria>();
    public DbSet<Produto> Produtos => Set<Produto>();
    public DbSet<Lote> Lotes => Set<Lote>();
    public DbSet<NotaDeEntrada> Notas => Set<NotaDeEntrada>();
    public DbSet<MovimentacaoDeEstoque> Movimentacoes => Set<MovimentacaoDeEstoque>();
    public DbSet<DevolucaoDeCliente> DevolucoesDeCliente => Set<DevolucaoDeCliente>();
    public DbSet<Inventario> Inventarios => Set<Inventario>();
    public DbSet<Domain.Fiscal.DocumentoFiscal> DocumentosFiscais => Set<Domain.Fiscal.DocumentoFiscal>();
    public DbSet<Loja> Lojas => Set<Loja>();
    public DbSet<Domain.Empresa.ModuloDaEmpresa> Modulos => Set<Domain.Empresa.ModuloDaEmpresa>();
    public DbSet<Usuario> Usuarios => Set<Usuario>();
    public DbSet<RegistroDeAcesso> RegistrosDeAcesso => Set<RegistroDeAcesso>();
    public DbSet<ContaAPagar> ContasAPagar => Set<ContaAPagar>();
    public DbSet<ContaAReceber> ContasAReceber => Set<ContaAReceber>();
    public DbSet<Recebimento> Recebimentos => Set<Recebimento>();
    public DbSet<Devolucao> Devolucoes => Set<Devolucao>();
    public DbSet<PedidoDeCompra> Pedidos => Set<PedidoDeCompra>();
    public DbSet<SessaoDeCaixa> SessoesDeCaixa => Set<SessaoDeCaixa>();
    public DbSet<SangriaDeCaixa> SangriasDeCaixa => Set<SangriaDeCaixa>();
    public DbSet<SuprimentoDeCaixa> SuprimentosDeCaixa => Set<SuprimentoDeCaixa>();
    public DbSet<Venda> Vendas => Set<Venda>();
    public DbSet<RelatorioDeFechamento> RelatoriosDeFechamento => Set<RelatorioDeFechamento>();
    public DbSet<CondicaoDaForma> CondicoesDasFormas => Set<CondicaoDaForma>();
    public DbSet<Domain.Auditoria.RegistroDeAuditoria> Auditoria => Set<Domain.Auditoria.RegistroDeAuditoria>();
    public DbSet<TerminalDoPdv> Terminais => Set<TerminalDoPdv>();

    internal DbSet<LinhaDoHistorico> Historico => Set<LinhaDoHistorico>();

    public override async Task<int> SaveChangesAsync(bool aceitarTudo, CancellationToken ct = default)
    {
        if (!Database.IsRelational())
            return await base.SaveChangesAsync(aceitarTudo, ct);

        // Mesma conexão para o SET e para o INSERT/UPDATE: a variável vale
        // por conexão. Sempre define (mesmo vazio) porque a conexão volta
        // para o pool e pode ter o usuário de outra requisição.
        var abriuAqui = Database.GetDbConnection().State != ConnectionState.Open;
        if (abriuAqui)
            await Database.OpenConnectionAsync(ct);
        try
        {
            await Database.ExecuteSqlRawAsync(DefinirQuem, ParametrosDeQuem(), ct);
            return await base.SaveChangesAsync(aceitarTudo, ct);
        }
        catch (DbUpdateException e) when (Traduzir(e) is { } traduzida)
        {
            throw traduzida;
        }
        finally
        {
            if (abriuAqui)
                await Database.CloseConnectionAsync();
        }
    }

    // O mesmo para quem gravar sem async: sem o SET, o histórico pegaria o
    // usuário que ficou na conexão do pool.
    public override int SaveChanges(bool aceitarTudo)
    {
        if (!Database.IsRelational())
            return base.SaveChanges(aceitarTudo);

        var abriuAqui = Database.GetDbConnection().State != ConnectionState.Open;
        if (abriuAqui)
            Database.OpenConnection();
        try
        {
            Database.ExecuteSqlRaw(DefinirQuem, ParametrosDeQuem());
            return base.SaveChanges(aceitarTudo);
        }
        catch (DbUpdateException e) when (Traduzir(e) is { } traduzida)
        {
            throw traduzida;
        }
        finally
        {
            if (abriuAqui)
                Database.CloseConnection();
        }
    }

    private static readonly string[] ChavesDeIdempotencia = ["uq_venda_chave", "uq_sangria_chave", "uq_suprimento_chave"];

    // Nome do índice único → o que dizer para quem usa. O serviço já confere
    // antes; isto cobre duas gravações ao mesmo tempo.
    private static readonly Dictionary<string, string> Repetidos = new()
    {
        ["uq_nota_chave"] = "Esta nota já foi importada.",
        ["uq_produto_codigo_barras"] = "Já existe um produto com este código de barras.",
        ["uq_produto_codigo"] = "Outro produto acabou de pegar este código. Tente salvar de novo.",
        ["uq_fornecedor_cnpj"] = "Já existe um fornecedor com este CNPJ.",
        ["uq_fornecedor_cpf"] = "Já existe um fornecedor com este CPF.",
        ["uq_fornecedor_codigo"] = "Outro fornecedor acabou de pegar este código. Tente salvar de novo.",
        ["uq_categoria_nome"] = "Já existe uma categoria com este nome.",
        ["uq_usuario_email"] = "Já existe um usuário com este e-mail.",
        ["uq_cliente_cpf"] = "Já existe um cliente com este CPF.",
        ["uq_cliente_codigo"] = "Outro cliente acabou de pegar este código. Tente salvar de novo.",
        ["uq_sessao_um_caixa_aberto"] = "O caixa acabou de ser aberto em outro computador.",
        ["uq_caixa_nome"] = "Já existe um caixa com este nome.",
        ["uq_inventario_um_aberto"] = "Outro inventário acabou de ser aberto. Aplique ou cancele esse antes.",
        ["uq_documento_fiscal_venda"] = "Esta venda já está na fila da NFC-e.",
        ["uq_documento_fiscal_numero"] = "Este número de NFC-e já foi usado nesta série. Tente de novo.",
        ["uq_documento_fiscal_chave"] = "Já existe uma NFC-e com esta chave de acesso.",
    };

    /// <summary>
    /// Erros do banco que têm resposta para o usuário: SIGNAL dos triggers
    /// (a mensagem já é escrita para gente) e índice único repetido.
    /// </summary>
    private static Exception? Traduzir(DbUpdateException e) => e.InnerException switch
    {
        // Antes do genérico: o serviço relê o que a outra requisição gravou com a mesma chave.
        MySql.Data.MySqlClient.MySqlException { Number: 1062 } chave
            when ChavesDeIdempotencia.Any(c => chave.Message.Contains(c)) => new ChaveDeIdempotenciaRepetidaException(),
        MySql.Data.MySqlClient.MySqlException { SqlState: "45000" } regra => new RegraDoBancoException(regra.Message),
        MySql.Data.MySqlClient.MySqlException { Number: 1062 } repetido =>
            new ConflitoException(Repetidos.FirstOrDefault(r => repetido.Message.Contains(r.Key)).Value
                                  ?? "Já existe um registro com este valor."),
        _ => null,
    };

    // Quem, de onde e o IP: os gatilhos do histórico e da auditoria leem daqui.
    // Os parâmetros têm nome diferente das variáveis: o conector troca todo
    // @nome igual ao de um parâmetro, inclusive o do lado esquerdo do SET.
    private const string DefinirQuem = "SET @usuario_id = @quem, @origem = @de_onde, @ip = @endereco";

    internal void DefinirQuemNaConexao(System.Data.Common.DbConnection conexao)
    {
        using var comando = ComandoDeQuem(conexao);
        comando.ExecuteNonQuery();
    }

    internal async Task DefinirQuemNaConexaoAsync(System.Data.Common.DbConnection conexao, CancellationToken ct)
    {
        await using var comando = ComandoDeQuem(conexao);
        await comando.ExecuteNonQueryAsync(ct);
    }

    private System.Data.Common.DbCommand ComandoDeQuem(System.Data.Common.DbConnection conexao)
    {
        var comando = conexao.CreateCommand();
        comando.CommandText = DefinirQuem;
        foreach (var parametro in ParametrosDeQuem())
            comando.Parameters.Add(parametro);
        return comando;
    }

    private MySql.Data.MySqlClient.MySqlParameter[] ParametrosDeQuem() =>
    [
        new("quem", MySql.Data.MySqlClient.MySqlDbType.VarChar) { Value = (object?)usuario?.Id?.ToString() ?? DBNull.Value },
        new("de_onde", MySql.Data.MySqlClient.MySqlDbType.VarChar)
            { Value = usuario?.Origem ?? Domain.Auditoria.OrigemDaAuditoria.Sistema },
        new("endereco", MySql.Data.MySqlClient.MySqlDbType.VarChar) { Value = (object?)usuario?.Ip ?? DBNull.Value },
    ];

    protected override void OnModelCreating(ModelBuilder modelBuilder)
    {
        // Aplica todas as classes IEntityTypeConfiguration<T> deste projeto.
        modelBuilder.ApplyConfigurationsFromAssembly(typeof(AppDbContext).Assembly);
    }
}