using GerentAll.Domain.Empresa;
using GerentAll.Domain.Enums;
using GerentAll.Domain.Fiscal;
using GerentAll.Domain.ValueObjects;

namespace GerentAll.Domain.Tests;

public class NfceTests
{
    private static readonly DateTime Agora = new(2026, 12, 20, 15, 0, 0, DateTimeKind.Utc);
    private const string Cnpj = "11222333000181";

    // A conta do dígito feita de outro jeito (a do manual da SEFAZ), para não conferir o código com ele mesmo.
    private static string ComDigito(string quarentaETres)
    {
        var pesos = new[] { 2, 3, 4, 5, 6, 7, 8, 9 };
        var soma = 0;
        for (var i = 0; i < 43; i++)
            soma += (quarentaETres[42 - i] - '0') * pesos[i % 8];
        var resto = soma % 11;
        return quarentaETres + (resto < 2 ? 0 : 11 - resto);
    }

    [Fact]
    public void A_chave_montada_bate_com_a_conta_do_manual_e_volta_pelas_partes()
    {
        var chave = ChaveDeAcesso.Montar(35, new DateOnly(2026, 12, 20), Cnpj, ChaveDeAcesso.ModeloNfce, 1, 4321,
            ChaveDeAcesso.EmissaoNormal, 12345678);

        Assert.Equal(ComDigito("35" + "2612" + Cnpj + "65" + "001" + "000004321" + "1" + "12345678"), chave.Valor);
        Assert.True(ChaveDeAcesso.TentarCriar(chave.Valor, out var lida));
        Assert.Equal((Cnpj, 65, 1, 4321), (lida.CnpjDoEmitente, lida.Modelo, lida.Serie, lida.Numero));
    }

    [Fact]
    public void A_chave_montada_de_uma_nota_conhecida_reproduz_a_chave_dela()
    {
        // A chave de exemplo dos testes de NF-e, desmontada: UF 31, AAMM 2611, série 1, número 4321.
        // O cNF dela é igual ao número (uma nota de terceiro): a nossa não pode, então confere com o modelo 55 e outro cNF.
        var original = ChaveDeAcesso.Criar("31261111222333000181550010000043211000043218");
        var parecida = ChaveDeAcesso.Montar(31, new DateOnly(2026, 11, 1), original.CnpjDoEmitente, original.Modelo,
            original.Serie, original.Numero, ChaveDeAcesso.EmissaoNormal, 43210);

        Assert.StartsWith(original.Valor[..35], parecida.Valor);   // UF, AAMM, CNPJ, modelo, série, número e tpEmis
        Assert.NotEqual(original.Valor, parecida.Valor);
    }

    [Fact]
    public void O_cnf_nunca_e_igual_ao_numero_da_nota()
    {
        Assert.Throws<ArgumentException>(() => ChaveDeAcesso.Montar(35, new DateOnly(2026, 12, 1), Cnpj, 65, 1, 4321, 1, 4321));
    }

    [Theory]
    [InlineData(10, 65, 1, 1, 1, 1)]          // UF inexistente
    [InlineData(35, 99, 1, 1, 1, 1)]          // modelo desconhecido
    [InlineData(35, 65, 1000, 1, 1, 1)]       // série com 4 dígitos
    [InlineData(35, 65, 1, 0, 1, 1)]          // número zero
    [InlineData(35, 65, 1, 1_000_000_000, 1, 1)]
    [InlineData(35, 65, 1, 5, 0, 1)]          // tipo de emissão
    [InlineData(35, 65, 1, 5, 1, 100_000_000)] // cNF com 9 dígitos
    public void Parte_fora_do_limite_nao_monta_chave(int uf, int modelo, int serie, int numero, int tipo, int cnf)
    {
        Assert.Throws<ArgumentException>(() =>
            ChaveDeAcesso.Montar(uf, new DateOnly(2026, 12, 1), Cnpj, modelo, serie, numero, tipo, cnf));
    }

    [Fact]
    public void Cnpj_do_emitente_precisa_ter_14_posicoes()
    {
        Assert.Throws<ArgumentException>(() =>
            ChaveDeAcesso.Montar(35, new DateOnly(2026, 12, 1), "1122233300018", 65, 1, 5, 1, 7));
        Assert.Throws<ArgumentException>(() =>
            ChaveDeAcesso.Montar(35, new DateOnly(2026, 12, 1), "11.222.333/0001-81", 65, 1, 5, 1, 7));
    }

