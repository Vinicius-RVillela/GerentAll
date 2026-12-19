using System.Net;
using System.Net.Http.Json;
using GerentAll.Api.Tests.Auditoria;
using GerentAll.Api.Tests.Categorias;
using GerentAll.Api.Tests.Clientes;
using GerentAll.Api.Tests.Empresa;
using GerentAll.Api.Tests.Estoque;
using GerentAll.Api.Tests.Fornecedores;
using GerentAll.Api.Tests.Produtos;
using GerentAll.Api.Tests.Vendas;
using GerentAll.Application.Auditoria;
using GerentAll.Application.Categorias;
using GerentAll.Application.Clientes;
using GerentAll.Application.Empresa;
using GerentAll.Application.Estoque;
using GerentAll.Application.Fornecedores;
using GerentAll.Application.Lojas;
using GerentAll.Application.Nfce;
using GerentAll.Application.Produtos;
using GerentAll.Application.Vendas;
using GerentAll.Domain.Auditoria;
using GerentAll.Domain.Empresa;
using GerentAll.Domain.Entities;
using GerentAll.Domain.Enums;
using GerentAll.Domain.Fiscal;
using GerentAll.Domain.ValueObjects;
using GerentAll.Domain.Vendas;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.AspNetCore.TestHost;
using Microsoft.Extensions.DependencyInjection;

namespace GerentAll.Api.Tests.Nfce;

/// <summary>A fila da NFC-e: entra com o módulo ligado, nunca derruba a venda e nunca autoriza sozinha.</summary>
public class NfceApiTests : IDisposable
{
    private const string Cpf = "529.982.247-25";

    private readonly ApiFactory _factory = new();
    private readonly WebApplicationFactory<Program> _app;
    private readonly HttpClient _gestao;
    private readonly HttpClient _gerente;
    private readonly HttpClient _caixa;
    private readonly EstoqueRepositorioEmMemoria _estoque = new();
    private readonly PdvRepositorioEmMemoria _pdv;
    private readonly NfceRepositorioEmMemoria _nfce = new();
    private readonly TransmissorDeTeste _transmissor = new();
    private readonly CertificadoDeTeste _certificado = new();
    private readonly LojaRepositorioEmMemoria _lojas = new();
    private readonly ModuloRepositorioEmMemoria _modulos = new();

    public NfceApiTests()
    {
        _pdv = new PdvRepositorioEmMemoria(_estoque);
        _app = _factory.WithWebHostBuilder(b => b.ConfigureTestServices(s =>
        {
            s.AddSingleton<IProdutoRepositorio, ProdutoRepositorioEmMemoria>();
            s.AddSingleton<ICategoriaRepositorio, CategoriaRepositorioEmMemoria>();
            s.AddSingleton<IFornecedorRepositorio, FornecedorRepositorioEmMemoria>();
            s.AddSingleton<ILojaRepositorio>(_lojas);
            s.AddSingleton<IClienteRepositorio, ClienteRepositorioEmMemoria>();
            s.AddSingleton<IEstoqueRepositorio>(_estoque);
            s.AddSingleton<IPdvRepositorio>(_pdv);
            s.AddSingleton<INfceRepositorio>(_nfce);
            s.AddSingleton<ITransmissorFiscal>(_transmissor);
            s.AddSingleton<ICertificadoFiscal>(_certificado);
            s.AddSingleton<IModuloRepositorio>(_modulos);
        }));
        _gestao = _app.CreateClient();
        _gestao.DefaultRequestHeaders.Authorization = ApiFactory.CabecalhoDeAdmin(_app.Services);
        _gerente = _app.CreateClient();
        _gerente.DefaultRequestHeaders.Authorization = ApiFactory.Cabecalho(_app.Services,
            new Usuario("Gerente de teste", "gerente@teste.local", "hash-qualquer", Perfil.Gerente));
        _caixa = _app.CreateClient();
        _caixa.DefaultRequestHeaders.Authorization = ApiFactory.Cabecalho(_app.Services,
            new Usuario("Operadora do caixa", "caixa@teste.local", "hash-qualquer", Perfil.Operador));
    }

    public void Dispose()
    {
        _gestao.Dispose();
        _gerente.Dispose();
        _caixa.Dispose();
        _factory.Dispose();
    }

