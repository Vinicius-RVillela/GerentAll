import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../modelos/cliente.dart';
import '../modelos/cobranca.dart';
import '../modelos/atualizacao.dart';
import '../modelos/conexao_celular.dart';
import '../modelos/banco.dart';
import '../modelos/contas.dart';
import '../modelos/contas_a_receber.dart';
import '../modelos/cupom.dart';
import '../modelos/estoque.dart';
import '../modelos/caixa.dart';
import '../modelos/extrato.dart';
import '../modelos/importacao.dart';
import '../modelos/inventario.dart';
import '../modelos/fiscal.dart';
import '../modelos/fornecedor.dart';
import '../modelos/gestao.dart';
import '../modelos/nfce.dart';
import '../modelos/nota.dart';
import '../modelos/pdv.dart';
import '../modelos/pedidos.dart';
import '../modelos/produto.dart';
import '../modelos/relatorios.dart';
import '../modelos/sessao.dart';
import '../modelos/usuario.dart';
import '../servidores.dart';
import 'certificado_fixado.dart';

/// Erro devolvido pela API, já com a mensagem pronta para mostrar.
class ApiException implements Exception {
  const ApiException(this.mensagem, {this.status, this.semResposta = false});

  final String mensagem;
  final int? status;

  /// A API não respondeu (rede, tempo esgotado ou 502/503/504): a requisição
  /// pode ou não ter chegado. É o que separa "a API caiu" (o PDV tenta a
  /// reserva, com a mesma chave) de "a API disse não" (erro de verdade).
  final bool semResposta;

  /// 401 numa rota que exige login: o token venceu ou foi recusado.
  bool get sessaoExpirada => status == 401;

  @override
  String toString() => mensagem;
}

/// Único lugar do app que conversa com a API por HTTP.
/// Recebe o http.Client de fora para os testes poderem usar um falso.
class ApiCliente {
  /// [clienteFixado] cria o cliente que só aceita o certificado da loja
  /// (celular conectado pelo QR code). Nos testes, com [cliente] falso e sem
  /// [clienteFixado], o falso atende os dois casos.
  ApiCliente({
    http.Client? cliente,
    String baseUrl = urlPrincipal,
    http.Client Function(String certificado)? clienteFixado,
  })  : _padrao = cliente ?? http.Client(),
        _criarFixado = clienteFixado ?? (cliente != null ? ((_) => cliente) : clienteComCertificadoFixado),
        _base = Uri.parse(baseUrl) {
    _http = _padrao;
  }

  final http.Client _padrao;
  final http.Client Function(String certificado) _criarFixado;
  late http.Client _http;
  Uri _base;

  /// true quando o app está ligado ao servidor de teste, não ao principal.
  bool servidorDeTeste = false;

  /// Impressão digital do certificado aceito, quando conectado à loja pelo QR code.
  String? certificadoFixado;

  String get baseUrl => _base.toString();

  /// Troca de servidor. O token de outro servidor não vale aqui. Com
  /// [certificado], só aceita a API que apresentar aquele certificado.
  void usarServidor(String url, {required bool teste, String? certificado}) {
    _base = Uri.parse(url.trim());
    servidorDeTeste = teste;
    if (certificado != certificadoFixado) {
      if (!identical(_http, _padrao)) _http.close();
      _http = certificado == null ? _padrao : _criarFixado(certificado);
      certificadoFixado = certificado;
    }
    sair();
  }

  /// Endereços e certificado para o QR code do celular (só a gestão).
  Future<ConexaoDoCelular> conexaoDoCelular() async =>
      ConexaoDoCelular.fromJson(await _enviar('GET', '/api/sistema/celular') as Map<String, dynamic>);

  /// true se a API responde no endereço (GET /health/live).
  Future<bool> testarConexao() async {
    try {
      final r = await _http
          .get(_base.replace(path: '/health/live'))
          .timeout(const Duration(seconds: 5));
      return r.statusCode == 200 && r.body.trim() == 'Healthy';
    } on Exception {
      return false;
    }
  }

  /// Token da sessão atual; vai no cabeçalho Authorization.
  String? token;

  /// O PDV registrado: o token do terminal (X-Terminal) e a versão do programa
  /// (X-Versao-Pdv) vão em toda requisição. O programa de gestão não usa: fica nulo.
  String? tokenDoTerminal;
  String? versaoDoPdv;

  /// O PDV liga isto ao [ControladorDeApi]: quando uma operação **com chave**
  /// falha sem resposta, ele confere se a API caiu e passa para a outra. Devolvendo
  /// true, a operação é reenviada uma vez, com a mesma chave (RN-6.6).
  Future<bool> Function()? aoFalharSemResposta;

  Future<T> _comChave<T>(String? chave, Future<T> Function() enviar) async {
    try {
      return await enviar();
    } on ApiException catch (e) {
      // Sem chave não dá para reenviar sem risco de duplicar: só devolve o erro.
      if (chave != null && e.semResposta && aoFalharSemResposta != null && await aoFalharSemResposta!()) return enviar();
      rethrow;
    }
  }

  /// Troca só o endereço, **sem sair**: o login do operador e o terminal
  /// continuam valendo (a reserva usa a mesma chave de login). É o que o PDV
  /// faz ao passar para a API reserva no meio do turno.
  void trocarEndereco(String url) => _base = Uri.parse(url.trim());

  /// Pergunta a uma API se ela e o banco dela estão de pé (GET /health/ready).
  /// Não usa o login, e uma resposta ruim ou nenhuma resposta dão `false`.
  Future<bool> estaPronta({String? url, Duration tempo = const Duration(seconds: 3)}) async {
    final base = url == null ? _base : Uri.parse(url.trim());
    if (semCriptografia(base.toString())) return false;
    try {
      final r = await _http.get(base.replace(path: '/health/ready')).timeout(tempo);
      return r.statusCode == 200;
    } on Exception {
      return false;
    }
  }

  /// Quem entrou (perfil e nome), para as telas mostrarem só o que ele pode fazer.
  Sessao? sessao;

  /// Chamado quando a API recusa o token (401) de quem estava logado: senha
  /// trocada em outro computador, usuário desativado ou login vencido. Vale
  /// para qualquer tela ou diálogo, não só para as listas.
  void Function()? aoSessaoExpirar;

  // ---------------------------------------------------------------- login

  Future<Sessao> entrar(String login, String senha) async {
    final json = await _enviar(
      'POST',
      '/api/autenticacao/entrar',
      corpo: {'login': login, 'senha': senha},
    );
    final nova = Sessao.fromJson(json as Map<String, dynamic>);
    token = nova.token;
    sessao = nova;
    return nova;
  }

  /// O Operador entra no PDV só com o código (até 4 números). O token só abre o caixa.
  Future<Sessao> entrarNoPdv(String codigo) async {
    final json = await _enviar('POST', '/api/autenticacao/pdv', corpo: {'codigo': codigo});
    final nova = Sessao.fromJson(json as Map<String, dynamic>);
    token = nova.token;
    sessao = nova;
    return nova;
  }

  /// Confere o login e a senha de um Gerente ou do Admin **sem entrar**: o token e a sessão de quem
  /// está no caixa continuam como estão. Para o menu de configuração do PDV. Quem não é da gestão
  /// recebe 403, e senha errada volta 401/400 como no login.
  Future<Sessao> conferirGestor(String login, String senha) async {
    final json = await _enviar('POST', '/api/autenticacao/entrar',
        corpo: {'login': login.trim(), 'senha': senha}, semSessao: true);
    final sessao = Sessao.fromJson(json as Map<String, dynamic>);
    if (!sessao.ehGestao) {
      throw const ApiException('Só o Gerente ou o Administrador abre a configuração do PDV.', status: 403);
    }
    return sessao;
  }

  void sair() {
    token = null;
    sessao = null;
  }

  Future<void> pedirCodigo(String login) => _enviar(
    'POST',
    '/api/autenticacao/esqueci-senha',
    corpo: {'login': login},
  );

  Future<void> redefinirSenha({
    required String login,
    required String codigo,
    required String novaSenha,
  }) => _enviar(
    'POST',
    '/api/autenticacao/redefinir-senha',
    corpo: {'login': login, 'codigo': codigo, 'novaSenha': novaSenha},
  );

