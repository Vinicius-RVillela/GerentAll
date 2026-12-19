using System.Text.Json.Serialization;

namespace GerentAll.Domain.Empresa;

/// <summary>Ramo do negócio. Só define os módulos ligados por padrão; tudo continua editável.</summary>
[JsonConverter(typeof(JsonStringEnumConverter<RamoDoNegocio>))]
public enum RamoDoNegocio
{
    Mercado = 1,
    Varejo = 2,
    MaterialDeConstrucao = 3,
    Farmacia = 4,
    Restaurante = 5,
    Servicos = 6,
    Distribuidora = 7,
    Outro = 8,
}

/// <summary>Parte do sistema que a empresa liga ou desliga. Desligar nunca apaga dados.</summary>
[JsonConverter(typeof(JsonStringEnumConverter<Modulo>))]
public enum Modulo
{
    /// <summary>Validade e lote nas entradas, alertas e relatório de vencimento.</summary>
    ValidadeLote = 1,
    /// <summary>Etiqueta de balança (produto pesado) no caixa.</summary>
    Balanca = 2,
    /// <summary>Entrada por XML de NF-e e devolução ao fornecedor.</summary>
    NfeEntrada = 3,
    /// <summary>Celular como leitor de código de barras e coletor.</summary>
    Coletor = 4,
    /// <summary>Frente de caixa.</summary>
    Pdv = 5,
    /// <summary>Venda a prazo para cliente com crédito e contas a receber.</summary>
    Fiado = 6,
    /// <summary>Itens do tipo serviço, vendidos sem estoque.</summary>
    Servicos = 7,
    /// <summary>
    /// NFC-e (nota fiscal do consumidor): a fila de notas das vendas e a prévia do que vai em cada uma.
    /// Nenhum ramo liga por padrão e a transmissão para a SEFAZ ainda não existe.
    /// </summary>
    Nfce = 8,
}

/// <summary>Nomes para mostrar e os módulos que cada ramo liga por padrão.</summary>
public static class PadroesDoRamo
{
    private static readonly Dictionary<RamoDoNegocio, Modulo[]> Ligados = new()
    {
        [RamoDoNegocio.Mercado] = [Modulo.ValidadeLote, Modulo.Balanca, Modulo.NfeEntrada, Modulo.Coletor, Modulo.Pdv, Modulo.Fiado],
        [RamoDoNegocio.Varejo] = [Modulo.NfeEntrada, Modulo.Coletor, Modulo.Pdv, Modulo.Fiado],
        [RamoDoNegocio.MaterialDeConstrucao] = [Modulo.Balanca, Modulo.NfeEntrada, Modulo.Coletor, Modulo.Pdv, Modulo.Fiado],
        [RamoDoNegocio.Farmacia] = [Modulo.ValidadeLote, Modulo.NfeEntrada, Modulo.Coletor, Modulo.Pdv],
        [RamoDoNegocio.Restaurante] = [Modulo.ValidadeLote, Modulo.Balanca, Modulo.NfeEntrada, Modulo.Pdv],
        [RamoDoNegocio.Servicos] = [Modulo.NfeEntrada, Modulo.Pdv, Modulo.Fiado, Modulo.Servicos],
        [RamoDoNegocio.Distribuidora] = [Modulo.ValidadeLote, Modulo.NfeEntrada, Modulo.Coletor, Modulo.Pdv, Modulo.Fiado],
        [RamoDoNegocio.Outro] = [Modulo.NfeEntrada, Modulo.Pdv, Modulo.Servicos],
    };

    /// <summary>
    /// Módulos que já têm lugar no banco e na tabela dos ramos, mas só chegam
    /// numa versão futura: não aparecem, não ligam e ficam sempre desligados.
    /// </summary>
    private static readonly Dictionary<Modulo, string> ChegamDepois = new();

    /// <summary>Se o módulo já existe nesta versão do programa.</summary>
    public static bool Disponivel(Modulo modulo) => !ChegamDepois.ContainsKey(modulo);