    // ---------------------------------------------------------------- apoio

    private void LigarNfce()
    {
        _modulos.Linhas.Add(new ModuloDaEmpresa(Modulo.Nfce, true));
        _app.Services.GetRequiredService<CacheDeModulos>().Esquecer();
    }

    private async Task<T> Ok<T>(Task<HttpResponseMessage> chamada)
    {
        var r = await chamada;
        Assert.True(r.IsSuccessStatusCode, await r.Content.ReadAsStringAsync());
        return (await r.Content.ReadFromJsonAsync<T>())!;
    }

    private static async Task<string?> Detalhe(HttpResponseMessage r) =>
        (await r.Content.ReadFromJsonAsync<ProblemDetails>())?.Detail;

    /// <summary>Todos os dados da empresa que a NFC-e pede: sem pendência.</summary>
    private void EmpresaCompleta()
    {
        var loja = new Loja("Mercado do Zé");
        loja.DefinirCnpj(Cnpj.Criar("11222333000181"));
        loja.AlterarLocal("SP", "São Paulo", "3550308");
        loja.AlterarRegime(RegimeTributario.SimplesNacional);
        loja.AlterarInscricaoEstadual("110042490114");
        loja.AlterarEndereco("01001000", "Praça da Sé", "100", null, "Sé");
        loja.AlterarNfce(AmbienteDaNfce.Homologacao, 1, "1", "ABCDEFGHIJKLMNOP1234");
        _lojas.Loja = loja;
        _certificado.Atual = new CertificadoDto(true, new DateTime(2027, 12, 20, 0, 0, 0, DateTimeKind.Utc), null);
    }

    private async Task<ProdutoDto> Produto(string nome, decimal preco, string? ncm = "04012010", TipoDeItem? tipo = null)
    {
        var p = await Ok<ProdutoDto>(_gestao.PostAsJsonAsync("/api/produtos",
            new SalvarProdutoRequest(nome, Unidade.UN, preco, preco / 2, Fiscal: new FiscalDoProdutoRequest(ncm), Tipo: tipo)));
        if (tipo != TipoDeItem.Servico)
            await Ok<MovimentacaoDto>(_gestao.PostAsJsonAsync($"/api/estoque/{p.Id}/entrada", new EntradaRequest(100)));
        return p;
    }

    private async Task AbrirCaixa() =>
        await Ok<SessaoDeCaixaDto>(_caixa.PostAsJsonAsync("/api/pdv/caixa/abrir", new AbrirCaixaRequest(100)));

    private Task<HttpResponseMessage> Vender(ProdutoDto produto, string? cpf = null, Guid? chave = null) =>
        _caixa.PostAsJsonAsync("/api/pdv/vendas", new NovaVendaRequest(null, [new ItemDaVendaRequest(produto.Id, 2)],
            [new PagamentoRequest(FormaDePagamento.Dinheiro, produto.PrecoVenda * 2)], ChaveDeIdempotencia: chave, CpfNaNota: cpf));

    private async Task<VendaFinalizadaDto> VenderOk(ProdutoDto produto, string? cpf = null) =>
        (await (await Vender(produto, cpf)).Content.ReadFromJsonAsync<VendaFinalizadaDto>())!;

    // ---------------------------------------------------------------- a fila

    [Fact]
    public async Task Com_o_modulo_desligado_a_venda_nao_entra_na_fila_e_o_cpf_e_ignorado()
    {
        var leite = await Produto("Leite", 5.99m);
        await AbrirCaixa();

        var venda = await VenderOk(leite, Cpf);

        Assert.Equal(1L, venda.Numero);
        Assert.Empty(_nfce.Dados);
        Assert.Equal(HttpStatusCode.Forbidden, (await _gestao.GetAsync("/api/nfce/situacao")).StatusCode);
        Assert.Null((await Ok<CupomDaVendaDto>(_caixa.GetAsync("/api/pdv/vendas/1/cupom"))).Nfce);
    }

