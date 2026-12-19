using System.Globalization;
using System.Security.Cryptography;
using System.Text;

namespace GerentAll.Domain.Auditoria;

/// <summary>De onde veio a mudança (coluna <c>origem</c>).</summary>
public static class OrigemDaAuditoria
{
    public const string Gerenciamento = "GERENCIAMENTO";
    public const string Pdv = "PDV";
    public const string Coletor = "COLETOR";
    /// <summary>O próprio sistema (backup automático, limpeza) ou alguém sem login.</summary>
    public const string Sistema = "SISTEMA";

    public static readonly IReadOnlyList<string> Todas = [Gerenciamento, Pdv, Coletor, Sistema];
}

/// <summary>Os grupos da tela de auditoria (fase 5 do plano).</summary>
public static class GrupoDaAuditoria
{
    public const string Produtos = "PRODUTOS";
    public const string Estoque = "ESTOQUE";
    public const string Caixa = "CAIXA";
    public const string Descontos = "DESCONTOS";
    public const string Pessoas = "PESSOAS";
    public const string Sistema = "SISTEMA";

    public static readonly IReadOnlyList<string> Todos = [Produtos, Estoque, Caixa, Descontos, Pessoas, Sistema];
}

/// <summary>
/// O que aconteceu. As ações dos dados (preço, estoque, caixa, descontos,
/// usuários, módulos) são gravadas pelos gatilhos do banco; as do sistema
/// (backup, restauração, atualização, limpeza) pela aplicação.
/// </summary>
public static class AcaoDaAuditoria
{
    public const string ProdutoAlterado = "PRODUTO_ALTERADO";
    public const string EstoqueAjuste = "ESTOQUE_AJUSTE";
    public const string EstoquePerda = "ESTOQUE_PERDA";
    public const string CaixaAberto = "CAIXA_ABERTO";
    public const string CaixaFechado = "CAIXA_FECHADO";
    public const string CaixaSangria = "CAIXA_SANGRIA";
    public const string CaixaSuprimento = "CAIXA_SUPRIMENTO";
    public const string VendaCancelada = "VENDA_CANCELADA";
    public const string DescontoNaVenda = "DESCONTO_NA_VENDA";
    public const string DescontoNoItem = "DESCONTO_NO_ITEM";
    public const string DevolucaoCliente = "DEVOLUCAO_CLIENTE";
    public const string UsuarioCriado = "USUARIO_CRIADO";
    public const string UsuarioPerfil = "USUARIO_PERFIL";
    public const string UsuarioSenha = "USUARIO_SENHA";
    public const string UsuarioAtivo = "USUARIO_ATIVO";
    public const string ClienteBloqueio = "CLIENTE_BLOQUEIO";
    public const string Modulo = "MODULO";
    public const string Ramo = "RAMO";
    public const string ToleranciaCaixa = "TOLERANCIA_CAIXA";
    public const string Backup = "BACKUP";
    public const string RestauracaoPedida = "RESTAURACAO_PEDIDA";
    public const string Restauracao = "RESTAURACAO";
    public const string AtualizacaoPreparada = "ATUALIZACAO_PREPARADA";
    public const string VersaoEmUso = "VERSAO_EM_USO";
    public const string Limpeza = "AUDITORIA_LIMPEZA";
    public const string TerminalCriado = "TERMINAL_CRIADO";
    public const string TerminalPareado = "TERMINAL_PAREADO";
    public const string TerminalRevogado = "TERMINAL_REVOGADO";
    public const string ApiTrocada = "API_TROCADA";
    public const string ContingenciaIniciada = "CONTINGENCIA_INICIADA";
    public const string ContingenciaConferida = "CONTINGENCIA_CONFERIDA";
    public const string PendenciaResolvida = "PENDENCIA_RESOLVIDA";
    public const string FiadoCliente = "FIADO_CLIENTE";
    public const string RegrasFiado = "REGRAS_FIADO";
    public const string FiadoLimiteAutorizado = "FIADO_LIMITE_AUTORIZADO";
    public const string ContaReceberManual = "CONTA_RECEBER_MANUAL";
    public const string EncargosDispensados = "ENCARGOS_DISPENSADOS";
    public const string RecebimentoEstornado = "RECEBIMENTO_ESTORNADO";
    public const string CaixaCriado = "CAIXA_CRIADO";
    public const string NfceTransmissao = "NFCE_TRANSMISSAO";
    public const string CaixaAlterado = "CAIXA_ALTERADO";
    public const string ImportacaoDeProdutos = "IMPORTACAO_PRODUTOS";
    public const string ImportacaoDeClientes = "IMPORTACAO_CLIENTES";

