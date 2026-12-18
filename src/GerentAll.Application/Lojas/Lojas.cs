using GerentAll.Domain.Enums;
using GerentAll.Domain.ValueObjects;
using GerentAll.Domain.Entities;
using GerentAll.Domain.Precos;

namespace GerentAll.Application.Lojas;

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
    int DiasAlertaValidade = 7,
    string? InscricaoEstadual = null,
    string? Cep = null,
    string? Logradouro = null,
    string? Numero = null,
    string? Complemento = null,
    string? Bairro = null,
    AmbienteDaNfce AmbienteNfce = AmbienteDaNfce.Homologacao,
    int SerieNfce = 1,
    string? CscId = null,
    // Só na ida: o CSC novo. Vazio mantém o guardado. A API nunca devolve o CSC.
    string? Csc = null,
    // Só na volta: se há CSC guardado e o que falta para emitir NFC-e.
    bool CscConfigurado = false,
    IReadOnlyList<string>? PendenciasNfce = null,
    // Null mantém a tolerância guardada (clientes que ainda não mandam o campo).
    decimal? ToleranciaDiferencaCaixa = null,
    // Regras do fiado (multa, juros ao mês e dias de tolerância). Null mantém o guardado.
    decimal? MultaDeAtrasoPercentual = null,
    decimal? JurosAoMesPercentual = null,
    int? DiasToleranciaDoFiado = null)
{
    public static LojaDto De(Loja l) =>
        new(l.Nome, l.Cnpj?.Valor, l.Uf, l.Municipio, l.CodigoMunicipio, l.Regime,
            l.Despesas.ImpostoPercentual, l.Despesas.TaxaCartaoPercentual, l.Despesas.DespesasFixasPercentual,
            l.DiasAlertaValidade,
            l.InscricaoEstadual, l.Cep, l.Logradouro, l.Numero, l.Complemento, l.Bairro,
            l.AmbienteNfce, l.SerieNfce, l.CscId,
            Csc: null,
            CscConfigurado: l.Csc is not null,
            PendenciasNfce: l.PendenciasDaNfce(),
            ToleranciaDiferencaCaixa: l.ToleranciaDiferencaCaixa,
            MultaDeAtrasoPercentual: l.MultaDeAtrasoPercentual,
            JurosAoMesPercentual: l.JurosAoMesPercentual,
            DiasToleranciaDoFiado: l.DiasToleranciaDoFiado);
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
                : throw new ArgumentException("CNPJ da empresa inválido.", "cnpj");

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
        loja.AlterarInscricaoEstadual(dados.InscricaoEstadual);
        loja.AlterarEndereco(dados.Cep, dados.Logradouro, dados.Numero, dados.Complemento, dados.Bairro);
        loja.AlterarNfce(dados.AmbienteNfce, dados.SerieNfce, dados.CscId, dados.Csc);
        if (dados.ToleranciaDiferencaCaixa is { } tolerancia)
            loja.AlterarToleranciaDiferencaCaixa(tolerancia);
        if (dados.MultaDeAtrasoPercentual is not null || dados.JurosAoMesPercentual is not null
            || dados.DiasToleranciaDoFiado is not null)
            loja.AlterarRegrasDoFiado(dados.MultaDeAtrasoPercentual ?? loja.MultaDeAtrasoPercentual,
                dados.JurosAoMesPercentual ?? loja.JurosAoMesPercentual,
                dados.DiasToleranciaDoFiado ?? loja.DiasToleranciaDoFiado);
        loja.AlterarDespesas(new ParametrosDeVenda(
            dados.ImpostoVendaPercentual, dados.TaxaCartaoPercentual, dados.DespesasFixasPercentual));

        await repositorio.SalvarAsync(ct);
        return LojaDto.De(loja);
    }
}