  // -------------------------------------------------------------- sistema

  /// Versão e ambiente da API (exige login).
  Future<({String versao, String ambiente, String sistema})> versaoDaApi() async {
    final json =
        await _enviar('GET', '/api/sistema/versao') as Map<String, dynamic>;
    return (
      versao: json['versao'] as String,
      ambiente: json['ambiente'] as String,
      // API antiga não manda: era sempre Linux.
      sistema: json['sistema'] as String? ?? 'Linux',
    );
  }

  // ------------------------------------------------------------ cadastros

  Future<List<Fornecedor>> listarFornecedores({
    String? busca,
    bool incluirInativos = false,
  }) async {
    final lista = await _enviar(
      'GET',
      '/api/fornecedores',
      consulta: {
        if (busca != null && busca.trim().isNotEmpty) 'busca': busca.trim(),
        if (incluirInativos) 'incluirInativos': 'true',
      },
    ) as List<dynamic>;
    return lista
        .map((item) => Fornecedor.fromJson(item as Map<String, dynamic>))
        .toList();
  }

  Future<Fornecedor> criarFornecedor(Map<String, Object?> dados) async =>
      Fornecedor.fromJson(
        await _enviar('POST', '/api/fornecedores', corpo: dados)
            as Map<String, dynamic>,
      );

  Future<Fornecedor> atualizarFornecedor(
    String id,
    Map<String, Object?> dados,
  ) async => Fornecedor.fromJson(
    await _enviar('PUT', '/api/fornecedores/$id', corpo: dados)
        as Map<String, dynamic>,
  );

  Future<void> desativarFornecedor(String id) =>
      _enviar('POST', '/api/fornecedores/$id/desativar');

  Future<void> ativarFornecedor(String id) =>
      _enviar('POST', '/api/fornecedores/$id/ativar');

  /// Apaga de vez (pedido do titular dos dados). Só o Admin, e só sem notas importadas.
  Future<void> apagarFornecedor(String id) => _enviar('DELETE', '/api/fornecedores/$id');

  /// Resumo fiscal do cadastro em edição. Não grava nada.
  Future<List<AvisoFiscal>> resumoFiscal(Map<String, Object?> dados) async {
    final lista = await _enviar(
      'POST',
      '/api/fornecedores/resumo-fiscal',
      corpo: dados,
    ) as List<dynamic>;
    return lista
        .map((a) => AvisoFiscal.fromJson(a as Map<String, dynamic>))
        .toList();
  }

  /// Dados públicos do CNPJ na Receita. Manda só os caracteres do CNPJ.
  Future<DadosDaReceita> consultarCnpj(String cnpj) async {
    final limpo = cnpj.replaceAll(RegExp(r'[^0-9A-Za-z]'), '').toUpperCase();
    final json = await _enviar('GET', '/api/fornecedores/consulta-cnpj/$limpo');
    return DadosDaReceita.fromJson(json as Map<String, dynamic>);
  }

  /// Dados da loja, ou null se ainda não foram cadastrados.
  Future<Loja?> buscarLoja() async {
    final json = await _enviar('GET', '/api/loja');
    return json == null ? null : Loja.fromJson(json as Map<String, dynamic>);
  }

  Future<Loja> salvarLoja(Loja loja) async => Loja.fromJson(
    await _enviar('PUT', '/api/loja', corpo: loja.toJson())
        as Map<String, dynamic>,
  );

  Future<List<Categoria>> listarCategorias({
    bool incluirInativas = false,
  }) async {
    final lista = await _enviar(
      'GET',
      '/api/categorias',
      consulta: {if (incluirInativas) 'incluirInativas': 'true'},
    ) as List<dynamic>;
    return lista
        .map((c) => Categoria.fromJson(c as Map<String, dynamic>))
        .toList();
  }

  Future<Categoria> criarCategoria(String nome) async =>
      Categoria.fromJson(await _enviar('POST', '/api/categorias', corpo: {'nome': nome}) as Map<String, dynamic>);

  Future<Categoria> renomearCategoria(String id, String nome) async =>
      Categoria.fromJson(await _enviar('PUT', '/api/categorias/$id', corpo: {'nome': nome}) as Map<String, dynamic>);

  Future<void> desativarCategoria(String id) => _enviar('POST', '/api/categorias/$id/desativar');

  Future<void> ativarCategoria(String id) => _enviar('POST', '/api/categorias/$id/ativar');

  Future<List<Produto>> listarProdutos({
    String? busca,
    String? categoriaId,
    String? fornecedorId,
    bool incluirInativos = false,
  }) async {
    final lista = await _enviar(
      'GET',
      '/api/produtos',
      consulta: {
        if (busca != null && busca.trim().isNotEmpty) 'busca': busca.trim(),
        'categoriaId': ?categoriaId,
        'fornecedorId': ?fornecedorId,
        if (incluirInativos) 'incluirInativos': 'true',
      },
    ) as List<dynamic>;
    return lista
        .map((p) => Produto.fromJson(p as Map<String, dynamic>))
        .toList();
  }

  Future<Produto> criarProduto(Map<String, Object?> dados) async =>
      Produto.fromJson(
        await _enviar('POST', '/api/produtos', corpo: dados)
            as Map<String, dynamic>,
      );

  Future<Produto> atualizarProduto(
    String id,
    Map<String, Object?> dados,
  ) async => Produto.fromJson(
    await _enviar('PUT', '/api/produtos/$id', corpo: dados)
        as Map<String, dynamic>,
  );

  Future<List<AlteracaoDoProduto>> historicoDoProduto(String id) async {
    final lista = await _enviar('GET', '/api/produtos/$id/historico') as List<dynamic>;
    return lista.map((a) => AlteracaoDoProduto.fromJson(a as Map<String, dynamic>)).toList();
  }

  /// Acha pelo código interno. A API devolve 404 se não existir.
  Future<Produto> buscarProdutoPorCodigo(int codigo) async =>
      Produto.fromJson(await _enviar('GET', '/api/produtos/codigo/$codigo') as Map<String, dynamic>);

  /// Põe o produto na tabela do fornecedor; null tira.
  Future<Produto> trocarFornecedorDoProduto(String produtoId, String? fornecedorId) async =>
      Produto.fromJson(await _enviar('PUT', '/api/produtos/$produtoId/fornecedor',
          corpo: {'fornecedorId': fornecedorId}) as Map<String, dynamic>);

  Future<void> desativarProduto(String id) =>
      _enviar('POST', '/api/produtos/$id/desativar');

  Future<void> ativarProduto(String id) =>
      _enviar('POST', '/api/produtos/$id/ativar');

  // ------------------------------------------------------------- estoque

  Future<List<SaldoDeEstoque>> listarEstoque({
    String? busca,
    String? categoriaId,
    String? fornecedorId,
    FiltroDeSituacao situacao = FiltroDeSituacao.todos,
  }) async {
    final lista = await _enviar('GET', '/api/estoque', consulta: {
      if (busca != null && busca.trim().isNotEmpty) 'busca': busca.trim(),
      'categoriaId': ?categoriaId,
      'fornecedorId': ?fornecedorId,
      if (situacao != FiltroDeSituacao.todos) 'situacao': situacao.api,
    }) as List<dynamic>;
    return lista.map((s) => SaldoDeEstoque.fromJson(s as Map<String, dynamic>)).toList();
  }

  Future<List<Movimentacao>> extratoDoEstoque(String produtoId) async {
    final lista = await _enviar('GET', '/api/estoque/$produtoId/movimentacoes') as List<dynamic>;
    return lista.map((m) => Movimentacao.fromJson(m as Map<String, dynamic>)).toList();
  }

  Future<List<LoteDeEstoque>> lotesDoEstoque(String produtoId) async {
    final lista = await _enviar('GET', '/api/estoque/$produtoId/lotes') as List<dynamic>;
    return lista.map((l) => LoteDeEstoque.fromJson(l as Map<String, dynamic>)).toList();
  }

  /// A venda do caixa pelo número do cupom, com o que ainda dá para devolver.
  Future<VendaParaDevolucao> buscarVendaParaDevolucao(int numero) async =>
      VendaParaDevolucao.fromJson(await _enviar('GET', '/api/estoque/vendas/$numero') as Map<String, dynamic>);

