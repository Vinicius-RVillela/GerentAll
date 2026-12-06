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
  PreferenciasDeServidor({this.usarTeste = false, String? urlTeste, this.urlLoja, this.certificadoLoja})
    : urlTeste = urlTeste ?? urlTesteSugerida,
      _prefs = null;

  PreferenciasDeServidor._(
    this._prefs, {
    required this.usarTeste,
    required this.urlTeste,
    this.urlLoja,
    this.certificadoLoja,
  });

  static const _chaveUsarTeste = 'servidor.usarTeste';
  static const _chaveUrlTeste = 'servidor.urlTeste';
  static const _chaveUrlLoja = 'servidor.urlLoja';
  static const _chaveCertificadoLoja = 'servidor.certificadoLoja';

  final SharedPreferences? _prefs;
  bool usarTeste;
  String urlTeste;

  /// Celular conectado à loja pelo QR code: o endereço https da API e o
  /// certificado aceito. No computador fica vazio (usa o [urlPrincipal]).
  String? urlLoja;
  String? certificadoLoja;

  bool get conectadoALoja => urlLoja != null && certificadoLoja != null;

  String get urlAtual => usarTeste ? urlTeste : (conectadoALoja ? urlLoja! : urlPrincipal);

  /// Certificado que o cliente deve exigir no servidor atual (só o da loja).
  String? get certificadoAtual => !usarTeste && conectadoALoja ? certificadoLoja : null;

  void conectarLoja(String url, String certificado) {
    urlLoja = url;
    certificadoLoja = certificado;
    usarTeste = false;
  }

  static Future<PreferenciasDeServidor> carregar() async {
    final prefs = await SharedPreferences.getInstance();
    return PreferenciasDeServidor._(
      prefs,
      usarTeste: prefs.getBool(_chaveUsarTeste) ?? false,
      urlTeste: prefs.getString(_chaveUrlTeste) ?? urlTesteSugerida,
      urlLoja: prefs.getString(_chaveUrlLoja),
      certificadoLoja: prefs.getString(_chaveCertificadoLoja),
    );
  }

  Future<void> salvar() async {
    await _prefs?.setBool(_chaveUsarTeste, usarTeste);
    await _prefs?.setString(_chaveUrlTeste, urlTeste);
    if (conectadoALoja) {
      await _prefs?.setString(_chaveUrlLoja, urlLoja!);
      await _prefs?.setString(_chaveCertificadoLoja, certificadoLoja!);
    }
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

/// Mensagem do bloqueio: o app não manda senha nem token por http aberto.
const String mensagemSemCriptografia =
    'Esse endereço usa http:// fora deste computador e fora do Tailscale: '
    'a senha e o login iriam abertos pela rede. Use https:// ou o endereço '
    'do Tailscale (100.x.y.z ou nome.ts.net).';

/// true quando a senha passaria aberta pela rede: http:// para um endereço
/// que não é este computador nem da rede Tailscale (que já criptografa).
/// O [ApiCliente] recusa esses endereços; as telas usam isto para avisar antes.
bool semCriptografia(String texto) {
  final uri = Uri.tryParse(texto.trim());
  if (uri == null || uri.scheme != 'http') return false;
  final host = uri.host.toLowerCase();
  if (host == 'localhost' || host == '::1' || host.endsWith('.ts.net')) {
    return false;
  }
  // Tailscale IPv6: fd7a:115c:a1e0::/48.
  if (host.startsWith('fd7a:115c:a1e0:')) return false;
  final partes = host.split('.').map(int.tryParse).toList();
  final ipv4 =
      partes.length == 4 && partes.every((p) => p != null && p >= 0 && p <= 255);
  if (!ipv4) return true;
  // 127.0.0.0/8: este computador.
  if (partes[0] == 127) return false;
  // 100.64.0.0/10: faixa de endereços que o Tailscale usa.
  final tailscale = partes[0] == 100 && partes[1]! >= 64 && partes[1]! <= 127;
  return !tailscale;
}