    [Fact]
    public void Cnpj_alfanumerico_tambem_monta()
    {
        var chave = ChaveDeAcesso.Montar(35, new DateOnly(2026, 12, 1), "12ABC34501DE35", 65, 1, 5, 1, 7);

        Assert.Equal("12ABC34501DE35", chave.CnpjDoEmitente);
    }

    // ---------------------------------------------------------------- módulo

    [Fact]
    public void O_modulo_nfce_nao_vem_ligado_em_nenhum_ramo()
    {
        Assert.True(PadroesDoRamo.Disponivel(Modulo.Nfce));
        foreach (var ramo in Enum.GetValues<RamoDoNegocio>())
            Assert.False(PadroesDoRamo.Liga(ramo, Modulo.Nfce));
        Assert.False(string.IsNullOrWhiteSpace(PadroesDoRamo.Nome(Modulo.Nfce)));
    }

    // ---------------------------------------------------------------- documento fiscal

    private static DocumentoFiscal Nova(string? cpf = null) => DocumentoFiscal.Criar(Guid.NewGuid(), 42, cpf, Agora);

    private static ChaveDeAcesso Chave(int numero = 1, int serie = 1) =>
        ChaveDeAcesso.Montar(35, new DateOnly(2026, 12, 20), Cnpj, 65, serie, numero, 1, 55555555);

    private static DocumentoFiscal Numerada(int numero = 1)
    {
        var d = Nova();
        d.Numerar(AmbienteDaNfce.Homologacao, 1, numero, Chave(numero), Agora);
        return d;
    }

    [Fact]
    public void A_nota_nasce_pendente_sem_numero_nem_protocolo()
    {
        var d = Nova();

        Assert.Equal(SituacaoDoDocumentoFiscal.Pendente, d.Situacao);
        Assert.Null(d.Numero);
        Assert.Null(d.Serie);
        Assert.Null(d.Ambiente);
        Assert.Null(d.Chave);
        Assert.Null(d.Protocolo);
        Assert.False(d.Numerado);
        Assert.Equal(0, d.Tentativas);
    }

    [Fact]
    public void So_autoriza_com_protocolo_de_15_numeros_e_nota_numerada()
    {
        Assert.Throws<InvalidOperationException>(() => Nova().Autorizar("123456789012345", Agora, Agora));   // sem número

        var d = Numerada();
        Assert.Throws<ArgumentException>(() => d.Autorizar("", Agora, Agora));
        Assert.Throws<ArgumentException>(() => d.Autorizar("12345", Agora, Agora));
        Assert.Throws<ArgumentException>(() => d.Autorizar("12345678901234A", Agora, Agora));
        Assert.Equal(SituacaoDoDocumentoFiscal.Pendente, d.Situacao);
        Assert.Null(d.Protocolo);

        d.Autorizar("135260000123456", Agora, Agora);

        Assert.Equal((SituacaoDoDocumentoFiscal.Autorizada, "135260000123456"), (d.Situacao, d.Protocolo));
        Assert.Equal(Agora, d.AutorizadoEm);
        Assert.False(d.PodeTransmitir);
    }

    [Fact]
    public void Nota_numerada_mantem_o_numero_e_a_chave_para_sempre()
    {
        var d = Numerada(7);
        var chave = d.Chave;

        Assert.Throws<InvalidOperationException>(() => d.Numerar(AmbienteDaNfce.Producao, 2, 8, Chave(8, 2), Agora));

        Assert.Equal((7, chave), (d.Numero, d.Chave));
    }

    [Fact]
    public void A_chave_tem_de_ser_de_nfce_e_bater_com_a_serie_e_o_numero()
    {
        var d = Nova();
        var nfe = ChaveDeAcesso.Criar("31261111222333000181550010000043211000043218");   // modelo 55

        Assert.Throws<ArgumentException>(() => d.Numerar(AmbienteDaNfce.Homologacao, 1, 4321, nfe, Agora));
        Assert.Throws<ArgumentException>(() => d.Numerar(AmbienteDaNfce.Homologacao, 1, 2, Chave(1), Agora));
        Assert.Throws<ArgumentException>(() => d.Numerar(AmbienteDaNfce.Homologacao, 2, 1, Chave(1), Agora));
        Assert.False(d.Numerado);
    }