  /// Devolve de uma vez os produtos da venda: ou entram todos no estoque, ou nenhum.
  Future<DevolucaoFeita> registrarDevolucao({
    required String vendaId,
    required FormaDeRessarcimento ressarcimento,
    required String motivo,
    required List<({String produtoId, double quantidade, String? loteId})> itens,
    int? caixaId,
  }) async =>
      DevolucaoFeita.fromJson(await _enviar('POST', '/api/estoque/devolucoes', corpo: {
        'vendaId': vendaId,
        'ressarcimento': ressarcimento.api,
        'motivo': motivo,
        'itens': [
          for (final i in itens) {'produtoId': i.produtoId, 'quantidade': i.quantidade, 'loteId': i.loteId},
        ],
        'caixaId': ?caixaId,
      }) as Map<String, dynamic>);

  /// Os caixas abertos, para a devolução em dinheiro dizer de qual sai.
  Future<List<CaixaAberto>> caixasAbertosDaDevolucao() async {
    final lista = await _enviar('GET', '/api/estoque/devolucoes/caixas') as List<dynamic>;
    return lista.map((c) => CaixaAberto.fromJson(c as Map<String, dynamic>)).toList();
  }

  /// Devoluções feitas entre os dias [de] e [ate] (inclusive), da mais nova para a mais velha.
  Future<List<DevolucaoFeita>> listarDevolucoesDeClientes(DateTime de, DateTime ate) async {
    final lista = await _enviar('GET', '/api/estoque/devolucoes', consulta: {'de': _diaIso(de), 'ate': _diaIso(ate)})
        as List<dynamic>;
    return lista.map((d) => DevolucaoFeita.fromJson(d as Map<String, dynamic>)).toList();
  }

  // ---------------------------------------------------------------- clientes

  /// [busca]: nome, CPF ou o código de 4 letras/números.
  Future<List<Cliente>> listarClientes({String? busca, FiltroDeCliente filtro = FiltroDeCliente.todos}) async {
    final lista = await _enviar('GET', '/api/clientes', consulta: {
      if (busca != null && busca.trim().isNotEmpty) 'busca': busca.trim(),
      if (filtro != FiltroDeCliente.todos) 'filtro': filtro.api,
    }) as List<dynamic>;
    return lista.map((c) => Cliente.fromJson(c as Map<String, dynamic>)).toList();
  }

  Future<Cliente> buscarClientePorCodigo(String codigo) async =>
      Cliente.fromJson(await _enviar('GET', '/api/clientes/codigo/${Uri.encodeComponent(codigo.trim())}')
          as Map<String, dynamic>);

  /// O que o cliente comprou, pagou e ainda deve no período, com o saldo devedor correndo.
  Future<ExtratoDoCliente> extratoDoCliente(String id, {DateTime? de, DateTime? ate}) async =>
      ExtratoDoCliente.fromJson(await _enviar('GET', '/api/clientes/$id/extrato',
          consulta: {if (de != null) 'de': dataIso(de), if (ate != null) 'ate': dataIso(ate)}) as Map<String, dynamic>);

  Future<Cliente> criarCliente(Map<String, Object?> dados) async =>
      Cliente.fromJson(await _enviar('POST', '/api/clientes', corpo: dados) as Map<String, dynamic>);

  Future<Cliente> atualizarCliente(String id, Map<String, Object?> dados) async =>
      Cliente.fromJson(await _enviar('PUT', '/api/clientes/$id', corpo: dados) as Map<String, dynamic>);

  Future<void> apagarCliente(String id) => _enviar('DELETE', '/api/clientes/$id');

  // ---------------------------------------------------------------- PDV (caixa)

  /// O turno aberto do caixa, ou null se o caixa está fechado (204).
  Future<SessaoDeCaixa?> caixaAtual() async {
    final json = await _enviar('GET', '/api/pdv/caixa');
    return json == null ? null : SessaoDeCaixa.fromJson(json as Map<String, dynamic>);
  }

  Future<SessaoDeCaixa> abrirCaixa(double valorAbertura) async => SessaoDeCaixa.fromJson(
      await _enviar('POST', '/api/pdv/caixa/abrir', corpo: {'valorAbertura': valorAbertura}) as Map<String, dynamic>);

  Future<FechamentoDeCaixa> fecharCaixa(double valorContado, {String? justificativa}) async =>
      FechamentoDeCaixa.fromJson(await _enviar('POST', '/api/pdv/caixa/fechar', corpo: {
        'valorContado': valorContado,
        if (justificativa != null && justificativa.trim().isNotEmpty) 'justificativa': justificativa.trim(),
      }) as Map<String, dynamic>);

  /// Registra uma retirada de dinheiro da gaveta durante o turno aberto.
  /// [chave] (UUID) faz o reenvio, inclusive à API reserva, não registrar duas vezes.
  Future<SangriaDoCaixa> registrarSangria({required double valor, required String motivo, String? chave}) async =>
      MovimentoDaGaveta.fromJson(await _comChave(chave, () => _enviar('POST', '/api/pdv/caixa/sangrias', corpo: {
        'valor': valor,
        'motivo': motivo.trim(),
        'chaveDeIdempotencia': ?chave,
      })) as Map<String, dynamic>);

  /// Sangrias registradas no turno aberto, da mais nova para a mais antiga.
  Future<List<SangriaDoCaixa>> listarSangriasDoTurno() async {
    final lista = await _enviar('GET', '/api/pdv/caixa/sangrias') as List<dynamic>;
    return lista.map((s) => MovimentoDaGaveta.fromJson(s as Map<String, dynamic>)).toList();
  }

  /// Reforço de troco: dinheiro que entra na gaveta durante o turno aberto.
  Future<SuprimentoDoCaixa> registrarSuprimento({required double valor, required String motivo, String? chave}) async =>
      MovimentoDaGaveta.fromJson(await _comChave(chave, () => _enviar('POST', '/api/pdv/caixa/suprimentos', corpo: {
        'valor': valor,
        'motivo': motivo.trim(),
        'chaveDeIdempotencia': ?chave,
      })) as Map<String, dynamic>);

  /// Suprimentos registrados no turno aberto, do mais novo para o mais antigo.
  Future<List<SuprimentoDoCaixa>> listarSuprimentosDoTurno() async {
    final lista = await _enviar('GET', '/api/pdv/caixa/suprimentos') as List<dynamic>;
    return lista.map((s) => MovimentoDaGaveta.fromJson(s as Map<String, dynamic>)).toList();
  }

  /// Login e senha do gerente para o desconto no item (F7). Senha errada volta 400 (não derruba o caixa).
  Future<AutorizacaoDeDesconto> autorizarDesconto({required String login, required String senha}) async =>
      AutorizacaoDeDesconto.fromJson(await _enviar('POST', '/api/pdv/autorizacao-de-desconto',
          corpo: {'login': login.trim(), 'senha': senha}) as Map<String, dynamic>);

  /// Login e senha do gerente para o fiado passar do limite do cliente (RN-3.5). O token só vale para o fiado.
  Future<AutorizacaoDeDesconto> autorizarFiado({required String login, required String senha}) async =>
      AutorizacaoDeDesconto.fromJson(await _enviar('POST', '/api/pdv/autorizacao-de-fiado',
          corpo: {'login': login.trim(), 'senha': senha}) as Map<String, dynamic>);

  /// O cupom (não fiscal) de uma venda já fechada, pelo número, para reimprimir.
  Future<CupomDaVenda> cupomDaVenda(int numero) async =>
      CupomDaVenda.fromJson(await _enviar('GET', '/api/pdv/vendas/$numero/cupom') as Map<String, dynamic>);

  /// O celular como pistola: manda ao caixa aberto o código lido pela câmera.
  Future<LeituraEnviada> enviarAoCaixa(String codigo) async => LeituraEnviada.fromJson(
      await _enviar('POST', '/api/pdv/leitor', corpo: {'codigo': codigo}) as Map<String, dynamic>);

