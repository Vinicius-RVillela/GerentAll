import 'dart:convert';

import 'package:http/http.dart' as http;

import '../modelos/fiscal.dart';
import '../modelos/fornecedor.dart';
import '../modelos/produto.dart';
import '../modelos/sessao.dart';
import '../servidores.dart';

/// Erro devolvido pela API, já com a mensagem pronta para mostrar.
class ApiException implements Exception {
  const ApiException(this.mensagem, {this.status});

  final String mensagem;
  final int? status;

  /// 401 numa rota que exige login: o token venceu ou foi recusado.
  bool get sessaoExpirada => status == 401;

  @override
  String toString() => mensagem;
}

/// Único lugar do app que conversa com a API por HTTP.
/// Recebe o http.Client de fora para os testes poderem usar um falso.
class ApiCliente {
  ApiCliente({http.Client? cliente, String baseUrl = urlPrincipal})
    : _http = cliente ?? http.Client(),
      _base = Uri.parse(baseUrl);

  final http.Client _http;
  Uri _base;

  /// true quando o app está ligado ao servidor de teste, não ao principal.
  bool servidorDeTeste = false;

  String get baseUrl => _base.toString();

  /// Troca de servidor. O token de outro servidor não vale aqui.
  void usarServidor(String url, {required bool teste}) {
    _base = Uri.parse(url.trim());
    servidorDeTeste = teste;
    token = null;
  }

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

  // ---------------------------------------------------------------- login

  Future<Sessao> entrar(String login, String senha) async {
    final json = await _enviar(
      'POST',
      '/api/autenticacao/entrar',
      corpo: {'login': login, 'senha': senha},
    );
    final sessao = Sessao.fromJson(json as Map<String, dynamic>);
    token = sessao.token;
    return sessao;
  }

  void sair() => token = null;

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
  Future<({String versao, String ambiente})> versaoDaApi() async {
    final json =
        await _enviar('GET', '/api/sistema/versao') as Map<String, dynamic>;
    return (
      versao: json['versao'] as String,
      ambiente: json['ambiente'] as String,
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

  // ---------------------------------------------------------------- HTTP

  Future<Object?> _enviar(
    String metodo,
    String caminho, {
    Map<String, String>? consulta,
    Object? corpo,
  }) async {
    final uri = _base.replace(
      path: caminho,
      queryParameters: (consulta == null || consulta.isEmpty) ? null : consulta,
    );
    final cabecalhos = {
      if (corpo != null) 'Content-Type': 'application/json',
      if (token != null) 'Authorization': 'Bearer $token',
    };

    final http.Response resposta;
    try {
      final corpoJson = corpo == null ? null : jsonEncode(corpo);
      final pedido = switch (metodo) {
        'GET' => _http.get(uri, headers: cabecalhos),
        'PUT' => _http.put(uri, headers: cabecalhos, body: corpoJson),
        _ => _http.post(uri, headers: cabecalhos, body: corpoJson),
      };
      resposta = await pedido.timeout(const Duration(seconds: 15));
    } on Exception {
      throw const ApiException(
        'Não foi possível falar com o servidor. A API está rodando?',
      );
    }

    final texto = utf8.decode(resposta.bodyBytes);
    if (resposta.statusCode >= 200 && resposta.statusCode < 300) {
      return texto.isEmpty ? null : jsonDecode(texto);
    }
    throw ApiException(
      _mensagemDeErro(texto, resposta.statusCode),
      status: resposta.statusCode,
    );
  }

  /// A API devolve ProblemDetails: {"title": ..., "detail": ...}.
  String _mensagemDeErro(String corpo, int status) {
    try {
      final json = jsonDecode(corpo) as Map<String, dynamic>;
      return (json['detail'] ?? json['title'] ?? 'Erro na API.') as String;
    } on Object {
      return status == 401
          ? 'Sua sessão expirou. Entre de novo.'
          : 'Erro inesperado na API.';
    }
  }
}