    [Fact]
    public async Task Com_o_modulo_ligado_a_venda_entra_pendente_sem_numero_nem_protocolo()
    {
        LigarNfce();
        var leite = await Produto("Leite", 5.99m);
        await AbrirCaixa();

        var venda = await VenderOk(leite);

        var nota = Assert.Single(_nfce.Dados);
        Assert.Equal((venda.Id, venda.Numero, SituacaoDoDocumentoFiscal.Pendente), (nota.VendaId, nota.NumeroDaVenda, nota.Situacao));
        Assert.Null(nota.Numero);
        Assert.Null(nota.Chave);
        Assert.Null(nota.Protocolo);
        Assert.Null(nota.CpfDoConsumidor);
        Assert.Equal(0, _nfce.NumerosPedidos);
    }

    [Fact]
    public async Task O_cpf_na_nota_fica_so_na_nota_e_a_lista_mostra_mascarado()
    {
        LigarNfce();
        var leite = await Produto("Leite", 5.99m);
        await AbrirCaixa();
        await VenderOk(leite, Cpf);

        Assert.Equal("52998224725", Assert.Single(_nfce.Dados).CpfDoConsumidor);

        var bruto = await (await _gestao.GetAsync("/api/nfce/documentos")).Content.ReadAsStringAsync();
        Assert.Contains("***.982.247-**", bruto);
        Assert.DoesNotContain("52998224725", bruto);
        Assert.DoesNotContain("529.982.247-25", bruto);
    }

    [Fact]
    public async Task Cpf_na_nota_invalido_volta_para_o_caixa_e_a_venda_nao_fecha()
    {
        LigarNfce();
        var leite = await Produto("Leite", 5.99m);
        await AbrirCaixa();

        var resposta = await Vender(leite, "111.111.111-11");

        Assert.Equal(HttpStatusCode.BadRequest, resposta.StatusCode);
        Assert.Equal("O CPF na nota é inválido.", await Detalhe(resposta));
        Assert.Empty(_pdv.Vendas);
        Assert.Empty(_nfce.Dados);
        Assert.Equal(100m, await _estoque.SaldoAsync(leite.Id, default));
    }

    [Fact]
    public async Task Reenviar_a_mesma_venda_nao_duplica_a_nota()
    {
        LigarNfce();
        var leite = await Produto("Leite", 5.99m);
        await AbrirCaixa();
        var chave = Guid.NewGuid();

        var primeira = await (await Vender(leite, null, chave)).Content.ReadFromJsonAsync<VendaFinalizadaDto>();
        var segunda = await (await Vender(leite, null, chave)).Content.ReadFromJsonAsync<VendaFinalizadaDto>();

        Assert.Equal(primeira!.Id, segunda!.Id);
        Assert.Single(_pdv.Vendas);
        Assert.Single(_nfce.Dados);
    }

    [Fact]
    public async Task Se_a_fila_da_nfce_cair_a_venda_fecha_e_o_cupom_sai_do_mesmo_jeito()
    {
        LigarNfce();
        var leite = await Produto("Leite", 5.99m);
        await AbrirCaixa();
        _nfce.FalharAoSalvar = true;

        var resposta = await Vender(leite);

        Assert.Equal(HttpStatusCode.OK, resposta.StatusCode);
        Assert.Single(_pdv.Vendas);
        Assert.Empty(_nfce.Dados);
        var cupom = await Ok<CupomDaVendaDto>(_caixa.GetAsync("/api/pdv/vendas/1/cupom"));
        Assert.Equal(1L, cupom.Numero);
        Assert.Null(cupom.Nfce);
        Assert.Equal(98m, await _estoque.SaldoAsync(leite.Id, default));
    }

    [Fact]
    public async Task O_cupom_diz_que_a_nota_esta_pendente_e_nao_mostra_cpf()
    {
        LigarNfce();
        var leite = await Produto("Leite", 5.99m);
        await AbrirCaixa();
        await VenderOk(leite, Cpf);

        var cupom = await Ok<CupomDaVendaDto>(_caixa.GetAsync("/api/pdv/vendas/1/cupom"));

        Assert.Equal(SituacaoDoDocumentoFiscal.Pendente, cupom.Nfce!.Situacao);
        Assert.Equal("NFC-e pendente: esta venda ainda não tem nota autorizada", cupom.Nfce.Texto);
        Assert.Null(cupom.Nfce.Protocolo);
        var bruto = await (await _caixa.GetAsync("/api/pdv/vendas/1/cupom")).Content.ReadAsStringAsync();
        Assert.DoesNotContain("52998224725", bruto);
    }

