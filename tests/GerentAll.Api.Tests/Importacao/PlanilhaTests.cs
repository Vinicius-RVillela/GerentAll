using GerentAll.Application.Importacao;

namespace GerentAll.Api.Tests.Importacao;

/// <summary>O leitor de CSV e o leitor de números das planilhas brasileiras.</summary>
public class PlanilhaTests
{
    [Theory]
    [InlineData("a;b;c\n1;2;3", ';')]
    [InlineData("a,b,c\n1,2,3", ',')]
    [InlineData("a\tb\tc\n1\t2\t3", '\t')]
    [InlineData("a|b|c\n1|2|3", '|')]
    [InlineData("\"a;b\",c,d\n1,2,3", ',')]   // o ';' dentro das aspas não conta
    public void Descobre_o_separador_pela_primeira_linha(string texto, char esperado)
    {
        var planilha = Planilha.Ler(texto);

        Assert.Equal(esperado, planilha.Delimitador);
        Assert.Equal(3, planilha.Colunas.Count);
        Assert.Equal(["1", "2", "3"], planilha.Linhas.Single().Celulas);
    }

    [Fact]
    public void Numera_as_linhas_do_arquivo_contando_o_cabecalho_e_pulando_as_vazias()
    {
        var planilha = Planilha.Ler("a;b\n1;2\n\n;\n3;4\n");

        Assert.Equal([2, 5], planilha.Linhas.Select(l => l.Linha).ToArray());
    }

    [Fact]
    public void Linha_com_quebra_dentro_das_aspas_conta_as_linhas_do_arquivo()
    {
        var planilha = Planilha.Ler("a;b\n\"x\ny\";1\n2;3");

        Assert.Equal([2, 4], planilha.Linhas.Select(l => l.Linha).ToArray());
        Assert.Equal("x\ny", planilha.Linhas[0].Celulas[0]);
    }

    [Fact]
    public void Linha_curta_completa_com_vazio_e_linha_longa_ignora_o_que_passa()
    {
        var planilha = Planilha.Ler("a;b;c\n1;2\n1;2;3;4");

        Assert.Equal(["1", "2", ""], planilha.Linhas[0].Celulas);
        Assert.Equal(["1", "2", "3"], planilha.Linhas[1].Celulas);
    }

    [Theory]
    [InlineData("")]
    [InlineData("   ")]
    [InlineData(";;;\n1;2;3")]
    [InlineData("a;a\n1;2")]
    [InlineData("a;;c\n1;2;3")]
    public void Cabecalho_ruim_e_recusado(string texto) =>
        Assert.Throws<ArgumentException>(() => Planilha.Ler(texto));

    [Fact]
    public void Aspas_no_meio_do_texto_sao_letra_comum_e_nao_engolem_o_resto_do_arquivo()
    {
        // Exportação sem aspas (mysql -B, sqlcmd): polegada no nome do produto.
        var planilha = Planilha.Ler("nome\tpreco\nTubo 3/4\" PVC\t12,50\nCurva 90\t3,10\nMolho \"da casa\"\t7,00\n");

        Assert.Equal('\t', planilha.Delimitador);
        Assert.Equal(3, planilha.Linhas.Count);
        Assert.Equal(["Tubo 3/4\" PVC", "12,50"], planilha.Linhas[0].Celulas);
        Assert.Equal(["Curva 90", "3,10"], planilha.Linhas[1].Celulas);
        Assert.Equal(["Molho \"da casa\"", "7,00"], planilha.Linhas[2].Celulas);
    }

    [Fact]
    public void Aspas_no_comeco_da_celula_continuam_abrindo_texto_com_separador_dentro()
    {
        var planilha = Planilha.Ler("nome;preco\n \"Arroz; \"\"tipo 1\"\"\";24,90\n");

        Assert.Equal(["Arroz; \"tipo 1\"", "24,90"], planilha.Linhas.Single().Celulas);
    }

    [Fact]
    public void Linha_sep_do_Excel_define_o_separador_e_nao_e_dado()
    {
        var planilha = Planilha.Ler("sep=,\r\nnome,preço\r\nArroz;tipo 1,24.90\r\n");

        Assert.Equal(',', planilha.Delimitador);
        Assert.Equal(["nome", "preço"], planilha.Colunas);
        var (linha, celulas) = Assert.Single(planilha.Linhas);
        Assert.Equal(3, linha);   // o "sep=" é a linha 1 do arquivo
        Assert.Equal(["Arroz;tipo 1", "24.90"], celulas);
        Assert.Throws<ArgumentException>(() => Planilha.Ler("sep=;"));
    }