    /// <summary>A versão em que o módulo chega (null se já está disponível).</summary>
    public static string? VersaoEmQueChega(Modulo modulo) => ChegamDepois.GetValueOrDefault(modulo);

    /// <summary>Os módulos desta versão, na ordem do enum.</summary>
    public static IEnumerable<Modulo> DestaVersao => Enum.GetValues<Modulo>().Where(Disponivel);

    /// <summary>Se o módulo vem ligado no ramo (um módulo que ainda não chegou nunca vem).</summary>
    public static bool Liga(RamoDoNegocio ramo, Modulo modulo) =>
        Ligados[Conferir(ramo)].Contains(modulo) && Disponivel(modulo);

    public static RamoDoNegocio Conferir(RamoDoNegocio ramo) =>
        Enum.IsDefined(ramo) ? ramo : throw new ArgumentException("Ramo do negócio inválido.", nameof(ramo));

    public static string Nome(RamoDoNegocio ramo) => Conferir(ramo) switch
    {
        RamoDoNegocio.Mercado => "Mercado ou mercearia",
        RamoDoNegocio.Varejo => "Loja de varejo",
        RamoDoNegocio.MaterialDeConstrucao => "Material de construção",
        RamoDoNegocio.Farmacia => "Farmácia ou drogaria",
        RamoDoNegocio.Restaurante => "Restaurante ou lanchonete",
        RamoDoNegocio.Servicos => "Prestação de serviços",
        RamoDoNegocio.Distribuidora => "Distribuidora ou atacado",
        _ => "Outro",
    };

    public static string Nome(Modulo modulo) => modulo switch
    {
        Modulo.ValidadeLote => "Validade e lotes",
        Modulo.Balanca => "Balança",
        Modulo.NfeEntrada => "NF-e de entrada",
        Modulo.Coletor => "Celular coletor",
        Modulo.Pdv => "PDV (frente de caixa)",
        Modulo.Fiado => "Fiado e contas a receber",
        Modulo.Servicos => "Serviços",
        Modulo.Nfce => "NFC-e (nota do consumidor)",
        _ => throw new ArgumentException("Módulo inválido.", nameof(modulo)),
    };

    public static string Descricao(Modulo modulo) => modulo switch
    {
        Modulo.ValidadeLote => "Validade nas entradas, alerta de vencimento e baixa do que vence primeiro.",
        Modulo.Balanca => "Etiqueta da balança no caixa, para produto vendido por peso.",
        Modulo.NfeEntrada => "Entrada de mercadoria pelo XML da NF-e e devolução ao fornecedor.",
        Modulo.Coletor => "Celular como leitor de código de barras no caixa e no estoque.",
        Modulo.Pdv => "Frente de caixa com login do operador por código.",
        Modulo.Fiado => "Venda a prazo para cliente com limite de crédito.",
        Modulo.Servicos => "Itens de serviço (mão de obra, entrega), vendidos sem estoque.",
        Modulo.Nfce => "Fila de NFC-e das vendas e prévia do que vai em cada nota. Ainda não transmite para a SEFAZ.",
        _ => throw new ArgumentException("Módulo inválido.", nameof(modulo)),
    };
}

/// <summary>Módulo ligado ou desligado (tabela modulo). Sem linha no banco: como era na 1.0.</summary>
public class ModuloDaEmpresa
{
    public Modulo Codigo { get; private set; }
    public bool Ativo { get; private set; }
    public Guid? AlteradoPor { get; private set; }
    public DateTime? AlteradoEm { get; private set; }

    private ModuloDaEmpresa() { }

    public ModuloDaEmpresa(Modulo codigo, bool ativo)
    {
        if (!Enum.IsDefined(codigo))
            throw new ArgumentException("Módulo inválido.", nameof(codigo));
        Codigo = codigo;
        Ativo = ativo;
    }

    public void Alterar(bool ativo, Guid usuarioId, DateTime agoraUtc)
    {
        Ativo = ativo;
        AlteradoPor = usuarioId;
        AlteradoEm = agoraUtc;
    }
}
