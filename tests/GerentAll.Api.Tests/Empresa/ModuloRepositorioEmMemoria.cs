using GerentAll.Application.Empresa;
using GerentAll.Domain.Empresa;

namespace GerentAll.Api.Tests.Empresa;

/// <summary>Módulos de mentira. Vazio = tudo ligado, como num banco que veio da 1.0.</summary>
public class ModuloRepositorioEmMemoria : IModuloRepositorio
{
    public List<ModuloDaEmpresa> Linhas { get; } = [];
    public int Salvamentos { get; private set; }

    public Task<List<ModuloDaEmpresa>> ListarAsync(CancellationToken ct) => Task.FromResult(Linhas.ToList());
    public void Adicionar(ModuloDaEmpresa modulo) => Linhas.Add(modulo);

    public Task SalvarAsync(CancellationToken ct)
    {
        Salvamentos++;
        return Task.CompletedTask;
    }
}

/// <summary>Impede desligar um módulo, como o fiado com conta em aberto.</summary>
public class ImpedimentoFalso(Modulo modulo) : IImpedimentoDeDesligar
{
    public Modulo Modulo { get; } = modulo;
    public string? Motivo { get; set; }
    public Task<string?> MotivoAsync(CancellationToken ct) => Task.FromResult(Motivo);
}
