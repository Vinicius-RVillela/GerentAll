using Mercadinho.Domain.Enums;
using Mercadinho.Domain.ValueObjects;
using Mercadinho.Domain.Entities;
using Mercadinho.Domain.Precos;

namespace Mercadinho.Application.Lojas;

public record LojaDto(
    string Nome,
    string? Cnpj,
    string? Uf,
    string? Municipio,
    string? CodigoMunicipio,
    RegimeTributario? Regime,
    decimal ImpostoVendaPercentual = 0,
    decimal TaxaCartaoPercentual = 0,
    decimal DespesasFixasPercentual = 0,
    int DiasAlertaValidade = 7)
{
    public static LojaDto De(Loja l) =>
        new(l.Nome, l.Cnpj?.Valor, l.Uf, l.Municipio, l.CodigoMunicipio, l.Regime,
            l.Despesas.ImpostoPercentual, l.Despesas.TaxaCartaoPercentual, l.Despesas.DespesasFixasPercentual,
            l.DiasAlertaValidade);
}

public interface ILojaRepositorio
{
    Task<Loja?> BuscarAsync(CancellationToken ct);
    void Adicionar(Loja loja);
    Task SalvarAsync(CancellationToken ct);
}

/// <summary>Dados da própria loja: uma linha só, criada no primeiro salvar.</summary>
public class LojaService(ILojaRepositorio repositorio)
{
    public async Task<LojaDto?> BuscarAsync(CancellationToken ct) =>
        await repositorio.BuscarAsync(ct) is { } loja ? LojaDto.De(loja) : null;

    public async Task<LojaDto> SalvarAsync(LojaDto dados, CancellationToken ct)
    {
        Cnpj? cnpj = null;
        if (!string.IsNullOrWhiteSpace(dados.Cnpj))
            cnpj = Cnpj.TentarCriar(dados.Cnpj, out var lido)
                ? lido
                : throw new ArgumentException("CNPJ da loja inválido.", "cnpj");

        var loja = await repositorio.BuscarAsync(ct);
        if (loja is null)
        {
            loja = new Loja(dados.Nome);
            repositorio.Adicionar(loja);
        }
        else
            loja.AlterarNome(dados.Nome);

        loja.DefinirCnpj(cnpj);
        loja.AlterarLocal(dados.Uf, dados.Municipio, dados.CodigoMunicipio);
        loja.AlterarRegime(dados.Regime);
        loja.AlterarDiasAlertaValidade(dados.DiasAlertaValidade);
        loja.AlterarDespesas(new ParametrosDeVenda(
            dados.ImpostoVendaPercentual, dados.TaxaCartaoPercentual, dados.DespesasFixasPercentual));

        await repositorio.SalvarAsync(ct);
        return LojaDto.De(loja);
    }
}