    /// <summary>Ação → (grupo, como aparece na tela).</summary>
    public static readonly IReadOnlyDictionary<string, (string Grupo, string Descricao)> Todas =
        new Dictionary<string, (string, string)>
        {
            [ProdutoAlterado] = (GrupoDaAuditoria.Produtos, "Produto alterado (preço, custo, tipo, unidade ou ativação)"),
            [EstoqueAjuste] = (GrupoDaAuditoria.Estoque, "Ajuste de estoque"),
            [EstoquePerda] = (GrupoDaAuditoria.Estoque, "Perda de estoque"),
            [CaixaAberto] = (GrupoDaAuditoria.Caixa, "Caixa aberto"),
            [CaixaFechado] = (GrupoDaAuditoria.Caixa, "Caixa fechado"),
            [CaixaSangria] = (GrupoDaAuditoria.Caixa, "Sangria"),
            [CaixaSuprimento] = (GrupoDaAuditoria.Caixa, "Suprimento"),
            [VendaCancelada] = (GrupoDaAuditoria.Caixa, "Venda cancelada"),
            [DescontoNaVenda] = (GrupoDaAuditoria.Descontos, "Desconto na venda autorizado"),
            [DescontoNoItem] = (GrupoDaAuditoria.Descontos, "Desconto no item autorizado"),
            [DevolucaoCliente] = (GrupoDaAuditoria.Descontos, "Devolução de cliente (estorno)"),
            [UsuarioCriado] = (GrupoDaAuditoria.Pessoas, "Usuário criado"),
            [UsuarioPerfil] = (GrupoDaAuditoria.Pessoas, "Perfil do usuário alterado"),
            [UsuarioSenha] = (GrupoDaAuditoria.Pessoas, "Senha do usuário trocada"),
            [UsuarioAtivo] = (GrupoDaAuditoria.Pessoas, "Usuário ativado ou desativado"),
            [ClienteBloqueio] = (GrupoDaAuditoria.Pessoas, "Cliente bloqueado ou desbloqueado"),
            [Modulo] = (GrupoDaAuditoria.Sistema, "Módulo ligado ou desligado"),
            [Ramo] = (GrupoDaAuditoria.Sistema, "Ramo do negócio alterado"),
            [ToleranciaCaixa] = (GrupoDaAuditoria.Sistema, "Tolerância de diferença no caixa alterada"),
            [Backup] = (GrupoDaAuditoria.Sistema, "Backup do banco"),
            [RestauracaoPedida] = (GrupoDaAuditoria.Sistema, "Restauração do banco pedida"),
            [Restauracao] = (GrupoDaAuditoria.Sistema, "Banco restaurado"),
            [AtualizacaoPreparada] = (GrupoDaAuditoria.Sistema, "Atualização do sistema preparada"),
            [VersaoEmUso] = (GrupoDaAuditoria.Sistema, "Versão do sistema em uso"),
            [Limpeza] = (GrupoDaAuditoria.Sistema, "Registros com mais de 5 anos apagados"),
            [TerminalCriado] = (GrupoDaAuditoria.Sistema, "Código de pareamento de terminal gerado"),
            [TerminalPareado] = (GrupoDaAuditoria.Sistema, "Terminal do PDV pareado"),
            [TerminalRevogado] = (GrupoDaAuditoria.Sistema, "Terminal do PDV revogado"),
            [ApiTrocada] = (GrupoDaAuditoria.Sistema, "PDV trocou de API (principal e reserva)"),
            [ContingenciaIniciada] = (GrupoDaAuditoria.Sistema, "API reserva entrou em contingência"),
            [ContingenciaConferida] = (GrupoDaAuditoria.Sistema, "Contingência conferida na API principal"),
            [PendenciaResolvida] = (GrupoDaAuditoria.Sistema, "Pendência da contingência resolvida"),
            [FiadoCliente] = (GrupoDaAuditoria.Pessoas, "Fiado do cliente (liberação, limite ou prazo) alterado"),
            [RegrasFiado] = (GrupoDaAuditoria.Sistema, "Regras de multa, juros e tolerância do fiado alteradas"),
            [FiadoLimiteAutorizado] = (GrupoDaAuditoria.Descontos, "Venda no fiado acima do limite autorizada"),
            [ContaReceberManual] = (GrupoDaAuditoria.Caixa, "Conta a receber lançada à mão"),
            [EncargosDispensados] = (GrupoDaAuditoria.Descontos, "Multa e juros do fiado dispensados"),
            [RecebimentoEstornado] = (GrupoDaAuditoria.Caixa, "Recebimento de fiado estornado"),
            [CaixaCriado] = (GrupoDaAuditoria.Sistema, "Caixa criado"),
            [NfceTransmissao] = (GrupoDaAuditoria.Sistema, "NFC-e: tentativa de transmissão"),
            [CaixaAlterado] = (GrupoDaAuditoria.Sistema, "Caixa renomeado, ativado ou desativado"),
            [ImportacaoDeProdutos] = (GrupoDaAuditoria.Sistema, "Produtos importados de planilha"),
            [ImportacaoDeClientes] = (GrupoDaAuditoria.Sistema, "Clientes importados de planilha"),
        };

