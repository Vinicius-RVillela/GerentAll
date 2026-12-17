using GerentAll.Application.Comum;
using GerentAll.Domain.Enums;

namespace GerentAll.Application.Unidades;

public record UnidadeDto(byte Id, string Sigla, string Nome, byte CasasDecimais, bool Ativa, bool DoSistema,
    int ProdutosUsando)
{
    public static UnidadeDto De(Unidade u, int produtos) =>
        new(u.Id, u.Sigla, u.Nome, u.CasasDecimais, u.Ativa, u.DoSistema, produtos);
}

public record CriarUnidadeRequest(string Sigla, string Nome, byte CasasDecimais);

public record AlterarUnidadeRequest(string Nome, byte CasasDecimais);

/// <summary>Tabela unidade. As do sistema já vêm no banco; as da empresa, a partir do id 50.</summary>
public interface IUnidadeRepositorio
{
    Task<List<Unidade>> ListarAsync(CancellationToken ct);
    Task<Dictionary<byte, int>> ProdutosPorUnidadeAsync(CancellationToken ct);
    Task AdicionarAsync(Unidade unidade, CancellationToken ct);
    Task AtualizarAsync(Unidade unidade, CancellationToken ct);
    Task RemoverAsync(byte id, CancellationToken ct);
}

/// <summary>Unidades de venda e estoque: as do sistema e as criadas pela empresa (ex.: ROLO).</summary>
public class UnidadeService(IUnidadeRepositorio repositorio)
{
    public async Task<List<UnidadeDto>> ListarAsync(CancellationToken ct)
    {
        var unidades = await RecarregarCatalogoAsync(ct);
        var uso = await repositorio.ProdutosPorUnidadeAsync(ct);
        return [.. unidades.Select(u => UnidadeDto.De(u, uso.GetValueOrDefault(u.Id)))];
    }

    public async Task<UnidadeDto> CriarAsync(CriarUnidadeRequest dados, CancellationToken ct)
    {
        var sigla = Unidade.ConferirSigla(dados.Sigla);
        var existentes = await repositorio.ListarAsync(ct);
        if (existentes.Any(u => u.Sigla == sigla))
            throw new ConflitoException($"Já existe a unidade {sigla}.");
        var maior = existentes.Where(u => !u.DoSistema).Select(u => (int)u.Id).DefaultIfEmpty(Unidade.PrimeiroIdDaEmpresa - 1).Max();
        if (maior >= byte.MaxValue)
            throw new ArgumentException("Chegou ao limite de unidades da empresa: desative ou apague alguma sem uso.", "sigla");

        var nova = new Unidade((byte)(maior + 1), sigla, dados.Nome, dados.CasasDecimais);
        await repositorio.AdicionarAsync(nova, ct);
        CatalogoDeUnidades.Registrar(nova);
        return UnidadeDto.De(nova, 0);
    }

    /// <summary>Muda nome e casas. Sigla e id não mudam: estão nos produtos e no histórico.</summary>
    public async Task<UnidadeDto> AlterarAsync(byte id, AlterarUnidadeRequest dados, CancellationToken ct)
    {
        var atual = await Buscar(id, ct);
        var produtos = (await repositorio.ProdutosPorUnidadeAsync(ct)).GetValueOrDefault(id);
        // Diminuir as casas deixaria quantidades já gravadas fora da regra.
        if (dados.CasasDecimais < atual.CasasDecimais && produtos > 0)
            throw new ArgumentException(
                $"{atual.Sigla} está em {produtos} produto(s): as casas decimais só podem aumentar.", "casasDecimais");

        var nova = atual.Com(nome: dados.Nome, casas: dados.CasasDecimais);
        await repositorio.AtualizarAsync(nova, ct);
        CatalogoDeUnidades.Registrar(nova);
        return UnidadeDto.De(nova, produtos);
    }

    /// <summary>Desativada não entra em produto novo; quem já usa continua normal.</summary>
    public async Task<UnidadeDto> DefinirAtivaAsync(byte id, bool ativa, CancellationToken ct)
    {
        var nova = (await Buscar(id, ct)).Com(ativa: ativa);
        await repositorio.AtualizarAsync(nova, ct);
        CatalogoDeUnidades.Registrar(nova);
        return UnidadeDto.De(nova, (await repositorio.ProdutosPorUnidadeAsync(ct)).GetValueOrDefault(id));
    }

    public async Task RemoverAsync(byte id, CancellationToken ct)
    {
        var atual = await Buscar(id, ct);
        if (atual.DoSistema)
            throw new ArgumentException($"{atual.Sigla} é do sistema e não se apaga: desative se não usar.", "id");
        var produtos = (await repositorio.ProdutosPorUnidadeAsync(ct)).GetValueOrDefault(id);
        if (produtos > 0)
            throw new ArgumentException(
                $"{atual.Sigla} está em {produtos} produto(s): desative em vez de apagar.", "id");
        await repositorio.RemoverAsync(id, ct);
        CatalogoDeUnidades.Esquecer(atual);
    }

    /// <summary>Lê o banco e põe no catálogo desta API (as criadas em outra API também).</summary>
    public async Task<List<Unidade>> RecarregarCatalogoAsync(CancellationToken ct)
    {
        var unidades = await repositorio.ListarAsync(ct);
        foreach (var u in unidades)
            CatalogoDeUnidades.Registrar(u);
        return unidades;
    }

    private async Task<Unidade> Buscar(byte id, CancellationToken ct) =>
        (await repositorio.ListarAsync(ct)).FirstOrDefault(u => u.Id == id)
        ?? throw new RecursoNaoEncontradoException("Unidade não encontrada.");
}
