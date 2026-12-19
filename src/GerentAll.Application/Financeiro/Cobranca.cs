using System.Globalization;
using System.Text;

namespace GerentAll.Application.Financeiro;

/// <summary>Uma conta vencida de um cliente, com o que ela custaria pagar hoje (multa e juros do atraso).</summary>
public record ContaParaCobrancaDto(
    long Numero, string Descricao, DateOnly Vencimento, int DiasDeAtraso, decimal Saldo, decimal Multa, decimal Juros);

/// <summary>Um cliente com fiado vencido: o total, as contas e o texto pronto para mandar.</summary>
public record ClienteParaCobrancaDto(
    Guid ClienteId,
    string Codigo,
    string Cliente,
    int Contas,
    int MaiorAtraso,
    decimal Saldo,
    decimal Encargos,
    decimal Total,
    string Mensagem,
    List<ContaParaCobrancaDto> Itens);

public record CobrancaDoFiadoDto(int Clientes, decimal Total, List<ClienteParaCobrancaDto> Lista);

/// <summary>O texto de cobrança: educado, com as contas e o total de hoje. O sistema só monta; quem envia é a pessoa.</summary>
public static class MensagemDeCobranca
{
    private static readonly CultureInfo Br = new("pt-BR");

    public static string Montar(string loja, string cliente, IReadOnlyList<ContaParaCobrancaDto> contas, decimal total)
    {
        var primeiroNome = cliente.Trim().Split(' ', StringSplitOptions.RemoveEmptyEntries).FirstOrDefault() ?? cliente;
        var texto = new StringBuilder();
        texto.Append($"Olá, {primeiroNome}! Aqui é da {loja}. ");
        texto.AppendLine(contas.Count == 1
            ? "Passando para lembrar de uma conta vencida no seu fiado:"
            : $"Passando para lembrar de {contas.Count} contas vencidas no seu fiado:");
        foreach (var c in contas.OrderBy(c => c.Vencimento))
            texto.AppendLine($"- Conta nº {c.Numero} ({c.Descricao}), venceu em {c.Vencimento.ToString("dd/MM/yyyy", Br)}: " +
                             c.Saldo.ToString("C2", Br));
        texto.AppendLine($"Total para pagar hoje, com multa e juros do atraso: {total.ToString("C2", Br)}.");
        texto.Append("Quando puder, passe aqui para acertar. Obrigado!");
        return texto.ToString();
    }
}