    [Theory]
    [InlineData("P\0r\0e\0ç\0o\0;\02\0")]   // texto Unicode (UTF-16) lido como se fosse ANSI
    [InlineData("a;b\n1;2\0")]
    public void Texto_com_caractere_nulo_nao_e_csv(string texto)
    {
        var erro = Assert.Throws<ArgumentException>(() => Planilha.Ler(texto));
        Assert.Contains("CSV", erro.Message);
    }

    [Theory]
    [InlineData("1.250", true)]
    [InlineData("R$ 2.000", true)]
    [InlineData("8.500", true)]
    [InlineData("0.500", false)]       // zero antes do ponto: só pode ser decimal
    [InlineData("5.99", false)]
    [InlineData("1.234.567", false)]
    [InlineData("1.250,00", false)]
    [InlineData("1250", false)]
    [InlineData("12.345", true)]
    [InlineData("1234.567", false)]    // 4 dígitos antes do ponto: só pode ser decimal
    [InlineData("", false)]
    public void Ponto_de_milhar_ambiguo_e_so_o_formato_N_ponto_tres_digitos(string texto, bool ambiguo) =>
        Assert.Equal(ambiguo, LeitorDeNumero.PontoAmbiguo(texto));

    [Fact]
    public void Recusa_arquivo_com_linhas_demais()
    {
        var texto = "a\n" + string.Join("\n", Enumerable.Range(0, Planilha.MaximoDeLinhas + 1));

        Assert.Throws<ArgumentException>(() => Planilha.Ler(texto));
        Assert.Equal(Planilha.MaximoDeLinhas, Planilha.Ler("a\n" + string.Join("\n", Enumerable.Range(1, Planilha.MaximoDeLinhas))).Linhas.Count);
    }

    [Theory]
    [InlineData("24,90", 24.90)]
    [InlineData("R$ 24,90", 24.90)]
    [InlineData("1.234,56", 1234.56)]
    [InlineData("1,234.56", 1234.56)]
    [InlineData("5.99", 5.99)]
    [InlineData("0.500", 0.5)]
    [InlineData("1.234", 1234)]        // como no Brasil: mil duzentos e trinta e quatro
    [InlineData("1.234.567", 1234567)]
    [InlineData("12", 12)]
    [InlineData("12,5", 12.5)]
    [InlineData("-3,5", -3.5)]
    [InlineData(" 7 ", 7)]
    public void Le_numeros_do_jeito_das_planilhas_brasileiras(string texto, double esperado)
    {
        Assert.True(LeitorDeNumero.TentarLer(texto, out var valor));
        Assert.Equal((decimal)esperado, valor);
    }

    [Theory]
    [InlineData("")]
    [InlineData("abc")]
    [InlineData("1,2,3")]
    [InlineData("12-3")]
    [InlineData("1e5")]
    [InlineData("R$")]
    public void Recusa_o_que_nao_e_numero(string texto) =>
        Assert.False(LeitorDeNumero.TentarLer(texto, out _));

    [Theory]
    [InlineData("Código de Barras", "codigodebarras")]
    [InlineData("  Preço (R$) ", "precor")]
    [InlineData("DESCRIÇÃO", "descricao")]
    public void Normaliza_o_nome_da_coluna(string texto, string esperado) =>
        Assert.Equal(esperado, NomeDeColuna.Normalizar(texto));

    [Theory]
    [InlineData("Pão", "Pao")]
    [InlineData("Pão", "PÃO")]
    [InlineData("Açougue", "acougue ")]
    [InlineData("Café", "CAFE")]
    public void Nome_igual_como_o_banco_compara_sem_maiuscula_nem_acento(string a, string b)
    {
        Assert.True(NomeParaComparar.Igual(a, b));
        Assert.True(NomeParaComparar.Comparador.Equals(a, b));
        Assert.Equal(NomeParaComparar.Comparador.GetHashCode(a), NomeParaComparar.Comparador.GetHashCode(b));
    }

    [Theory]
    [InlineData("Pão doce", "Pão-doce")]
    [InlineData("Pão doce", "Pãodoce")]
    [InlineData("Café", "Cafés")]
    public void Nome_com_espaco_ou_pontuacao_diferente_nao_e_o_mesmo(string a, string b) =>
        Assert.False(NomeParaComparar.Igual(a, b));
}