    [Fact]
    public async Task Venda_da_contingencia_nao_entra_na_fila()
    {
        LigarNfce();
        using var escopo = _app.Services.CreateScope();
        var servico = escopo.ServiceProvider.GetRequiredService<NfceService>();

        var resultado = await servico.RegistrarDaVendaAsync(Guid.NewGuid(), Venda.PrimeiroNumeroDaContingencia + 1, null, default);

        Assert.Null(resultado);
        Assert.Empty(_nfce.Dados);
    }

    // ---------------------------------------------------------------- situação, lista e prévia

    [Fact]
    public async Task So_a_gestao_ve_a_nfce_e_o_operador_nao()
    {
        LigarNfce();

        Assert.Equal(HttpStatusCode.OK, (await _gerente.GetAsync("/api/nfce/situacao")).StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden, (await _caixa.GetAsync("/api/nfce/situacao")).StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden, (await _caixa.GetAsync("/api/nfce/documentos")).StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden, (await _caixa.GetAsync("/api/nfce/vendas/1/previa")).StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden, (await _caixa.PostAsync($"/api/nfce/documentos/{Guid.NewGuid()}/emitir", null)).StatusCode);
    }

    [Fact]
    public async Task A_situacao_mostra_o_que_falta_e_que_nada_pode_ser_emitido_hoje()
    {
        LigarNfce();
        _nfce.ProdutosSemNcm = 3;
        _lojas.Loja = new Loja("Mercado do Zé");

        var s = await Ok<SituacaoDaNfceDto>(_gestao.GetAsync("/api/nfce/situacao"));

        Assert.Equal((AmbienteDaNfce.Homologacao, 1, false, 3), (s.Ambiente, s.Serie, s.CscConfigurado, s.ProdutosSemNcm));
        Assert.Contains("Falta o CNPJ.", s.PendenciasDaLoja);
        Assert.Contains("Falta a inscrição estadual.", s.PendenciasDaLoja);
        Assert.False(s.Certificado.Configurado);
        Assert.Equal(("Não configurado", false), (s.Transmissor.Nome, s.Transmissor.Configurado));
        Assert.Equal(TransmissorNaoConfigurado.Explicacao, s.Transmissor.Motivo);
        Assert.False(s.ProntaParaEmitir);
    }

    [Fact]
    public async Task Mesmo_com_tudo_completo_nao_fica_pronta_sem_transmissor()
    {
        LigarNfce();
        EmpresaCompleta();

        var s = await Ok<SituacaoDaNfceDto>(_gestao.GetAsync("/api/nfce/situacao"));
        Assert.Empty(s.PendenciasDaLoja);
        Assert.True(s.Certificado.Configurado);
        Assert.False(s.ProntaParaEmitir);

        _transmissor.Configurado = true;
        Assert.True((await Ok<SituacaoDaNfceDto>(_gestao.GetAsync("/api/nfce/situacao"))).ProntaParaEmitir);

        _certificado.Atual = new CertificadoDto(true, null, "O certificado digital venceu em 01/12/2026.");
        Assert.False((await Ok<SituacaoDaNfceDto>(_gestao.GetAsync("/api/nfce/situacao"))).ProntaParaEmitir);
    }

    [Fact]
    public async Task A_lista_vem_da_venda_mais_nova_e_filtra_por_situacao()
    {
        LigarNfce();
        var leite = await Produto("Leite", 5.99m);
        await AbrirCaixa();
        for (var i = 0; i < 3; i++)
            await VenderOk(leite);
        _nfce.Dados[0].Rejeitar("Rejeição de teste.", DateTime.UtcNow);

        var todas = await Ok<PaginaDeNfceDto>(_gestao.GetAsync("/api/nfce/documentos"));
        var pendentes = await Ok<PaginaDeNfceDto>(_gestao.GetAsync("/api/nfce/documentos?situacao=Pendente"));
        var rejeitadas = await Ok<PaginaDeNfceDto>(_gestao.GetAsync("/api/nfce/documentos?situacao=Rejeitada&tamanho=1"));
        var paginada = await Ok<PaginaDeNfceDto>(_gestao.GetAsync("/api/nfce/documentos?tamanho=2&pagina=2"));

        Assert.Equal([3L, 2, 1], todas.Itens.Select(d => d.NumeroDaVenda));
        Assert.Equal([3L, 2], pendentes.Itens.Select(d => d.NumeroDaVenda));
        Assert.Equal((1, 1L), (rejeitadas.Total, rejeitadas.Itens.Single().NumeroDaVenda));
        Assert.Equal((3, 1), (paginada.Total, paginada.Itens.Count));
        Assert.Equal(HttpStatusCode.BadRequest, (await _gestao.GetAsync("/api/nfce/documentos?situacao=99")).StatusCode);
    }

