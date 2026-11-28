import 'package:flutter/widgets.dart';

/// Guarda as escolhas de aparência: modo escuro e estilo das janelas.
/// É um ChangeNotifier: quando algo muda, avisa quem está ouvindo
/// (o MaterialApp troca o tema, os painéis trocam vidro ↔ comum).
class AparenciaController extends ChangeNotifier {
  AparenciaController({this._modoEscuro = true, this._vidro = true});

  bool _modoEscuro;
  bool _vidro;

  bool get modoEscuro => _modoEscuro;

  /// true = janelas de vidro fosco (estilo Apple); false = janelas comuns.
  bool get vidro => _vidro;

  set modoEscuro(bool valor) {
    if (valor == _modoEscuro) return;
    _modoEscuro = valor;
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