    [Fact]
    public void Rejeitada_pode_ser_corrigida_e_autorizada_depois_com_o_mesmo_numero()
    {
        var d = Numerada(3);

        d.Rejeitar("Rejeição 539: duplicidade de NF-e.", Agora);
        Assert.Equal(SituacaoDoDocumentoFiscal.Rejeitada, d.Situacao);
        Assert.Equal("Rejeição 539: duplicidade de NF-e.", d.Mensagem);
        Assert.True(d.PodeTransmitir);

        d.Autorizar("135260000999999", Agora, Agora);
        Assert.Equal((SituacaoDoDocumentoFiscal.Autorizada, 3), (d.Situacao, d.Numero));
    }

    [Fact]
    public void Rejeicao_exige_motivo_e_a_mensagem_longa_e_cortada()
    {
        var d = Numerada();
        Assert.Throws<ArgumentException>(() => d.Rejeitar("  ", Agora));

        d.Rejeitar(new string('x', 500), Agora);

        Assert.Equal(DocumentoFiscal.TamanhoMaximoDaMensagem, d.Mensagem!.Length);
    }

    [Fact]
    public void Contingencia_pede_nota_numerada_e_depois_pode_ser_autorizada()
    {
        Assert.Throws<InvalidOperationException>(() => Nova().EntrarEmContingencia("SEFAZ fora do ar", Agora));

        var d = Numerada();
        d.EntrarEmContingencia("SEFAZ fora do ar", Agora);
        Assert.Equal(SituacaoDoDocumentoFiscal.Contingencia, d.Situacao);

        d.Autorizar("135260000111111", Agora, Agora);
        Assert.Equal(SituacaoDoDocumentoFiscal.Autorizada, d.Situacao);
    }

    [Fact]
    public void Cancelar_so_nota_autorizada_e_com_justificativa_de_15_caracteres()
    {
        var d = Numerada();
        Assert.Throws<InvalidOperationException>(() => d.Cancelar("Venda lançada em duplicidade", Agora));   // ainda pendente

        d.Autorizar("135260000123456", Agora, Agora);
        Assert.Throws<ArgumentException>(() => d.Cancelar("curto demais", Agora));
        Assert.Equal(SituacaoDoDocumentoFiscal.Autorizada, d.Situacao);

        d.Cancelar("Venda lançada em duplicidade", Agora);

        Assert.Equal(SituacaoDoDocumentoFiscal.Cancelada, d.Situacao);
        Assert.Equal("135260000123456", d.Protocolo);   // o protocolo da autorização fica
        Assert.False(d.PodeTransmitir);
        Assert.Throws<InvalidOperationException>(() => d.Rejeitar("x", Agora));
    }

    [Fact]
    public void Tentativa_conta_e_guarda_a_mensagem_sem_mudar_a_situacao()
    {
        var d = Numerada();

        d.RegistrarTentativa("SEFAZ não respondeu.", Agora);
        d.RegistrarTentativa(null, Agora);

        Assert.Equal((SituacaoDoDocumentoFiscal.Pendente, 2, (string?)null), (d.Situacao, d.Tentativas, d.Mensagem));
    }

    [Theory]
    [InlineData("529.982.247-25", "52998224725")]
    [InlineData("52998224725", "52998224725")]
    [InlineData(null, null)]
    [InlineData("  ", null)]
    public void O_cpf_na_nota_so_vale_valido_e_fica_so_com_numeros(string? entrada, string? esperado)
    {
        Assert.Equal(esperado, Nova(entrada).CpfDoConsumidor);
    }

    [Theory]
    [InlineData("111.111.111-11")]
    [InlineData("529.982.247-24")]
    [InlineData("123")]
    public void Cpf_invalido_nao_entra_na_nota(string cpf)
    {
        Assert.Throws<ArgumentException>(() => Nova(cpf));
    }

    [Fact]
    public void O_cpf_aparece_mascarado()
    {
        Assert.Equal("***.982.247-**", DocumentoFiscal.Mascarar("52998224725"));
        Assert.Null(DocumentoFiscal.Mascarar(null));
        Assert.Null(DocumentoFiscal.Mascarar("123"));
    }

    [Fact]
    public void Venda_invalida_nao_entra_na_fila()
    {
        Assert.Throws<ArgumentException>(() => DocumentoFiscal.Criar(Guid.Empty, 1, null, Agora));
        Assert.Throws<ArgumentException>(() => DocumentoFiscal.Criar(Guid.NewGuid(), 0, null, Agora));
    }
}
