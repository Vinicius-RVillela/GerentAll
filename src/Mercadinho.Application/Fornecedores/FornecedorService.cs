using Mercadinho.Application.Comum;
using Mercadinho.Application.Lojas;
using Mercadinho.Domain.Entities;
using Mercadinho.Domain.Enums;
using Mercadinho.Domain.Fiscal;
using Mercadinho.Domain.ValueObjects;

namespace Mercadinho.Application.Fornecedores;

/// <summary>
/// Casos de uso do cadastro de fornecedores. As regras de cada campo
/// ficam na entidade <see cref="Fornecedor"/>; aqui ficam as regras que
/// dependem de outros registros, como o CNPJ não poder se repetir.
/// </summary>
public class FornecedorService(
    IFornecedorRepositorio repositorio,
    ILojaRepositorio lojas,
    IConsultaCnpj receita,
    TimeProvider relogio)
{
    public async Task<List<FornecedorDto>> ListarAsync(
        string? busca, bool incluirInativos, CancellationToken ct)
    {
        var fornecedores = await repositorio.ListarAsync(busca, incluirInativos, ct);
        return fornecedores.Select(FornecedorDto.De).ToList();
    }

    public async Task<FornecedorDto> BuscarAsync(Guid id, CancellationToken ct) =>
        FornecedorDto.De(await Carregar(id, ct));

    public async Task<FornecedorDto> CriarAsync(
        SalvarFornecedorRequest dados, CancellationToken ct)
    {
        var fornecedor = ConferirTipo(dados.Tipo) == TipoDeFornecedor.PessoaFisica
            ? new Fornecedor(LerCpf(dados.Documento), dados.RazaoSocial)
            : new Fornecedor(LerCnpj(dados.Documento), dados.RazaoSocial, dados.Tipo);
        Aplicar(fornecedor, dados);
        await GarantirDocumentoLivre(fornecedor, ct);

        repositorio.Adicionar(fornecedor);
        await repositorio.SalvarAsync(ct);
        return FornecedorDto.De(fornecedor);
    }

    public async Task<FornecedorDto> AtualizarAsync(
        Guid id, SalvarFornecedorRequest dados, CancellationToken ct)
    {
        var fornecedor = await Carregar(id, ct);
        if (ConferirTipo(dados.Tipo) == TipoDeFornecedor.PessoaFisica)
            fornecedor.DefinirCpf(LerCpf(dados.Documento));
        else
            fornecedor.DefinirCnpj(LerCnpj(dados.Documento), dados.Tipo);
        Aplicar(fornecedor, dados);
        await GarantirDocumentoLivre(fornecedor, ct);

        await repositorio.SalvarAsync(ct);
        return FornecedorDto.De(fornecedor);
    }

    public async Task DesativarAsync(Guid id, CancellationToken ct)
    {
        var fornecedor = await Carregar(id, ct);
        fornecedor.Desativar();
        await repositorio.SalvarAsync(ct);
    }

    /// <summary>
    /// Apaga o cadastro, como no pedido de eliminação do titular (LGPD,
    /// art. 18, VI). Com nota importada ou conta a pagar não apaga: a nota e a
    /// conta têm que ser guardadas (art. 16, I), e o cadastro fica só desativado.
    /// </summary>
    public async Task ApagarAsync(Guid id, CancellationToken ct)
    {
        var fornecedor = await Carregar(id, ct);
        if (await repositorio.TemNotasAsync(id, ct))
            throw new ConflitoException(
                "Este fornecedor tem notas fiscais importadas, que precisam ser guardadas. Desative o cadastro em vez de apagar.");
        // Conta lançada à mão também é registro contábil (e o banco não deixa apagar o fornecedor dela).
        if (await repositorio.TemContasAsync(id, ct))
            throw new ConflitoException(
                "Este fornecedor tem contas a pagar lançadas, que precisam ser guardadas. Desative o cadastro em vez de apagar.");
        await repositorio.ApagarAsync(fornecedor, ct);
        await repositorio.SalvarAsync(ct);
    }

    public async Task AtivarAsync(Guid id, CancellationToken ct)
    {
        var fornecedor = await Carregar(id, ct);
        fornecedor.Ativar();
        await repositorio.SalvarAsync(ct);
    }

    /// <summary>
    /// Resumo fiscal de um cadastro ainda em edição: não precisa de CNPJ
    /// nem razão social, só confere os dados fiscais.
    /// </summary>
    public async Task<IReadOnlyList<AvisoFiscal>> ResumoFiscalAsync(
        SalvarFornecedorRequest dados, CancellationToken ct)
    {
        var tipo = ConferirTipo(dados.Tipo);
        var fiscal = (dados.Fiscal ?? new DadosFiscais()).Normalizar(tipo);
        var situacao = tipo == TipoDeFornecedor.PessoaFisica ? null : dados.Situacao;
        var perfil = new PerfilDoFornecedor(tipo, situacao, situacao is null ? null : dados.SituacaoConsultadaEm, fiscal);

        return AnaliseFiscal.Avaliar(perfil, await lojas.BuscarAsync(ct), Hoje());
    }

    public async Task<DadosDaReceita> ConsultarCnpjAsync(string cnpj, CancellationToken ct) =>
        await receita.ConsultarAsync(LerCnpj(cnpj), ct)
        ?? throw new RecursoNaoEncontradoException("CNPJ não encontrado na Receita Federal.");

    private DateOnly Hoje() => DateOnly.FromDateTime(relogio.GetLocalNow().DateTime);

    private async Task<Fornecedor> Carregar(Guid id, CancellationToken ct) =>
        await repositorio.BuscarAsync(id, ct)
        ?? throw new RecursoNaoEncontradoException($"Fornecedor {id} não encontrado.");

    private static TipoDeFornecedor ConferirTipo(TipoDeFornecedor tipo) =>
        Enum.IsDefined(tipo) ? tipo : throw new ArgumentException("Tipo de fornecedor inválido.", "tipo");

    private static Cnpj LerCnpj(string? texto) =>
        Cnpj.TentarCriar(texto, out var cnpj)
            ? cnpj
            : throw new ArgumentException("CNPJ inválido.", "documento");

    private static Cpf LerCpf(string? texto) =>
        Cpf.TentarCriar(texto, out var cpf)
            ? cpf
            : throw new ArgumentException("CPF inválido.", "documento");

    private async Task GarantirDocumentoLivre(Fornecedor f, CancellationToken ct)
    {
        var emUso = f.Cnpj is { } cnpj
            ? await repositorio.CnpjEmUsoAsync(cnpj, f.Id, ct)
            : await repositorio.CpfEmUsoAsync(f.Cpf!.Value, f.Id, ct);
        if (emUso)
            throw new ConflitoException(
                $"Já existe um fornecedor com o {(f.Cnpj is null ? "CPF" : "CNPJ")} {f.DocumentoFormatado}.");
    }

    // Os campos opcionais aceitam null ou texto em branco e ficam vazios.
    private static void Aplicar(Fornecedor f, SalvarFornecedorRequest dados)
    {
        f.AlterarRazaoSocial(dados.RazaoSocial);
        f.AlterarNomeFantasia(dados.NomeFantasia);
        f.AlterarTelefone(dados.Telefone);
        f.AlterarEmail(dados.Email);
        f.RegistrarSituacao(dados.Situacao, dados.SituacaoConsultadaEm);
        f.AlterarDadosFiscais(dados.Fiscal ?? new DadosFiscais());
    }
}
