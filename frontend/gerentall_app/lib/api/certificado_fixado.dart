import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

/// true se o certificado (DER) é exatamente o que o QR code mostrou.
bool certificadoConfere(List<int> der, String impressaoDigital) =>
    sha256.convert(der).toString() == impressaoDigital.toLowerCase();

/// Cliente HTTP que só fala com a API da loja: aceita um único certificado,
/// o da impressão digital lida no QR code. Sem as autoridades do sistema
/// (withTrustedRoots: false), todo certificado passa pela conferência,
/// inclusive um "válido" que alguém no Wi-Fi tente usar.
http.Client clienteComCertificadoFixado(String impressaoDigital) {
  final cliente = HttpClient(context: SecurityContext(withTrustedRoots: false))
    ..connectionTimeout = const Duration(seconds: 8)
    ..badCertificateCallback = (certificado, _, _) => certificadoConfere(certificado.der, impressaoDigital);
  return IOClient(cliente);
}
