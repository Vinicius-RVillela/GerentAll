using GerentAll.Application.Comum;
using GerentAll.Domain.Clientes;
using GerentAll.Domain.ValueObjects;

namespace GerentAll.Application.Clientes;

/// <summary>
/// Cadastro de clientes. As regras de cada campo ficam na entidade
/// <see cref="Cliente"/>; aqui ficam as que dependem de outros registros:
/// o código sorteado e o CPF não podem se repetir.
/// </summary>
public class ClienteService(IClienteRepositorio repositorio, TimeProvider relogio)
{
    // Com ~1 milhão de códigos, repetir 10 vezes seguidas só acontece com o
    // cadastro quase cheio: aí é melhor parar com erro do que ficar tentando.
    private const int TentativasDeCodigo = 10;

    public async Task<List<ClienteDto>> ListarAsync(string? busca, FiltroDeCliente filtro, CancellationToken ct)
    {
        if (!Enum.IsDefined(filtro))
            throw new ArgumentException("Filtro inválido.", nameof(filtro));
        return (await repositorio.ListarAsync(busca, filtro, ct)).Select(ClienteDto.De).ToList();
    }

    public async Task<ClienteDto> BuscarAsync(Guid id, CancellationToken ct) =>
        ClienteDto.De(await Carregar(id, ct));

    /// <summary>Pelo código que o cliente fala no balcão (K7QM). Maiúscula ou minúscula, tanto faz.</summary>
    public async Task<ClienteDto> BuscarPorCodigoAsync(string codigo, CancellationToken ct)
    {
        var encontrado = CodigoDeCliente.TentarCriar(codigo, out var c)
            ? await repositorio.BuscarPorCodigoAsync(c, ct)
            : null;
        return ClienteDto.De(encontrado
            ?? throw new RecursoNaoEncontradoException($"Nenhum cliente com o código {codigo.Trim().ToUpperInvariant()}."));
    }

    public async Task<ClienteDto> CriarAsync(SalvarClienteRequest dados, CancellationToken ct)
    {
        var cliente = new Cliente(await CodigoLivre(ct), dados.Nome, LerEndereco(dados), relogio.GetUtcNow().UtcDateTime);
        Aplicar(cliente, dados);
        await GarantirCpfLivre(cliente, ct);

        repositorio.Adicionar(cliente);
        await repositorio.SalvarAsync(ct);
        return ClienteDto.De(cliente);
    }

    public async Task<ClienteDto> AtualizarAsync(Guid id, SalvarClienteRequest dados, CancellationToken ct)
    {
        var cliente = await Carregar(id, ct);
        cliente.AlterarNome(dados.Nome);
        cliente.AlterarEndereco(LerEndereco(dados));
        Aplicar(cliente, dados);
        await GarantirCpfLivre(cliente, ct);

        await repositorio.SalvarAsync(ct);
        return ClienteDto.De(cliente);
    }

    /// <summary>Apaga o cadastro, como no pedido de eliminação do titular (LGPD, art. 18, VI).</summary>
    public async Task ApagarAsync(Guid id, CancellationToken ct)
    {
        repositorio.Remover(await Carregar(id, ct));
        await repositorio.SalvarAsync(ct);
    }

    private async Task<CodigoDeCliente> CodigoLivre(CancellationToken ct)
    {
        for (var i = 0; i < TentativasDeCodigo; i++)
        {
            var codigo = CodigoDeCliente.Sortear();
            if (!await repositorio.CodigoEmUsoAsync(codigo, ct))
                return codigo;
        }
        throw new ConflitoException("Não deu para sortear um código livre para o cliente. Tente salvar de novo.");
    }

    private async Task<Cliente> Carregar(Guid id, CancellationToken ct) =>
        await repositorio.BuscarAsync(id, ct)
        ?? throw new RecursoNaoEncontradoException("Cliente não encontrado.");

    private static Endereco LerEndereco(SalvarClienteRequest dados) =>
        (dados.Endereco ?? throw new ArgumentException("Informe o endereço.", "endereco")).ParaDominio();

    private async Task GarantirCpfLivre(Cliente cliente, CancellationToken ct)
    {
        if (cliente.Cpf is { } cpf && await repositorio.CpfEmUsoAsync(cpf, cliente.Id, ct))
            throw new ConflitoException($"Já existe um cliente com o CPF {cpf.Formatado}.");
    }

    // CPF em branco = sem CPF. Bloqueio sempre com motivo; ao liberar, o motivo some.
    private static void Aplicar(Cliente cliente, SalvarClienteRequest dados)
    {
        cliente.AlterarCpf(string.IsNullOrWhiteSpace(dados.Cpf) ? null
            : Cpf.TentarCriar(dados.Cpf, out var cpf) ? cpf
            : throw new ArgumentException("CPF inválido.", "cpf"));

        if (dados.Bloqueado)
            cliente.Bloquear(dados.MotivoBloqueio ?? "");
        else
            cliente.Desbloquear();

        cliente.DefinirDesconto(dados.DescontoPercentual);

        if (dados.FiadoLiberado is not null || dados.LimiteDeCredito is not null || dados.PrazoDias is not null)
            cliente.ConfigurarFiado(dados.FiadoLiberado ?? cliente.FiadoLiberado,
                dados.LimiteDeCredito ?? cliente.LimiteDeCredito, dados.PrazoDias ?? cliente.PrazoDias);
    }
}