  /// O PDV espera (a API segura até 10 s) pelos códigos lidos no celular.
  Future<LeiturasDoCelular> leiturasDoCelular({required int depois}) async => LeiturasDoCelular.fromJson(
      await _enviar('GET', '/api/pdv/leitor', consulta: {'depois': '$depois'}, tempo: const Duration(seconds: 25))
          as Map<String, dynamic>);

  /// Relatório de vendas do turno aberto (o caixa continua aberto).
  Future<RelatorioDoTurno> relatorioDoTurno() async => RelatorioDoTurno.fromJson(
      await _enviar('GET', '/api/pdv/caixa/relatorio') as Map<String, dynamic>);

  /// Pelo código de barras (EAN-13) ou pelo código interno do produto.
  Future<ProdutoDoPdv> produtoDoCaixa(String codigo) async => ProdutoDoPdv.fromJson(
      await _enviar('GET', '/api/pdv/produtos/${Uri.encodeComponent(codigo.trim())}') as Map<String, dynamic>);

  Future<List<ProdutoDoPdv>> buscarProdutosDoCaixa(String busca) async {
    final lista = await _enviar('GET', '/api/pdv/produtos', consulta: {'busca': busca.trim()}) as List<dynamic>;
    return lista.map((p) => ProdutoDoPdv.fromJson(p as Map<String, dynamic>)).toList();
  }

  /// Pelo código (K7QM) ou pelo CPF. O CPF vai no corpo, nunca na URL.
  Future<ClienteDoPdv> clienteDoCaixa({String? codigo, String? cpf}) async => ClienteDoPdv.fromJson(
      await _enviar('POST', '/api/pdv/cliente', corpo: {'codigo': codigo, 'cpf': cpf}) as Map<String, dynamic>);

  /// [chave] (UUID) é a chave de idempotência (RN-6.6): a mesma venda reenviada,
  /// à principal ou à reserva, volta a mesma resposta e nunca duplica.
  Future<VendaFinalizada> finalizarVenda(Map<String, Object?> venda, {String? chave}) async => VendaFinalizada.fromJson(
      await _comChave(chave, () => _enviar('POST', '/api/pdv/vendas', corpo: {...venda, 'chaveDeIdempotencia': ?chave}))
          as Map<String, dynamic>);

  /// RN-6.1: troca o código de 6 dígitos do Admin pelo token do terminal (só aparece desta vez).
  Future<TerminalPareado> parearTerminal(String codigo) async => TerminalPareado.fromJson(
      await _enviar('POST', '/api/terminais/parear', corpo: {'codigo': codigo.trim()}) as Map<String, dynamic>);

  /// RN-6.9: avisa a API que o PDV passou a usar que ele trocou, e por quê. [de] e [para]: "principal" ou "reserva".
  Future<void> avisarTrocaDeApi({required String de, required String para, required String motivo}) =>
      _enviar('POST', '/api/pdv/troca-de-api', corpo: {'de': de, 'para': para, 'motivo': motivo});

  /// A segunda via do relatório de fechamento de um turno (as linhas de 40 colunas).
  Future<SegundaViaDoFechamento> segundaViaDoFechamento(String sessaoId) async => SegundaViaDoFechamento.fromJson(
      await _enviar('GET', '/api/pdv/sessoes/$sessaoId/relatorio') as Map<String, dynamic>);

  // ---------------------------------------------------- ramo, módulos e unidades

  Future<ModulosDaEmpresa> listarModulos() async =>
      ModulosDaEmpresa.fromJson(await _enviar('GET', '/api/modulos') as Map<String, dynamic>);

  /// Liga e desliga módulos (só o Admin): código do módulo → ligado.
  Future<ModulosDaEmpresa> alterarModulos(Map<String, bool> modulos) async => ModulosDaEmpresa.fromJson(
      await _enviar('PUT', '/api/modulos', corpo: {
        'modulos': [for (final e in modulos.entries) {'codigo': e.key, 'ativo': e.value}],
      }) as Map<String, dynamic>);

  Future<PreviaDoRamo> previaDoRamo(RamoDoNegocio ramo) async =>
      PreviaDoRamo.fromJson(await _enviar('GET', '/api/modulos/ramo/${ramo.api}/previa') as Map<String, dynamic>);

  Future<ModulosDaEmpresa> alterarRamo(RamoDoNegocio ramo, {required bool aplicarPadroes}) async =>
      ModulosDaEmpresa.fromJson(await _enviar('PUT', '/api/modulos/ramo',
          corpo: {'ramo': ramo.api, 'aplicarPadroes': aplicarPadroes}) as Map<String, dynamic>);

  Future<List<UnidadeCadastrada>> listarUnidadesCadastradas() async {
    final lista = await _enviar('GET', '/api/unidades') as List<dynamic>;
    return lista.map((u) => UnidadeCadastrada.fromJson(u as Map<String, dynamic>)).toList();
  }

  Future<UnidadeCadastrada> criarUnidade({required String sigla, required String nome, required int casasDecimais}) async =>
      UnidadeCadastrada.fromJson(await _enviar('POST', '/api/unidades',
          corpo: {'sigla': sigla, 'nome': nome, 'casasDecimais': casasDecimais}) as Map<String, dynamic>);

  Future<UnidadeCadastrada> alterarUnidade(int id, {required String nome, required int casasDecimais}) async =>
      UnidadeCadastrada.fromJson(await _enviar('PUT', '/api/unidades/$id',
          corpo: {'nome': nome, 'casasDecimais': casasDecimais}) as Map<String, dynamic>);

  Future<void> desativarUnidade(int id) => _enviar('POST', '/api/unidades/$id/desativar');

  Future<void> ativarUnidade(int id) => _enviar('POST', '/api/unidades/$id/ativar');

  Future<void> apagarUnidade(int id) => _enviar('DELETE', '/api/unidades/$id');

  // ---------------------------------------------------- terminais do PDV (só o Admin)

  Future<List<TerminalDoPdv>> listarTerminais() async {
    final lista = await _enviar('GET', '/api/terminais') as List<dynamic>;
    return lista.map((t) => TerminalDoPdv.fromJson(t as Map<String, dynamic>)).toList();
  }

  /// O código de 6 números aparece só nesta resposta (vale 10 minutos, uma vez).
  Future<CodigoDePareamento> gerarCodigoDeTerminal(String nome, {int? caixaId}) async => CodigoDePareamento.fromJson(
      await _enviar('POST', '/api/terminais/codigos', corpo: {'nome': nome, 'caixaId': ?caixaId}) as Map<String, dynamic>);

  Future<void> revogarTerminal(String id) => _enviar('DELETE', '/api/terminais/$id');

  // --------------------------------------------------------------- caixas

  Future<List<Caixa>> listarCaixas() async {
    final lista = await _enviar('GET', '/api/caixas') as List<dynamic>;
    return lista.map((c) => Caixa.fromJson(c as Map<String, dynamic>)).toList();
  }

  Future<Caixa> criarCaixa(String nome) async =>
      Caixa.fromJson(await _enviar('POST', '/api/caixas', corpo: {'nome': nome}) as Map<String, dynamic>);

  Future<void> renomearCaixa(int id, String nome) => _enviar('PUT', '/api/caixas/$id', corpo: {'nome': nome});

  Future<void> desativarCaixa(int id) => _enviar('POST', '/api/caixas/$id/desativar');

  Future<void> ativarCaixa(int id) => _enviar('POST', '/api/caixas/$id/ativar');

  /// Os caixas com turno aberto: onde o fiado recebido em dinheiro pode entrar.
  Future<List<CaixaAberto>> caixasAbertosDoFiado() async {
    final lista = await _enviar('GET', '/api/contas-a-receber/caixas-abertos') as List<dynamic>;
    return lista.map((c) => CaixaAberto.fromJson(c as Map<String, dynamic>)).toList();
  }

  // ---------------------------------------------------- importação de planilha (CSV), só a gestão

  /// Lê e confere a planilha sem gravar nada. [mapeamento] é campo → coluna; sem ele, a API descobre pelos nomes.
  Future<PreviaDaPlanilha> previaDaPlanilha(
    TipoDeImportacao tipo,
    String conteudo, {
    Map<String, String?>? mapeamento,
    Map<String, Object?> opcoes = const {},
  }) async => PreviaDaPlanilha.fromJson(
    await _enviar(
          'POST',
          '/api/importacao/${tipo.api}/previa',
          corpo: {'conteudo': conteudo, 'mapeamento': mapeamento, ...opcoes},
          tempo: const Duration(minutes: 2),
        )
        as Map<String, dynamic>,
  );

