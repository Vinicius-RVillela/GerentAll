using Mercadinho.Domain.Clientes;
using Mercadinho.Domain.ValueObjects;

namespace Mercadinho.Domain.Tests;

public class ClienteTests
{
    private static readonly DateTime Agora = new(2026, 12, 9, 15, 0, 0, DateTimeKind.Utc);

    private static Endereco NaSe() => Endereco.Criar("01001-000", "Praça da Sé", "s/n", null, "Sé", "São Paulo", "sp");

    private static Cliente Maria() => new(CodigoDeCliente.Sortear(), "Maria", NaSe(), Agora);

    [Fact]
    public void Codigo_sorteado_tem_4_caracteres_sem_os_que_se_confundem()
    {
        for (var i = 0; i < 500; i++)
        {
            var codigo = CodigoDeCliente.Sortear().Valor;
            Assert.Equal(4, codigo.Length);
            Assert.DoesNotContain(codigo, c => c is '0' or 'O' or '1' or 'I');
            Assert.True(CodigoDeCliente.TentarCriar(codigo, out _));
        }
    }

    [Theory]
    [InlineData(" k7qm ", true)]
    [InlineData("K7Q", false)]
    [InlineData("K7QM1", false)]
    [InlineData("K0QM", false)]
    [InlineData("", false)]
    public void Codigo_digitado(string texto, bool valido)
    {
        Assert.Equal(valido, CodigoDeCliente.TentarCriar(texto, out var codigo));
        if (valido)
            Assert.Equal("K7QM", codigo.Valor);
    }

    [Fact]
    public void Endereco_limpa_e_confere_os_campos()
    {
        var e = NaSe();
        Assert.Equal("01001000", e.Cep);
        Assert.Equal("01001-000", e.CepFormatado);
        Assert.Equal("S/N", e.Numero);
        Assert.Equal("SP", e.Uf);
        Assert.Null(e.Complemento);

        Assert.Throws<ArgumentException>(() => Endereco.Criar("0100100", "Rua", "1", null, "B", "C", "SP"));
        Assert.Throws<ArgumentException>(() => Endereco.Criar("01001-00a", "Rua", "1", null, "B", "C", "SP"));
        Assert.Throws<ArgumentException>(() => Endereco.Criar("01001000", " ", "1", null, "B", "C", "SP"));
        Assert.Throws<ArgumentException>(() => Endereco.Criar("01001000", "Rua", "1", null, "B", "C", "XX"));
    }

    [Fact]
    public void Bloqueio_com_motivo_e_desbloqueio_limpa()
    {
        var maria = Maria();
        Assert.Throws<ArgumentException>(() => maria.Bloquear(" "));

        maria.Bloquear(" Conta em aberto ");
        Assert.True(maria.Bloqueado);
        Assert.Equal("Conta em aberto", maria.MotivoBloqueio);

        maria.Desbloquear();
        Assert.False(maria.Bloqueado);
        Assert.Null(maria.MotivoBloqueio);
    }

    [Theory]
    [InlineData(0, true)]
    [InlineData(10, true)]
    [InlineData(12.5, true)]
    [InlineData(99.99, true)]
    [InlineData(100, false)]
    [InlineData(-1, false)]
    [InlineData(10.555, false)]
    public void Desconto_de_0_a_menos_de_100(double valor, bool aceito)
    {
        var percentual = (decimal)valor;
        var maria = Maria();
        if (aceito)
        {
            maria.DefinirDesconto(percentual);
            Assert.Equal(percentual, maria.DescontoPercentual);
        }
        else
            Assert.Throws<ArgumentException>(() => maria.DefinirDesconto(percentual));
    }

    [Fact]
    public void Nome_obrigatorio_e_cpf_opcional()
    {
        Assert.Throws<ArgumentException>(() => new Cliente(CodigoDeCliente.Sortear(), " ", NaSe(), Agora));

        var maria = Maria();
        maria.AlterarCpf(Cpf.Criar("529.982.247-25"));
        Assert.Equal("52998224725", maria.Cpf!.Value.Valor);
        maria.AlterarCpf(null);
        Assert.Null(maria.Cpf);
    }
}
