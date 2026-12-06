using Mercadinho.Application.Autenticacao;

namespace Mercadinho.Api.Tests.Autenticacao;

/// <summary>Limites do código de troca de senha: contam por usuário e por hora.</summary>
public class CodigosDeRedefinicaoTests
{
    private readonly RelogioDeTeste _relogio = new(new DateTimeOffset(2026, 12, 4, 10, 0, 0, TimeSpan.Zero));
    private readonly CodigosDeRedefinicao _codigos;
    private readonly Guid _usuario = Guid.NewGuid();

    public CodigosDeRedefinicaoTests() => _codigos = new CodigosDeRedefinicao(_relogio);

    private static string Errado(string certo) => certo == "000000" ? "111111" : "000000";

    [Fact]
    public void Codigo_certo_vale_uma_vez()
    {
        var codigo = _codigos.Gerar(_usuario)!;

        Assert.True(_codigos.Usar(_usuario, codigo));
        Assert.False(_codigos.Usar(_usuario, codigo));
    }

    [Fact]
    public void Pedir_codigo_novo_nao_zera_as_tentativas()
    {
        // O ataque antigo: chuta 4, pede outro código, chuta mais...
        var primeiro = _codigos.Gerar(_usuario)!;
        for (var i = 0; i < 4; i++)
            Assert.False(_codigos.Usar(_usuario, Errado(primeiro)));

        var segundo = _codigos.Gerar(_usuario)!;
        Assert.False(_codigos.Usar(_usuario, Errado(segundo)));   // 5ª tentativa da hora

        // Acabaram as tentativas da hora: nem o código certo passa.
        Assert.False(_codigos.Usar(_usuario, segundo));
    }

    [Fact]
    public void So_tres_codigos_por_hora()
    {
        for (var i = 0; i < CodigosDeRedefinicao.CodigosPorHora; i++)
            Assert.NotNull(_codigos.Gerar(_usuario));

        Assert.Null(_codigos.Gerar(_usuario));

        _relogio.Agora = _relogio.Agora.AddMinutes(61);
        Assert.NotNull(_codigos.Gerar(_usuario));
    }

    [Fact]
    public void Depois_de_uma_hora_as_tentativas_voltam()
    {
        var codigo = _codigos.Gerar(_usuario)!;
        for (var i = 0; i < CodigosDeRedefinicao.TentativasMaximas; i++)
            _codigos.Usar(_usuario, Errado(codigo));

        _relogio.Agora = _relogio.Agora.AddMinutes(61);
        var novo = _codigos.Gerar(_usuario)!;

        Assert.True(_codigos.Usar(_usuario, novo));
    }

    [Fact]
    public void Limite_de_um_usuario_nao_atrapalha_outro()
    {
        for (var i = 0; i < CodigosDeRedefinicao.CodigosPorHora; i++)
            _codigos.Gerar(_usuario);

        var outro = Guid.NewGuid();
        var codigo = _codigos.Gerar(outro);

        Assert.NotNull(codigo);
        Assert.True(_codigos.Usar(outro, codigo));
    }

    [Fact]
    public void Troca_com_sucesso_zera_os_limites()
    {
        _codigos.Gerar(_usuario);
        var codigo = _codigos.Gerar(_usuario)!;
        Assert.True(_codigos.Usar(_usuario, codigo));

        for (var i = 0; i < CodigosDeRedefinicao.CodigosPorHora; i++)
            Assert.NotNull(_codigos.Gerar(_usuario));
    }

    [Fact]
    public void Codigo_vencido_nao_vale()
    {
        var codigo = _codigos.Gerar(_usuario)!;
        _relogio.Agora = _relogio.Agora.AddMinutes(16);

        Assert.False(_codigos.Usar(_usuario, codigo));
    }
}
