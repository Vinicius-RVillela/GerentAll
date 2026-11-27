import 'dart:convert';

import 'package:http/http.dart' as http;

import '../modelos/fornecedor.dart';

/// Endereço da API. Em desenvolvimento é o do launchSettings.json da API;
/// para trocar: flutter run --dart-define=API_URL=http://outro:8080
const String apiUrlPadrao =
    String.fromEnvironment('API_URL', defaultValue: 'http://localhost:5272');

/// Erro devolvido pela API, já com a mensagem pronta para mostrar.
class ApiException implements Exception {
  const ApiException(this.mensagem, {this.status});

  final String mensagem;
  final int? status;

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

  Future<List<Fornecedor>> listarFornecedores({
    String? busca,
    bool incluirInativos = false,
  }) async {
    final uri = _base.replace(
      path: '/api/fornecedores',
      queryParameters: {
        if (busca != null && busca.trim().isNotEmpty) 'busca': busca.trim(),
        if (incluirInativos) 'incluirInativos': 'true',
      },
    );
    final lista = await _get(uri) as List<dynamic>;
    return lista
        .map((item) => Fornecedor.fromJson(item as Map<String, dynamic>))
        .toList();
  }

  Future<Object?> _get(Uri uri) async {
    final http.Response resposta;
    try {
      resposta = await _http.get(uri).timeout(const Duration(seconds: 10));
    } on Exception {
      throw const ApiException(
        'Não foi possível falar com o servidor. A API está rodando?',
      );
    }

    final corpo = utf8.decode(resposta.bodyBytes);
    if (resposta.statusCode >= 200 && resposta.statusCode < 300) {
      return corpo.isEmpty ? null : jsonDecode(corpo);
    }
    throw ApiException(_mensagemDeErro(corpo), status: resposta.statusCode);
  }

  /// A API devolve ProblemDetails: {"title": ..., "detail": ...}.
  String _mensagemDeErro(String corpo) {
    try {
      final json = jsonDecode(corpo) as Map<String, dynamic>;
      return (json['detail'] ?? json['title'] ?? 'Erro na API.') as String;
    } on Object {
      return 'Erro inesperado na API.';
    }
  }
}