  Future<ResultadoDaImportacao> importarPlanilha(
    TipoDeImportacao tipo,
    String conteudo, {
    Map<String, String?>? mapeamento,
    Map<String, Object?> opcoes = const {},
  }) async => ResultadoDaImportacao.fromJson(
    await _enviar(
          'POST',
          '/api/importacao/${tipo.api}',
          corpo: {'conteudo': conteudo, 'mapeamento': mapeamento, ...opcoes},
          // Grava linha por linha (uns 10 ms cada): 5 mil linhas levam quase um minuto.
          tempo: const Duration(minutes: 10),
        )
        as Map<String, dynamic>,
  );

  // ---------------------------------------------------- NFC-e (módulo "Nfce", só a gestão)

  Future<SituacaoDaNfce> situacaoDaNfce() async =>
      SituacaoDaNfce.fromJson(await _enviar('GET', '/api/nfce/situacao') as Map<String, dynamic>);

  Future<PaginaDeNfce> listarNfce({SituacaoDaNota? situacao, int pagina = 1, int tamanho = 30}) async =>
      PaginaDeNfce.fromJson(await _enviar('GET', '/api/nfce/documentos', consulta: {
        if (situacao != null) 'situacao': situacao.api,
        'pagina': '$pagina',
        'tamanho': '$tamanho',
      }) as Map<String, dynamic>);

  Future<PreviaDaNfce> previaDaNfce(int numeroDaVenda) async =>
      PreviaDaNfce.fromJson(await _enviar('GET', '/api/nfce/vendas/$numeroDaVenda/previa') as Map<String, dynamic>);

  /// Hoje a API responde 409 explicando que a transmissão ainda não existe: a mensagem vem pronta.
  Future<DocumentoFiscal> emitirNfce(String id) async =>
      DocumentoFiscal.fromJson(await _enviar('POST', '/api/nfce/documentos/$id/emitir') as Map<String, dynamic>);

  // ---------------------------------------------------- auditoria (só o Admin)

  Future<PaginaDaAuditoria> listarAuditoria({
    DateTime? de,
    DateTime? ate,
    String? usuario,
    String? grupo,
    String? texto,
    int pagina = 1,
    int tamanho = 50,
  }) async =>
      PaginaDaAuditoria.fromJson(await _enviar('GET', '/api/auditoria', consulta: {
        if (de != null) 'de': dataIso(de),
        if (ate != null) 'ate': dataIso(ate),
        if (usuario != null && usuario.isNotEmpty) 'usuario': usuario,
        if (grupo != null && grupo.isNotEmpty) 'grupo': grupo,
        if (texto != null && texto.trim().isNotEmpty) 'texto': texto.trim(),
        'pagina': '$pagina',
        'tamanho': '$tamanho',
      }) as Map<String, dynamic>);

  /// Refaz a cadeia de hash inteira (RN-5.2).
  Future<ConferenciaDaAuditoria> conferirAuditoria() async =>
      ConferenciaDaAuditoria.fromJson(await _enviar('GET', '/api/auditoria/conferencia', tempo: const Duration(minutes: 2))
          as Map<String, dynamic>);

  // ---------------------------------------------------- resultado, fluxo, operadores e fechamentos

  /// Sem datas: o mês de hoje até hoje.
  Future<ResultadoDoPeriodo> resultadoDoPeriodo({DateTime? de, DateTime? ate}) async =>
      ResultadoDoPeriodo.fromJson(await _enviar('GET', '/api/relatorios/resultado', consulta: {
        if (de != null) 'de': dataIso(de),
        if (ate != null) 'ate': dataIso(ate),
      }) as Map<String, dynamic>);

  /// [horizonte]: 30, 60 ou 90 dias de projeção; [saldoInicial] é o que a empresa diz ter hoje.
  Future<FluxoDeCaixa> fluxoDeCaixa({DateTime? de, DateTime? ate, int? horizonte, double? saldoInicial}) async =>
      FluxoDeCaixa.fromJson(await _enviar('GET', '/api/relatorios/fluxo-de-caixa', consulta: {
        if (de != null) 'de': dataIso(de),
        if (ate != null) 'ate': dataIso(ate),
        if (horizonte != null) 'horizonte': '$horizonte',
        if (saldoInicial != null) 'saldoInicial': '$saldoInicial',
      }) as Map<String, dynamic>);

  Future<RelatorioDosOperadores> relatorioDosOperadores({required PeriodoDoRelatorio periodo, DateTime? data}) async =>
      RelatorioDosOperadores.fromJson(await _enviar('GET', '/api/relatorios/operadores', consulta: {
        'periodo': periodo.api,
        if (data != null) 'data': dataIso(data),
      }) as Map<String, dynamic>);

  /// Os caixas fechados no período. Sem datas: os últimos 30 dias.
  Future<List<FechamentoDaLista>> listarFechamentos({DateTime? de, DateTime? ate}) async {
    final lista = await _enviar('GET', '/api/relatorios/fechamentos', consulta: {
      if (de != null) 'de': dataIso(de),
      if (ate != null) 'ate': dataIso(ate),
    }) as List<dynamic>;
    return lista.map((f) => FechamentoDaLista.fromJson(f as Map<String, dynamic>)).toList();
  }

  // ---------------------------------------------------- contingência

  Future<SituacaoDaContingencia> situacaoDaContingencia() async =>
      SituacaoDaContingencia.fromJson(await _enviar('GET', '/api/contingencia') as Map<String, dynamic>);

  /// Na API reserva: tudo o que ela gravou desde que entrou em contingência (só o Admin).
  Future<Map<String, dynamic>> exportarContingencia() async =>
      await _enviar('GET', '/api/contingencia/exportacao', tempo: const Duration(minutes: 2)) as Map<String, dynamic>;

  /// Na principal: confere o pacote da reserva (faz o backup antes; só o Admin).
  Future<ResultadoDaConferencia> conferirContingencia(Map<String, dynamic> pacote) async =>
      ResultadoDaConferencia.fromJson(
          await _enviar('POST', '/api/contingencia/conferir', corpo: pacote, tempo: const Duration(minutes: 10))
              as Map<String, dynamic>);

  Future<List<PendenciaDaConferencia>> listarPendencias({bool abertas = true}) async {
    final lista = await _enviar('GET', '/api/contingencia/pendencias', consulta: {'abertas': '$abertas'}) as List<dynamic>;
    return lista.map((p) => PendenciaDaConferencia.fromJson(p as Map<String, dynamic>)).toList();
  }

  Future<void> resolverPendencia(int id, {String? observacao}) =>
      _enviar('POST', '/api/contingencia/pendencias/$id/resolver', corpo: {'observacao': observacao});

  // ---------------------------------------------------- usuários (só o Admin)

  Future<List<UsuarioDoSistema>> listarUsuarios() async {
    final lista = await _enviar('GET', '/api/usuarios') as List<dynamic>;
    return lista.map((u) => UsuarioDoSistema.fromJson(u as Map<String, dynamic>)).toList();
  }

  Future<UsuarioDoSistema> criarUsuario({
    required String nome,
    String? email,
    required PerfilDeUsuario perfil,
    String? senha,
  }) async =>
      UsuarioDoSistema.fromJson(await _enviar('POST', '/api/usuarios',
          corpo: {'nome': nome, 'email': email, 'perfil': perfil.api, 'senha': senha}) as Map<String, dynamic>);

  Future<UsuarioDoSistema> alterarUsuario(String id,
          {required String nome, String? email, required PerfilDeUsuario perfil}) async =>
      UsuarioDoSistema.fromJson(await _enviar('PUT', '/api/usuarios/$id',
          corpo: {'nome': nome, 'email': email, 'perfil': perfil.api}) as Map<String, dynamic>);

  Future<void> desativarUsuario(String id) => _enviar('POST', '/api/usuarios/$id/desativar');

