using GerentAll.Application.Financeiro;
using GerentAll.Domain.Financeiro;

namespace GerentAll.Api.Tests.Financeiro;

/// <summary>Contas a receber de mentira. Sem turno aberto por padrão; os testes de dinheiro abrem um.</summary>
public class ContaAReceberRepositorioEmMemoria : IContaAReceberRepositorio
{
    public readonly List<ContaAReceber> Dados = [];
    /// <summary>Os caixas com turno aberto. Sem nenhum por padrão.</summary>
    public readonly List<CaixaAbertoDto> Abertos = [];

    /// <summary>Atalho dos testes de um caixa só: abre (ou fecha) o "Caixa 1".</summary>
    public Guid? Sessao
    {
        get => Abertos.FirstOrDefault()?.SessaoId;
        set
        {
            Abertos.Clear();
            if (value is { } sessao)
                Abertos.Add(new CaixaAbertoDto(1, "Caixa 1", sessao));
        }
    }

    private static bool Devendo(ContaAReceber c) =>
        c.Situacao is SituacaoDaContaAReceber.Aberta or SituacaoDaContaAReceber.Parcial;

    public Task<ContaAReceber?> BuscarAsync(Guid id, CancellationToken ct) =>
        Task.FromResult(Dados.FirstOrDefault(c => c.Id == id));

    public Task<List<ContaAReceber>> EmAbertoDoClienteAsync(Guid clienteId, CancellationToken ct) =>
        Task.FromResult(Dados.Where(c => c.ClienteId == clienteId && Devendo(c)).ToList());

    public Task<List<ContaAReceber>> ListarAsync(Guid? clienteId, CancellationToken ct) =>
        Task.FromResult(Dados.Where(c => clienteId is null || c.ClienteId == clienteId).OrderBy(c => c.Vencimento).ToList());

    public Task<List<ContaAReceber>> EmAbertoAsync(CancellationToken ct) =>
        Task.FromResult(Dados.Where(Devendo).ToList());

    public Task<ContaAReceber?> DaVendaAsync(Guid vendaId, CancellationToken ct) =>
        Task.FromResult(Dados.FirstOrDefault(c => c.VendaId == vendaId));

    public Task<ContaAReceber?> TravarDaVendaAsync(Guid vendaId, CancellationToken ct) => DaVendaAsync(vendaId, ct);

    public Task<List<CaixaAbertoDto>> SessoesAbertasAsync(CancellationToken ct) => Task.FromResult(Abertos.ToList());

    public void Adicionar(ContaAReceber conta) => Dados.Add(conta);

    public Task SalvarAsync(CancellationToken ct) => Task.CompletedTask;

    /// <summary>As contas que o serviço travou (o banco de verdade segura o <c>FOR UPDATE</c>; aqui só se anota).</summary>
    public readonly List<Guid> Travadas = [];

    public Task<T> ComContaTravadaAsync<T>(Guid id, Func<Task<T>> acao, CancellationToken ct)
    {
        Travadas.Add(id);
        return acao();
    }
}
