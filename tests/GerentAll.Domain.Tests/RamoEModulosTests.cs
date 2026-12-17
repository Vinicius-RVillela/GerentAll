using GerentAll.Domain.Empresa;
using GerentAll.Domain.Entities;

namespace GerentAll.Domain.Tests;

public class RamoEModulosTests
{
    [Theory]
    [InlineData(RamoDoNegocio.Mercado, Modulo.ValidadeLote, true)]
    [InlineData(RamoDoNegocio.Varejo, Modulo.ValidadeLote, false)]
    [InlineData(RamoDoNegocio.MaterialDeConstrucao, Modulo.Balanca, true)]
    [InlineData(RamoDoNegocio.Farmacia, Modulo.Fiado, false)]
    [InlineData(RamoDoNegocio.Restaurante, Modulo.Coletor, false)]
    [InlineData(RamoDoNegocio.Servicos, Modulo.Servicos, true)]
    [InlineData(RamoDoNegocio.Outro, Modulo.Servicos, true)]
    public void Cada_ramo_liga_os_modulos_da_tabela_do_plano(RamoDoNegocio ramo, Modulo modulo, bool ligado) =>
        Assert.Equal(ligado, PadroesDoRamo.Liga(ramo, modulo));

    [Fact]
    public void Todo_ramo_tem_nome_e_liga_o_pdv()
    {
        foreach (var ramo in Enum.GetValues<RamoDoNegocio>())
        {
            Assert.False(string.IsNullOrWhiteSpace(PadroesDoRamo.Nome(ramo)));
            Assert.True(PadroesDoRamo.Liga(ramo, Modulo.Pdv));
        }
        foreach (var modulo in Enum.GetValues<Modulo>())
            Assert.False(string.IsNullOrWhiteSpace(PadroesDoRamo.Descricao(modulo)));
    }

    [Fact]
    public void Fiado_fica_para_a_2_5_e_nenhum_ramo_liga()
    {
        Assert.False(PadroesDoRamo.Disponivel(Modulo.Fiado));
        Assert.Equal("2.5", PadroesDoRamo.VersaoEmQueChega(Modulo.Fiado));
        Assert.DoesNotContain(Modulo.Fiado, PadroesDoRamo.DestaVersao);
        Assert.Null(PadroesDoRamo.VersaoEmQueChega(Modulo.Pdv));
        foreach (var ramo in Enum.GetValues<RamoDoNegocio>())
            Assert.False(PadroesDoRamo.Liga(ramo, Modulo.Fiado));
    }

    [Fact]
    public void Ramo_invalido_e_recusado()
    {
        var loja = new Loja("Empresa");

        Assert.Equal(RamoDoNegocio.Mercado, loja.Ramo);
        Assert.Throws<ArgumentException>(() => loja.AlterarRamo((RamoDoNegocio)99));
        Assert.Throws<ArgumentException>(() => new ModuloDaEmpresa((Modulo)99, true));
    }
}
