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
    public void Fiado_chegou_na_2_5_e_os_ramos_do_plano_ligam()
    {
        Assert.True(PadroesDoRamo.Disponivel(Modulo.Fiado));
        Assert.Null(PadroesDoRamo.VersaoEmQueChega(Modulo.Fiado));
        Assert.Contains(Modulo.Fiado, PadroesDoRamo.DestaVersao);
        foreach (var ramo in new[] { RamoDoNegocio.Mercado, RamoDoNegocio.Varejo, RamoDoNegocio.MaterialDeConstrucao,
                     RamoDoNegocio.Servicos, RamoDoNegocio.Distribuidora })
            Assert.True(PadroesDoRamo.Liga(ramo, Modulo.Fiado));
        foreach (var ramo in new[] { RamoDoNegocio.Farmacia, RamoDoNegocio.Restaurante, RamoDoNegocio.Outro })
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
