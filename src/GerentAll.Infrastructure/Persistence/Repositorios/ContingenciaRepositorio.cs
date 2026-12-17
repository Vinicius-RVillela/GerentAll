using System.Globalization;
using GerentAll.Application.Contingencia;
using GerentAll.Domain.Vendas;
using Microsoft.EntityFrameworkCore;
using MySql.Data.MySqlClient;

namespace GerentAll.Infrastructure.Persistence.Repositorios;

/// <summary>
/// SQL da contingência. A importação (principal) não usa as entidades: cada venda é refeita aqui, dentro de
/// uma transação, pelas regras do banco da principal (estoque, preço praticado, turno). As consultas são
/// fixas; só os valores entram, sempre como parâmetros.
/// </summary>
public class ContingenciaRepositorio(AppDbContext db) : IContingenciaRepositorio
{
    private static DateTime Utc(DateTime d) => DateTime.SpecifyKind(d, DateTimeKind.Utc);
    private static DateTime? Utc(DateTime? d) => d is null ? null : Utc(d.Value);
    private static Guid? G(string? s) => string.IsNullOrEmpty(s) ? null : Guid.Parse(s);
    private static string? S(Guid? g) => g?.ToString();

    // =============================================================== reserva

    public async Task<DadosDaContingencia?> AtualAsync(CancellationToken ct)
    {
        var linha = await db.Database.SqlQuery<LinhaContingencia>(
            $"SELECT CAST(id AS CHAR) AS Id, iniciada_em AS IniciadaEm FROM contingencia ORDER BY iniciada_em LIMIT 1").FirstOrDefaultAsync(ct);
        return linha is null ? null : new(Guid.Parse(linha.Id), Utc(linha.IniciadaEm));
    }

    public async Task<DadosDaContingencia> IniciarAsync(Guid? terminalId, CancellationToken ct)
    {
        var id = Guid.CreateVersion7();
        var agora = DateTime.UtcNow;
        agora = new DateTime(agora.Ticks - agora.Ticks % TimeSpan.TicksPerMillisecond, DateTimeKind.Utc);
        await db.Database.ExecuteSqlInterpolatedAsync(
            $"INSERT INTO contingencia (id, iniciada_em, terminal_id) VALUES ({id.ToString()}, {agora}, {S(terminalId)})", ct);
        return new(id, agora);
    }