  Future<void> ativarUsuario(String id) => _enviar('POST', '/api/usuarios/$id/ativar');

  Future<void> definirSenhaDoUsuario(String id, String novaSenha) =>
      _enviar('POST', '/api/usuarios/$id/senha', corpo: {'novaSenha': novaSenha});

  // ------------------------------------------------------ painel e relatórios

  Future<ResumoDoPainel> painel() async =>
      ResumoDoPainel.fromJson(await _enviar('GET', '/api/painel') as Map<String, dynamic>);

  /// Datas na hora da loja, as duas inclusas.
  Future<RelatorioDeVendas> relatorioDeVendas({required DateTime de, required DateTime ate}) async =>
      RelatorioDeVendas.fromJson(await _enviar('GET', '/api/relatorios/vendas', consulta: {
        'de': _diaIso(de),
        'ate': _diaIso(ate),
      }) as Map<String, dynamic>);

  Future<List<MargemDoProduto>> relatorioDeMargens() async {
    final lista = await _enviar('GET', '/api/relatorios/margens') as List<dynamic>;
    return lista.map((m) => MargemDoProduto.fromJson(m as Map<String, dynamic>)).toList();
  }

  Future<List<ProjecaoDoProduto>> relatorioDeProjecao() async {
    final lista = await _enviar('GET', '/api/relatorios/projecao') as List<dynamic>;
    return lista.map((p) => ProjecaoDoProduto.fromJson(p as Map<String, dynamic>)).toList();
  }

  /// Lotes que vencem em até [dias] dias (e os vencidos), com a promoção sugerida.
  Future<RelatorioDeValidade> relatorioDeValidade({int dias = 15}) async => RelatorioDeValidade.fromJson(
      await _enviar('GET', '/api/relatorios/validade', consulta: {'dias': '$dias'}) as Map<String, dynamic>);

  Future<RelatorioDePerdas> relatorioDePerdas({required DateTime de, required DateTime ate}) async =>
      RelatorioDePerdas.fromJson(await _enviar('GET', '/api/relatorios/perdas',
          consulta: {'de': _diaIso(de), 'ate': _diaIso(ate)}) as Map<String, dynamic>);

  /// Custo subiu e o preço não acompanhou. Com [produtoIds], só esses produtos.
  Future<List<AlertaDeMargem>> alertasDeMargem({List<String>? produtoIds}) async {
    final uri = _base.replace(path: '/api/relatorios/alertas-de-margem', queryParameters: {
      if (produtoIds != null && produtoIds.isNotEmpty) 'produtoId': produtoIds,
    });
    final lista = await _enviar('GET', uri.path, consultaCompleta: uri.query) as List<dynamic>;
    return lista.map((a) => AlertaDeMargem.fromJson(a as Map<String, dynamic>)).toList();
  }

  Future<List<ComparacaoDeFornecedores>> compararFornecedores({bool todos = false}) async {
    final lista = await _enviar('GET', '/api/relatorios/fornecedores', consulta: {if (todos) 'todos': 'true'})
        as List<dynamic>;
    return lista.map((c) => ComparacaoDeFornecedores.fromJson(c as Map<String, dynamic>)).toList();
  }

  /// Muda só o preço de venda (ex.: aplicar o reajuste do alerta de margem).
  Future<Produto> alterarPrecoDeVenda(String produtoId, double precoVenda) async => Produto.fromJson(
      await _enviar('PUT', '/api/produtos/$produtoId/preco-venda', corpo: {'precoVenda': precoVenda})
          as Map<String, dynamic>);