    [Fact]
    public async Task A_previa_mostra_os_codigos_de_cada_item_e_o_que_falta()
    {
        LigarNfce();
        EmpresaCompleta();
        var leite = await Produto("Leite", 5.99m);
        var sabonete = await Produto("Sabonete", 3m, ncm: null);
        await AbrirCaixa();
        await Ok<VendaFinalizadaDto>(_caixa.PostAsJsonAsync("/api/pdv/vendas", new NovaVendaRequest(null,
            [new ItemDaVendaRequest(leite.Id, 2), new ItemDaVendaRequest(sabonete.Id, 1)],
            [new PagamentoRequest(FormaDePagamento.Dinheiro, 14.98m)])));

        var previa = await Ok<PreviaDaNfceDto>(_gestao.GetAsync("/api/nfce/vendas/1/previa"));

        Assert.Equal((1L, 14.98m, false), (previa.NumeroDaVenda, previa.Total, previa.Completa));
        var itemLeite = previa.Itens.Single(i => i.Nome == "Leite");
        Assert.Equal(("04012010", "5102", "102", "49", 2m, 11.98m), (itemLeite.Ncm, itemLeite.Cfop, itemLeite.SituacaoIcms,
            itemLeite.SituacaoPisCofins, itemLeite.Quantidade, itemLeite.Valor));
        Assert.Empty(itemLeite.Pendencias);
        Assert.Equal(["Falta o NCM."], previa.Itens.Single(i => i.Nome == "Sabonete").Pendencias);
        Assert.Equal(["Sabonete: Falta o NCM."], previa.Pendencias);
        Assert.Equal(SituacaoDoDocumentoFiscal.Pendente, previa.Documento!.Situacao);
        Assert.Equal(HttpStatusCode.NotFound, (await _gestao.GetAsync("/api/nfce/vendas/99/previa")).StatusCode);
    }

    [Fact]
    public async Task Servico_na_venda_aparece_como_pendencia_da_nfce()
    {
        LigarNfce();
        EmpresaCompleta();
        _modulos.Linhas.Add(new ModuloDaEmpresa(Modulo.Servicos, true));
        _app.Services.GetRequiredService<CacheDeModulos>().Esquecer();
        var entrega = await Produto("Entrega", 10m, ncm: null, tipo: TipoDeItem.Servico);
        await AbrirCaixa();
        await Ok<VendaFinalizadaDto>(_caixa.PostAsJsonAsync("/api/pdv/vendas", new NovaVendaRequest(null,
            [new ItemDaVendaRequest(entrega.Id, 1)], [new PagamentoRequest(FormaDePagamento.Dinheiro, 10m)])));

        var previa = await Ok<PreviaDaNfceDto>(_gestao.GetAsync("/api/nfce/vendas/1/previa"));

        Assert.False(previa.Completa);
        Assert.Contains(previa.Pendencias, p => p.Contains("É um serviço"));
    }

    // ---------------------------------------------------------------- emitir

    [Fact]
    public async Task Sem_transmissor_emitir_responde_o_motivo_e_nao_gasta_numero_nenhum()
    {
        LigarNfce();
        EmpresaCompleta();
        var leite = await Produto("Leite", 5.99m);
        await AbrirCaixa();
        await VenderOk(leite);
        var nota = _nfce.Dados.Single();

        var r = await _gestao.PostAsync($"/api/nfce/documentos/{nota.Id}/emitir", null);

        Assert.Equal(HttpStatusCode.Conflict, r.StatusCode);
        Assert.Equal(TransmissorNaoConfigurado.Explicacao, await Detalhe(r));
        Assert.Equal((SituacaoDoDocumentoFiscal.Pendente, (int?)null, (string?)null, 0), (nota.Situacao, nota.Numero, nota.Protocolo, nota.Tentativas));
        Assert.Equal(0, _nfce.NumerosPedidos);
        Assert.Empty(_nfce.Contadores);
        Assert.Empty(_transmissor.Pedidos);
        Assert.Equal(HttpStatusCode.NotFound, (await _gestao.PostAsync($"/api/nfce/documentos/{Guid.NewGuid()}/emitir", null)).StatusCode);
    }

