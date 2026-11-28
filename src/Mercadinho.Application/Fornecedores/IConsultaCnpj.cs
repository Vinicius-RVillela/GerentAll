using Mercadinho.Domain.ValueObjects;

namespace Mercadinho.Application.Fornecedores;

/// <summary>
/// Busca os dados públicos de um CNPJ na Receita (por um serviço de fora).
/// Devolve null se o CNPJ não existir e lança ServicoIndisponivelException
/// se o serviço não responder.
/// </summary>
public interface IConsultaCnpj
{
    Task<DadosDaReceita?> ConsultarAsync(Cnpj cnpj, CancellationToken ct);
}
