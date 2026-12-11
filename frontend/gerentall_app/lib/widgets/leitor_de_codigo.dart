import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../tema.dart';

/// Abre o leitor de código de barras. Cada código lido vai para [aoLer], que
/// devolve o recado mostrado embaixo da câmera (ex.: "Arroz 5kg: 3 de 10").
/// Com [continuo], a câmera fica aberta para ler caixa atrás de caixa; sem,
/// fecha na primeira leitura.
///
/// As telas recebem isto de fora para os testes trocarem a câmera por
/// códigos prontos (não há câmera no `flutter test`).
typedef AbrirLeitor = Future<void> Function(
  BuildContext context, {
  required Future<String> Function(String codigo) aoLer,
  bool continuo,
});

/// Só os formatos de produto e de caixa: EAN-13/8 e UPC (unidade) e ITF-14
/// (DUN-14, da caixa fechada). Restringir deixa a leitura mais rápida e
/// evita ler o QR Code da nota ou de uma propaganda por engano.
const _formatos = [
  BarcodeFormat.ean13,
  BarcodeFormat.ean8,
  BarcodeFormat.upcA,
  BarcodeFormat.upcE,
  BarcodeFormat.itf14,
  BarcodeFormat.code128,
];

/// O leitor de verdade: a câmera traseira, em tela cheia.
Future<void> abrirCamera(
  BuildContext context, {
  required Future<String> Function(String codigo) aoLer,
  bool continuo = false,
}) =>
    Navigator.of(context).push<void>(MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => _CameraPagina(aoLer: aoLer, continuo: continuo),
    ));

/// Lê o QR code que o computador mostra em Configurações → Conectar celular.
/// Devolve o texto lido, ou null se a pessoa voltou sem ler.
typedef LerQrCode = Future<String?> Function(BuildContext context);

Future<String?> lerQrCode(BuildContext context) async {
  String? lido;
  await Navigator.of(context).push<void>(MaterialPageRoute(
    fullscreenDialog: true,
    builder: (_) => _CameraPagina(
      aoLer: (texto) async {
        lido = texto;
        return '';
      },
      continuo: false,
      formatos: const [BarcodeFormat.qrCode],
      titulo: 'Leia o QR code do computador',
      moldura: const Size(240, 240),
    ),
  ));
  return lido;
}

class _CameraPagina extends StatefulWidget {
  const _CameraPagina({
    required this.aoLer,
    required this.continuo,
    this.formatos = _formatos,
    this.titulo,
    this.moldura = const Size(280, 140),
  });

  final Future<String> Function(String codigo) aoLer;
  final bool continuo;
  final List<BarcodeFormat> formatos;
  final String? titulo;
  final Size moldura;

  @override
  State<_CameraPagina> createState() => _CameraPaginaState();
}

class _CameraPaginaState extends State<_CameraPagina> {
  late final _camera = MobileScannerController(formats: widget.formatos);
  String? _recado;
  bool _processando = false;

  // A câmera vê o mesmo código várias vezes por segundo enquanto a caixa
  // está na frente. Só conta de novo depois de um tempo, como o bipe do caixa.
  String? _ultimo;
  DateTime _quando = DateTime(2000);
  static const _intervalo = Duration(milliseconds: 1500);

  Future<void> _detectou(BarcodeCapture captura) async {
    if (_processando) return;
    final codigo = captura.barcodes.map((b) => b.rawValue).whereType<String>().firstOrNull?.trim();
    if (codigo == null || codigo.isEmpty) return;
    final agora = DateTime.now();
    if (codigo == _ultimo && agora.difference(_quando) < _intervalo) return;
    _ultimo = codigo;
    _quando = agora;

    if (!widget.continuo) {
      // Fecha antes: quem chamou mostra o produto na própria tela.
      Navigator.of(context).pop();
      widget.aoLer(codigo);
      return;
    }
    _processando = true;
    try {
      final recado = await widget.aoLer(codigo);
      if (mounted) setState(() => _recado = recado);
    } finally {
      _processando = false;
    }
  }

  @override
  void dispose() {
    _camera.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: Text(widget.titulo ?? (widget.continuo ? 'Leia as caixas' : 'Leia o código de barras')),
        actions: [
          IconButton(
            tooltip: 'Lanterna',
            onPressed: _camera.toggleTorch,
            icon: const Icon(Icons.flashlight_on_outlined),
          ),
        ],
      ),
      body: Stack(
        children: [
          Positioned.fill(
            child: MobileScanner(
              controller: _camera,
              onDetect: _detectou,
              errorBuilder: (context, erro) => Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    erro.errorCode == MobileScannerErrorCode.permissionDenied
                        ? 'O GerentAll não tem permissão para usar a câmera. Libere nas configurações do celular, '
                            'ou volte e digite o código.'
                        : 'Não foi possível abrir a câmera. Volte e digite o código.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white),
                  ),
                ),
              ),
            ),
          ),
          // Moldura no meio: onde pôr o código.
          Center(
            child: Container(
              width: widget.moldura.width,
              height: widget.moldura.height,
              decoration: BoxDecoration(
                border: Border.all(color: Paleta.destaque, width: 3),
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
          if (_recado != null)
            Positioned(
              left: 16,
              right: 16,
              bottom: 24,
              child: Material(
                color: Colors.black.withValues(alpha: 0.75),
                borderRadius: BorderRadius.circular(12),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Text(_recado!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700)),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Campo para o código de barras: digitar (ou um leitor USB/Bluetooth, que
/// "digita" o código e aperta Enter) e o botão da câmera ao lado.
class CampoDeCodigo extends StatefulWidget {
  const CampoDeCodigo({
    super.key,
    required this.aoInformar,
    required this.aoAbrirCamera,
    this.rotulo = 'Código de barras',
    this.habilitado = true,
  });

  final ValueChanged<String> aoInformar;
  final VoidCallback aoAbrirCamera;
  final String rotulo;
  final bool habilitado;

  @override
  State<CampoDeCodigo> createState() => _CampoDeCodigoState();
}

class _CampoDeCodigoState extends State<CampoDeCodigo> {
  final _texto = TextEditingController();

  @override
  void dispose() {
    _texto.dispose();
    super.dispose();
  }

  void _enviar() {
    final codigo = _texto.text.trim();
    if (codigo.isEmpty) return;
    _texto.clear();
    widget.aoInformar(codigo);
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: TextField(
            key: const Key('campoCodigo'),
            controller: _texto,
            enabled: widget.habilitado,
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              labelText: widget.rotulo,
              prefixIcon: const Icon(Icons.qr_code_2),
              suffixIcon: IconButton(
                tooltip: 'Usar o código digitado',
                onPressed: widget.habilitado ? _enviar : null,
                icon: const Icon(Icons.keyboard_return),
              ),
            ),
            onSubmitted: (_) => _enviar(),
          ),
        ),
        const SizedBox(width: 10),
        SizedBox(
          height: 56,
          child: FilledButton.icon(
            key: const Key('abrirCamera'),
            onPressed: widget.habilitado ? widget.aoAbrirCamera : null,
            icon: const Icon(Icons.photo_camera_outlined),
            label: const Text('Ler'),
          ),
        ),
      ],
    );
  }
}
