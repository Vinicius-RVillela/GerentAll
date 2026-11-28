import 'dart:convert';

import 'package:http/http.dart' as http;

import '../modelos/fornecedor.dart';
import '../modelos/sessao.dart';

/// Endereço da API. Em desenvolvimento é o do launchSettings.json da API;
/// para trocar: flutter run --dart-define=API_URL=http://outro:8080
const String apiUrlPadrao =
    String.fromEnvironment('API_URL', defaultValue: 'http://localhost:5272');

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
  ApiCliente({http.Client? cliente, String baseUrl = apiUrlPadrao})
      : _http = cliente ?? http.Client(),
        _base = Uri.parse(baseUrl);

  final http.Client _http;
  final Uri _base;

  /// Token da sessão atual; vai no cabeçalho Authorization.
  String? token;

  // ---------------------------------------------------------------- login

  Future<Sessao> entrar(String login, String senha) async {
    final json = await _enviar('POST', '/api/autenticacao/entrar',
        corpo: {'login': login, 'senha': senha});
    final sessao = Sessao.fromJson(json as Map<String, dynamic>);
    token = sessao.token;
    return sessao;
  }

  void sair() => token = null;

  Future<void> pedirCodigo(String login) =>
      _enviar('POST', '/api/autenticacao/esqueci-senha', corpo: {'login': login});

  Future<void> redefinirSenha({
    required String login,
    required String codigo,
    required String novaSenha,
  }) =>
      _enviar('POST', '/api/autenticacao/redefinir-senha', corpo: {
        'login': login,
        'codigo': codigo,
        'novaSenha': novaSenha,
      });

  // ------------------------------------------------------------ cadastros

  Future<List<Fornecedor>> listarFornecedores({
    String? busca,
    bool incluirInativos = false,
  }) async {
    final lista = await _enviar('GET', '/api/fornecedores', consulta: {
      if (busca != null && busca.trim().isNotEmpty) 'busca': busca.trim(),
      if (incluirInativos) 'incluirInativos': 'true',
    }) as List<dynamic>;
    return lista
        .map((item) => Fornecedor.fromJson(item as Map<String, dynamic>))
        .toList();
  }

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
      final pedido = metodo == 'GET'
          ? _http.get(uri, headers: cabecalhos)
          : _http.post(uri, headers: cabecalhos, body: jsonEncode(corpo));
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
    throw ApiException(_mensagemDeErro(texto, resposta.statusCode),
        status: resposta.statusCode);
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
