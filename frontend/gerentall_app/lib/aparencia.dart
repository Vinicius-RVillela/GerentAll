import 'package:flutter/widgets.dart';

/// Guarda as escolhas de aparência: modo escuro, visual todo branco e
/// estilo das janelas.
/// É um ChangeNotifier: quando algo muda, avisa quem está ouvindo
/// (o MaterialApp troca o tema, os painéis trocam vidro ↔ comum).
class AparenciaController extends ChangeNotifier {
  AparenciaController({this._modoEscuro = true, this._vidro = true, this._branco = false});

  bool _modoEscuro;
  bool _vidro;
  bool _branco;

  bool get modoEscuro => _modoEscuro;

  /// Visual todo branco: fundo, painéis e cartões brancos, sem as manchas
  /// de cor. Liga o modo claro; ligar o modo escuro desliga o branco.
  bool get branco => _branco;

  set branco(bool valor) {
    if (valor == _branco) return;
    _branco = valor;
    if (valor) _modoEscuro = false;
    notifyListeners();
  }

  /// true = janelas de vidro fosco (estilo Apple); false = janelas comuns.
  bool get vidro => _vidro;

  set modoEscuro(bool valor) {
    if (valor == _modoEscuro) return;
    _modoEscuro = valor;
    if (valor) _branco = false;
    notifyListeners();
  }

  set vidro(bool valor) {
    if (valor == _vidro) return;
    _vidro = valor;
    notifyListeners();
  }
}

/// Deixa o controller disponível para qualquer widget abaixo dele:
/// `Aparencia.of(context).vidro`. Quem lê assim é reconstruído
/// automaticamente quando a aparência muda.
class Aparencia extends InheritedNotifier<AparenciaController> {
  const Aparencia({
    super.key,
    required AparenciaController controller,
    required super.child,
  }) : super(notifier: controller);

  static AparenciaController of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<Aparencia>()!.notifier!;
}
