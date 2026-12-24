import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/api_cliente.dart';
import '../impressora.dart';
import '../modelos/cupom.dart';
import '../modelos/estoque.dart';
import '../modelos/pdv.dart';
import '../modelos/produto.dart';
import '../pdv/chaves.dart';
import '../tema.dart';
import 'painel_tela.dart' show IconeEmCaixa;
import 'pdv_teclas.dart';

// Regra do caixa, em todo diálogo: Enter confirma (sim), Esc volta (não).

const _numerosTabulares = [FontFeature.tabularFigures()];

/// Uma tecla desenhada como tecla: [F2] Buscar.
class TeclaVisual extends StatelessWidget {
  const TeclaVisual(this.tecla, this.texto, {super.key});

  final String tecla;
  final String texto;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);
    final caixinha = Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
          decoration: BoxDecoration(
            color: cores.controleFundo,
            borderRadius: BorderRadius.circular(6),
            border: Border(
              top: BorderSide(color: cores.controleBorda),
              left: BorderSide(color: cores.controleBorda),
              right: BorderSide(color: cores.controleBorda),
              bottom: BorderSide(color: cores.controleBorda, width: 2.5),
            ),
          ),
          child: Text(tecla, style: tema.textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w800)),
        );
    if (texto.isEmpty) return caixinha;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        caixinha,
        const SizedBox(width: 6),
        Text(texto, style: tema.textTheme.bodySmall?.copyWith(color: cores.textoSuave)),
      ],
    );
  }
}

/// A moldura de todo diálogo do caixa: ícone, título, conteúdo e as teclas embaixo.
class MolduraDoCaixa extends StatelessWidget {
  const MolduraDoCaixa({
    super.key,
    required this.icone,
    required this.titulo,
    this.subtitulo,
    required this.child,
    this.teclas = const [],
    this.largura = 480,
    this.cor,
  });

