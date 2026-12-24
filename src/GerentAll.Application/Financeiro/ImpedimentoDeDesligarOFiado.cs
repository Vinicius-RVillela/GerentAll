using System.Globalization;
using GerentAll.Application.Empresa;
using GerentAll.Domain.Empresa;

namespace GerentAll.Application.Financeiro;

/// <summary>Com dívida de cliente em aberto o fiado não desliga: as telas de cobrar e receber sumiriam junto.</summary>
public class ImpedimentoDeDesligarOFiado(IContaAReceberRepositorio contas) : IImpedimentoDeDesligar
{
    public Modulo Modulo => Modulo.Fiado;

    public async Task<string?> MotivoAsync(CancellationToken ct)
    {
        var devendo = (await contas.EmAbertoAsync(ct)).Where(c => c.Saldo > 0).ToList();
        return devendo.Count == 0
            ? null
            : string.Create(CultureInfo.GetCultureInfo("pt-BR"),
                $"há R$ {devendo.Sum(c => c.Saldo):N2} em aberto em {devendo.Count} conta(s) a receber. Receba essas contas antes.");
    }
}