    [Fact]
    public async Task O_transmissor_registrado_de_verdade_tambem_diz_que_nao_esta_configurado()
    {
        // Sem o transmissor de teste: o que o programa traz hoje.
        var puro = _factory.WithWebHostBuilder(b => b.ConfigureTestServices(s =>
        {
            s.AddSingleton<INfceRepositorio>(_nfce);
            s.AddSingleton<IModuloRepositorio>(_modulos);
        }));
        var transmissor = puro.Services.GetRequiredService<ITransmissorFiscal>();

        Assert.IsType<TransmissorNaoConfigurado>(transmissor);
        Assert.False(transmissor.Configurado);
        var resposta = await transmissor.TransmitirAsync(null!, default);
        Assert.IsType<ResultadoDaTransmissao.NaoConfigurado>(resposta);
    }

    private async Task<DocumentoFiscal> VendaPronta(string nome = "Leite")
    {
        LigarNfce();
        EmpresaCompleta();
        _transmissor.Configurado = true;
        var produto = await Produto(nome + _nfce.Dados.Count, 5.99m);
        if (_pdv.Sessoes.Count == 0)
            await AbrirCaixa();
        await VenderOk(produto);
        return _nfce.Dados[^1];
    }

    private Task<HttpResponseMessage> Emitir(DocumentoFiscal nota) =>
        _gestao.PostAsync($"/api/nfce/documentos/{nota.Id}/emitir", null);

    [Fact]
    public async Task Com_transmissor_autorizando_a_nota_ganha_numero_chave_e_protocolo()
    {
        var nota = await VendaPronta();

        var dto = await Ok<DocumentoFiscalDto>(Emitir(nota));

        Assert.Equal((SituacaoDoDocumentoFiscal.Autorizada, AmbienteDaNfce.Homologacao, 1, 1, 1), (dto.Situacao, dto.Ambiente, dto.Serie, dto.Numero, dto.Tentativas));
        Assert.Equal("135260000000001", dto.Protocolo);
        Assert.True(ChaveDeAcesso.TentarCriar(dto.Chave, out var chave));
        Assert.Equal((65, 1, 1, "11222333000181"), (chave.Modelo, chave.Serie, chave.Numero, chave.CnpjDoEmitente));
        Assert.StartsWith("35", dto.Chave);   // UF do código IBGE da empresa
        var pedido = Assert.Single(_transmissor.Pedidos);
        Assert.Equal((nota.Id, 1, chave.Valor), (pedido.DocumentoId, pedido.Numero, pedido.Chave.Valor));
        Assert.Equal(Assert.Single(pedido.Itens).Ncm, "04012010");
        Assert.Equal(HttpStatusCode.Conflict, (await Emitir(nota)).StatusCode);   // já autorizada
        Assert.Equal(1, _nfce.NumerosPedidos);
    }

    [Fact]
    public async Task O_numero_da_serie_e_um_so_para_todos_os_caixas_e_nunca_repete()
    {
        var primeira = await VendaPronta("A");
        var segunda = await VendaPronta("B");

        var a = await Ok<DocumentoFiscalDto>(Emitir(primeira));
        var b = await Ok<DocumentoFiscalDto>(Emitir(segunda));

        Assert.Equal([1, 2], new[] { a.Numero!.Value, b.Numero!.Value });
        Assert.NotEqual(a.Chave, b.Chave);
        Assert.Equal(2, _nfce.Contadores[(AmbienteDaNfce.Homologacao, 1)]);
    }

