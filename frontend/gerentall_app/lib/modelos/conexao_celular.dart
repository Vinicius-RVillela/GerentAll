import 'dart:convert';

/// O que a API devolve em GET /api/sistema/celular: se a rede da loja está
/// ligada, os endereços https e a impressão digital do certificado.
class ConexaoDoCelular {
  const ConexaoDoCelular({required this.ativa, required this.enderecos, this.certificado});

  final bool ativa;
  final List<String> enderecos;
  final String? certificado;

  factory ConexaoDoCelular.fromJson(Map<String, dynamic> json) => ConexaoDoCelular(
        ativa: json['ativa'] as bool? ?? false,
        enderecos: [for (final e in json['enderecos'] as List? ?? const []) e as String],
        certificado: json['certificado'] as String?,
      );

  /// O convite para o QR code, ou null se não dá para o celular conectar.
  ConviteDaLoja? get convite =>
      ativa && enderecos.isNotEmpty && certificado != null
          ? ConviteDaLoja.ler(ConviteDaLoja(enderecos: enderecos, certificado: certificado!).paraQr())
          : null;
}

/// O conteúdo do QR code que o computador mostra e o celular lê. Não tem
/// segredo nenhum: só onde achar a API e qual certificado aceitar.
class ConviteDaLoja {
  const ConviteDaLoja({required this.enderecos, required this.certificado});

  final List<String> enderecos;

  /// SHA-256 do certificado da API, em hexadecimal minúsculo.
  final String certificado;

  static final _hex64 = RegExp(r'^[0-9a-f]{64}$');

  String paraQr() => jsonEncode({'gerentall': 1, 'enderecos': enderecos, 'certificado': certificado});

  /// Lê o texto do QR code. Devolve null se não for um convite do GerentAll
  /// (outro QR code qualquer, ou endereço que não seja https).
  static ConviteDaLoja? ler(String texto) {
    final Object? json;
    try {
      json = jsonDecode(texto);
    } on FormatException {
      return null;
    }
    if (json is! Map || json['gerentall'] != 1) return null;
    final certificado = json['certificado'];
    final lista = json['enderecos'];
    if (certificado is! String || !_hex64.hasMatch(certificado) || lista is! List) return null;
    final enderecos = <String>[];
    for (final e in lista) {
      final uri = e is String ? Uri.tryParse(e) : null;
      // Só https: o certificado fixado só vale com TLS.
      if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) return null;
      enderecos.add(uri.toString());
    }
    if (enderecos.isEmpty) return null;
    return ConviteDaLoja(enderecos: enderecos, certificado: certificado);
  }
}