    public async Task<PacoteDaContingencia> MontarPacoteAsync(DadosDaContingencia c, DateTime agora, CancellationToken ct)
    {
        var desde = c.IniciadaEm;
        var primeira = Venda.PrimeiroNumeroDaContingencia;

        var sessoes = (await db.Database.SqlQuery<LinhaSessao>($@"
            SELECT CAST(id AS CHAR) AS Id, CAST(caixa_id AS SIGNED) AS CaixaId, CAST(aberta_por AS CHAR) AS AbertaPor,
                   aberta_em AS AbertaEm, valor_abertura AS ValorAbertura, CAST(fechada_por AS CHAR) AS FechadaPor,
                   fechada_em AS FechadaEm, valor_fechamento_informado AS ValorContado, justificativa_diferenca AS Justificativa
            FROM sessao_caixa
            WHERE aberta_em >= {desde} OR fechada_em >= {desde}
               OR id IN (SELECT sessao_caixa_id FROM venda WHERE finalizada_em >= {desde} AND numero >= {primeira})
               OR id IN (SELECT sessao_caixa_id FROM sangria_caixa WHERE ocorrida_em >= {desde})
               OR id IN (SELECT sessao_caixa_id FROM suprimento_caixa WHERE ocorrida_em >= {desde})
            ORDER BY aberta_em").ToListAsync(ct))
            .Select(s => new SessaoExportada(Guid.Parse(s.Id), (byte)s.CaixaId, Guid.Parse(s.AbertaPor), Utc(s.AbertaEm),
                s.ValorAbertura, G(s.FechadaPor), Utc(s.FechadaEm), s.ValorContado, s.Justificativa)).ToList();

        var cabecalhos = await db.Database.SqlQuery<LinhaVenda>($@"
            SELECT CAST(id AS CHAR) AS Id, numero AS Numero, CAST(sessao_caixa_id AS CHAR) AS SessaoId,
                   CAST(usuario_id AS CHAR) AS UsuarioId, CAST(cliente_id AS CHAR) AS ClienteId, subtotal AS Subtotal,
                   desconto AS Desconto, desconto_na_venda AS DescontoNaVenda,
                   CAST(desconto_autorizado_por AS CHAR) AS DescontoAutorizadoPor, CAST(chave_idempotencia AS CHAR) AS Chave,
                   chave_conteudo AS ChaveConteudo, iniciada_em AS IniciadaEm, finalizada_em AS FinalizadaEm
            FROM venda
            WHERE status = 'FINALIZADA' AND numero >= {primeira} AND finalizada_em >= {desde} AND chave_idempotencia IS NOT NULL
            ORDER BY numero").ToListAsync(ct);

        var itens = (await db.Database.SqlQuery<LinhaItem>($@"
            SELECT CAST(i.venda_id AS CHAR) AS VendaId, CAST(i.produto_id AS CHAR) AS ProdutoId, CAST(i.lote_id AS CHAR) AS LoteId,
                   i.quantidade AS Quantidade, i.preco_unitario AS Preco, i.desconto AS Desconto,
                   CAST(i.desconto_autorizado_por AS CHAR) AS AutorizadoPor
            FROM venda_item i JOIN venda v ON v.id = i.venda_id
            WHERE v.status = 'FINALIZADA' AND v.numero >= {primeira} AND v.finalizada_em >= {desde} AND v.chave_idempotencia IS NOT NULL
            ORDER BY i.id").ToListAsync(ct)).ToLookup(i => i.VendaId);

        var pagamentos = (await db.Database.SqlQuery<LinhaPagamento>($@"
            SELECT CAST(p.venda_id AS CHAR) AS VendaId, CAST(p.forma AS CHAR) AS Forma, p.valor AS Valor, p.troco AS Troco,
                   p.recebido_em AS RecebidoEm
            FROM pagamento p JOIN venda v ON v.id = p.venda_id
            WHERE v.status = 'FINALIZADA' AND v.numero >= {primeira} AND v.finalizada_em >= {desde} AND v.chave_idempotencia IS NOT NULL
            ORDER BY p.id").ToListAsync(ct)).ToLookup(p => p.VendaId);

        var vendas = cabecalhos.Select(v => new VendaExportada(Guid.Parse(v.Id), v.Numero, Guid.Parse(v.SessaoId),
            Guid.Parse(v.UsuarioId), G(v.ClienteId), v.Subtotal, v.Desconto, v.DescontoNaVenda, G(v.DescontoAutorizadoPor),
            Guid.Parse(v.Chave!), v.ChaveConteudo!, Utc(v.IniciadaEm), Utc(v.FinalizadaEm),
            itens[v.Id].Select(i => new ItemExportado(Guid.Parse(i.ProdutoId), G(i.LoteId), i.Quantidade, i.Preco, i.Desconto,
                G(i.AutorizadoPor))).ToList(),
            pagamentos[v.Id].Select(p => new PagamentoExportado(p.Forma, p.Valor, p.Troco, Utc(p.RecebidoEm))).ToList())).ToList();

        var sangrias = (await db.Database.SqlQuery<LinhaMovimento>($@"
            SELECT CAST(id AS CHAR) AS Id, CAST(sessao_caixa_id AS CHAR) AS SessaoId, CAST(usuario_id AS CHAR) AS UsuarioId,
                   valor AS Valor, motivo AS Motivo, ocorrida_em AS OcorridaEm, CAST(chave_idempotencia AS CHAR) AS Chave
            FROM sangria_caixa WHERE ocorrida_em >= {desde} AND chave_idempotencia IS NOT NULL ORDER BY ocorrida_em").ToListAsync(ct))
            .Select(M).ToList();
        var suprimentos = (await db.Database.SqlQuery<LinhaMovimento>($@"
            SELECT CAST(id AS CHAR) AS Id, CAST(sessao_caixa_id AS CHAR) AS SessaoId, CAST(usuario_id AS CHAR) AS UsuarioId,
                   valor AS Valor, motivo AS Motivo, ocorrida_em AS OcorridaEm, CAST(chave_idempotencia AS CHAR) AS Chave
            FROM suprimento_caixa WHERE ocorrida_em >= {desde} AND chave_idempotencia IS NOT NULL ORDER BY ocorrida_em").ToListAsync(ct))
            .Select(M).ToList();

        var trocas = (await db.Database.SqlQuery<LinhaTroca>($@"
            SELECT quando AS Quando, antes AS Antes, depois AS Depois
            FROM auditoria WHERE acao = 'API_TROCADA' AND quando >= {desde} ORDER BY id").ToListAsync(ct))
            .Select(t => new TrocaExportada(Utc(t.Quando), t.Antes, t.Depois)).ToList();

        return new PacoteDaContingencia(1, c.Id, c.IniciadaEm, Utc(agora), sessoes, vendas, sangrias, suprimentos, trocas);
    }

    private static MovimentoExportado M(LinhaMovimento m) =>
        new(Guid.Parse(m.Id), Guid.Parse(m.SessaoId), Guid.Parse(m.UsuarioId), m.Valor, m.Motivo, Utc(m.OcorridaEm), Guid.Parse(m.Chave!));

    // =============================================================== principal: conferência

    public async Task<bool> TemConferenciaAsync(Guid contingenciaId, CancellationToken ct)
    {
        var id = contingenciaId.ToString();
        return await db.Database.SqlQuery<long>(
            $"SELECT CAST(COUNT(*) AS SIGNED) AS Value FROM conferencia_contingencia WHERE contingencia_id = {id}").SingleAsync(ct) > 0;
    }

    public async Task<Guid> AbrirConferenciaAsync(Guid contingenciaId, DateTime inicio, Guid usuarioId, string? backup, CancellationToken ct)
    {
        var id = Guid.CreateVersion7();
        await db.Database.ExecuteSqlInterpolatedAsync($@"
            INSERT INTO conferencia_contingencia (id, contingencia_id, contingencia_inicio, conferida_por, backup_antes)
            VALUES ({id.ToString()}, {contingenciaId.ToString()}, {inicio}, {usuarioId.ToString()}, {backup})", ct);
        return id;
    }

    public Task FecharConferenciaAsync(Guid conferenciaId, ContagemDaConferencia c, CancellationToken ct) =>
        db.Database.ExecuteSqlInterpolatedAsync($@"
            UPDATE conferencia_contingencia SET vendas_importadas = {c.VendasImportadas}, vendas_ja_existiam = {c.VendasJaExistiam},
                vendas_recusadas = {c.VendasRecusadas}, sangrias_importadas = {c.SangriasImportadas},
                suprimentos_importados = {c.SuprimentosImportados}, pendencias = {c.Pendencias}
            WHERE id = {conferenciaId.ToString()}", ct);

    public async Task<SessaoNaPrincipal?> SessaoAsync(Guid sessaoId, CancellationToken ct)
    {
        var id = sessaoId.ToString();
        var s = await db.Database.SqlQuery<LinhaSessaoSimples>($@"
            SELECT CAST(id AS CHAR) AS Id, CAST(caixa_id AS SIGNED) AS CaixaId, fechada_em AS FechadaEm
            FROM sessao_caixa WHERE id = {id}").FirstOrDefaultAsync(ct);
        return s is null ? null : new(Guid.Parse(s.Id), (byte)s.CaixaId, s.FechadaEm is null);
    }

    public async Task<bool> CaixaTemTurnoAbertoAsync(byte caixaId, CancellationToken ct)
    {
        var id = (long)caixaId;
        return await db.Database.SqlQuery<long>(
            $"SELECT CAST(COUNT(*) AS SIGNED) AS Value FROM sessao_caixa WHERE caixa_id = {id} AND fechada_em IS NULL").SingleAsync(ct) > 0;
    }

    public async Task GravarSessaoAsync(SessaoExportada s, bool aberta, CancellationToken ct)
    {
        var caixa = (long)s.CaixaId;
        var fechadaPor = aberta ? null : S(s.FechadaPor);
        var fechadaEm = aberta ? null : s.FechadaEm;
        var contado = aberta ? null : s.ValorFechamentoInformado;
        var justificativa = aberta ? null : s.Justificativa;
        await db.Database.ExecuteSqlInterpolatedAsync($@"
            INSERT INTO sessao_caixa (id, caixa_id, aberta_por, aberta_em, valor_abertura, fechada_por, fechada_em,
                                      valor_fechamento_informado, justificativa_diferenca)
            VALUES ({s.Id.ToString()}, {caixa}, {s.AbertaPor.ToString()}, {s.AbertaEm}, {s.ValorAbertura}, {fechadaPor},
                    {fechadaEm}, {contado}, {justificativa})", ct);
    }

    public async Task<VendaJaGravada?> VendaPorChaveAsync(Guid chave, CancellationToken ct)
    {
        var c = chave.ToString();
        var v = await db.Database.SqlQuery<LinhaVendaGravada>($@"
            SELECT CAST(id AS CHAR) AS Id, numero AS Numero, chave_conteudo AS ChaveConteudo
            FROM venda WHERE chave_idempotencia = {c}").FirstOrDefaultAsync(ct);
        return v is null ? null : new(Guid.Parse(v.Id), v.Numero, v.ChaveConteudo);
    }

    public async Task<ResultadoDaGravacao> GravarVendaAsync(VendaExportada v, CancellationToken ct)
    {
        await using var transacao = await db.Database.BeginTransactionAsync(ct);
        try
        {
            var vendaId = v.Id.ToString();
            var chave = v.Chave.ToString();
            var sessao = v.SessaoId.ToString();

            // O turno primeiro (como a venda do caixa), depois os produtos sempre na mesma ordem.
            var turno = await db.Database.SqlQuery<string>($"SELECT CAST(id AS CHAR) AS Value FROM sessao_caixa WHERE id = {sessao} FOR UPDATE")
                .FirstOrDefaultAsync(ct);
            if (turno is null)
                return await Recusar(transacao, "o turno de caixa da venda não existe na principal.");
            if (await db.Database.SqlQuery<long>($"SELECT CAST(COUNT(*) AS SIGNED) AS Value FROM venda WHERE chave_idempotencia = {chave}")
                    .SingleAsync(ct) > 0)
            {
                await transacao.RollbackAsync(ct);
                return new(SituacaoDaGravacao.JaExistia);
            }

            var produtos = new Dictionary<Guid, LinhaProduto>();
            foreach (var id in v.Itens.Select(i => i.ProdutoId).Distinct().OrderBy(i => i.ToString(), StringComparer.Ordinal))
            {
                var texto = id.ToString();
                var p = await db.Database.SqlQuery<LinhaProduto>($@"
                    SELECT nome AS Nome, ativo AS Ativo, tipo AS Tipo, preco_venda AS Preco
                    FROM produto WHERE id = {texto} FOR UPDATE").FirstOrDefaultAsync(ct);
                if (p is null)
                    return await Recusar(transacao, "um produto da venda não existe na principal.");
                produtos[id] = p;
            }

            var cliente = S(v.ClienteId);
            if (cliente is not null && await db.Database.SqlQuery<long>(
                    $"SELECT CAST(COUNT(*) AS SIGNED) AS Value FROM cliente WHERE id = {cliente}").SingleAsync(ct) == 0)
                cliente = null;   // o cadastro foi apagado depois (LGPD): a venda fica sem ele

            // O número da contingência já é de outra venda (a réplica nasceu de uma principal que já o usou)?
            var numero = v.Numero;
            var repetido = await db.Database.SqlQuery<long>(
                $"SELECT CAST(COUNT(*) AS SIGNED) AS Value FROM venda WHERE numero = {numero}").SingleAsync(ct) > 0;
            if (repetido)
                numero = await db.Database.SqlQuery<long>($"SELECT CAST(NEXTVAL(seq_venda_numero) AS SIGNED) AS Value").SingleAsync(ct);

            var usuario = v.UsuarioId.ToString();
            var autorizou = S(v.DescontoAutorizadoPor);
            await db.Database.ExecuteSqlInterpolatedAsync($@"
                INSERT INTO venda (id, numero, sessao_caixa_id, usuario_id, cliente_id, status, subtotal, desconto, desconto_na_venda,
                                   chave_idempotencia, chave_conteudo, desconto_autorizado_por, iniciada_em, finalizada_em)
                VALUES ({vendaId}, {numero}, {sessao}, {usuario}, {cliente}, 'FINALIZADA', {v.Subtotal}, {v.Desconto}, {v.DescontoNaVenda},
                        {chave}, {v.ChaveConteudo}, {autorizou}, {v.IniciadaEm}, {v.FinalizadaEm})", ct);

            var faltas = new List<FaltaDeEstoque>();
            var precos = new Dictionary<Guid, PrecoDiferente>();
            foreach (var item in v.Itens)
            {
                var produto = produtos[item.ProdutoId];
                var produtoTexto = item.ProdutoId.ToString();
                var baixa = item.Quantidade;
                Guid? lote = item.LoteId;

                if (produto.Tipo == "Servico")
                {
                    lote = null;          // serviço não tem estoque
                    baixa = 0;
                }
                else if (produto.Ativo == 0)
                {
                    lote = null;          // o banco não deixa vender produto desativado: sem baixa, e vira pendência
                    baixa = 0;
                    faltas.Add(new(item.ProdutoId, produto.Nome, item.Quantidade, 0, "Produto desativado na principal"));
                }
                else
                {
                    var saldo = await db.Database.SqlQuery<decimal>($"SELECT fn_saldo_produto({produtoTexto}) AS Value").SingleAsync(ct);
                    baixa = Math.Max(0, Math.Min(item.Quantidade, saldo));
                    if (baixa < item.Quantidade)
                        faltas.Add(new(item.ProdutoId, produto.Nome, item.Quantidade, baixa, "Estoque insuficiente na principal"));
                    if (lote is { } l)
                    {
                        var loteTexto = l.ToString();
                        var saldoDoLote = await db.Database.SqlQuery<decimal>($@"
                            SELECT COALESCE(SUM(quantidade), 0) AS Value FROM movimentacao_estoque WHERE lote_id = {loteTexto}").SingleAsync(ct);
                        if (baixa <= 0 || saldoDoLote < baixa)
                            lote = null;   // o item guarda só o lote de onde a baixa realmente saiu
                    }
                }

                var loteFinal = S(lote);
                var autorizouItem = S(item.DescontoAutorizadoPor);
                await db.Database.ExecuteSqlInterpolatedAsync($@"
                    INSERT INTO venda_item (venda_id, produto_id, lote_id, quantidade, preco_unitario, desconto, desconto_autorizado_por)
                    VALUES ({vendaId}, {produtoTexto}, {loteFinal}, {item.Quantidade}, {item.PrecoUnitario}, {item.Desconto}, {autorizouItem})", ct);
                if (baixa > 0)
                {
                    var negativa = -baixa;
                    await db.Database.ExecuteSqlInterpolatedAsync($@"
                        INSERT INTO movimentacao_estoque (produto_id, lote_id, tipo, quantidade, venda_id, usuario_id, ocorrido_em)
                        VALUES ({produtoTexto}, {loteFinal}, 'VENDA', {negativa}, {vendaId}, {usuario}, {v.FinalizadaEm})", ct);
                }
                if (produto.Preco != item.PrecoUnitario)
                    precos[item.ProdutoId] = new(item.ProdutoId, produto.Nome, item.PrecoUnitario, produto.Preco);
            }

            foreach (var p in v.Pagamentos)
                await db.Database.ExecuteSqlInterpolatedAsync($@"
                    INSERT INTO pagamento (venda_id, forma, valor, troco, recebido_em)
                    VALUES ({vendaId}, {p.Forma}, {p.Valor}, {p.Troco}, {p.RecebidoEm})", ct);

            await transacao.CommitAsync(ct);
            return new(SituacaoDaGravacao.Gravada, null, v.Id, numero, repetido, faltas, precos.Values.ToList());
        }
        catch (MySqlException e)
        {
            await transacao.RollbackAsync(CancellationToken.None);
            // Duas conferências ao mesmo tempo: o índice único da chave decide.
            if (e.Number == 1062 && e.Message.Contains("uq_venda_chave"))
                return new(SituacaoDaGravacao.JaExistia);
            return new(SituacaoDaGravacao.Recusada, Explicar(e));
        }
    }

    private static async Task<ResultadoDaGravacao> Recusar(Microsoft.EntityFrameworkCore.Storage.IDbContextTransaction t, string motivo)
    {
        await t.RollbackAsync(CancellationToken.None);
        return new(SituacaoDaGravacao.Recusada, motivo);
    }

    private static string Explicar(MySqlException e) => e switch
    {
        { SqlState: "45000" } => e.Message,
        { Number: 1452 } => "a venda aponta para um usuário, cliente, produto, lote ou turno que não existe na principal.",
        { Number: 3819 or 4025 } => "algum valor da venda não passa nas regras do banco da principal.",
        _ => "o banco da principal recusou a gravação.",
    };

    public Task<ResultadoDoMovimento> GravarSangriaAsync(MovimentoExportado m, CancellationToken ct) => GravarMovimento("sangria_caixa", "uq_sangria_chave", m, ct);

    public Task<ResultadoDoMovimento> GravarSuprimentoAsync(MovimentoExportado m, CancellationToken ct) => GravarMovimento("suprimento_caixa", "uq_suprimento_chave", m, ct);

    private async Task<ResultadoDoMovimento> GravarMovimento(string tabela, string indice, MovimentoExportado m, CancellationToken ct)
    {
        var (id, sessao, usuario, chave) = (m.Id.ToString(), m.SessaoId.ToString(), m.UsuarioId.ToString(), m.Chave.ToString());
        try
        {
            // A chave primeiro: o gatilho BEFORE INSERT (turno fechado, saldo da gaveta) roda antes do
            // índice único, e um pacote conferido de novo seria recusado em vez de ignorado.
            var jaTem = tabela == "sangria_caixa"
                ? await db.Database.SqlQuery<long>($"SELECT CAST(COUNT(*) AS SIGNED) AS Value FROM sangria_caixa WHERE chave_idempotencia = {chave}").SingleAsync(ct)
                : await db.Database.SqlQuery<long>($"SELECT CAST(COUNT(*) AS SIGNED) AS Value FROM suprimento_caixa WHERE chave_idempotencia = {chave}").SingleAsync(ct);
            if (jaTem > 0)
                return new(SituacaoDaGravacao.JaExistia);
            // Duas consultas fixas (uma por tabela): nome de tabela nunca vem de fora.
            if (tabela == "sangria_caixa")
                await db.Database.ExecuteSqlInterpolatedAsync($@"
                    INSERT INTO sangria_caixa (id, sessao_caixa_id, usuario_id, valor, motivo, ocorrida_em, chave_idempotencia)
                    VALUES ({id}, {sessao}, {usuario}, {m.Valor}, {m.Motivo}, {m.OcorridaEm}, {chave})", ct);
            else
                await db.Database.ExecuteSqlInterpolatedAsync($@"
                    INSERT INTO suprimento_caixa (id, sessao_caixa_id, usuario_id, valor, motivo, ocorrida_em, chave_idempotencia)
                    VALUES ({id}, {sessao}, {usuario}, {m.Valor}, {m.Motivo}, {m.OcorridaEm}, {chave})", ct);
            return new(SituacaoDaGravacao.Gravada);
        }
        catch (MySqlException e) when (e.Number == 1062 && (e.Message.Contains(indice) || e.Message.Contains("PRIMARY")))
        {
            return new(SituacaoDaGravacao.JaExistia);
        }
        catch (MySqlException e)
        {
            return new(SituacaoDaGravacao.Recusada, Explicar(e));
        }
    }

    public async Task<long> AvancarNumeracaoAsync(long ultimoNumero, CancellationToken ct)
    {
        if (ultimoNumero >= Venda.PrimeiroNumeroDaContingencia)
            // SETVAL só sobe: com um valor menor que o atual, não faz nada.
            await db.Database.ExecuteSqlInterpolatedAsync($"SELECT SETVAL(seq_venda_contingencia, {ultimoNumero})", ct);
        return await db.Database.SqlQuery<long>(
            $"SELECT CAST(next_not_cached_value AS SIGNED) AS Value FROM seq_venda_contingencia").SingleAsync(ct);
    }

    public async Task<bool> AbrirPendenciaAsync(NovaPendencia p, CancellationToken ct)
    {
        var descricao = p.Descricao.Length > 300 ? p.Descricao[..300] : p.Descricao;
        try
        {
            await db.Database.ExecuteSqlInterpolatedAsync($@"
                INSERT INTO pendencia_contingencia (conferencia_id, tipo, gravidade, venda_id, numero, chave_idempotencia, descricao, detalhes)
                VALUES ({p.ConferenciaId.ToString()}, {p.Tipo}, {p.Gravidade}, {S(p.VendaId)}, {p.Numero}, {S(p.Chave)}, {descricao}, {p.Detalhes})", ct);
            return true;
        }
        catch (MySqlException e) when (e.Number == 1062)
        {
            return false;
        }
    }

    public async Task<List<PendenciaDto>> PendenciasAsync(bool soAbertas, CancellationToken ct)
    {
        var linhas = await db.Database.SqlQuery<LinhaPendencia>($@"
            SELECT p.id AS Id, CAST(p.conferencia_id AS CHAR) AS ConferenciaId, p.criada_em AS CriadaEm, CAST(p.tipo AS CHAR) AS Tipo,
                   CAST(p.gravidade AS CHAR) AS Gravidade, CAST(p.venda_id AS CHAR) AS VendaId, p.numero AS Numero,
                   CAST(p.chave_idempotencia AS CHAR) AS Chave, p.descricao AS Descricao, p.detalhes AS Detalhes,
                   p.resolvida_em AS ResolvidaEm, u.nome AS ResolvidaPor, p.observacao AS Observacao
            FROM pendencia_contingencia p LEFT JOIN usuario u ON u.id = p.resolvida_por
            WHERE ({soAbertas} = 0 OR p.resolvida_em IS NULL)
            ORDER BY p.resolvida_em IS NOT NULL, FIELD(p.gravidade, 'CRITICA', 'ATENCAO', 'INFO'), p.id DESC
            LIMIT 500").ToListAsync(ct);
        return linhas.Select(l => new PendenciaDto(l.Id, Guid.Parse(l.ConferenciaId), Utc(l.CriadaEm), l.Tipo, l.Gravidade,
            G(l.VendaId), l.Numero, G(l.Chave), l.Descricao, l.Detalhes, Utc(l.ResolvidaEm), l.ResolvidaPor, l.Observacao)).ToList();
    }

    public async Task<bool> ResolverPendenciaAsync(long id, Guid usuarioId, string? observacao, DateTime quando, CancellationToken ct) =>
        await db.Database.ExecuteSqlInterpolatedAsync($@"
            UPDATE pendencia_contingencia SET resolvida_em = {quando}, resolvida_por = {usuarioId.ToString()}, observacao = {observacao}
            WHERE id = {id} AND resolvida_em IS NULL", ct) == 1;

    // ---------------------------------------------------------------- linhas das consultas
    private sealed class LinhaContingencia { public string Id { get; set; } = ""; public DateTime IniciadaEm { get; set; } }

    private sealed class LinhaSessao
    {
        public string Id { get; set; } = ""; public long CaixaId { get; set; } public string AbertaPor { get; set; } = "";
        public DateTime AbertaEm { get; set; } public decimal ValorAbertura { get; set; } public string? FechadaPor { get; set; }
        public DateTime? FechadaEm { get; set; } public decimal? ValorContado { get; set; } public string? Justificativa { get; set; }
    }

    private sealed class LinhaSessaoSimples { public string Id { get; set; } = ""; public long CaixaId { get; set; } public DateTime? FechadaEm { get; set; } }

    private sealed class LinhaVenda
    {
        public string Id { get; set; } = ""; public long Numero { get; set; } public string SessaoId { get; set; } = "";
        public string UsuarioId { get; set; } = ""; public string? ClienteId { get; set; } public decimal Subtotal { get; set; }
        public decimal Desconto { get; set; } public decimal DescontoNaVenda { get; set; } public string? DescontoAutorizadoPor { get; set; }
        public string? Chave { get; set; } public string? ChaveConteudo { get; set; } public DateTime IniciadaEm { get; set; }
        public DateTime FinalizadaEm { get; set; }
    }

    private sealed class LinhaItem
    {
        public string VendaId { get; set; } = ""; public string ProdutoId { get; set; } = ""; public string? LoteId { get; set; }
        public decimal Quantidade { get; set; } public decimal Preco { get; set; } public decimal Desconto { get; set; }
        public string? AutorizadoPor { get; set; }
    }

    private sealed class LinhaPagamento
    {
        public string VendaId { get; set; } = ""; public string Forma { get; set; } = ""; public decimal Valor { get; set; }
        public decimal Troco { get; set; } public DateTime RecebidoEm { get; set; }
    }

    private sealed class LinhaMovimento
    {
        public string Id { get; set; } = ""; public string SessaoId { get; set; } = ""; public string UsuarioId { get; set; } = "";
        public decimal Valor { get; set; } public string Motivo { get; set; } = ""; public DateTime OcorridaEm { get; set; }
        public string? Chave { get; set; }
    }

    private sealed class LinhaTroca { public DateTime Quando { get; set; } public string? Antes { get; set; } public string? Depois { get; set; } }

    private sealed class LinhaVendaGravada { public string Id { get; set; } = ""; public long Numero { get; set; } public string? ChaveConteudo { get; set; } }

    private sealed class LinhaProduto
    {
        public string Nome { get; set; } = ""; public int Ativo { get; set; } public string Tipo { get; set; } = ""; public decimal Preco { get; set; }
    }

    private sealed class LinhaPendencia
    {
        public long Id { get; set; } public string ConferenciaId { get; set; } = ""; public DateTime CriadaEm { get; set; }
        public string Tipo { get; set; } = ""; public string Gravidade { get; set; } = ""; public string? VendaId { get; set; }
        public long? Numero { get; set; } public string? Chave { get; set; } public string Descricao { get; set; } = "";
        public string? Detalhes { get; set; } public DateTime? ResolvidaEm { get; set; } public string? ResolvidaPor { get; set; }
        public string? Observacao { get; set; }
    }
}