  final IconData icone;
  final String titulo;
  final String? subtitulo;
  final Widget child;
  final List<(String, String)> teclas;
  final double largura;
  final Color? cor;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: largura),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 22, 24, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  IconeEmCaixa(icone, cor: cor ?? Paleta.destaque, tamanho: 42),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(titulo, style: tema.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
                        if (subtitulo != null)
                          Text(subtitulo!, style: tema.textTheme.bodyMedium?.copyWith(color: cores.textoSuave)),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              child,
              if (teclas.isNotEmpty) ...[
                const SizedBox(height: 18),
                Wrap(
                  spacing: 16,
                  runSpacing: 8,
                  children: [for (final (t, texto) in teclas) TeclaVisual(t, texto)],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Campo grande de dinheiro ou número: aceita só números, vírgula e ponto.
/// Pega o foco ao abrir (o operador digita sem clicar): pede de novo quando a janela
/// termina de aparecer, porque no Windows o foco do diálogo às vezes fica na moldura e as teclas se perdem.
class CampoDoCaixa extends StatefulWidget {
  const CampoDoCaixa({
    super.key,
    required this.controller,
    required this.rotulo,
    required this.aoConfirmar,
    this.prefixo,
    this.focusNode,
    this.formatadores,
    this.maiusculas = false,
    this.erro,
    this.habilitado = true,
  });

  final TextEditingController controller;
  final String rotulo;
  final VoidCallback aoConfirmar;
  final String? prefixo;
  final FocusNode? focusNode;
  final List<TextInputFormatter>? formatadores;
  final bool maiusculas;
  final String? erro;
  final bool habilitado;

  @override
  State<CampoDoCaixa> createState() => _CampoDoCaixaState();
}

class _CampoDoCaixaState extends State<CampoDoCaixa> {
  FocusNode? _proprio;

  FocusNode get _foco => widget.focusNode ?? (_proprio ??= FocusNode());

  @override
  void initState() {
    super.initState();
    Future<void>.delayed(const Duration(milliseconds: 350), _pedirFoco);
  }

  /// Só toma o foco de quem não é um campo de texto (a moldura do diálogo ou ninguém).
  void _pedirFoco() {
    if (!mounted || !widget.habilitado) return;
    final atual = FocusManager.instance.primaryFocus;
    if (atual == _foco) return;
    if (atual?.context?.widget is EditableText) return;
    _foco.requestFocus();
  }

  @override
  void dispose() {
    _proprio?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    return TextField(
      controller: widget.controller,
      focusNode: _foco,
      autofocus: true,
      enabled: widget.habilitado,
      textCapitalization: widget.maiusculas ? TextCapitalization.characters : TextCapitalization.none,
      inputFormatters: widget.formatadores ?? [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
      style: tema.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700, fontFeatures: _numerosTabulares),
      decoration: InputDecoration(
        labelText: widget.rotulo,
        prefixText: widget.prefixo,
        errorText: widget.erro,
        errorMaxLines: 3,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
      ),
      // Sem isto o Enter tiraria o foco do campo, e as teclas seguintes (D, P...) se perderiam.
      onEditingComplete: () {},
      // No computador, um clique fora tiraria o foco: o operador ficaria sem teclado no meio do pagamento.
      onTapOutside: (_) {},
      onSubmitted: (_) => widget.aoConfirmar(),
    );
  }
}

/// Teclas do diálogo. [esc] e [outras] recebem a tecla antes do resto do app.
class _TeclasDoDialogo extends StatelessWidget {
  const _TeclasDoDialogo({required this.child, this.esc, this.enter, this.outras});

  final Widget child;
  final VoidCallback? esc;

  /// Só para etapa sem campo de texto (no campo, quem confirma é o onSubmitted).
  final VoidCallback? enter;
  final KeyEventResult Function(KeyEvent evento)? outras;

  @override
  Widget build(BuildContext context) {
    // Escopo, e não um Focus comum: quando um campo perde o foco, ele volta para o escopo e as teclas continuam
    // chegando aqui.
    return FocusScope(
      autofocus: true,
      onKeyEvent: (_, evento) {
        if (evento is! KeyDownEvent) return KeyEventResult.ignored;
        if (evento.logicalKey == LogicalKeyboardKey.escape && esc != null) {
          esc!();
          return KeyEventResult.handled;
        }
        if (enter != null &&
            (evento.logicalKey == LogicalKeyboardKey.enter || evento.logicalKey == LogicalKeyboardKey.numpadEnter)) {
          enter!();
          return KeyEventResult.handled;
        }
        return outras?.call(evento) ?? KeyEventResult.ignored;
      },
      child: child,
    );
  }
}

String _mensagem(Object e) => e is ApiException ? e.mensagem : 'Algo deu errado. Tente de novo.';

/// "26,72" para pré-preencher um campo de dinheiro.
String _valorNoCampo(int centavos) => deCentavos(centavos).toStringAsFixed(2).replaceAll('.', ',');

int? _lerCentavos(String texto) {
  final v = lerNumeroBr(texto);
  return v == null ? null : emCentavos(v);
}

// ---------------------------------------------------------------- confirmar

/// Pergunta de sim ou não: Enter é sim, Esc é não.
Future<bool> confirmarNoCaixa(BuildContext context,
    {required String titulo, required String texto, IconData icone = Icons.help_outline, Color? cor}) async {
  final sim = await showDialog<bool>(
    context: context,
    builder: (contexto) => _TeclasDoDialogo(
      esc: () => Navigator.pop(contexto, false),
      enter: () => Navigator.pop(contexto, true),
      child: MolduraDoCaixa(
        icone: icone,
        cor: cor,
        titulo: titulo,
        teclas: const [('Enter', 'Sim'), ('Esc', 'Não')],
        child: Text(texto, style: Theme.of(contexto).textTheme.bodyLarge),
      ),
    ),
  );
  return sim ?? false;
}

// ---------------------------------------------------------------- abrir o caixa

/// Abre o turno com o troco inicial. Esc volta ao programa (null).
class AbrirCaixaDialogo extends StatefulWidget {
  const AbrirCaixaDialogo({super.key, required this.api});

  final ApiCliente api;

  @override
  State<AbrirCaixaDialogo> createState() => _AbrirCaixaDialogoState();
}

class _AbrirCaixaDialogoState extends State<AbrirCaixaDialogo> {
  final _valor = TextEditingController(text: '0,00');
  String? _erro;
  bool _enviando = false;

  @override
  void initState() {
    super.initState();
    _valor.selection = TextSelection(baseOffset: 0, extentOffset: _valor.text.length);
  }

  @override
  void dispose() {
    _valor.dispose();
    super.dispose();
  }

  Future<void> _abrir() async {
    if (pareceCodigoDeBarras(_valor.text)) {
      setState(() => _erro = avisoDeCodigoNoCampo);
      return;
    }
    final centavos = _valor.text.trim().isEmpty ? 0 : _lerCentavos(_valor.text);
    if (centavos == null || centavos < 0) {
      setState(() => _erro = 'Digite o troco inicial (ou 0).');
      return;
    }
    setState(() {
      _enviando = true;
      _erro = null;
    });
    try {
      final sessao = await widget.api.abrirCaixa(deCentavos(centavos));
      if (mounted) Navigator.pop(context, sessao);
    } on Exception catch (e) {
      if (mounted) setState(() => _erro = _mensagem(e));
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return _TeclasDoDialogo(
      esc: () => Navigator.pop(context),
      child: MolduraDoCaixa(
        icone: Icons.point_of_sale,
        titulo: 'Abrir o caixa',
        subtitulo: 'Quanto de troco tem na gaveta para começar?',
        teclas: const [('Enter', 'Abrir o caixa'), ('Esc', 'Voltar ao programa')],
        child: CampoDoCaixa(
          key: const Key('trocoInicial'),
          controller: _valor,
          rotulo: 'Troco inicial',
          prefixo: 'R\$ ',
          erro: _erro,
          habilitado: !_enviando,
          aoConfirmar: _abrir,
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- cliente

/// O que fazer com o cliente da venda depois do diálogo.
sealed class EscolhaDeCliente {
  const EscolhaDeCliente();
}

/// Achou o cliente: entra na venda (com o desconto dele).
class ComCliente extends EscolhaDeCliente {
  const ComCliente(this.cliente);
  final ClienteDoPdv cliente;
}

/// Venda sem cliente identificado (ou tirar o que estava).
class SemCliente extends EscolhaDeCliente {
  const SemCliente();
}

enum _EtapaDoCliente { pergunta, codigo, cpf }

/// "O cliente possui código?" Enter: sim, digita o código. Esc: não, busca
/// pelo CPF. No CPF, Esc de novo: segue sem cliente (ou mantém o que já estava).
/// Devolve null quando nada muda.
class ClienteDoCaixaDialogo extends StatefulWidget {
  const ClienteDoCaixaDialogo({super.key, required this.api, this.atual});

  final ApiCliente api;
  final ClienteDoPdv? atual;

  @override
  State<ClienteDoCaixaDialogo> createState() => _ClienteDoCaixaDialogoState();
}

class _ClienteDoCaixaDialogoState extends State<ClienteDoCaixaDialogo> {
  var _etapa = _EtapaDoCliente.pergunta;
  final _codigo = TextEditingController();
  final _cpf = TextEditingController();
  String? _erro;
  bool _buscando = false;

  @override
  void dispose() {
    _codigo.dispose();
    _cpf.dispose();
    super.dispose();
  }

  void _irPara(_EtapaDoCliente etapa) => setState(() {
        _etapa = etapa;
        _erro = null;
      });

  void _voltar() {
    switch (_etapa) {
      case _EtapaDoCliente.pergunta:
        _irPara(_EtapaDoCliente.cpf);
      case _EtapaDoCliente.codigo:
        _irPara(_EtapaDoCliente.pergunta);
      case _EtapaDoCliente.cpf:
        // Já tinha cliente: Esc mantém ele. Venda nova: segue sem cliente.
        Navigator.pop(context, widget.atual == null ? const SemCliente() : null);
    }
  }

  Future<void> _buscar() async {
    final porCodigo = _etapa == _EtapaDoCliente.codigo;
    final texto = (porCodigo ? _codigo : _cpf).text.trim();
    if (texto.isEmpty) {
      setState(() => _erro = porCodigo ? 'Digite o código do cliente (4 letras e números).' : 'Digite o CPF do cliente.');
      return;
    }
    setState(() {
      _buscando = true;
      _erro = null;
    });
    try {
      final cliente = porCodigo
          ? await widget.api.clienteDoCaixa(codigo: texto)
          : await widget.api.clienteDoCaixa(cpf: texto);
      if (mounted) Navigator.pop(context, ComCliente(cliente));
    } on Exception catch (e) {
      if (mounted) setState(() => _erro = _mensagem(e));
    } finally {
      if (mounted) setState(() => _buscando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);
    final atual = widget.atual;

    final Widget conteudo = switch (_etapa) {
      _EtapaDoCliente.pergunta => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (atual != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: Text('Agora: ${atual.codigo} · ${atual.nome}',
                    style: tema.textTheme.bodyMedium?.copyWith(color: cores.textoSuave)),
              ),
            Row(
              children: [
                Expanded(
                  child: _BotaoDeEscolha(
                    key: const Key('clienteTemCodigo'),
                    tecla: 'Enter',
                    titulo: 'Sim',
                    texto: 'Digitar o código',
                    destaque: true,
                    aoTocar: () => _irPara(_EtapaDoCliente.codigo),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _BotaoDeEscolha(
                    key: const Key('clienteSemCodigo'),
                    tecla: 'Esc',
                    titulo: 'Não',
                    texto: 'Buscar pelo CPF',
                    aoTocar: () => _irPara(_EtapaDoCliente.cpf),
                  ),
                ),
              ],
            ),
          ],
        ),
      _EtapaDoCliente.codigo => CampoDoCaixa(
          key: const Key('codigoDoCliente'),
          controller: _codigo,
          rotulo: 'Código do cliente (ex.: K7QM)',
          maiusculas: true,
          formatadores: [
            FilteringTextInputFormatter.allow(RegExp('[A-Za-z0-9]')),
            LengthLimitingTextInputFormatter(4),
            TextInputFormatter.withFunction((_, novo) => novo.copyWith(text: novo.text.toUpperCase())),
          ],
          erro: _erro,
          habilitado: !_buscando,
          aoConfirmar: _buscar,
        ),
      _EtapaDoCliente.cpf => CampoDoCaixa(
          key: const Key('cpfDoCliente'),
          controller: _cpf,
          rotulo: 'CPF do cliente',
          formatadores: [
            FilteringTextInputFormatter.allow(RegExp(r'[0-9.\-]')),
            LengthLimitingTextInputFormatter(14),
          ],
          erro: _erro,
          habilitado: !_buscando,
          aoConfirmar: _buscar,
        ),
    };

    final teclas = switch (_etapa) {
      _EtapaDoCliente.pergunta => [
          ('Enter', 'Sim, tem código'),
          ('Esc', 'Não, buscar pelo CPF'),
          if (atual != null) ('Delete', 'Tirar o cliente da venda'),
        ],
      _EtapaDoCliente.codigo => [('Enter', 'Buscar'), ('Esc', 'Voltar')],
      _EtapaDoCliente.cpf => [
          ('Enter', 'Buscar'),
          ('Esc', atual == null ? 'Seguir sem cliente' : 'Manter ${atual.nome.split(' ').first}'),
        ],
    };

    return _TeclasDoDialogo(
      esc: _buscando ? null : _voltar,
      enter: _etapa == _EtapaDoCliente.pergunta ? () => _irPara(_EtapaDoCliente.codigo) : null,
      outras: (evento) {
        if (_etapa == _EtapaDoCliente.pergunta && atual != null && evento.logicalKey == LogicalKeyboardKey.delete) {
          Navigator.pop(context, const SemCliente());
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: MolduraDoCaixa(
        icone: Icons.badge_outlined,
        titulo: switch (_etapa) {
          _EtapaDoCliente.pergunta => 'O cliente possui código?',
          _EtapaDoCliente.codigo => 'Código do cliente',
          _EtapaDoCliente.cpf => 'CPF do cliente',
        },
        subtitulo: switch (_etapa) {
          _EtapaDoCliente.pergunta => 'Com o cliente na venda, o desconto dele entra sozinho.',
          _EtapaDoCliente.codigo => 'As 4 letras e números do cartão do cliente.',
          _EtapaDoCliente.cpf => 'Só os números ou com pontos, tanto faz.',
        },
        teclas: teclas,
        child: conteudo,
      ),
    );
  }
}

class _BotaoDeEscolha extends StatelessWidget {
  const _BotaoDeEscolha({
    super.key,
    required this.tecla,
    required this.titulo,
    required this.texto,
    required this.aoTocar,
    this.destaque = false,
  });

  final String tecla;
  final String titulo;
  final String texto;
  final VoidCallback aoTocar;
  final bool destaque;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);
    final cor = destaque ? Paleta.destaque : cores.textoSuave;
    return Material(
      color: destaque ? Paleta.destaque.withValues(alpha: 0.1) : cores.controleFundo,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: aoTocar,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: destaque ? Paleta.destaque.withValues(alpha: 0.5) : cores.controleBorda),
          ),
          child: Column(
            children: [
              Text(titulo, style: tema.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800, color: cor)),
              const SizedBox(height: 4),
              Text(texto, style: tema.textTheme.bodyMedium),
              const SizedBox(height: 10),
              TeclaVisual(tecla, ''),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- quantidade

/// Quantidade (ou peso) de um item. Devolve os milésimos, ou null se voltou.
class QuantidadeDialogo extends StatefulWidget {
  const QuantidadeDialogo({super.key, required this.produto, this.atual, required this.disponivelEmMilesimos});

  final ProdutoDoPdv produto;

  /// A quantidade que já está na linha (null: produto pesado sendo lançado agora).
  final int? atual;

  /// Quanto pode ter na linha, pelo saldo do estoque.
  final int disponivelEmMilesimos;

  @override
  State<QuantidadeDialogo> createState() => _QuantidadeDialogoState();
}

class _QuantidadeDialogoState extends State<QuantidadeDialogo> {
  late final _valor = TextEditingController(text: widget.atual == null ? '' : quantidade3(widget.atual! / 1000));
  String? _erro;

  bool get _fracao => aceitaFracao(widget.produto.unidade);

  @override
  void initState() {
    super.initState();
    _valor.selection = TextSelection(baseOffset: 0, extentOffset: _valor.text.length);
  }

  @override
  void dispose() {
    _valor.dispose();
    super.dispose();
  }

  void _confirmar() {
    if (pareceCodigoDeBarras(_valor.text)) {
      setState(() => _erro = avisoDeCodigoNoCampo);
      return;
    }
    final qtd = lerNumeroBr(_valor.text);
    if (qtd == null || qtd <= 0) {
      setState(() => _erro = 'Digite uma quantidade maior que zero.');
      return;
    }
    if (!_fracao && qtd != qtd.truncateToDouble()) {
      setState(() => _erro = '${widget.produto.nome} é vendido em ${widget.produto.unidade.api}: use número inteiro.');
      return;
    }
    final milesimos = emMilesimos(qtd);
    if (milesimos > widget.disponivelEmMilesimos) {
      setState(() => _erro = 'Só tem ${quantidade3(widget.disponivelEmMilesimos / 1000)} '
          '${widget.produto.unidade.api} no estoque.');
      return;
    }
    Navigator.pop(context, milesimos);
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.produto;
    return _TeclasDoDialogo(
      esc: () => Navigator.pop(context),
      child: MolduraDoCaixa(
        icone: _fracao ? Icons.scale_outlined : Icons.exposure_plus_1,
        titulo: widget.atual == null && _fracao ? 'Peso de ${p.nome}' : 'Quantidade de ${p.nome}',
        subtitulo: '${dinheiro(p.preco)} o ${p.unidade.rotulo.toLowerCase()}',
        teclas: const [('Enter', 'Confirmar'), ('Esc', 'Voltar')],
        child: CampoDoCaixa(
          key: const Key('quantidadeDoItem'),
          controller: _valor,
          rotulo: _fracao ? 'Quantidade em ${p.unidade.api} (ex.: 0,350)' : 'Quantidade',
          erro: _erro,
          aoConfirmar: _confirmar,
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- buscar produto

/// Busca pelo nome (F2). ↑ ↓ escolhem, Enter lança, Esc volta.
class BuscaDeProdutoDialogo extends StatefulWidget {
  const BuscaDeProdutoDialogo({super.key, required this.api});

  final ApiCliente api;

  @override
  State<BuscaDeProdutoDialogo> createState() => _BuscaDeProdutoDialogoState();
}

class _BuscaDeProdutoDialogoState extends State<BuscaDeProdutoDialogo> {
  final _busca = TextEditingController();
  final _foco = FocusNode();

  @override
  void initState() {
    super.initState();
    // No Windows o foco do diálogo às vezes fica na moldura: pede de novo quando a janela termina de aparecer.
    Future<void>.delayed(const Duration(milliseconds: 350), () {
      if (mounted && !_foco.hasFocus) _foco.requestFocus();
    });
  }

  Timer? _espera;
  List<ProdutoDoPdv> _achados = const [];
  int _escolhido = 0;
  String? _erro;
  bool _buscando = false;
  int _pedido = 0;

  @override
  void dispose() {
    _espera?.cancel();
    _busca.dispose();
    _foco.dispose();
    super.dispose();
  }

  void _aoDigitar(String texto) {
    _espera?.cancel();
    if (texto.trim().length < 2) {
      setState(() {
        _achados = const [];
        _erro = null;
      });
      return;
    }
    _espera = Timer(const Duration(milliseconds: 300), _buscar);
  }

  Future<void> _buscar() async {
    final texto = _busca.text.trim();
    if (texto.length < 2) return;
    final pedido = ++_pedido;
    setState(() => _buscando = true);
    try {
      final lista = await widget.api.buscarProdutosDoCaixa(texto);
      if (!mounted || pedido != _pedido) return;
      setState(() {
        _achados = lista;
        _escolhido = 0;
        _erro = lista.isEmpty ? 'Nenhum produto com "$texto".' : null;
      });
    } on Exception catch (e) {
      if (mounted && pedido == _pedido) setState(() => _erro = _mensagem(e));
    } finally {
      if (mounted && pedido == _pedido) setState(() => _buscando = false);
    }
  }

  void _confirmar() {
    if (_achados.isEmpty) {
      _buscar();
      return;
    }
    Navigator.pop(context, _achados[_escolhido]);
  }

  KeyEventResult _setas(KeyEvent evento) {
    if (_achados.isEmpty) return KeyEventResult.ignored;
    final passo = switch (evento.logicalKey) {
      LogicalKeyboardKey.arrowDown => 1,
      LogicalKeyboardKey.arrowUp => -1,
      _ => 0,
    };
    if (passo == 0) return KeyEventResult.ignored;
    setState(() => _escolhido = (_escolhido + passo).clamp(0, _achados.length - 1));
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);
    return _TeclasDoDialogo(
      esc: () => Navigator.pop(context),
      outras: (e) => e is KeyDownEvent || e is KeyRepeatEvent ? _setas(e) : KeyEventResult.ignored,
      child: MolduraDoCaixa(
        icone: Icons.search,
        titulo: 'Buscar produto',
        subtitulo: 'Pelo nome, para quem não tem o código de barras na mão.',
        largura: 640,
        teclas: const [('Enter', 'Lançar o escolhido'), ('↑ ↓', 'Escolher'), ('Esc', 'Voltar')],
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              key: const Key('buscaDeProduto'),
              controller: _busca,
              focusNode: _foco,
              autofocus: true,
              onChanged: _aoDigitar,
              onEditingComplete: () {},
              onTapOutside: (_) {},
              onSubmitted: (_) => _confirmar(),
              decoration: InputDecoration(
                labelText: 'Nome do produto',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _buscando
                    ? const Padding(padding: EdgeInsets.all(14), child: SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2)))
                    : null,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
              ),
            ),
            const SizedBox(height: 12),
            if (_erro != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(_erro!, style: TextStyle(color: tema.colorScheme.error)),
              ),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 320),
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: _achados.length,
                itemBuilder: (_, i) {
                  final p = _achados[i];
                  final escolhido = i == _escolhido;
                  return Material(
                    color: escolhido ? Paleta.destaque.withValues(alpha: 0.12) : Colors.transparent,
                    borderRadius: BorderRadius.circular(12),
                    child: ListTile(
                      key: Key('achado-${p.codigo}'),
                      dense: true,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      title: Text(p.nome, style: const TextStyle(fontWeight: FontWeight.w600)),
                      subtitle: Text('${p.codigoParaMostrar} · estoque ${quantidade3(p.saldo)} ${p.unidade.api}',
                          style: TextStyle(color: cores.textoSuave)),
                      trailing: Text(dinheiro(p.preco),
                          style: tema.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800, fontFeatures: _numerosTabulares)),
                      onTap: () => Navigator.pop(context, p),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- consultar preço

/// Consulta o preço sem lançar (F9). Achou: Enter lança, Esc volta.
class ConsultaDePrecoDialogo extends StatefulWidget {
  const ConsultaDePrecoDialogo({super.key, required this.api});

  final ApiCliente api;

  @override
  State<ConsultaDePrecoDialogo> createState() => _ConsultaDePrecoDialogoState();
}

class _ConsultaDePrecoDialogoState extends State<ConsultaDePrecoDialogo> {
  final _codigo = TextEditingController();
  ProdutoDoPdv? _achado;
  String? _consultado;
  String? _erro;
  bool _buscando = false;

  @override
  void dispose() {
    _codigo.dispose();
    super.dispose();
  }

  Future<void> _confirmar() async {
    final texto = _codigo.text.trim();
    // Já mostrou este produto: o segundo Enter lança na venda.
    if (_achado != null && texto == _consultado) {
      Navigator.pop(context, _achado);
      return;
    }
    if (texto.isEmpty) return;
    setState(() {
      _buscando = true;
      _erro = null;
    });
    try {
      final p = await widget.api.produtoDoCaixa(texto);
      if (mounted) {
        setState(() {
          _achado = p;
          _consultado = texto;
        });
      }
    } on Exception catch (e) {
      if (mounted) {
        setState(() {
          _achado = null;
          _erro = _mensagem(e);
        });
      }
    } finally {
      if (mounted) setState(() => _buscando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);
    final p = _achado;
    return _TeclasDoDialogo(
      esc: () => Navigator.pop(context),
      child: MolduraDoCaixa(
        icone: Icons.sell_outlined,
        titulo: 'Consultar preço',
        subtitulo: 'Passe o código: o produto não entra na venda.',
        teclas: [p == null ? ('Enter', 'Consultar') : ('Enter', 'Lançar na venda'), ('Esc', 'Voltar')],
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            CampoDoCaixa(
              key: const Key('codigoConsulta'),
              controller: _codigo,
              rotulo: 'Código de barras ou código',
              formatadores: [FilteringTextInputFormatter.digitsOnly],
              erro: _erro,
              habilitado: !_buscando,
              aoConfirmar: _confirmar,
            ),
            if (p != null) ...[
              const SizedBox(height: 18),
              Text(p.nome, style: tema.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
              Text('${p.codigoParaMostrar} · estoque ${quantidade3(p.saldo)} ${p.unidade.api}',
                  style: tema.textTheme.bodyMedium?.copyWith(color: cores.textoSuave)),
              const SizedBox(height: 8),
              Text('${dinheiro(p.preco)} / ${p.unidade.api}',
                  key: const Key('precoConsultado'),
                  style: tema.textTheme.displaySmall?.copyWith(
                      fontWeight: FontWeight.w800, color: Paleta.destaque, fontFeatures: _numerosTabulares)),
            ],
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- pagamento

/// Recebe e finaliza (F10). D, P, B, C e V escolhem a forma; Enter confirma o
/// valor (vazio: o que falta). Quando o pago cobre o total, a venda fecha
/// sozinha. Devolve a venda finalizada, ou null se voltou.
class PagamentoDialogo extends StatefulWidget {
  const PagamentoDialogo({super.key, required this.api, required this.carrinho, this.chave});

  final ApiCliente api;
  final CarrinhoDoCaixa carrinho;

  /// A chave de idempotência da venda (do PDV, que a guarda entre uma abertura do diálogo e outra).
  final ChaveDeEnvio? chave;

  @override
  State<PagamentoDialogo> createState() => _PagamentoDialogoState();
}

class _PagamentoDialogoState extends State<PagamentoDialogo> {
  static final _letras = {
    LogicalKeyboardKey.keyD: FormaDePagamento.dinheiro,
    LogicalKeyboardKey.keyP: FormaDePagamento.pix,
    LogicalKeyboardKey.keyB: FormaDePagamento.debito,
    LogicalKeyboardKey.keyC: FormaDePagamento.credito,
    LogicalKeyboardKey.keyV: FormaDePagamento.vale,
    LogicalKeyboardKey.keyF: FormaDePagamento.fiado,
  };

  final _valor = TextEditingController();
  final _foco = FocusNode();
  var _forma = FormaDePagamento.dinheiro;
  final List<(FormaDePagamento, int)> _pagos = [];
  String? _erro;
  bool _enviando = false;
  VendaFinalizada? _venda;

  /// A autorização do gerente para o fiado passar do limite (vale só para o fiado).
  AutorizacaoDeDesconto? _autorizacaoDeFiado;

  ClienteDoPdv? get _cliente => widget.carrinho.cliente;

  /// O que já foi lançado no fiado nesta venda.
  int get _fiadoLancado => _pagos.where((p) => p.$1 == FormaDePagamento.fiado).fold(0, (s, p) => s + p.$2);

  int get _total => widget.carrinho.totalEmCentavos;
  int get _pago => _pagos.fold(0, (s, p) => s + p.$2);
  int get _falta => (_total - _pago).clamp(0, _total);
  int get _troco => (_pago - _total).clamp(0, _pago);

  @override
  void initState() {
    super.initState();
    _prepararCampo();
  }

  @override
  void dispose() {
    _valor.dispose();
    _foco.dispose();
    super.dispose();
  }

  void _prepararCampo() {
    _valor.text = _valorNoCampo(_falta);
    _valor.selection = TextSelection(baseOffset: 0, extentOffset: _valor.text.length);
  }

  void _escolher(FormaDePagamento forma) {
    if (forma == FormaDePagamento.fiado && _cliente == null) {
      setState(() => _erro = 'O fiado precisa do cliente: volte à venda e identifique o cliente (F3).');
      return;
    }
    setState(() {
      _forma = forma;
      _erro = null;
    });
    _prepararCampo();
    _foco.requestFocus();
  }

  Future<void> _confirmar() async {
    if (_venda != null) {
      Navigator.pop(context, _venda);
      return;
    }
    if (_enviando) return;
    if (pareceCodigoDeBarras(_valor.text)) {
      setState(() => _erro = avisoDeCodigoNoCampo);
      return;
    }
    final valor = _valor.text.trim().isEmpty ? _falta : _lerCentavos(_valor.text);
    if (valor == null || valor <= 0) {
      setState(() => _erro = 'Digite o valor recebido.');
      return;
    }
    if (_forma != FormaDePagamento.dinheiro && valor > _falta) {
      setState(() => _erro = '${_forma.rotulo} não passa do que falta (${dinheiro(deCentavos(_falta))}): '
          'troco só no dinheiro.');
      return;
    }
    if (_forma == FormaDePagamento.fiado && !await _conferirFiado(valor)) return;
    if (!mounted) return;
    setState(() {
      _pagos.add((_forma, valor));
      _erro = null;
    });
    if (_falta > 0) {
      _prepararCampo();
      return;
    }
    await _finalizar();
  }

  /// RN-3.2 a 3.5: o cliente tem que poder comprar no fiado e o valor tem que caber no limite; passando dele,
  /// só com a senha de um gerente. Devolve se o fiado pode entrar.
  Future<bool> _conferirFiado(int valor) async {
    final cliente = _cliente;
    if (cliente == null) {
      setState(() => _erro = 'O fiado precisa do cliente: volte à venda e identifique o cliente (F3).');
      return false;
    }
    final disponivel = cliente.fiadoDisponivel;
    if (disponivel == null) {
      setState(() => _erro = cliente.motivoSemFiado ?? 'Este cliente não pode comprar no fiado.');
      return false;
    }
    final cabe = emCentavos(disponivel) - _fiadoLancado;
    if (valor <= cabe || (_autorizacaoDeFiado?.valeAinda ?? false)) return true;
    final autorizacao = await showDialog<AutorizacaoDeDesconto>(
      context: context,
      barrierDismissible: false,
      builder: (_) => AutorizacaoDeFiadoDialogo(
          api: widget.api, cliente: cliente.nome, valor: valor, disponivel: cabe < 0 ? 0 : cabe),
    );
    if (!mounted) return false;
    if (autorizacao == null) {
      setState(() => _erro = 'Passa do limite do fiado (cabem ${dinheiro(deCentavos(cabe < 0 ? 0 : cabe))}). '
          'Diminua o valor ou peça a autorização do gerente.');
      return false;
    }
    _autorizacaoDeFiado = autorizacao;
    return true;
  }

  Future<void> _finalizar() async {
    setState(() => _enviando = true);
    try {
      final porForma = <FormaDePagamento, int>{};
      for (final (forma, valor) in _pagos) {
        porForma[forma] = (porForma[forma] ?? 0) + valor;
      }
      final corpo = widget.carrinho.paraApi(porForma);
      if (porForma.containsKey(FormaDePagamento.fiado) && _autorizacaoDeFiado != null) {
        corpo['autorizacaoDeFiado'] = _autorizacaoDeFiado!.token;
      }
      // A mesma venda tentada de novo (rede caiu, diálogo reaberto) leva a mesma chave; mudou o
      // conteúdo (tirou um pagamento), a chave muda. Só o sucesso apaga a chave (RN-6.6).
      final chave = widget.chave?.para(corpo);
      final venda = await widget.api.finalizarVenda(corpo, chave: chave);
      widget.chave?.concluir();
      if (mounted) setState(() => _venda = venda);
    } on Exception catch (e) {
      // Não fechou: o operador vê o motivo e pode tirar o último pagamento (Delete).
      if (mounted) setState(() => _erro = _mensagem(e));
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  KeyEventResult _teclas(KeyEvent evento) {
    if (_venda != null || _enviando) return KeyEventResult.ignored;
    if (_letras[evento.logicalKey] case final forma?) {
      _escolher(forma);
      return KeyEventResult.handled;
    }
    if (evento.logicalKey == LogicalKeyboardKey.delete && _pagos.isNotEmpty) {
      setState(() {
        _pagos.removeLast();
        _erro = null;
      });
      _prepararCampo();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);
    final venda = _venda;

    if (venda != null) {
      return _TeclasDoDialogo(
        esc: () => Navigator.pop(context, venda),
        enter: () => Navigator.pop(context, venda),
        child: MolduraDoCaixa(
          icone: Icons.check_circle_outline,
          cor: Colors.green.shade600,
          titulo: 'Venda nº ${venda.numero} concluída',
          subtitulo: venda.cliente == null ? 'Obrigado pela compra!' : 'Obrigado, ${venda.cliente!.split(' ').first}!',
          teclas: const [('Enter', 'Próxima venda')],
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _LinhaDeValor('Total', dinheiro(venda.total)),
              if (venda.desconto > 0) _LinhaDeValor('Descontos', '- ${dinheiro(venda.desconto)}'),
              const SizedBox(height: 14),
              if (_fiadoLancado > 0)
                Container(
                  key: const Key('fiadoDaVenda'),
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: tema.colorScheme.primary.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Column(
                    children: [
                      Text('NO FIADO', style: tema.textTheme.labelLarge?.copyWith(letterSpacing: 1.2, fontWeight: FontWeight.w800)),
                      Text(dinheiro(deCentavos(_fiadoLancado)),
                          style: tema.textTheme.headlineMedium?.copyWith(
                              fontWeight: FontWeight.w900, fontFeatures: _numerosTabulares)),
                      if (_cliente?.fiadoDisponivel case final disponivel?)
                        Text('Ainda cabe no fiado de ${_cliente!.nome.split(' ').first}: '
                            '${dinheiro(((disponivel - deCentavos(_fiadoLancado)).clamp(0.0, disponivel)).toDouble())}',
                            style: tema.textTheme.bodyMedium),
                    ],
                  ),
                ),
              if (_fiadoLancado == 0 || venda.troco > 0) Container(
                key: const Key('trocoDaVenda'),
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: Colors.green.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  children: [
                    Text('TROCO', style: tema.textTheme.labelLarge?.copyWith(letterSpacing: 1.2, fontWeight: FontWeight.w800)),
                    Text(dinheiro(venda.troco),
                        style: tema.textTheme.displayMedium?.copyWith(
                            fontWeight: FontWeight.w900, color: Colors.green.shade700, fontFeatures: _numerosTabulares)),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    return _TeclasDoDialogo(
      esc: _enviando ? null : () => Navigator.pop(context),
      outras: _teclas,
      child: MolduraDoCaixa(
        icone: Icons.payments_outlined,
        titulo: 'Pagamento',
        subtitulo: 'Escolha a forma pela letra e confirme o valor.',
        largura: 560,
        teclas: const [('Enter', 'Confirmar o valor'), ('Delete', 'Tirar o último'), ('Esc', 'Voltar para a venda')],
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
              decoration: BoxDecoration(
                gradient: LinearGradient(colors: cores.faixa),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Row(
                children: [
                  const Text('Total', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 16)),
                  const Spacer(),
                  Text(dinheiro(deCentavos(_total)),
                      key: const Key('totalDoPagamento'),
                      style: const TextStyle(
                          color: Colors.white, fontWeight: FontWeight.w900, fontSize: 30, fontFeatures: _numerosTabulares)),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final f in FormaDePagamento.values)
                  if (f != FormaDePagamento.fiado || _cliente != null)
                    ChoiceChip(
                      key: Key('forma-${f.api}'),
                      label: Text('${f.rotulo} (${_letraDe(f)})'),
                      selected: _forma == f,
                      onSelected: _enviando ? null : (_) => _escolher(f),
                    ),
              ],
            ),
            if (_forma == FormaDePagamento.fiado && _cliente != null)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(
                  _cliente!.fiadoDisponivel == null
                      ? (_cliente!.motivoSemFiado ?? 'Este cliente não pode comprar no fiado.')
                      : 'Fiado disponível de ${_cliente!.nome}: ${dinheiro(_cliente!.fiadoDisponivel!)}',
                  key: const Key('fiadoDisponivel'),
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
            const SizedBox(height: 14),
            CampoDoCaixa(
              key: const Key('valorDoPagamento'),
              controller: _valor,
              focusNode: _foco,
              rotulo: 'Valor em ${_forma.rotulo.toLowerCase()}',
              prefixo: 'R\$ ',
              erro: _erro,
              habilitado: !_enviando,
              aoConfirmar: _confirmar,
            ),
            if (_pagos.isNotEmpty) ...[
              const SizedBox(height: 12),
              for (final (forma, valor) in _pagos) _LinhaDeValor(forma.rotulo, dinheiro(deCentavos(valor))),
            ],
            const Divider(height: 24),
            _LinhaDeValor('Falta', dinheiro(deCentavos(_falta)), forte: true, chave: const Key('faltaDoPagamento')),
            if (_troco > 0) _LinhaDeValor('Troco', dinheiro(deCentavos(_troco)), forte: true),
            if (_enviando) const Padding(padding: EdgeInsets.only(top: 12), child: LinearProgressIndicator()),
          ],
        ),
      ),
    );
  }

  static String _letraDe(FormaDePagamento f) =>
      _letras.entries.firstWhere((e) => e.value == f).key.keyLabel.toUpperCase();
}

/// O gerente digita login e senha para deixar o fiado passar do limite do cliente (RN-3.5).
/// Enter autoriza; Esc volta sem autorizar.
class AutorizacaoDeFiadoDialogo extends StatefulWidget {
  const AutorizacaoDeFiadoDialogo({
    super.key,
    required this.api,
    required this.cliente,
    required this.valor,
    required this.disponivel,
  });

  final ApiCliente api;
  final String cliente;
  final int valor;
  final int disponivel;

  @override
  State<AutorizacaoDeFiadoDialogo> createState() => _AutorizacaoDeFiadoDialogoState();
}

class _AutorizacaoDeFiadoDialogoState extends State<AutorizacaoDeFiadoDialogo> {
  final _login = TextEditingController();
  final _senha = TextEditingController();
  final _focoDoLogin = FocusNode();
  final _focoDaSenha = FocusNode();
  String? _erro;
  bool _enviando = false;

  @override
  void dispose() {
    _login.dispose();
    _senha.dispose();
    _focoDoLogin.dispose();
    _focoDaSenha.dispose();
    super.dispose();
  }

  Future<void> _autorizar() async {
    if (_login.text.trim().isEmpty) {
      _focoDoLogin.requestFocus();
      return;
    }
    if (_senha.text.isEmpty) {
      _focoDaSenha.requestFocus();
      return;
    }
    setState(() {
      _enviando = true;
      _erro = null;
    });
    try {
      final autorizacao = await widget.api.autorizarFiado(login: _login.text, senha: _senha.text);
      if (mounted) Navigator.pop(context, autorizacao);
    } on Exception catch (e) {
      if (mounted) {
        setState(() => _erro = _mensagem(e));
        _senha.clear();
        _focoDaSenha.requestFocus();
      }
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final borda = OutlineInputBorder(borderRadius: BorderRadius.circular(14));
    return _TeclasDoDialogo(
      esc: _enviando ? null : () => Navigator.pop(context),
      child: MolduraDoCaixa(
        icone: Icons.lock_person_outlined,
        titulo: 'Fiado acima do limite',
        subtitulo: '${widget.cliente}: ${dinheiro(deCentavos(widget.valor))} no fiado, mas só cabem '
            '${dinheiro(deCentavos(widget.disponivel))}. Precisa da senha de um Gerente ou do Admin.',
        teclas: const [('Enter', 'Autorizar'), ('Esc', 'Voltar')],
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              key: const Key('loginDoGerenteFiado'),
              controller: _login,
              focusNode: _focoDoLogin,
              autofocus: true,
              enabled: !_enviando,
              decoration: InputDecoration(labelText: 'Gerente (e-mail ou nome)', border: borda),
              onEditingComplete: () {},
              onSubmitted: (_) => _focoDaSenha.requestFocus(),
            ),
            const SizedBox(height: 10),
            TextField(
              key: const Key('senhaDoGerenteFiado'),
              controller: _senha,
              focusNode: _focoDaSenha,
              enabled: !_enviando,
              obscureText: true,
              decoration: InputDecoration(labelText: 'Senha', border: borda),
              onEditingComplete: () {},
              onSubmitted: (_) => _autorizar(),
            ),
            if (_erro != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_erro!, key: const Key('erroDoFiado'), style: TextStyle(color: tema.colorScheme.error)),
              ),
            if (_enviando) const Padding(padding: EdgeInsets.only(top: 12), child: LinearProgressIndicator()),
          ],
        ),
      ),
    );
  }
}

class _LinhaDeValor extends StatelessWidget {
  const _LinhaDeValor(this.rotulo, this.valor, {this.forte = false, this.chave});

  final String rotulo;
  final String valor;
  final bool forte;
  final Key? chave;

  @override
  Widget build(BuildContext context) {
    final estilo = (forte ? Theme.of(context).textTheme.titleMedium : Theme.of(context).textTheme.bodyLarge)
        ?.copyWith(fontWeight: forte ? FontWeight.w800 : FontWeight.w500, fontFeatures: _numerosTabulares);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(child: Text(rotulo, style: estilo, maxLines: 1, overflow: TextOverflow.ellipsis)),
          const SizedBox(width: 12),
          Text(valor, key: chave, style: estilo),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- fechar o caixa

/// Fecha o turno (F12): conta o dinheiro da gaveta e mostra o resumo.
class FecharCaixaDialogo extends StatefulWidget {
  const FecharCaixaDialogo({super.key, required this.api, this.imprimir});

  final ApiCliente api;

  /// Para onde vai o relatório de fechamento (40 colunas). Sem impressora, o resumo só aparece na tela.
  final Impressora? imprimir;

  @override
  State<FecharCaixaDialogo> createState() => _FecharCaixaDialogoState();
}

class _FecharCaixaDialogoState extends State<FecharCaixaDialogo> {
  final _valor = TextEditingController();
  final _justificativa = TextEditingController();
  final _focoDaJustificativa = FocusNode();
  String? _erro;
  bool _enviando = false;
  bool _pedirJustificativa = false;
  String? _avisoDaImpressao;
  FechamentoDeCaixa? _resumo;

  @override
  void dispose() {
    _valor.dispose();
    _justificativa.dispose();
    _focoDaJustificativa.dispose();
    super.dispose();
  }

  Future<void> _fechar() async {
    if (pareceCodigoDeBarras(_valor.text)) {
      setState(() => _erro = avisoDeCodigoNoCampo);
      return;
    }
    final centavos = _lerCentavos(_valor.text);
    if (centavos == null || centavos < 0) {
      setState(() => _erro = 'Conte o dinheiro da gaveta e digite o valor (ou 0).');
      return;
    }
    setState(() {
      _enviando = true;
      _erro = null;
    });
    try {
      final resumo = await widget.api.fecharCaixa(deCentavos(centavos), justificativa: _justificativa.text);
      if (mounted) setState(() => _resumo = resumo);
      await _imprimir(resumo);
    } on ApiException catch (e) {
      // A gaveta passou da tolerância: o turno só fecha com uma justificativa (RN-4.8).
      final pede = e.status == 400 && e.mensagem.contains('justificativa');
      if (mounted) {
        setState(() {
          _pedirJustificativa = _pedirJustificativa || pede;
          _erro = pede && _justificativa.text.trim().isEmpty ? e.mensagem : _mensagem(e);
        });
        if (pede) WidgetsBinding.instance.addPostFrameCallback((_) => _focoDaJustificativa.requestFocus());
      }
    } on Exception catch (e) {
      if (mounted) setState(() => _erro = _mensagem(e));
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  /// O relatório de fechamento sai na impressora do cupom logo que o turno fecha.
  Future<void> _imprimir(FechamentoDeCaixa resumo) async {
    final imprimir = widget.imprimir;
    if (imprimir == null || resumo.impressao.isEmpty) return;
    final erro = await imprimir(resumo.impressao.join('\n'));
    if (erro != null && mounted) setState(() => _avisoDaImpressao = 'O relatório não imprimiu: $erro');
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final resumo = _resumo;
    if (resumo != null) {
      final diferenca = resumo.diferenca;
      final corDaDiferenca = diferenca == 0
          ? Colors.green.shade700
          : diferenca < 0
              ? tema.colorScheme.error
              : Colors.orange.shade800;
      return _TeclasDoDialogo(
        esc: () => Navigator.pop(context, resumo),
        enter: () => Navigator.pop(context, resumo),
        child: MolduraDoCaixa(
          icone: Icons.lock_outline,
          titulo: '${resumo.caixa} fechado',
          subtitulo: '${resumo.vendas} ${resumo.vendas == 1 ? 'venda' : 'vendas'} neste turno',
          teclas: const [('Enter', 'Voltar ao programa')],
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _LinhaDeValor('Total vendido', dinheiro(resumo.totalVendido), forte: true),
              for (final f in FormaDePagamento.values)
                if (resumo.porForma[f] case final v?) _LinhaDeValor('  ${f.rotulo}', dinheiro(v)),
              const Divider(height: 24),
              if (resumo.recebimentosEmDinheiro > 0)
                _LinhaDeValor('Fiado recebido em dinheiro', dinheiro(resumo.recebimentosEmDinheiro)),
              if (resumo.totalSuprimentos > 0) _LinhaDeValor('Suprimentos (entrou)', dinheiro(resumo.totalSuprimentos)),
              if (resumo.totalSangrias > 0) _LinhaDeValor('Sangrias (saiu)', '- ${dinheiro(resumo.totalSangrias)}'),
              _LinhaDeValor('Dinheiro esperado na gaveta', dinheiro(resumo.dinheiroEsperado)),
              _LinhaDeValor('Dinheiro contado', dinheiro(resumo.valorContado)),
              if (_avisoDaImpressao case final aviso?)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(aviso, key: const Key('avisoDaImpressao'), style: TextStyle(color: tema.colorScheme.error)),
                ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Text(diferenca == 0 ? 'Bateu certinho' : diferenca < 0 ? 'Faltou' : 'Sobrou',
                      style: tema.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800, color: corDaDiferenca)),
                  const Spacer(),
                  Text(dinheiro(diferenca.abs()),
                      key: const Key('diferencaDoCaixa'),
                      style: tema.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800, color: corDaDiferenca, fontFeatures: _numerosTabulares)),
                ],
              ),
            ],
          ),
        ),
      );
    }
    return _TeclasDoDialogo(
      esc: _enviando ? null : () => Navigator.pop(context),
      child: MolduraDoCaixa(
        icone: Icons.lock_clock_outlined,
        titulo: 'Fechar o caixa',
        subtitulo: 'Conte o dinheiro da gaveta (com o troco inicial) e digite o total.',
        teclas: const [('Enter', 'Fechar o caixa'), ('Esc', 'Voltar')],
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CampoDoCaixa(
              key: const Key('dinheiroContado'),
              controller: _valor,
              rotulo: 'Dinheiro contado na gaveta',
              prefixo: 'R\$ ',
              erro: _pedirJustificativa ? null : _erro,
              habilitado: !_enviando,
              aoConfirmar: _fechar,
            ),
            if (_pedirJustificativa) ...[
              const SizedBox(height: 12),
              CampoDoCaixa(
                key: const Key('justificativaDoFechamento'),
                controller: _justificativa,
                focusNode: _focoDaJustificativa,
                formatadores: const [],
                rotulo: 'Justificativa da diferença',
                erro: _erro,
                habilitado: !_enviando,
                aoConfirmar: _fechar,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- ajuda e última venda

/// O mapa das teclas (F1). Enter ou Esc fecham.
class AjudaDoCaixaDialogo extends StatelessWidget {
  const AjudaDoCaixaDialogo({super.key});

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);
    return _TeclasDoDialogo(
      esc: () => Navigator.pop(context),
      enter: () => Navigator.pop(context),
      outras: (e) {
        if (e.logicalKey == LogicalKeyboardKey.f1) {
          Navigator.pop(context);
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: MolduraDoCaixa(
        icone: Icons.keyboard_outlined,
        titulo: 'Teclas do caixa',
        subtitulo: 'Enter sempre confirma (sim). Esc sempre volta (não).',
        largura: 900,
        teclas: const [('Enter', 'Fechar'), ('Esc', 'Fechar')],
        child: Wrap(
          spacing: 28,
          runSpacing: 18,
          children: [
            Container(
              width: 848,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Paleta.destaque.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                'Pistola USB: é só conectar e ler. Ela funciona como um teclado e o código cai sempre no campo do '
                'caixa (deixe a pistola mandando Enter ou Tab no fim). '
                'Celular: no app do celular, aba Caixa, leia pela câmera e o produto entra aqui.',
                key: const Key('ajudaDosLeitores'),
                style: tema.textTheme.bodyMedium,
              ),
            ),
            for (final grupo in mapaDeTeclas)
              SizedBox(
                width: 410,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(grupo.titulo.toUpperCase(),
                        style: tema.textTheme.labelSmall?.copyWith(
                            color: cores.textoSuave, fontWeight: FontWeight.w800, letterSpacing: 0.8)),
                    const SizedBox(height: 6),
                    for (final t in grupo.teclas)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: Row(
                          children: [
                            SizedBox(width: 180, child: Align(alignment: Alignment.centerLeft, child: TeclaVisual(t.tecla, ''))),
                            Expanded(
                              child: Text(t.funcao,
                                  style: tema.textTheme.bodyMedium?.copyWith(color: t.emBreve ? cores.textoSuave : null)),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// A última venda (F11): número, total e troco, para conferir com o cliente.
class UltimaVendaDialogo extends StatelessWidget {
  const UltimaVendaDialogo({super.key, required this.venda});

  final VendaFinalizada venda;

  @override
  Widget build(BuildContext context) {
    final hora = horaCurta(venda.finalizadaEm);
    return _TeclasDoDialogo(
      esc: () => Navigator.pop(context),
      enter: () => Navigator.pop(context),
      child: MolduraDoCaixa(
        icone: Icons.receipt_long_outlined,
        titulo: 'Última venda: nº ${venda.numero}',
        subtitulo: 'Às $hora${venda.cliente == null ? '' : ' · ${venda.cliente}'}',
        teclas: const [('Enter', 'Fechar')],
        child: Column(
          children: [
            _LinhaDeValor('Subtotal', dinheiro(venda.subtotal)),
            if (venda.desconto > 0) _LinhaDeValor('Desconto', '- ${dinheiro(venda.desconto)}'),
            _LinhaDeValor('Total', dinheiro(venda.total), forte: true),
            _LinhaDeValor('Troco', dinheiro(venda.troco), forte: true),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- relatório ao sair

/// O relatório de vendas do turno, ao sair do caixa (a seta ou Ctrl+Q).
/// Enter salva a planilha e sai; Esc volta ao caixa. Devolve true para sair.
class RelatorioDoTurnoDialogo extends StatefulWidget {
  const RelatorioDoTurnoDialogo({super.key, required this.relatorio, required this.salvar});

  final RelatorioDoTurno relatorio;

  /// Salva a planilha; false se a pessoa desistiu de escolher onde salvar.
  final Future<bool> Function(BuildContext context) salvar;

  @override
  State<RelatorioDoTurnoDialogo> createState() => _RelatorioDoTurnoDialogoState();
}

class _RelatorioDoTurnoDialogoState extends State<RelatorioDoTurnoDialogo> {
  bool _salvando = false;
  String? _erro;

  Future<void> _salvarESair() async {
    if (_salvando) return;
    setState(() {
      _salvando = true;
      _erro = null;
    });
    try {
      if (await widget.salvar(context) && mounted) Navigator.pop(context, true);
    } on Exception {
      if (mounted) setState(() => _erro = 'Não deu para salvar a planilha nesse lugar. Escolha outra pasta.');
    } finally {
      if (mounted) setState(() => _salvando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);
    final r = widget.relatorio;
    final cabecalho = tema.textTheme.labelSmall?.copyWith(color: cores.textoSuave, fontWeight: FontWeight.w800);
    final numeros = tema.textTheme.bodyMedium?.copyWith(fontFeatures: _numerosTabulares);
    final abertura = horaCurta(r.abertaEm);

    return _TeclasDoDialogo(
      esc: _salvando ? null : () => Navigator.pop(context, false),
      enter: _salvarESair,
      child: MolduraDoCaixa(
        icone: Icons.summarize_outlined,
        titulo: 'Relatório de vendas do turno',
        subtitulo: '${r.caixa} aberto às $abertura · o caixa continua aberto (F12 fecha)',
        largura: 720,
        teclas: const [('Enter', 'Salvar o relatório e sair'), ('Esc', 'Voltar ao caixa')],
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                _Numero('Vendas', '${r.vendas}'),
                _Numero('Total vendido', dinheiro(r.totalVendido), chave: const Key('totalDoTurno')),
                _Numero('Descontos', dinheiro(r.totalDeDescontos)),
                _Numero('Dinheiro na gaveta', dinheiro(r.dinheiroEsperado)),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 18,
              children: [
                for (final f in FormaDePagamento.values)
                  if (r.porForma[f] case final v?)
                    Text('${f.rotulo}: ${dinheiro(v)}', style: numeros?.copyWith(color: cores.textoSuave)),
                if (r.recebimentosEmDinheiro > 0)
                  Text('Fiado recebido: ${dinheiro(r.recebimentosEmDinheiro)}',
                      key: const Key('fiadoRecebidoDoTurno'), style: numeros?.copyWith(color: cores.textoSuave)),
                if (r.totalSuprimentos > 0)
                  Text('Suprimentos: ${dinheiro(r.totalSuprimentos)}',
                      key: const Key('suprimentosDoTurno'), style: numeros?.copyWith(color: cores.textoSuave)),
                if (r.totalSangrias > 0)
                  Text('Sangrias: ${dinheiro(r.totalSangrias)}',
                      key: const Key('sangriasDoTurno'), style: numeros?.copyWith(color: cores.textoSuave)),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                SizedBox(width: 70, child: Text('VENDA', style: cabecalho)),
                SizedBox(width: 60, child: Text('HORA', style: cabecalho)),
                Expanded(child: Text('CLIENTE', style: cabecalho)),
                SizedBox(width: 130, child: Text('PAGAMENTO', style: cabecalho)),
                SizedBox(width: 100, child: Text('TOTAL', style: cabecalho, textAlign: TextAlign.right)),
              ],
            ),
            const Divider(height: 12),
            if (r.lista.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 18),
                child: Text('Nenhuma venda neste turno ainda.', style: TextStyle(color: cores.textoSuave)),
              )
            else
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 260),
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final v in r.lista)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(
                          children: [
                            SizedBox(width: 70, child: Text('nº ${v.numero}', style: numeros)),
                            SizedBox(width: 60, child: Text(horaCurta(v.finalizadaEm), style: numeros)),
                            Expanded(child: Text(v.cliente ?? 'Consumidor', overflow: TextOverflow.ellipsis)),
                            SizedBox(width: 130, child: Text(v.formas, overflow: TextOverflow.ellipsis, style: numeros)),
                            SizedBox(
                              width: 100,
                              child: Text(dinheiro(v.total),
                                  textAlign: TextAlign.right, style: numeros?.copyWith(fontWeight: FontWeight.w700)),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            if (_erro != null)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(_erro!, style: TextStyle(color: tema.colorScheme.error)),
              ),
            const SizedBox(height: 14),
            Row(
              children: [
                TextButton(
                  key: const Key('sairSemSalvar'),
                  onPressed: _salvando ? null : () => Navigator.pop(context, true),
                  child: const Text('Sair sem salvar'),
                ),
                const Spacer(),
                FilledButton.icon(
                  key: const Key('salvarRelatorioESair'),
                  onPressed: _salvando ? null : _salvarESair,
                  icon: const Icon(Icons.save_alt),
                  label: const Text('Salvar e sair'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Numero extends StatelessWidget {
  const _Numero(this.rotulo, this.valor, {this.chave});

  final String rotulo;
  final String valor;
  final Key? chave;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);
    return Container(
      width: 154,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Paleta.destaque.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(rotulo, style: tema.textTheme.bodySmall?.copyWith(color: cores.textoSuave)),
          const SizedBox(height: 2),
          Text(valor,
              key: chave,
              style: tema.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800, fontFeatures: _numerosTabulares)),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- sangria e suprimento

/// Sangria (Ctrl+S: tira dinheiro da gaveta) ou suprimento (Ctrl+U: reforça o
/// troco). Enter no valor vai para o motivo; Enter no motivo registra.
class MovimentoDaGavetaDialogo extends StatefulWidget {
  const MovimentoDaGavetaDialogo({super.key, required this.api, required this.sangria, this.dinheiroNaGaveta, this.chave});

  final ApiCliente api;

  /// true: sangria (sai dinheiro). false: suprimento (entra dinheiro).
  final bool sangria;

  /// O que deve ter na gaveta agora (mostrado na sangria).
  final double? dinheiroNaGaveta;

  /// A chave de idempotência da operação (guardada pelo PDV entre uma abertura do diálogo e outra).
  final ChaveDeEnvio? chave;

  @override
  State<MovimentoDaGavetaDialogo> createState() => _MovimentoDaGavetaDialogoState();
}

class _MovimentoDaGavetaDialogoState extends State<MovimentoDaGavetaDialogo> {
  final _valor = TextEditingController();
  late final _motivo = TextEditingController(text: widget.sangria ? '' : 'Reforço de troco');
  final _focoDoMotivo = FocusNode();
  String? _erro;
  bool _enviando = false;

  @override
  void dispose() {
    _valor.dispose();
    _motivo.dispose();
    _focoDoMotivo.dispose();
    super.dispose();
  }

  void _irParaMotivo() {
    if (_lerValor() == null) return;
    _focoDoMotivo.requestFocus();
    _motivo.selection = TextSelection(baseOffset: 0, extentOffset: _motivo.text.length);
  }

  int? _lerValor() {
    if (pareceCodigoDeBarras(_valor.text)) {
      setState(() => _erro = avisoDeCodigoNoCampo);
      return null;
    }
    final centavos = _lerCentavos(_valor.text);
    if (centavos == null || centavos <= 0) {
      setState(() => _erro = widget.sangria ? 'Digite o valor da sangria.' : 'Digite o valor do suprimento.');
      return null;
    }
    final gaveta = widget.dinheiroNaGaveta;
    if (widget.sangria && gaveta != null && centavos > emCentavos(gaveta)) {
      setState(() => _erro = 'Só há ${dinheiro(gaveta)} em dinheiro na gaveta.');
      return null;
    }
    setState(() => _erro = null);
    return centavos;
  }

  Future<void> _registrar() async {
    final centavos = _lerValor();
    if (centavos == null) return;
    if (_motivo.text.trim().isEmpty) {
      setState(() => _erro = widget.sangria
          ? 'Escreva o motivo da sangria (ex.: depósito no banco).'
          : 'Escreva o motivo do suprimento.');
      _focoDoMotivo.requestFocus();
      return;
    }
    setState(() {
      _enviando = true;
      _erro = null;
    });
    try {
      final valor = deCentavos(centavos);
      final chave = widget.chave?.para({'valor': valor, 'motivo': _motivo.text.trim()});
      final feito = widget.sangria
          ? await widget.api.registrarSangria(valor: valor, motivo: _motivo.text, chave: chave)
          : await widget.api.registrarSuprimento(valor: valor, motivo: _motivo.text, chave: chave);
      widget.chave?.concluir();
      if (mounted) Navigator.pop(context, feito);
    } on Exception catch (e) {
      if (mounted) setState(() => _erro = _mensagem(e));
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final gaveta = widget.dinheiroNaGaveta;
    return _TeclasDoDialogo(
      esc: _enviando ? null : () => Navigator.pop(context),
      child: MolduraDoCaixa(
        icone: widget.sangria ? Icons.outbox_outlined : Icons.move_to_inbox_outlined,
        cor: widget.sangria ? Colors.orange.shade800 : Colors.green.shade700,
        titulo: widget.sangria ? 'Sangria: tirar dinheiro da gaveta' : 'Suprimento: reforçar o troco',
        subtitulo: widget.sangria
            ? (gaveta == null ? 'Quanto vai sair e por quê?' : 'Na gaveta agora: ${dinheiro(gaveta)}')
            : 'Quanto de dinheiro está entrando na gaveta?',
        teclas: const [('Enter', 'Próximo / registrar'), ('Esc', 'Voltar')],
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            CampoDoCaixa(
              key: Key(widget.sangria ? 'valorDaSangria' : 'valorDoSuprimento'),
              controller: _valor,
              rotulo: widget.sangria ? 'Valor que sai' : 'Valor que entra',
              prefixo: 'R\$ ',
              habilitado: !_enviando,
              aoConfirmar: _irParaMotivo,
            ),
            const SizedBox(height: 14),
            TextField(
              key: Key(widget.sangria ? 'motivoDaSangria' : 'motivoDoSuprimento'),
              controller: _motivo,
              focusNode: _focoDoMotivo,
              enabled: !_enviando,
              maxLength: 200,
              style: tema.textTheme.titleMedium,
              decoration: InputDecoration(
                labelText: 'Motivo',
                hintText: widget.sangria ? 'Depósito no banco, pagamento da entrega...' : 'Reforço de troco',
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
              ),
              onEditingComplete: () {},
              onSubmitted: (_) => _registrar(),
            ),
            if (_erro != null)
              Text(_erro!, key: const Key('erroDaGaveta'), style: TextStyle(color: tema.colorScheme.error)),
            if (_enviando) const Padding(padding: EdgeInsets.only(top: 12), child: LinearProgressIndicator()),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- desconto (item ou venda toda)

/// O que o F7 / Ctrl+D decidiu: o desconto (0 tira) e a autorização usada.
typedef DescontoDecidido = ({int centavos, AutorizacaoDeDesconto? autorizacao});

/// Desconto no item escolhido (F7) ou na venda toda (Ctrl+D): "10%" ou "2,50"
/// sobre [baseEmCentavos]. Com desconto, pede o login e a senha de um Gerente
/// ou do Admin (uma vez por venda, enquanto a autorização valer).
class DescontoDialogo extends StatefulWidget {
  const DescontoDialogo({
    super.key,
    required this.api,
    required this.titulo,
    required this.subtitulo,
    required this.baseEmCentavos,
    this.atualEmCentavos = 0,
    this.autorizacao,
    this.chaveDoCampo = const Key('descontoDoItem'),
  });

  final ApiCliente api;
  final String titulo;
  final String subtitulo;

  /// O valor sobre o qual o desconto é dado (o item, ou o total da venda).
  final int baseEmCentavos;
  final int atualEmCentavos;

  /// A autorização que a venda já tem (se ainda vale, não pede a senha de novo).
  final AutorizacaoDeDesconto? autorizacao;
  final Key chaveDoCampo;

  @override
  State<DescontoDialogo> createState() => _DescontoDialogoState();
}

class _DescontoDialogoState extends State<DescontoDialogo> {
  late final _desconto =
      TextEditingController(text: widget.atualEmCentavos > 0 ? _valorNoCampo(widget.atualEmCentavos) : '');
  final _login = TextEditingController();
  final _senha = TextEditingController();
  final _focoDoLogin = FocusNode();
  final _focoDaSenha = FocusNode();
  String? _erro;
  bool _enviando = false;
  int? _centavos;

  bool get _jaAutorizado => widget.autorizacao?.valeAinda ?? false;
  int get _base => widget.baseEmCentavos;

  @override
  void initState() {
    super.initState();
    _desconto.selection = TextSelection(baseOffset: 0, extentOffset: _desconto.text.length);
  }

  @override
  void dispose() {
    _desconto.dispose();
    _login.dispose();
    _senha.dispose();
    _focoDoLogin.dispose();
    _focoDaSenha.dispose();
    super.dispose();
  }

  void _confirmarDesconto() {
    final texto = _desconto.text.trim();
    if (texto.isEmpty || lerNumeroBr(texto.replaceAll('%', '')) == 0) {
      // Vazio ou zero: tira o desconto (não precisa de gerente).
      Navigator.pop(context, (centavos: 0, autorizacao: widget.autorizacao));
      return;
    }
    if (pareceCodigoDeBarras(texto)) {
      setState(() => _erro = avisoDeCodigoNoCampo);
      return;
    }
    final centavos = lerDescontoEmCentavos(texto, _base);
    if (centavos == null) {
      setState(() => _erro = 'Digite em reais (2,50) ou em porcentagem (10%), menor que '
          '${dinheiro(deCentavos(_base))}.');
      return;
    }
    if (_jaAutorizado) {
      Navigator.pop(context, (centavos: centavos, autorizacao: widget.autorizacao));
      return;
    }
    setState(() {
      _centavos = centavos;
      _erro = null;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _focoDoLogin.requestFocus());
  }

  Future<void> _autorizar() async {
    if (_login.text.trim().isEmpty) {
      _focoDoLogin.requestFocus();
      return;
    }
    if (_senha.text.isEmpty) {
      _focoDaSenha.requestFocus();
      return;
    }
    setState(() {
      _enviando = true;
      _erro = null;
    });
    try {
      final autorizacao = await widget.api.autorizarDesconto(login: _login.text, senha: _senha.text);
      if (mounted) Navigator.pop(context, (centavos: _centavos!, autorizacao: autorizacao));
    } on Exception catch (e) {
      if (mounted) {
        setState(() => _erro = _mensagem(e));
        _senha.clear();
        _focoDaSenha.requestFocus();
      }
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);
    final pedindoSenha = _centavos != null;
    final borda = OutlineInputBorder(borderRadius: BorderRadius.circular(14));

    return _TeclasDoDialogo(
      esc: _enviando
          ? null
          : pedindoSenha
              ? () => setState(() {
                    _centavos = null;
                    _erro = null;
                  })
              : () => Navigator.pop(context),
      child: MolduraDoCaixa(
        icone: Icons.sell_outlined,
        titulo: widget.titulo,
        subtitulo: widget.subtitulo,
        teclas: [
          ('Enter', pedindoSenha ? 'Autorizar' : 'Confirmar'),
          ('Esc', pedindoSenha ? 'Mudar o desconto' : 'Voltar'),
        ],
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            CampoDoCaixa(
              key: widget.chaveDoCampo,
              controller: _desconto,
              rotulo: 'Desconto em R\$ ou % (vazio ou 0 tira)',
              formatadores: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,%]'))],
              habilitado: !_enviando && !pedindoSenha,
              aoConfirmar: _confirmarDesconto,
            ),
            const SizedBox(height: 8),
            Text(
              _jaAutorizado
                  ? 'Autorizado por ${widget.autorizacao!.gerente} nesta venda.'
                  : 'Desconto precisa da senha de um Gerente ou do Admin.',
              style: tema.textTheme.bodySmall?.copyWith(color: cores.textoSuave),
            ),
            if (pedindoSenha) ...[
              const SizedBox(height: 14),
              Text('Desconto de ${dinheiro(deCentavos(_centavos!))}: o gerente digita',
                  style: tema.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              TextField(
                key: const Key('loginDoGerente'),
                controller: _login,
                focusNode: _focoDoLogin,
                enabled: !_enviando,
                decoration: InputDecoration(labelText: 'Gerente (e-mail ou nome)', border: borda),
                onEditingComplete: () {},
                onSubmitted: (_) => _focoDaSenha.requestFocus(),
              ),
              const SizedBox(height: 10),
              TextField(
                key: const Key('senhaDoGerente'),
                controller: _senha,
                focusNode: _focoDaSenha,
                enabled: !_enviando,
                obscureText: true,
                decoration: InputDecoration(labelText: 'Senha', border: borda),
                onEditingComplete: () {},
                onSubmitted: (_) => _autorizar(),
              ),
            ],
            if (_erro != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_erro!, key: const Key('erroDoDesconto'), style: TextStyle(color: tema.colorScheme.error)),
              ),
            if (_enviando) const Padding(padding: EdgeInsets.only(top: 12), child: LinearProgressIndicator()),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- vendas em espera

/// As vendas postas em espera (Ctrl+O). ↑ ↓ escolhe, Enter retoma, Esc volta.
/// Devolve a posição da venda escolhida.
class VendasEmEsperaDialogo extends StatefulWidget {
  const VendasEmEsperaDialogo({super.key, required this.vendas});

  final List<CarrinhoDoCaixa> vendas;

  @override
  State<VendasEmEsperaDialogo> createState() => _VendasEmEsperaDialogoState();
}

class _VendasEmEsperaDialogoState extends State<VendasEmEsperaDialogo> {
  var _escolhida = 0;

  KeyEventResult _teclas(KeyEvent evento) {
    final tecla = evento.logicalKey;
    if (tecla == LogicalKeyboardKey.arrowDown || tecla == LogicalKeyboardKey.arrowUp) {
      setState(() => _escolhida =
          (_escolhida + (tecla == LogicalKeyboardKey.arrowDown ? 1 : -1)).clamp(0, widget.vendas.length - 1));
      return KeyEventResult.handled;
    }
    final numero = int.tryParse(evento.character ?? '');
    if (numero != null && numero >= 1 && numero <= widget.vendas.length) {
      Navigator.pop(context, numero - 1);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);
    return _TeclasDoDialogo(
      esc: () => Navigator.pop(context),
      enter: () => Navigator.pop(context, _escolhida),
      outras: _teclas,
      child: MolduraDoCaixa(
        icone: Icons.pause_circle_outline,
        titulo: 'Vendas em espera',
        subtitulo: 'Escolha a venda para continuar de onde parou.',
        teclas: const [('↑ ↓', 'Escolher'), ('Enter', 'Retomar'), ('1 a 9', 'Retomar direto'), ('Esc', 'Voltar')],
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, v) in widget.vendas.indexed)
              Material(
                key: Key('vendaEmEspera-$i'),
                color: i == _escolhida ? Paleta.destaque.withValues(alpha: 0.12) : Colors.transparent,
                borderRadius: BorderRadius.circular(12),
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => Navigator.pop(context, i),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    child: Row(
                      children: [
                        TeclaVisual('${i + 1}', ''),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(v.cliente?.nome ?? 'Consumidor',
                                  style: tema.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                              Text(
                                '${v.itens.length} ${v.itens.length == 1 ? 'produto' : 'produtos'} · '
                                '${v.itens.map((x) => x.produto.nome).take(3).join(', ')}'
                                '${v.itens.length > 3 ? '...' : ''}',
                                overflow: TextOverflow.ellipsis,
                                style: tema.textTheme.bodySmall?.copyWith(color: cores.textoSuave),
                              ),
                            ],
                          ),
                        ),
                        Text(dinheiro(deCentavos(v.totalEmCentavos)),
                            style: tema.textTheme.titleMedium
                                ?.copyWith(fontWeight: FontWeight.w800, fontFeatures: _numerosTabulares)),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- cupom

/// Reimpressão do cupom (Ctrl+R): o número da venda (já vem o da última), o
/// cupom como a API gravou e Enter para imprimir.
class CupomDialogo extends StatefulWidget {
  const CupomDialogo({super.key, required this.api, this.numeroInicial, this.imprimir = imprimirNaPadrao});

  final ApiCliente api;
  final int? numeroInicial;
  final Impressora imprimir;

  @override
  State<CupomDialogo> createState() => _CupomDialogoState();
}

class _CupomDialogoState extends State<CupomDialogo> {
  late final _numero = TextEditingController(text: widget.numeroInicial?.toString() ?? '');
  CupomDaVenda? _cupom;
  bool _ocupado = false;
  String? _resultado;
  bool _deuErro = false;

  @override
  void initState() {
    super.initState();
    _numero.selection = TextSelection(baseOffset: 0, extentOffset: _numero.text.length);
    if (widget.numeroInicial != null) _buscar();
  }

  @override
  void dispose() {
    _numero.dispose();
    super.dispose();
  }

  /// Enter: número novo busca o cupom; o mesmo número, já na tela, imprime.
  Future<void> _enter() async {
    final numero = int.tryParse(_numero.text.trim());
    if (_cupom != null && numero == _cupom!.numero) return _imprimir();
    await _buscar();
  }

  Future<void> _buscar() async {
    final numero = int.tryParse(_numero.text.trim());
    if (numero == null || numero <= 0) {
      setState(() {
        _deuErro = true;
        _resultado = 'Digite o número da venda (está no cupom e no relatório do turno).';
      });
      return;
    }
    setState(() {
      _ocupado = true;
      _resultado = null;
    });
    try {
      final cupom = await widget.api.cupomDaVenda(numero);
      if (mounted) setState(() => _cupom = cupom);
    } on Exception catch (e) {
      if (mounted) {
        setState(() {
          _cupom = null;
          _deuErro = true;
          _resultado = _mensagem(e);
        });
      }
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  Future<void> _imprimir() async {
    final cupom = _cupom;
    if (_ocupado || cupom == null) return;
    setState(() {
      _ocupado = true;
      _resultado = null;
    });
    final erro = await widget.imprimir(cupom.texto());
    if (!mounted) return;
    setState(() {
      _ocupado = false;
      _deuErro = erro != null;
      _resultado = erro ?? 'Cupom da venda nº ${cupom.numero} enviado para a impressora.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);
    final cupom = _cupom;
    return _TeclasDoDialogo(
      esc: () => Navigator.pop(context),
      child: MolduraDoCaixa(
        icone: Icons.print_outlined,
        titulo: cupom == null ? 'Reimprimir cupom' : 'Cupom da venda nº ${cupom.numero}',
        subtitulo: 'Comprovante não fiscal (a NFC-e ainda não é emitida pelo caixa).',
        largura: 520,
        teclas: const [('Enter', 'Buscar / imprimir'), ('Esc', 'Fechar')],
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            CampoDoCaixa(
              key: const Key('numeroDaVenda'),
              controller: _numero,
              rotulo: 'Número da venda',
              formatadores: [FilteringTextInputFormatter.digitsOnly],
              habilitado: !_ocupado,
              aoConfirmar: _enter,
            ),
            if (cupom != null) ...[
              const SizedBox(height: 12),
              Container(
                constraints: const BoxConstraints(maxHeight: 360),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: cores.controleFundo,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: cores.controleBorda),
                ),
                child: SingleChildScrollView(
                  child: SelectableText(
                    cupom.texto(),
                    key: const Key('textoDoCupom'),
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 13, height: 1.3),
                  ),
                ),
              ),
            ],
            if (_ocupado) const Padding(padding: EdgeInsets.only(top: 12), child: LinearProgressIndicator()),
            if (_resultado != null)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(_resultado!,
                    key: const Key('resultadoDaImpressao'),
                    style: TextStyle(
                        color: _deuErro ? tema.colorScheme.error : Colors.green.shade700, fontWeight: FontWeight.w600)),
              ),
          ],
        ),
      ),
    );
  }
}
