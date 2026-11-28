using Mercadinho.Application.Comum;
using Mercadinho.Application.Fornecedores;
using Mercadinho.Application.Lojas;
using Mercadinho.Domain.Entities;
using Mercadinho.Domain.Enums;
using Mercadinho.Domain.ValueObjects;

namespace Mercadinho.Api.Tests.Fornecedores;

public class LojaRepositorioEmMemoria : ILojaRepositorio
{
    public Loja? Loja { get; set; }

    public Task<Loja?> BuscarAsync(CancellationToken ct) => Task.FromResult(Loja);
    public void Adicionar(Loja loja) => Loja = loja;
    public Task SalvarAsync(CancellationToken ct) => Task.CompletedTask;
}

/// <summary>Receita de mentira: conhece um CNPJ e pode fingir que está fora do ar.</summary>
public class ConsultaCnpjFalsa : IConsultaCnpj
{
    public bool ForaDoAr { get; set; }

    public Task<DadosDaReceita?> ConsultarAsync(Cnpj cnpj, CancellationToken ct)
    {
        if (ForaDoAr)
            throw new ServicoIndisponivelException("A consulta de CNPJ não respondeu.");

        DadosDaReceita? dados = cnpj.Valor == "11222333000181"
            ? new(cnpj.Valor, "DISTRIBUIDORA EXEMPLO LTDA", "DISTRIBUIDORA", TipoDeFornecedor.Empresa,
                SituacaoCadastral.Ativa, new DateOnly(2005, 11, 3), RegimeTributario.SimplesNacional,
                "MG", "Belo Horizonte", "3106200", "(31) 0000-0001", null, "4639701 - Comércio atacadista",
                new DateOnly(2026, 11, 28))
            : null;
        return Task.FromResult(dados);
    }
}
