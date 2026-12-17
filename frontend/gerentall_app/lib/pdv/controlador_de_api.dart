import 'dart:async';

import 'package:flutter/foundation.dart';

import '../api/api_cliente.dart';

enum QualApi {
  principal('principal'),
  reserva('reserva');

  const QualApi(this.nome);
  final String nome;
}

/// Decide qual API o PDV usa (RN-6.5 e RN-6.7). Dart puro, sem widget: o
/// relógio e a sondagem entram de fora, e os testes chamam [verificar] sem esperar.
///
/// - A cada 5 s pergunta à API atual se ela está pronta (`/health/ready`, até 3 s).
/// - Com **2 falhas seguidas** e a reserva respondendo, passa para a reserva e
///   avisa a reserva da troca e do motivo (RN-6.9).
/// - Na reserva, só **volta à principal** depois de **60 s seguidos** de
///   resposta dela, e só **entre vendas** (nunca no meio de uma).
class ControladorDeApi extends ChangeNotifier {
  ControladorDeApi({
    required this.api,
    required this.urlPrincipal,
    this.urlReserva,
    this.entreVendas,
    Future<bool> Function(String url)? sondar,
    DateTime Function()? agora,
    this.intervalo = const Duration(seconds: 5),
    this.falhasParaTrocar = 2,
    this.estabilidade = const Duration(seconds: 60),
  }) : _sondar = sondar ?? ((url) => api.estaPronta(url: url)),
       _agora = agora ?? DateTime.now;

  final ApiCliente api;
  String urlPrincipal;
  String? urlReserva;

  /// true quando o caixa está entre duas vendas (carrinho vazio, sem diálogo aberto).
  bool Function()? entreVendas;
  final Duration intervalo;
  final int falhasParaTrocar;
  final Duration estabilidade;

  final Future<bool> Function(String url) _sondar;
  final DateTime Function() _agora;

  QualApi atual = QualApi.principal;
  int _falhas = 0;
  DateTime? _principalRespondeDesde;
  Timer? _timer;
  bool _verificando = false;
  ({String de, String para, String motivo})? _avisoPendente;

  bool get naReserva => atual == QualApi.reserva;
  bool get temReserva => (urlReserva ?? '').trim().isNotEmpty;
  String get urlAtual => naReserva ? urlReserva! : urlPrincipal;

  /// Liga a API atual no cliente e começa a vigiar.
  void iniciar() {
    api.trocarEndereco(urlAtual);
    _timer?.cancel();
    _timer = Timer.periodic(intervalo, (_) => verificar());
  }

  void parar() {
    _timer?.cancel();
    _timer = null;
  }

  @override
  void dispose() {
    parar();
    super.dispose();
  }

  /// Um passo da vigilância. Uma verificação por vez.
  Future<void> verificar() async {
    if (_verificando) return;
    _verificando = true;
    try {
      await _tentarAvisar();
      if (atual == QualApi.principal) {
        await _vigiarPrincipal();
      } else {
        await _vigiarReserva();
      }
    } finally {
      _verificando = false;
    }
  }

  Future<void> _vigiarPrincipal() async {
    if (await _sondar(urlPrincipal)) {
      _falhas = 0;
      return;
    }
    _falhas++;
    if (_falhas >= falhasParaTrocar && temReserva && await _sondar(urlReserva!)) {
      await _trocar(QualApi.reserva, 'A API principal parou de responder ($_falhas falhas seguidas).');
    }
  }

  Future<void> _vigiarReserva() async {
    if (!await _sondar(urlPrincipal)) {
      _principalRespondeDesde = null;
      return;
    }
    final desde = _principalRespondeDesde ??= _agora();
    if (_agora().difference(desde) >= estabilidade && (entreVendas?.call() ?? true)) {
      await _trocar(QualApi.principal, 'A API principal voltou e respondeu por ${estabilidade.inSeconds} s seguidos.');
    }
  }

  /// A requisição de uma operação com chave falhou sem resposta: confere a API
  /// atual e, se ela caiu e a outra responde, troca na hora. Devolve true se
  /// trocou, e quem chamou reenvia com a **mesma chave**.
  Future<bool> aoFalharSemResposta() async {
    if (atual == QualApi.reserva) return false;
    if (!temReserva) return false;
    if (await _sondar(urlPrincipal)) return false; // a principal está de pé: foi só um soluço
    if (!await _sondar(urlReserva!)) return false;
    await _trocar(QualApi.reserva, 'A API principal não respondeu no meio de uma operação.');
    return true;
  }

  Future<void> _trocar(QualApi para, String motivo) async {
    final de = atual;
    atual = para;
    _falhas = 0;
    _principalRespondeDesde = null;
    api.trocarEndereco(urlAtual);
    _avisoPendente = (de: de.nome, para: para.nome, motivo: motivo);
    notifyListeners();
    await _tentarAvisar();
  }

  /// RN-6.9: a troca vai para a auditoria da API que passou a valer. Se o aviso
  /// não passar agora, tenta de novo na próxima verificação.
  Future<void> _tentarAvisar() async {
    final aviso = _avisoPendente;
    if (aviso == null || api.token == null) return;
    try {
      await api.avisarTrocaDeApi(de: aviso.de, para: aviso.para, motivo: aviso.motivo);
      _avisoPendente = null;
    } on ApiException {
      // Fica pendente.
    }
  }
}