    [Fact]
    public async Task Rejeitada_guarda_o_motivo_e_tentar_de_novo_mantem_o_mesmo_numero()
    {
        var nota = await VendaPronta();
        _transmissor.Resposta = _ => new ResultadoDaTransmissao.Rejeitada("Rejeição 999: dados inválidos.");

        var rejeitada = await Ok<DocumentoFiscalDto>(Emitir(nota));
        Assert.Equal((SituacaoDoDocumentoFiscal.Rejeitada, 1, 1, "Rejeição 999: dados inválidos."),
            (rejeitada.Situacao, rejeitada.Numero, rejeitada.Tentativas, rejeitada.Mensagem));

        _transmissor.Resposta = p => new ResultadoDaTransmissao.Autorizada("135260000000777", DateTime.UtcNow);
        var autorizada = await Ok<DocumentoFiscalDto>(Emitir(nota));

        Assert.Equal((SituacaoDoDocumentoFiscal.Autorizada, 1, 2, rejeitada.Chave), (autorizada.Situacao, autorizada.Numero, autorizada.Tentativas, autorizada.Chave));
        Assert.Equal(1, _nfce.NumerosPedidos);   // o número é da nota, não da tentativa
    }

    [Fact]
    public async Task Sefaz_fora_do_ar_deixa_a_nota_pendente_e_contingencia_fica_registrada()
    {
        var nota = await VendaPronta();
        _transmissor.Resposta = _ => new ResultadoDaTransmissao.Indisponivel("A SEFAZ não respondeu.");

        var fora = await Ok<DocumentoFiscalDto>(Emitir(nota));
        Assert.Equal((SituacaoDoDocumentoFiscal.Pendente, 1, "A SEFAZ não respondeu.", (string?)null), (fora.Situacao, fora.Tentativas, fora.Mensagem, fora.Protocolo));

        _transmissor.Resposta = _ => new ResultadoDaTransmissao.EmContingencia("Emitida offline.");
        var contingencia = await Ok<DocumentoFiscalDto>(Emitir(nota));
        Assert.Equal((SituacaoDoDocumentoFiscal.Contingencia, 2, (string?)null), (contingencia.Situacao, contingencia.Tentativas, contingencia.Protocolo));
    }

    [Fact]
    public async Task Pendencia_na_empresa_ou_no_produto_impede_de_emitir_e_nao_gasta_numero()
    {
        var nota = await VendaPronta();
        _lojas.Loja!.AlterarNfce(AmbienteDaNfce.Homologacao, 1, null, null);   // sem CSC

        var r = await Emitir(nota);

        Assert.Equal(HttpStatusCode.Conflict, r.StatusCode);
        Assert.Contains("Falta o CSC da NFC-e", await Detalhe(r));
        Assert.Equal(0, _nfce.NumerosPedidos);
        Assert.Empty(_transmissor.Pedidos);
        Assert.Equal(SituacaoDoDocumentoFiscal.Pendente, nota.Situacao);
    }

    [Fact]
    public async Task Sem_certificado_nao_emite()
    {
        var nota = await VendaPronta();
        _certificado.Atual = new CertificadoDto(false, null, null);

        var r = await Emitir(nota);

        Assert.Equal(HttpStatusCode.Conflict, r.StatusCode);
        Assert.Contains("Falta o certificado digital A1", await Detalhe(r));
        Assert.Equal(0, _nfce.NumerosPedidos);
    }

    [Fact]
    public async Task A_tentativa_de_transmitir_fica_na_auditoria_sem_o_cpf()
    {
        var nota = await VendaPronta();
        await Emitir(nota);
        var auditoria = (AuditoriaRepositorioEmMemoria)_app.Services.GetRequiredService<IAuditoriaRepositorio>();

        var linha = Assert.Single(auditoria.Linhas, l => l.Acao == AcaoDaAuditoria.NfceTransmissao);

        Assert.Equal(("documento_fiscal", nota.Id.ToString()), (linha.Entidade, linha.EntidadeId));
        Assert.Contains("Autorizada", linha.Depois);
        Assert.DoesNotContain("529", linha.Depois);
    }

    [Fact]
    public async Task Quem_e_do_gerente_pode_emitir_e_o_operador_nao()
    {
        var nota = await VendaPronta();

        Assert.Equal(HttpStatusCode.Forbidden, (await _caixa.PostAsync($"/api/nfce/documentos/{nota.Id}/emitir", null)).StatusCode);
        Assert.Equal(HttpStatusCode.OK, (await _gerente.PostAsync($"/api/nfce/documentos/{nota.Id}/emitir", null)).StatusCode);
    }
}
