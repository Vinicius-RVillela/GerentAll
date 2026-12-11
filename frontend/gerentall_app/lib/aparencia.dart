import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Claro (o padrão, lavanda com painéis brancos), escuro ou todo branco.
enum ModoDoTema { claro, escuro, branco }

/// A cor principal do programa: botões, seleção, a faixa do Início.
enum CorPrincipal {
  roxo('Roxo', Color(0xFF7B5CF5)),
  azul('Azul', Color(0xFF3B82F6)),
  verde('Verde', Color(0xFF16A34A)),
  laranja('Laranja', Color(0xFFF96436)),
  rosa('Rosa', Color(0xFFE0457B)),
  grafite('Grafite', Color(0xFF4E4E73));

  const CorPrincipal(this.nome, this.cor);

  final String nome;
  final Color cor;
}

/// Fontes que vêm com o Linux da loja. Se a escolhida não estiver instalada,
/// o texto sai na próxima da lista (ver `fontesReserva`).
enum FonteDoApp {
  inter('Inter', 'Inter'),
  notoSans('Noto Sans', 'Noto Sans'),
  liberation('Liberation Sans (parecida com Arial)', 'Liberation Sans'),
  serifada('Noto Serif (com serifa)', 'Noto Serif');

  const FonteDoApp(this.nome, this.familia);

  final String nome;
  final String familia;
}

/// Se a fonte escolhida faltar no computador, usa a próxima que existir.
const fontesReserva = ['Inter', 'Noto Sans', 'Liberation Sans', 'DejaVu Sans'];

/// Tamanhos da letra (1 = normal). Multiplica todo texto do programa.
const tamanhosDaLetra = [0.9, 1.0, 1.1, 1.2, 1.3];

/// Guarda as escolhas de aparência: tema, cor, fonte, tamanho da letra e
/// modo vidro. Qualquer usuário muda as suas; ficam salvas neste computador,
/// separadas por usuário.
///
/// É um ChangeNotifier: quando algo muda, avisa quem está ouvindo
/// (o MaterialApp troca o tema, os painéis trocam vidro ↔ comum).
class AparenciaController extends ChangeNotifier {
  /// Sem [prefs] (testes), nada é salvo.
  AparenciaController({this._prefs}) {
    _aplicar(_prefs?.getString(_chaveUltima));
  }

  static const _chaveUltima = 'aparencia.ultima';

  final SharedPreferences? _prefs;
  String? _usuario;

  ModoDoTema _modo = ModoDoTema.claro;
  CorPrincipal _cor = CorPrincipal.roxo;
  FonteDoApp _fonte = FonteDoApp.inter;
  double _tamanho = 1.0;
  // Desligado no padrão: o desfoque pesa em computador sem placa de vídeo.
  bool _vidro = false;

  ModoDoTema get modo => _modo;
  CorPrincipal get cor => _cor;
  FonteDoApp get fonte => _fonte;
  double get tamanhoDaLetra => _tamanho;

  /// true = janelas de vidro fosco (translúcidas, com desfoque); false = comuns.
  bool get vidro => _vidro;

  bool get modoEscuro => _modo == ModoDoTema.escuro;

  /// Visual todo branco: fundo, painéis e cartões brancos, sem cor no fundo.
  bool get branco => _modo == ModoDoTema.branco;

  set modo(ModoDoTema valor) => _mudar(() => _modo = valor, valor == _modo);
  set cor(CorPrincipal valor) => _mudar(() => _cor = valor, valor == _cor);
  set fonte(FonteDoApp valor) => _mudar(() => _fonte = valor, valor == _fonte);
  set tamanhoDaLetra(double valor) =>
      _mudar(() => _tamanho = valor, valor == _tamanho);
  set vidro(bool valor) => _mudar(() => _vidro = valor, valor == _vidro);

  /// Atalho da barra de cima: alterna claro ↔ escuro.
  set modoEscuro(bool valor) =>
      modo = valor ? ModoDoTema.escuro : ModoDoTema.claro;

  /// Volta tudo ao padrão (claro, roxo, Inter, letra normal, sem vidro).
  void restaurarPadrao() {
    _padrao();
    _salvar();
    notifyListeners();
  }

  void _padrao() {
    _modo = ModoDoTema.claro;
    _cor = CorPrincipal.roxo;
    _fonte = FonteDoApp.inter;
    _tamanho = 1.0;
    _vidro = false;
  }

  /// Ao entrar: usa o que este usuário escolheu da última vez. Quem nunca
  /// escolheu começa no padrão (não herda a aparência de quem saiu).
  void usarDoUsuario(String nome) {
    _usuario = nome.trim().toLowerCase();
    final salvo = _prefs?.getString(_chaveDoUsuario);
    _padrao();
    _aplicar(salvo);
    if (salvo != null) _prefs?.setString(_chaveUltima, salvo);
    notifyListeners();
  }

  /// Ao sair: nada mais é gravado para o usuário que saiu.
  void sair() => _usuario = null;

  String get _chaveDoUsuario => 'aparencia.usuario.$_usuario';

  void _mudar(void Function() mudanca, bool igual) {
    if (igual) return;
    mudanca();
    _salvar();
    notifyListeners();
  }

  void _salvar() {
    final prefs = _prefs;
    if (prefs == null) return;
    final texto = jsonEncode({
      'modo': _modo.name,
      'cor': _cor.name,
      'fonte': _fonte.name,
      'tamanho': _tamanho,
      'vidro': _vidro,
    });
    // A tela de login usa a última escolha; cada usuário guarda a sua.
    prefs.setString(_chaveUltima, texto);
    if (_usuario != null) prefs.setString(_chaveDoUsuario, texto);
  }

  /// Lê o que foi salvo. Valor estranho (arquivo mexido, versão antiga) é ignorado.
  void _aplicar(String? texto) {
    if (texto == null) return;
    try {
      final m = jsonDecode(texto) as Map<String, dynamic>;
      T? por<T extends Enum>(List<T> valores, Object? nome) =>
          valores.where((v) => v.name == nome).firstOrNull;
      _modo = por(ModoDoTema.values, m['modo']) ?? _modo;
      _cor = por(CorPrincipal.values, m['cor']) ?? _cor;
      _fonte = por(FonteDoApp.values, m['fonte']) ?? _fonte;
      // Confere o tipo de cada campo: um valor estranho não para a leitura do resto.
      if (m['tamanho'] case final num t when tamanhosDaLetra.contains(t.toDouble())) {
        _tamanho = t.toDouble();
      }
      if (m['vidro'] case final bool v) _vidro = v;
    } on Object {
      // Fica com o padrão.
    }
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