  static String _diaIso(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  /// tipo: 'entrada', 'avaria' ou 'ajuste'.
  Future<Movimentacao> movimentarEstoque(String produtoId, String tipo, Map<String, Object?> dados) async =>
      Movimentacao.fromJson(await _enviar('POST', '/api/estoque/$produtoId/$tipo', corpo: dados) as Map<String, dynamic>);

  // ---------------------------------------------------------- inventário

  Future<List<Inventario>> listarInventarios() async {
    final lista = await _enviar('GET', '/api/estoque/inventarios') as List<dynamic>;
    return lista.map((i) => Inventario.fromJson(i as Map<String, dynamic>)).toList();
  }

  Future<Inventario> abrirInventario(String? observacao) async => Inventario.fromJson(
      await _enviar('POST', '/api/estoque/inventarios', corpo: {'observacao': observacao}) as Map<String, dynamic>);

  Future<Inventario> contarNoInventario(String id, String produtoId, double contado) async => Inventario.fromJson(
      await _enviar('PUT', '/api/estoque/inventarios/$id/itens/$produtoId', corpo: {'contado': contado})
          as Map<String, dynamic>);

  Future<Inventario> removerDoInventario(String id, String produtoId) async => Inventario.fromJson(
      await _enviar('DELETE', '/api/estoque/inventarios/$id/itens/$produtoId') as Map<String, dynamic>);

  Future<Inventario> aplicarInventario(String id) async =>
      Inventario.fromJson(await _enviar('POST', '/api/estoque/inventarios/$id/aplicar') as Map<String, dynamic>);

  Future<Inventario> cancelarInventario(String id) async =>
      Inventario.fromJson(await _enviar('POST', '/api/estoque/inventarios/$id/cancelar') as Map<String, dynamic>);

  // --------------------------------------------------------------- notas

  Future<List<Nota>> listarNotas({StatusDaNota? status}) async {
    final lista = await _enviar('GET', '/api/notas', consulta: {if (status != null) 'status': status.api})
        as List<dynamic>;
    return lista.map((n) => Nota.fromJson(n as Map<String, dynamic>)).toList();
  }

  Future<Nota> buscarNota(String id) async =>
      Nota.fromJson(await _enviar('GET', '/api/notas/$id') as Map<String, dynamic>);

  /// Lê o XML e devolve como ficaria a importação. Não grava nada.
  Future<PreviaDaNota> previaDaNota(String xml) async =>
      PreviaDaNota.fromJson(await _enviar('POST', '/api/notas/previa', corpo: {'xml': xml}) as Map<String, dynamic>);

  Future<Nota> importarNota(Map<String, Object?> pedido) async =>
      Nota.fromJson(await _enviar('POST', '/api/notas/importar', corpo: pedido) as Map<String, dynamic>);

  Future<Nota> receberNota(String id) async =>
      Nota.fromJson(await _enviar('POST', '/api/notas/$id/receber') as Map<String, dynamic>);

  // ---------------------------------------------------------- atualização

  Future<Atualizacao> procurarAtualizacao(String versaoDoApp) async => Atualizacao.fromJson(
      await _enviar('GET', '/api/sistema/atualizacao', consulta: {'versaoDoApp': versaoDoApp})
          as Map<String, dynamic>);

  /// A API baixa e confere a atualização. Pode levar alguns minutos.
  Future<AtualizacaoPreparada> prepararAtualizacao(String versaoDoApp) async => AtualizacaoPreparada.fromJson(
      await _enviar('POST', '/api/sistema/atualizacao/preparar',
          corpo: {'versaoDoApp': versaoDoApp}, tempo: const Duration(minutes: 10)) as Map<String, dynamic>);

  // ------------------------------------------------- atualização do PDV
  // Quem autoriza é o gestor que abriu a configuração, sem entrar no lugar do operador: o token vai só nestas.

  Future<({bool disponivel, String? versaoNova, String? notas, double tamanhoMb, String mensagem})>
      procurarAtualizacaoDoPdv(String tokenDoGestor, String versao, String sistema) async {
    final j = await _enviar('GET', '/api/pdv/atualizacao',
        consulta: {'versao': versao, 'sistema': sistema}, comToken: tokenDoGestor) as Map<String, dynamic>;
    return (
      disponivel: j['disponivel'] as bool,
      versaoNova: j['versaoNova'] as String?,
      notas: j['notas'] as String?,
      tamanhoMb: (j['tamanhoMb'] as num).toDouble(),
      mensagem: j['mensagem'] as String,
    );
  }

  /// O servidor baixa e confere o pacote. Recusa com o caixa aberto.
  Future<({String versao, List<String> arquivos})> prepararAtualizacaoDoPdv(
      String tokenDoGestor, String versao, String sistema) async {
    final j = await _enviar('POST', '/api/pdv/atualizacao/preparar',
        consulta: {'versao': versao, 'sistema': sistema},
        comToken: tokenDoGestor,
        tempo: const Duration(minutes: 10)) as Map<String, dynamic>;
    return (versao: j['versao'] as String, arquivos: (j['arquivos'] as List).cast<String>());
  }

  Future<Uint8List> baixarArquivoDoPdv(String tokenDoGestor, String versao, String sistema, String nome) async {
    if (semCriptografia(_base.toString())) throw const ApiException(mensagemSemCriptografia);
    final uri = _base.replace(
        path: '/api/pdv/atualizacao/arquivos/${Uri.encodeComponent(versao)}/$sistema/${Uri.encodeComponent(nome)}');
    final http.Response resposta;
    try {
      resposta = await _http.get(uri, headers: {
        'Authorization': 'Bearer $tokenDoGestor',
        'X-Terminal': ?tokenDoTerminal,
      }).timeout(const Duration(minutes: 10));
    } on Exception {
      throw const ApiException('O download parou no meio. Tente de novo.', semResposta: true);
    }
    if (resposta.statusCode != 200) {
      throw ApiException(_mensagemDeErro(utf8.decode(resposta.bodyBytes), resposta.statusCode), status: resposta.statusCode);
    }
    return resposta.bodyBytes;
  }

  // ---------------------------------------------------------------- HTTP

  Future<Object?> _enviar(
    String metodo,
    String caminho, {
    Map<String, String>? consulta,
    // Já montada (para parâmetro repetido, como produtoId=a&produtoId=b).
    String? consultaCompleta,
    Object? corpo,
    Duration tempo = const Duration(seconds: 15),
    // Sem o login do momento: uma conferência de senha não derruba a sessão de quem está no caixa.
    bool semSessao = false,
    // O token de outra pessoa (o gestor), só nesta chamada; a sessão de quem está no caixa continua.
    String? comToken,
  }) async {
    // Segurança: nem tenta mandar login, senha ou token por http aberto na
    // rede (Wi-Fi da loja). Só https, este computador ou o Tailscale.
    if (semCriptografia(_base.toString())) {
      throw const ApiException(mensagemSemCriptografia);
    }
    final uri = consultaCompleta != null && consultaCompleta.isNotEmpty
        ? _base.replace(path: caminho, query: consultaCompleta)
        : _base.replace(
            path: caminho,
            queryParameters: (consulta == null || consulta.isEmpty) ? null : consulta,
          );
    final cabecalhos = {
      if (corpo != null) 'Content-Type': 'application/json',
      if (comToken != null)
        'Authorization': 'Bearer $comToken'
      else if (token != null && !semSessao)
        'Authorization': 'Bearer $token',
      'X-Terminal': ?tokenDoTerminal,
      if (tokenDoTerminal != null && versaoDoPdv != null) 'X-Versao-Pdv': versaoDoPdv!,
    };

    final http.Response resposta;
    try {
      final corpoJson = corpo == null ? null : jsonEncode(corpo);
      final pedido = switch (metodo) {
        'GET' => _http.get(uri, headers: cabecalhos),
        'PUT' => _http.put(uri, headers: cabecalhos, body: corpoJson),
        'DELETE' => _http.delete(uri, headers: cabecalhos),
        _ => _http.post(uri, headers: cabecalhos, body: corpoJson),
      };
      resposta = await pedido.timeout(tempo);
    } on Exception {
      throw const ApiException(
        'Não foi possível falar com o servidor. A API está rodando?',
        semResposta: true,
      );
    }

    final texto = utf8.decode(resposta.bodyBytes);
    if (resposta.statusCode >= 200 && resposta.statusCode < 300) {
      return texto.isEmpty ? null : jsonDecode(texto);
    }
    if (resposta.statusCode == 401 && token != null && !semSessao && comToken == null) aoSessaoExpirar?.call();
    throw ApiException(
      _mensagemDeErro(texto, resposta.statusCode),
      status: resposta.statusCode,
      semResposta: const {502, 503, 504}.contains(resposta.statusCode),
    );
  }

  /// A API devolve ProblemDetails: {"title": ..., "detail": ...}.
  String _mensagemDeErro(String corpo, int status) {
    try {
      final json = jsonDecode(corpo) as Map<String, dynamic>;
      return (json['detail'] ?? json['title'] ?? 'Erro na API.') as String;
    } on Object {
      return switch (status) {
        401 => 'Sua sessão expirou. Entre de novo.',
        403 => 'Seu perfil não pode fazer isso. Peça a um gerente ou ao administrador.',
        _ => 'Erro inesperado na API.',
      };
    }
  }

  // ------------------------------------------------------ banco de dados
  // (no fim da classe de propósito: a branch do coletor mexe no meio dela)

  // Mais que os 10 minutos da API, para o erro dela chegar antes do tempo esgotado daqui.
  static const _tempoDoBanco = Duration(minutes: 15);

  Future<SituacaoDoBanco> situacaoDoBanco() async =>
      SituacaoDoBanco.fromJson(await _enviar('GET', '/api/banco') as Map<String, dynamic>);

  Future<BackupDoBanco> fazerBackup() async => BackupDoBanco.fromJson(
      await _enviar('POST', '/api/banco/backups', tempo: _tempoDoBanco) as Map<String, dynamic>);

  /// Confere as tabelas e todos os arquivos de backup. Pode levar um tempo.
  Future<VerificacaoDoBanco> verificarBanco() async => VerificacaoDoBanco.fromJson(
      await _enviar('POST', '/api/banco/verificacao', tempo: _tempoDoBanco) as Map<String, dynamic>);

  Future<RestauracaoPreparada> prepararRestauracao(String nome) async => RestauracaoPreparada.fromJson(
      await _enviar('POST', '/api/banco/restauracao/preparar', corpo: {'nome': nome}) as Map<String, dynamic>);

  /// O arquivo do backup, para salvar uma cópia neste computador (pendrive, nuvem).
  Future<Uint8List> baixarBackup(String nome) async {
    final uri = _base.replace(path: '/api/banco/backups/${Uri.encodeComponent(nome)}');
    final http.Response resposta;
    try {
      resposta = await _http.get(uri, headers: {if (token != null) 'Authorization': 'Bearer $token'})
          .timeout(const Duration(minutes: 5));
    } on Exception {
      throw const ApiException('Não foi possível falar com o servidor. A API está rodando?');
    }
    if (resposta.statusCode == 200) return resposta.bodyBytes;
    if (resposta.statusCode == 401 && token != null) aoSessaoExpirar?.call();
    throw ApiException(_mensagemDeErro(utf8.decode(resposta.bodyBytes), resposta.statusCode),
        status: resposta.statusCode);
  }

  // ------------------------------------------- contas a receber (fiado, 2.5)

  Future<List<ContaAReceber>> listarContasAReceber({
    FiltroDeContaAReceber filtro = FiltroDeContaAReceber.emAberto,
    String? clienteId,
    String? busca,
  }) async {
    final lista = await _enviar('GET', '/api/contas-a-receber', consulta: {
      'situacao': filtro.api,
      'clienteId': ?clienteId,
      if (busca != null && busca.trim().isNotEmpty) 'busca': busca.trim(),
    }) as List<dynamic>;
    return [for (final c in lista) ContaAReceber.fromJson(c as Map<String, dynamic>)];
  }

  Future<ContaAReceber> buscarContaAReceber(String id) async =>
      ContaAReceber.fromJson(await _enviar('GET', '/api/contas-a-receber/$id') as Map<String, dynamic>);

  Future<ResumoDeContasAReceber> resumoDeContasAReceber() async => ResumoDeContasAReceber.fromJson(
      await _enviar('GET', '/api/contas-a-receber/resumo') as Map<String, dynamic>);

  /// Quem está com o fiado vencido, com o total de hoje e a mensagem de cobrança de cada um.
  Future<CobrancaDoFiado> cobrancaDoFiado() async =>
      CobrancaDoFiado.fromJson(await _enviar('GET', '/api/contas-a-receber/cobranca') as Map<String, dynamic>);

  Future<SimulacaoDeRecebimento> simularRecebimento(String id, double valor) async =>
      SimulacaoDeRecebimento.fromJson(await _enviar('GET', '/api/contas-a-receber/$id/simulacao',
          consulta: {'valor': valor.toStringAsFixed(2)}) as Map<String, dynamic>);

  Future<ContaAReceber> receberConta(String id, double valor, FormaDeRecebimento forma,
          {bool dispensarEncargos = false, int? caixaId}) async =>
      ContaAReceber.fromJson(await _enviar('POST', '/api/contas-a-receber/$id/recebimentos',
          corpo: {'valor': valor, 'forma': forma.api, 'dispensarEncargos': dispensarEncargos, 'caixaId': ?caixaId})
          as Map<String, dynamic>);

  Future<ContaAReceber> estornarRecebimento(String id, String recebimentoId, String motivo) async =>
      ContaAReceber.fromJson(await _enviar('POST', '/api/contas-a-receber/$id/recebimentos/$recebimentoId/estorno',
          corpo: {'motivo': motivo}) as Map<String, dynamic>);

  /// Como está o fiado do cliente: limite, o que já deve e quanto ainda cabe.
  Future<Map<String, dynamic>> creditoDoCliente(String clienteId) async =>
      await _enviar('GET', '/api/contas-a-receber/credito/$clienteId') as Map<String, dynamic>;

  Future<ContaAReceber> lancarContaAReceber(
          {required String clienteId, required String descricao, required double valor, required DateTime vencimento}) async =>
      ContaAReceber.fromJson(await _enviar('POST', '/api/contas-a-receber',
          corpo: {'clienteId': clienteId, 'descricao': descricao, 'valor': valor, 'vencimento': dataIso(vencimento)})
          as Map<String, dynamic>);

  // ------------------------------------------- contas a pagar e devoluções
  // (no fim da classe de propósito: a branch do coletor mexe no meio dela)

  Future<List<ContaAPagar>> listarContas({
    FiltroDeContas filtro = FiltroDeContas.emAberto,
    DateTime? de,
    DateTime? ate,
    String? fornecedorId,
    String? notaId,
    String? busca,
    String? pedidoId,
  }) async {
    final lista = await _enviar('GET', '/api/contas-a-pagar', consulta: {
      'pedidoId': ?pedidoId,
      'situacao': filtro.api,
      if (de != null) 'de': dataIso(de),
      if (ate != null) 'ate': dataIso(ate),
      'fornecedorId': ?fornecedorId,
      'notaId': ?notaId,
      if (busca != null && busca.trim().isNotEmpty) 'busca': busca.trim(),
    }) as List<dynamic>;
    return [for (final c in lista) ContaAPagar.fromJson(c as Map<String, dynamic>)];
  }

  Future<ContaAPagar> buscarConta(String id) async =>
      ContaAPagar.fromJson(await _enviar('GET', '/api/contas-a-pagar/$id') as Map<String, dynamic>);

  Future<ResumoDeContas> resumoDeContas() async =>
      ResumoDeContas.fromJson(await _enviar('GET', '/api/contas-a-pagar/resumo') as Map<String, dynamic>);

  /// Lança (sem id) ou altera (com id) uma conta.
  Future<ContaAPagar> salvarConta(Map<String, Object?> dados, {String? id}) async => ContaAPagar.fromJson(
      await _enviar(id == null ? 'POST' : 'PUT', id == null ? '/api/contas-a-pagar' : '/api/contas-a-pagar/$id',
          corpo: dados) as Map<String, dynamic>);

  Future<void> excluirConta(String id) => _enviar('DELETE', '/api/contas-a-pagar/$id');

  Future<ContaAPagar> pagarConta(String id, Map<String, Object?> pagamento) async => ContaAPagar.fromJson(
      await _enviar('POST', '/api/contas-a-pagar/$id/pagamentos', corpo: pagamento) as Map<String, dynamic>);

  Future<ContaAPagar> desfazerPagamento(String contaId, int pagamentoId) async => ContaAPagar.fromJson(
      await _enviar('DELETE', '/api/contas-a-pagar/$contaId/pagamentos/$pagamentoId') as Map<String, dynamic>);

  /// Recebe a nota com o que foi contado (na unidade da loja). O que faltou
  /// vira devolução e abate as contas da nota.
  Future<Nota> receberNotaContada(String id, Map<int, double> contados, {String? motivo}) async => Nota.fromJson(
      await _enviar('POST', '/api/notas/$id/receber', corpo: {
        'itens': [
          for (final e in contados.entries) {'numeroItem': e.key, 'quantidadeNaLoja': e.value},
        ],
        if (motivo != null && motivo.trim().isNotEmpty) 'motivoDaDevolucao': motivo.trim(),
      }) as Map<String, dynamic>);

  Future<List<Devolucao>> listarDevolucoes({StatusDaDevolucao? status, String? notaId}) async {
    final lista = await _enviar('GET', '/api/devolucoes', consulta: {
      if (status != null) 'status': status.api,
      'notaId': ?notaId,
    }) as List<dynamic>;
    return [for (final d in lista) Devolucao.fromJson(d as Map<String, dynamic>)];
  }

  Future<Devolucao> buscarDevolucao(String id) async =>
      Devolucao.fromJson(await _enviar('GET', '/api/devolucoes/$id') as Map<String, dynamic>);

  Future<Devolucao> registrarEmissaoDaDevolucao(String id, int numero, {String? chave}) async => Devolucao.fromJson(
      await _enviar('POST', '/api/devolucoes/$id/emissao', corpo: {
        'numero': numero,
        if (chave != null && chave.trim().isNotEmpty) 'chave': chave.replaceAll(RegExp(r'\D'), ''),
      }) as Map<String, dynamic>);

  Future<Devolucao> cancelarDevolucao(String id) async =>
      Devolucao.fromJson(await _enviar('POST', '/api/devolucoes/$id/cancelar') as Map<String, dynamic>);

  // ------------------------------------------- pedidos de compra

  /// As notas de um fornecedor (para ligar uma conta à nota).
  Future<List<Nota>> listarNotasDoFornecedor(String fornecedorId) async {
    final lista = await _enviar('GET', '/api/notas', consulta: {'fornecedorId': fornecedorId}) as List<dynamic>;
    return [for (final n in lista) Nota.fromJson(n as Map<String, dynamic>)];
  }

  Future<List<Pedido>> listarPedidos({StatusDoPedido? status, String? fornecedorId}) async {
    final lista = await _enviar('GET', '/api/pedidos-de-compra', consulta: {
      if (status != null) 'status': status.api,
      'fornecedorId': ?fornecedorId,
    }) as List<dynamic>;
    return [for (final p in lista) Pedido.fromJson(p as Map<String, dynamic>)];
  }

  Future<Pedido> buscarPedido(String id) async =>
      Pedido.fromJson(await _enviar('GET', '/api/pedidos-de-compra/$id') as Map<String, dynamic>);

  /// A tabela do fornecedor: o que dá para pedir dele, com o último preço pago.
  Future<List<ItemDoCatalogo>> catalogoDoFornecedor(String fornecedorId) async {
    final lista = await _enviar('GET', '/api/pedidos-de-compra/catalogo/$fornecedorId') as List<dynamic>;
    return [for (final i in lista) ItemDoCatalogo.fromJson(i as Map<String, dynamic>)];
  }

  /// Cria (sem id) ou altera (com id) um pedido.
  Future<Pedido> salvarPedido(Map<String, Object?> dados, {String? id}) async => Pedido.fromJson(
      await _enviar(id == null ? 'POST' : 'PUT', id == null ? '/api/pedidos-de-compra' : '/api/pedidos-de-compra/$id',
          corpo: dados) as Map<String, dynamic>);

  Future<Pedido> marcarPedidoComoEnviado(String id) async =>
      Pedido.fromJson(await _enviar('POST', '/api/pedidos-de-compra/$id/enviar') as Map<String, dynamic>);

  Future<Pedido> cancelarPedido(String id) async =>
      Pedido.fromJson(await _enviar('POST', '/api/pedidos-de-compra/$id/cancelar') as Map<String, dynamic>);

  Future<void> excluirPedido(String id) => _enviar('DELETE', '/api/pedidos-de-compra/$id');
}
