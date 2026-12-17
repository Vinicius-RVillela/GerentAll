using GerentAll.Domain.Auditoria;

namespace GerentAll.Domain.Tests;

public class AuditoriaTests
{
    private static readonly DateTime Quando = new DateTime(2026, 12, 3, 15, 0, 0, DateTimeKind.Utc).AddTicks(1234560);
    private static readonly Guid Operador = Guid.Parse("6f1c2a3b-0000-4000-8000-000000000001");

    /// <summary>
    /// O mesmo valor que o gatilho tg_auditoria_cadeia do MariaDB dá para estes
    /// campos (conferido num banco de teste): se mudar aqui, a conferência da
    /// auditoria passa a acusar todas as linhas gravadas pelo banco.
    /// </summary>
    [Fact]
    public void Hash_e_o_mesmo_do_gatilho_do_banco() =>
        Assert.Equal("b4d2e9606afd401949898378e315e911f05c473cdcde17025fddc8296de7c862",
            RegistroDeAuditoria.Calcular(RegistroDeAuditoria.HashInicial, Quando, Operador, OrigemDaAuditoria.Pdv,
                GrupoDaAuditoria.Caixa, AcaoDaAuditoria.CaixaSangria, "sessao_caixa", "abc", null,
                """{"valor": 50.00, "motivo": "Depósito no banco"}""", "192.168.0.5"));

    [Fact]
    public void Qualquer_campo_mudado_nao_confere()
    {
        var hash = RegistroDeAuditoria.Calcular(RegistroDeAuditoria.HashInicial, Quando, Operador, "PDV", "CAIXA",
            "CAIXA_SANGRIA", "sessao_caixa", "abc", null, "{}", "1.2.3.4");
        RegistroDeAuditoria Linha(string? depois = "{}", string? ip = "1.2.3.4", string anterior = "") =>
            new(1, Quando, Operador, "PDV", "CAIXA", "CAIXA_SANGRIA", "sessao_caixa", "abc", null, depois, ip,
                anterior == "" ? RegistroDeAuditoria.HashInicial : anterior, hash);

        Assert.True(Linha().Confere);
        Assert.False(Linha(depois: "{ }").Confere);
        Assert.False(Linha(ip: null).Confere);
        Assert.False(Linha(anterior: new string('1', 64)).Confere);
    }

    [Fact]
    public void Toda_acao_tem_grupo_conhecido() =>
        Assert.All(AcaoDaAuditoria.Todas.Values, a => Assert.Contains(a.Grupo, GrupoDaAuditoria.Todos));
}
