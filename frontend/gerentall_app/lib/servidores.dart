import 'package:shared_preferences/shared_preferences.dart';

/// Servidor principal. Hoje é a API local; no produto, a nuvem.
/// Para trocar: flutter run --dart-define=API_URL=https://api.exemplo.com
const String urlPrincipal = String.fromEnvironment(
  'API_URL',
  defaultValue: 'http://localhost:5272',
);

/// Sugestão para o servidor de teste, passada no build. Fica fora do
/// repositório: flutter build linux --dart-define=API_URL_TESTE=http://100.x.y.z:8090
const String urlTesteSugerida = String.fromEnvironment('API_URL_TESTE');

/// Qual servidor usar e o endereço do servidor de teste. Fica salvo neste
/// computador (shared_preferences), nunca no código.
class PreferenciasDeServidor {
  PreferenciasDeServidor({this.usarTeste = false, String? urlTeste})
    : urlTeste = urlTeste ?? urlTesteSugerida,
      _prefs = null;

  PreferenciasDeServidor._(
    this._prefs, {
    required this.usarTeste,
    required this.urlTeste,
  });

  static const _chaveUsarTeste = 'servidor.usarTeste';
  static const _chaveUrlTeste = 'servidor.urlTeste';

  final SharedPreferences? _prefs;
  bool usarTeste;
  String urlTeste;

  String get urlAtual => usarTeste ? urlTeste : urlPrincipal;

  static Future<PreferenciasDeServidor> carregar() async {
    final prefs = await SharedPreferences.getInstance();
    return PreferenciasDeServidor._(
      prefs,
      usarTeste: prefs.getBool(_chaveUsarTeste) ?? false,
      urlTeste: prefs.getString(_chaveUrlTeste) ?? urlTesteSugerida,
    );
  }

  Future<void> salvar() async {
    await _prefs?.setBool(_chaveUsarTeste, usarTeste);
    await _prefs?.setString(_chaveUrlTeste, urlTeste);
  }
}

/// Mensagem de erro para o endereço digitado, ou null se estiver bom.
String? validarUrl(String texto) {
  final uri = Uri.tryParse(texto.trim());
  if (uri == null ||
      !uri.hasAuthority ||
      !(uri.scheme == 'http' || uri.scheme == 'https')) {
    return 'Use um endereço como http://100.x.y.z:8090';
  }
  return null;
}

/// true quando a senha passaria aberta pela rede: http:// para um endereço
/// que não é este computador nem da rede Tailscale (que já criptografa).
bool semCriptografia(String texto) {
  final uri = Uri.tryParse(texto.trim());
  if (uri == null || uri.scheme != 'http') return false;
  final host = uri.host;
  if (host == 'localhost' || host == '127.0.0.1' || host.endsWith('.ts.net')) {
    return false;
  }
  final partes = host.split('.').map(int.tryParse).toList();
  // 100.64.0.0/10: faixa de endereços que o Tailscale usa.
  final tailscale =
      partes.length == 4 &&
      partes[0] == 100 &&
      (partes[1] ?? 0) >= 64 &&
      (partes[1] ?? 0) <= 127;
  return !tailscale;
}
