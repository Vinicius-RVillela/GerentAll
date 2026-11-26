using Mercadinho.Domain.Entities;

namespace Mercadinho.Application.Fornecedores;

/// <summary>O que a API devolve sobre um fornecedor.</summary>
public record FornecedorDto(
    Guid Id,
    string Cnpj,
    string CnpjFormatado,
    string RazaoSocial,
    string? NomeFantasia,
    string? Telefone,
    string? Email,
    bool Ativo)
{
    public static FornecedorDto De(Fornecedor f) => new(
        f.Id, f.Cnpj.Valor, f.Cnpj.Formatado, f.RazaoSocial,
        f.NomeFantasia, f.Telefone, f.Email, f.Ativo);
}

/// <summary>Dados para cadastrar ou alterar um fornecedor.</summary>
public record SalvarFornecedorRequest(
    string Cnpj,
    string RazaoSocial,
    string? NomeFantasia,
    string? Telefone,
    string? Email);
