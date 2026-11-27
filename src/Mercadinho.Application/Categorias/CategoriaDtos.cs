using Mercadinho.Domain.Entities;

namespace Mercadinho.Application.Categorias;

/// <summary>O que a API devolve sobre uma categoria.</summary>
public record CategoriaDto(Guid Id, string Nome, bool Ativo)
{
    public static CategoriaDto De(Categoria c) => new(c.Id, c.Nome, c.Ativo);
}

/// <summary>Dados para cadastrar ou renomear uma categoria.</summary>
public record SalvarCategoriaRequest(string Nome);