    public static string Descricao(string acao) => Todas.TryGetValue(acao, out var a) ? a.Descricao : acao;
}

/// <summary>
/// Uma linha da auditoria (tabela <c>auditoria</c>). Só leitura na aplicação:
/// quem grava é o banco (gatilhos e <c>sp_auditar</c>), que também põe a hora
/// e o hash. RN-5.2: <see cref="Hash"/> = SHA-256 do hash anterior com o
/// conteúdo; mudar qualquer campo, ou tirar uma linha do meio, quebra a cadeia.
/// </summary>
public class RegistroDeAuditoria
{
    /// <summary>Quanto tempo a auditoria guarda (RN-5.4).</summary>
    public const int AnosGuardados = 5;
    /// <summary>O "hash anterior" da primeira linha de todas.</summary>
    public static readonly string HashInicial = new('0', 64);
    /// <summary>Tamanho máximo da coluna <c>auditoria.entidade_id</c>.</summary>
    public const int TamanhoMaximoEntidadeId = 120;

    public long Id { get; private set; }
    public DateTime Quando { get; private set; }
    public Guid? UsuarioId { get; private set; }
    public string Origem { get; private set; } = null!;
    public string Grupo { get; private set; } = null!;
    public string Acao { get; private set; } = null!;
    public string Entidade { get; private set; } = null!;
    public string? EntidadeId { get; private set; }
    public string? Antes { get; private set; }
    public string? Depois { get; private set; }
    public string? Ip { get; private set; }
    public string HashAnterior { get; private set; } = null!;
    public string Hash { get; private set; } = null!;

    private RegistroDeAuditoria() { }

    /// <summary>Monta uma linha já gravada (o repositório de mentira dos testes usa).</summary>
    public RegistroDeAuditoria(long id, DateTime quando, Guid? usuarioId, string origem, string grupo, string acao,
        string entidade, string? entidadeId, string? antes, string? depois, string? ip, string hashAnterior, string hash)
    {
        Id = id;
        Quando = quando;
        UsuarioId = usuarioId;
        Origem = origem;
        Grupo = grupo;
        Acao = acao;
        Entidade = entidade;
        EntidadeId = entidadeId;
        Antes = antes;
        Depois = depois;
        Ip = ip;
        HashAnterior = hashAnterior;
        Hash = hash;
    }

    /// <summary>true se o hash gravado é o que o conteúdo dá.</summary>
    public bool Confere => Hash == Calcular(HashAnterior, Quando, UsuarioId, Origem, Grupo, Acao, Entidade,
        EntidadeId, Antes, Depois, Ip);

    /// <summary>
    /// A mesma conta do gatilho <c>tg_auditoria_cadeia</c>: os campos separados
    /// por "|", com antes e depois resumidos no SHA-256 deles (o JSON pode ter
    /// "|", os outros campos não). A hora vai com microssegundos, em UTC.
    /// </summary>
    public static string Calcular(string hashAnterior, DateTime quando, Guid? usuarioId, string origem,
        string grupo, string acao, string entidade, string? entidadeId, string? antes, string? depois, string? ip)
    {
        var texto = string.Join('|',
            hashAnterior,
            quando.ToString("yyyy-MM-dd HH:mm:ss.ffffff", CultureInfo.InvariantCulture),
            usuarioId?.ToString() ?? "",
            origem, grupo, acao, entidade,
            entidadeId ?? "",
            Sha256(antes ?? ""),
            Sha256(depois ?? ""),
            ip ?? "");
        return Sha256(texto);
    }

    private static string Sha256(string texto) =>
        Convert.ToHexStringLower(SHA256.HashData(Encoding.UTF8.GetBytes(texto)));
}
