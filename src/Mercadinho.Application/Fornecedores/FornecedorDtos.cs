using Mercadinho.Domain.Entities;
using Mercadinho.Domain.Enums;
using Mercadinho.Domain.Fiscal;

namespace Mercadinho.Application.Fornecedores;

/// <summary>O que a API devolve sobre um fornecedor.</summary>
public record FornecedorDto(
    Guid Id,
    int Codigo,
    TipoDeFornecedor Tipo,
    string Documento,
    string DocumentoFormatado,
    string RazaoSocial,
    string? NomeFantasia,
    string? Telefone,
    string? Email,
    bool Ativo,
    SituacaoCadastral? Situacao,
    DateOnly? SituacaoConsultadaEm,
    // Regime, alíquotas e inscrições: vazio (null) para o Operador.
    DadosFiscais? Fiscal)
{
    public FornecedorDto SemFiscal() => this with { Fiscal = null };

    public static FornecedorDto De(Fornecedor f) => new(
        f.Id, f.Codigo, f.Tipo, f.Documento, f.DocumentoFormatado, f.RazaoSocial,
        f.NomeFantasia, f.Telefone, f.Email, f.Ativo,
        f.Situacao, f.SituacaoConsultadaEm, f.Fiscal);
}

/// <summary>Dados para cadastrar ou alterar um fornecedor. Documento é o CNPJ ou o CPF.</summary>
public record SalvarFornecedorRequest(
    TipoDeFornecedor Tipo,
    string Documento,
    string RazaoSocial,
    string? NomeFantasia = null,
    string? Telefone = null,
    string? Email = null,
    SituacaoCadastral? Situacao = null,
    DateOnly? SituacaoConsultadaEm = null,
    DadosFiscais? Fiscal = null);

/// <summary>O que a Receita Federal tem sobre um CNPJ, já no formato do cadastro.</summary>
public record DadosDaReceita(
    string Cnpj,
    string RazaoSocial,
    string? NomeFantasia,
    TipoDeFornecedor Tipo,
    SituacaoCadastral? Situacao,
    DateOnly? DataDaSituacao,
    RegimeTributario? Regime,
    string? Uf,
    string? Municipio,
    string? CodigoMunicipio,
    string? Telefone,
    string? Email,
    string? AtividadePrincipal,
    DateOnly ConsultadoEm);
