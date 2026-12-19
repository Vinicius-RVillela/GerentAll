using GerentAll.Api.Autenticacao;
using GerentAll.Application.Comum;
using GerentAll.Application.Importacao;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;

namespace GerentAll.Api.Controllers;

/// <summary>
/// Importação de produtos e clientes de uma planilha (CSV). Cada cadastro tem duas chamadas: a prévia lê e confere
/// o arquivo sem gravar nada; a importação grava. Só Gerente e Admin.
/// </summary>
[ApiController]
[Route("api/importacao")]
[Authorize(Roles = Perfis.Gestao)]
public class ImportacaoController(
    ImportacaoDeProdutosService produtos, ImportacaoDeClientesService clientes, IUsuarioAtual usuario) : ControllerBase
{
    [HttpPost("produtos/previa")]
    public Task<PreviaDaImportacaoDto> PreviaDeProdutos(ImportarProdutosRequest dados, CancellationToken ct) =>
        produtos.PreviaAsync(dados, ct);

    [HttpPost("produtos")]
    public Task<ResultadoDaImportacaoDto> ImportarProdutos(ImportarProdutosRequest dados, CancellationToken ct) =>
        produtos.ImportarAsync(dados, usuario.IdObrigatorio(), ct);

    [HttpPost("clientes/previa")]
    public Task<PreviaDeClientesDto> PreviaDeClientes(ImportarClientesRequest dados, CancellationToken ct) =>
        clientes.PreviaAsync(dados, ct);

    [HttpPost("clientes")]
    public Task<ResultadoDeClientesDto> ImportarClientes(ImportarClientesRequest dados, CancellationToken ct) =>
        clientes.ImportarAsync(dados, ct);
}
