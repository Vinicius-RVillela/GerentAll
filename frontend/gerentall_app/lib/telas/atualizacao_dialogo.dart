import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';

import '../api/api_cliente.dart';
import '../atualizador_local.dart';
import '../modelos/atualizacao.dart';
import '../tema.dart';
import '../versao.dart';
import '../widgets/fundo.dart';

/// Chama o atualizador (que espera o programa fechar) e fecha o programa.
typedef IniciarAtualizador = Future<void> Function(AtualizacaoPreparada preparada);

Future<void> _iniciarNoComputador(AtualizacaoPreparada p) async {
  // No Windows o atualizador pede a permissão de administrador e monta o caminho sozinho: só vai a versão.
  await iniciarSolto(
    p.atualizador,
    Platform.isWindows ? ['-Versao', p.versaoNova, '-ProcessoDoPrograma', '$pid'] : [p.pasta, '$pid'],
  );
  exit(0);
}

/// O caminho que a API devolve nunca é usado direto: tem de ser o atualizador desta instalação, e a pasta
/// baixada tem de estar dentro dela. No Windows o caminho não diferencia maiúsculas.
bool ehDaMesmaInstalacao(AtualizacaoPreparada p, String local, {required bool windows}) {
  String igualar(String s) => windows ? s.replaceAll('/', r'\').toLowerCase() : s;
  final separador = windows ? r'\' : '/';
  final atualizador = igualar(local);
  final base = atualizador.substring(0, atualizador.lastIndexOf(separador));
  return igualar(p.atualizador) == atualizador &&
      igualar(p.pasta).startsWith('$base${separador}atualizacao$separador') &&
      !p.pasta.contains('..') &&
      RegExp(r'^\d+\.\d+\.\d+$').hasMatch(p.versaoNova);
}

/// Procura versão nova e, se o Admin confirmar, baixa, confere e instala.
class AtualizacaoDialogo extends StatefulWidget {
  const AtualizacaoDialogo({
    super.key,
    required this.api,
    this.iniciar = _iniciarNoComputador,
    this.atualizadorLocal = _atualizadorDaInstalacao,
    this.windows,
  });

  final ApiCliente api;
  final IniciarAtualizador iniciar;

  /// O atualizador da instalação deste programa, ou null se não houver
  /// (rodando pelo código-fonte). Só ele pode ser chamado (veja [ehDaMesmaInstalacao]).
  final String? Function() atualizadorLocal;

  /// Nulo: o deste computador (os testes trocam).
  final bool? windows;

  bool get noWindows => windows ?? Platform.isWindows;

  // Instalado: <base>/app/gerentall_app e <base>/atualizador.sh (ou .ps1).
  static String? _atualizadorDaInstalacao() {
    final base = File(Platform.resolvedExecutable).parent.parent.path;
    final caminho = '$base${Platform.pathSeparator}atualizador.${Platform.isWindows ? 'ps1' : 'sh'}';
    return File(caminho).existsSync() ? caminho : null;
  }

  @override
  State<AtualizacaoDialogo> createState() => _AtualizacaoDialogoState();
}

enum _Etapa { procurando, resultado, baixando, reiniciando, erro }

class _AtualizacaoDialogoState extends State<AtualizacaoDialogo> {
  _Etapa _etapa = _Etapa.procurando;
  Atualizacao? _achada;
  String? _erro;

  @override
  void initState() {
    super.initState();
    _procurar();
  }

  Future<void> _procurar() async {
    setState(() => _etapa = _Etapa.procurando);
    try {
      final a = await widget.api.procurarAtualizacao(versaoDoApp);
      if (mounted) {
        setState(() {
          _achada = a;
          _etapa = _Etapa.resultado;
        });
      }
    } on ApiException catch (e) {
      _falhou(e.mensagem);
    }
  }

  Future<void> _instalar() async {
    setState(() => _etapa = _Etapa.baixando);
    try {
      final p = await widget.api.prepararAtualizacao(versaoDoApp);
      final local = widget.atualizadorLocal();
      if (local == null || !ehDaMesmaInstalacao(p, local, windows: widget.noWindows)) {
        _falhou('A atualização foi baixada no servidor, mas a API roda em outra máquina '
            '(ou este programa não é o instalado junto com ela): termine a instalação por lá.');
        return;
      }
      if (!mounted) return;
      setState(() => _etapa = _Etapa.reiniciando);
      await widget.iniciar(p);
    } on ApiException catch (e) {
      _falhou(e.mensagem);
    } on Object catch (e) {
      _falhou('Não deu para iniciar o atualizador: $e');
    }
  }

  void _falhou(String mensagem) {
    if (!mounted) return;
    setState(() {
      _erro = mensagem;
      _etapa = _Etapa.erro;
    });
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);
    final a = _achada;
    final suave = TextStyle(color: cores.textoSuave, height: 1.4);

    Widget carregando(String texto) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 18),
          child: Row(children: [
            const SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2.5)),
            const SizedBox(width: 14),
            Expanded(child: Text(texto, style: suave)),
          ]),
        );

    final conteudo = switch (_etapa) {
      _Etapa.procurando => carregando('Procurando versão nova…'),
      _Etapa.baixando => carregando('Baixando e conferindo a assinatura. Não feche o programa.'),
      _Etapa.reiniciando => carregando('Instalando. O programa vai fechar e abrir de novo sozinho.'),
      _Etapa.erro => Text(_erro ?? '', key: const Key('erroAtualizacao'), style: TextStyle(color: tema.colorScheme.error)),
      _Etapa.resultado => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(a!.mensagem, key: const Key('mensagemAtualizacao'),
                style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 10),
            Text('Programa: $versaoDoApp${a.atualizaApp ? ' para ${a.appNovo}' : ' (em dia)'}', style: suave),
            Text('API: ${a.versaoDaApi}${a.atualizaApi ? ' para ${a.apiNova}' : ' (em dia)'}', style: suave),
            if (a.disponivel) Text('Download: ${a.tamanhoMb.toStringAsFixed(1).replaceAll('.', ',')} MB', style: suave),
            if ((a.notas ?? '').trim().isNotEmpty) ...[
              const SizedBox(height: 12),
              Text('O que mudou', style: tema.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
              const SizedBox(height: 4),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 200),
                child: SingleChildScrollView(child: Text(a.notas!.trim(), style: suave)),
              ),
            ],
            if (a.disponivel && a.atualizaApi) ...[
              const SizedBox(height: 12),
              Text(
                  widget.noWindows
                      ? 'Feche os caixas antes. O Windows vai pedir a permissão de administrador e o programa fica '
                          'fechado até terminar. Se a versão nova não subir, a anterior volta sozinha.'
                      : 'A API fica fora do ar por alguns segundos. Se a nova não subir, a anterior volta sozinha.',
                  style: suave.copyWith(fontSize: 12)),
            ],
          ],
        ),
    };

    // Baixando ou instalando, a janela fica presa: o programa vai fechar ao terminar.
    return PopScope(
      canPop: _etapa != _Etapa.baixando && _etapa != _Etapa.reiniciando,
      child: Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      child: SizedBox(
        width: 500,
        child: Painel(
          padding: const EdgeInsets.fromLTRB(26, 18, 18, 20),
          child: Material(
            type: MaterialType.transparency,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(children: [
                  Icon(Icons.system_update_alt, color: Paleta.destaque),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text('Atualizações', style: tema.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
                  ),
                  if (_etapa != _Etapa.baixando && _etapa != _Etapa.reiniciando)
                    IconButton(
                      tooltip: 'Fechar',
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close),
                    ),
                ]),
                const SizedBox(height: 8),
                Padding(padding: const EdgeInsets.only(right: 8), child: conteudo),
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    if (_etapa == _Etapa.erro)
                      TextButton(onPressed: _procurar, child: const Text('Tentar de novo')),
                    if (_etapa == _Etapa.resultado && a!.disponivel && a.instalado)
                      FilledButton.icon(
                        key: const Key('instalarAtualizacao'),
                        onPressed: _instalar,
                        icon: const Icon(Icons.download, size: 18),
                        label: Text('Baixar e instalar ${a.versaoNova}'),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    ),
    );
  }
}

/// O que o atualizador deixou da última vez (sucesso ou volta à versão
/// anterior). Lido uma vez só, quando o programa abre.
String? lerResultadoDaUltimaAtualizacao() => lerResultadoDoScript('atualizacao');

/// O que o atualizador.sh ou o restaurador.sh deixou em
/// `<base>/<pasta>/ultimo-resultado.json`. Lido uma vez só: vira `.lido`.
String? lerResultadoDoScript(String pasta) {
  try {
    // Instalado: <base>/app/gerentall_app.
    final base = File(Platform.resolvedExecutable).parent.parent.path;
    final arquivo = File('$base/$pasta/ultimo-resultado.json');
    if (!arquivo.existsSync()) return null;
    final texto = arquivo.readAsStringSync();
    arquivo.renameSync('${arquivo.path}.lido');
    final json = jsonDecode(texto);
    return json is Map && json['mensagem'] is String ? json['mensagem'] as String : null;
  } on Object {
    return null;
  }
}
