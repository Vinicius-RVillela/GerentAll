import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../api/api_cliente.dart';
import '../modelos/banco.dart';
import '../tema.dart';
import '../widgets/fundo.dart';
import 'painel_tela.dart' show corDeAlta;

/// Chama o restaurador.sh (que espera o programa fechar) e fecha o programa.
typedef IniciarRestaurador = Future<void> Function(RestauracaoPreparada preparada);

Future<void> _iniciarNoComputador(RestauracaoPreparada p) async {
  await Process.start('/bin/bash', [p.restaurador, p.arquivo, '$pid'], mode: ProcessStartMode.detached);
  exit(0);
}

Future<String?> _escolherOndeSalvar(String nomeSugerido) async => (await getSaveLocation(
  suggestedName: nomeSugerido,
  acceptedTypeGroups: [
    const XTypeGroup(label: 'Backup do GerentAll', extensions: ['gz']),
  ],
))?.path;

/// O backup é um SQL compactado: se o nome escolhido vier sem ".gz" (o Windows costuma escondê-lo), completa.
String comExtensaoDeBackup(String destino) {
  final minusculo = destino.toLowerCase();
  if (minusculo.endsWith('.gz')) return destino;
  return minusculo.endsWith('.sql') ? '$destino.gz' : '$destino.sql.gz';
}

/// Grava a cópia baixada só para o dono ler: o backup tem o banco inteiro
/// (hash de senha, dados pessoais). Fora do Windows, chmod 600; em pendrive
/// FAT não há permissão e o chmod só falha, sem impedir a cópia.
Future<void> gravarCopiaDoBackup(String destino, List<int> bytes) async {
  await File(destino).writeAsBytes(bytes, flush: true);
  if (Platform.isWindows) return;
  try {
    await Process.run('chmod', ['600', destino]);
  } on ProcessException {
    // Sem chmod no PATH: a cópia já está salva; o aviso da tela cobre o resto.
  }
}

/// O caminho sem links simbólicos (a API pode ver /home e o programa
/// /data/home). Se não existe neste computador, fica como veio.
String _semLinks(String caminho) {
  try {
    return File(caminho).resolveSymbolicLinksSync();
  } on FileSystemException {
    return caminho;
  }
}

/// Backup, verificação e restauração do banco. Só o Admin; sem SQL livre.
class BancoDeDadosDialogo extends StatefulWidget {
  const BancoDeDadosDialogo({
    super.key,
    required this.api,
    this.iniciar = _iniciarNoComputador,
    this.restauradorLocal = _restauradorDaInstalacao,
    this.escolherOndeSalvar = _escolherOndeSalvar,
    this.gravarCopia = gravarCopiaDoBackup,
  });

  final ApiCliente api;
  final IniciarRestaurador iniciar;

  /// O restaurador.sh da instalação deste programa, ou null se não houver.
  /// Só ele pode ser chamado: o caminho que a API devolve é conferido contra
  /// este, nunca usado direto.
  final String? Function() restauradorLocal;

  final Future<String?> Function(String nomeSugerido) escolherOndeSalvar;
  final Future<void> Function(String destino, List<int> bytes) gravarCopia;

  // Instalado: <base>/app/gerentall_app e <base>/api/restaurador.sh.
  static String? _restauradorDaInstalacao() {
    final base = File(Platform.resolvedExecutable).parent.parent.path;
    final caminho = '$base/api/restaurador.sh';
    return File(caminho).existsSync() ? caminho : null;
  }

  @override
  State<BancoDeDadosDialogo> createState() => _BancoDeDadosDialogoState();
}

class _BancoDeDadosDialogoState extends State<BancoDeDadosDialogo> {
  SituacaoDoBanco? _situacao;
  VerificacaoDoBanco? _verificacao;

  /// O que está fazendo agora (backup, verificação...), ou null se está livre.
  String? _ocupado;
  String? _erro;
  String? _aviso;
  bool _reiniciando = false;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar() async {
    try {
      final s = await widget.api.situacaoDoBanco();
      if (mounted) setState(() => _situacao = s);
    } on ApiException catch (e) {
      if (mounted) setState(() => _erro = e.mensagem);
    }
  }

  /// Roda uma ação mostrando o que está fazendo e, no fim, a mensagem ou o erro.
  Future<void> _fazer(String texto, Future<String?> Function() acao) async {
    setState(() {
      _ocupado = texto;
      _erro = null;
      _aviso = null;
    });
    try {
      final aviso = await acao();
      if (mounted) setState(() => _aviso = aviso);
    } on ApiException catch (e) {
      if (mounted) setState(() => _erro = e.mensagem);
    } on FileSystemException catch (e) {
      if (mounted) setState(() => _erro = 'Não deu para gravar o arquivo: ${e.message}');
    } on ProcessException catch (e) {
      if (mounted) {
        setState(() {
          _reiniciando = false;
          _erro = 'Não deu para iniciar o restaurador: ${e.message}';
        });
      }
    } on Exception catch (e) {
      // Qualquer outro erro (resposta que o programa não entendeu, rede) também aparece, em vez de a tela ficar calada.
      if (mounted) setState(() => _erro = 'Não deu para concluir: $e');
    } finally {
      if (mounted) setState(() => _ocupado = null);
    }
  }

  Future<void> _fazerBackup() => _fazer('Fazendo o backup. Pode levar alguns segundos…', () async {
    try {
      final b = await widget.api.fazerBackup();
      return 'Backup feito: ${_quando(b.criadoEm)} (${_tamanho(b.tamanho)}).';
    } finally {
      // O backup pode ter saído mesmo quando a resposta deu problema: a lista sempre se atualiza.
      await _carregar();
    }
  });

  Future<void> _verificar() => _fazer('Conferindo as tabelas e os arquivos de backup…', () async {
    final v = await widget.api.verificarBanco();
    if (mounted) setState(() => _verificacao = v);
    return null;
  });

  Future<void> _salvarCopia(BackupDoBanco b) async {
    final escolhido = await widget.escolherOndeSalvar(b.nome);
    if (escolhido == null) return;
    final destino = comExtensaoDeBackup(escolhido);
    await _fazer('Baixando o backup…', () async {
      // A janela "Salvar como" só confirma a troca do nome que a pessoa viu; o nome completado é outro arquivo.
      if (destino != escolhido && File(destino).existsSync()) {
        throw ApiException('Já existe o arquivo $destino. Escolha outro nome para não apagar a cópia antiga.');
      }
      final bytes = await widget.api.baixarBackup(b.nome);
      await widget.gravarCopia(destino, bytes);
      return 'Cópia salva em $destino.';
    });
  }

  Future<void> _restaurar(BackupDoBanco b) async {
    final confirmou = await showDialog<bool>(
      context: context,
      builder: (_) => _ConfirmarRestauracao(backup: b),
    );
    if (confirmou != true || !mounted) return;
    await _fazer('Conferindo o backup…', () async {
      final p = await widget.api.prepararRestauracao(b.nome);
      final local = widget.restauradorLocal();
      final base = local == null ? null : _semLinks(File(local).parent.parent.path);
      final daMesmaInstalacao =
          local != null &&
          !p.arquivo.contains('..') &&
          _semLinks(p.restaurador) == _semLinks(local) &&
          _semLinks(p.arquivo).startsWith('$base/backups/');
      if (!daMesmaInstalacao) {
        throw const ApiException(
          'O backup está no computador da API, e este programa não é o instalado '
          'junto com ela: restaure pelo GerentAll daquele computador.',
        );
      }
      if (mounted) setState(() => _reiniciando = true);
      await widget.iniciar(p);
      return null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);
    final suave = TextStyle(color: cores.textoSuave, height: 1.4);
    final s = _situacao;
    final livre = _ocupado == null && !_reiniciando;

    final List<Widget> conteudo;
    if (_reiniciando) {
      conteudo = [
        _Carregando('Restaurando. O programa vai fechar e abrir de novo sozinho em cerca de 1 minuto.', estilo: suave),
      ];
    } else if (s == null) {
      conteudo = [
        if (_erro == null)
          _Carregando('Carregando…', estilo: suave)
        else
          Semantics(
            liveRegion: true,
            child: Text(
              _erro!,
              key: const Key('erroBanco'),
              style: TextStyle(color: tema.colorScheme.error),
            ),
          ),
      ];
    } else {
      final ultimo = s.backups.where((b) => b.tipo != 'antes-de-restaurar').firstOrNull;
      conteudo = [
        _Linha(
          'Backup automático',
          s.automatico ? 'Todo dia às ${s.hora}h · guarda os últimos ${s.guardarAutomaticos}' : 'Desligado',
        ),
        _Linha('Último backup', ultimo == null ? 'Nenhum ainda' : _quando(ultimo.criadoEm)),
        _Linha('Pasta no computador da API', s.pasta),
        if (!s.backupDisponivel && s.motivo != null) ...[
          const SizedBox(height: 8),
          _Aviso(icone: Icons.warning_amber_rounded, cor: Paleta.destaque, texto: s.motivo!),
        ],
        if (s.ultimaRestauracao case final r?) ...[
          const SizedBox(height: 8),
          _Aviso(
            icone: r.sucesso ? Icons.check_circle_outline : Icons.error_outline,
            cor: r.sucesso ? corDeAlta : tema.colorScheme.error,
            texto: 'Última restauração${r.em == null ? '' : ' (${_quando(r.em!)})'}: ${r.mensagem}',
          ),
        ],
        const SizedBox(height: 14),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              key: const Key('fazerBackup'),
              onPressed: livre && s.backupDisponivel ? _fazerBackup : null,
              icon: const Icon(Icons.backup_outlined, size: 18),
              label: const Text('Fazer backup agora'),
            ),
            OutlinedButton.icon(
              key: const Key('verificarBanco'),
              onPressed: livre ? _verificar : null,
              icon: const Icon(Icons.fact_check_outlined, size: 18),
              label: const Text('Verificar'),
            ),
          ],
        ),
        if (_ocupado != null) _Carregando(_ocupado!, estilo: suave),
        if (_erro != null) ...[
          const SizedBox(height: 10),
          Semantics(
            liveRegion: true,
            child: Text(
              _erro!,
              key: const Key('erroBanco'),
              style: TextStyle(color: tema.colorScheme.error),
            ),
          ),
        ],
        if (_aviso != null) ...[
          const SizedBox(height: 10),
          // O resultado aparece sozinho: o leitor de tela anuncia.
          Semantics(
            liveRegion: true,
            child: SelectableText(
              _aviso!,
              key: const Key('avisoBanco'),
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        ],
        if (_verificacao case final v?) ...[
          const SizedBox(height: 16),
          Text(
            v.tudoCerto ? 'Verificação: tudo certo' : 'Verificação: veja os pontos abaixo',
            style: tema.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 6),
          for (final i in v.itens) _ItemDaVerificacao(i),
        ],
        const SizedBox(height: 16),
        Text('Backups', style: tema.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
        const SizedBox(height: 2),
        Text(
          'A cópia salva tem todos os dados da loja, inclusive dados pessoais e senhas cifradas: '
          'guarde num lugar seguro (pendrive guardado, nuvem com senha).',
          style: suave.copyWith(fontSize: 12),
        ),
        const SizedBox(height: 8),
        if (s.backups.isEmpty)
          Text('Nenhum backup ainda.', style: suave)
        else
          for (final b in s.backups)
            _LinhaDoBackup(
              backup: b,
              livre: livre,
              motivoParaNaoRestaurar: !s.restauracaoDisponivel
                  ? s.motivoDaRestauracao ?? 'A restauração não está disponível.'
                  : !b.compativel
                  ? 'Backup de antes da última atualização do sistema: não dá para restaurar.'
                  : null,
              aoSalvar: () => _salvarCopia(b),
              aoRestaurar: () => _restaurar(b),
            ),
      ];
    }

    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 760, maxHeight: MediaQuery.sizeOf(context).height * .88),
        child: Painel(
          padding: const EdgeInsets.fromLTRB(26, 18, 18, 20),
          child: Material(
            type: MaterialType.transparency,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(Icons.storage_outlined, color: Paleta.destaque),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Banco de dados',
                        style: tema.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
                      ),
                    ),
                    if (livre)
                      IconButton(
                        tooltip: 'Fechar',
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.close),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.only(right: 8),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: conteudo),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _LinhaDoBackup extends StatelessWidget {
  const _LinhaDoBackup({
    required this.backup,
    required this.livre,
    required this.motivoParaNaoRestaurar,
    required this.aoSalvar,
    required this.aoRestaurar,
  });

  final BackupDoBanco backup;
  final bool livre;
  final String? motivoParaNaoRestaurar;
  final VoidCallback aoSalvar;
  final VoidCallback aoRestaurar;

  @override
  Widget build(BuildContext context) {
    final cores = CoresGerentAll.of(context);
    return Padding(
      key: Key('backup-${backup.nome}'),
      padding: const EdgeInsets.only(bottom: 6),
      child: Cartao(
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(_quando(backup.criadoEm), style: const TextStyle(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 2),
                  Text(
                    '${backup.rotuloDoTipo} · ${_tamanho(backup.tamanho)}',
                    style: TextStyle(color: cores.textoSuave, fontSize: 12.5),
                  ),
                ],
              ),
            ),
            TextButton.icon(
              onPressed: livre ? aoSalvar : null,
              icon: const Icon(Icons.download_outlined, size: 18),
              label: const Text('Salvar cópia'),
            ),
            const SizedBox(width: 4),
            Tooltip(
              message: motivoParaNaoRestaurar ?? '',
              child: TextButton.icon(
                key: Key('restaurar-${backup.nome}'),
                onPressed: livre && motivoParaNaoRestaurar == null ? aoRestaurar : null,
                icon: const Icon(Icons.settings_backup_restore, size: 18),
                label: const Text('Restaurar'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Pede para confirmar, deixando claro o que se perde.
class _ConfirmarRestauracao extends StatefulWidget {
  const _ConfirmarRestauracao({required this.backup});

  final BackupDoBanco backup;

  @override
  State<_ConfirmarRestauracao> createState() => _ConfirmarRestauracaoState();
}

class _ConfirmarRestauracaoState extends State<_ConfirmarRestauracao> {
  bool _entendi = false;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final quando = _quando(widget.backup.criadoEm);
    return AlertDialog(
      title: Text('Restaurar o backup de $quando?'),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'O banco volta a ser exatamente como era nesse momento. Tudo o que foi lançado depois '
              '(vendas, notas, cadastros, estoque, usuários e senhas trocadas) deixa de existir.',
              style: TextStyle(height: 1.4),
            ),
            const SizedBox(height: 10),
            Text(
              'Antes, o sistema guarda um backup de agora: se algo der errado, ele volta sozinho, e você '
              'pode desfazer restaurando esse backup. O programa fecha e a API fica fora do ar por cerca de '
              '1 minuto. Peça para os outros computadores e celulares pararem de lançar.\n\n'
              'Se alguém pediu para apagar os dados dele depois de $quando, eles voltam com o backup: '
              'apague de novo depois de restaurar (LGPD).',
              style: const TextStyle(height: 1.4),
            ),
            const SizedBox(height: 10),
            CheckboxListTile(
              key: const Key('entendiRestauracao'),
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _entendi,
              onChanged: (v) => setState(() => _entendi = v ?? false),
              title: Text('Entendi que o que foi lançado depois de $quando será perdido.'),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancelar')),
        FilledButton(
          key: const Key('confirmarRestauracao'),
          style: FilledButton.styleFrom(backgroundColor: tema.colorScheme.error),
          onPressed: _entendi ? () => Navigator.of(context).pop(true) : null,
          child: const Text('Restaurar'),
        ),
      ],
    );
  }
}

class _ItemDaVerificacao extends StatelessWidget {
  const _ItemDaVerificacao(this.item);

  final ItemDaVerificacao item;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);
    final (icone, cor) = switch (item.situacao) {
      'ok' => (Icons.check_circle_outline, corDeAlta),
      'aviso' => (Icons.warning_amber_rounded, Paleta.destaque),
      _ => (Icons.error_outline, tema.colorScheme.error),
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icone, size: 20, color: cor, semanticLabel: item.situacao),
          const SizedBox(width: 8),
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: '${item.titulo}: ',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  TextSpan(
                    text: item.detalhe,
                    style: TextStyle(color: cores.textoSuave),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Aviso extends StatelessWidget {
  const _Aviso({required this.icone, required this.cor, required this.texto});

  final IconData icone;
  final Color cor;
  final String texto;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(10),
    decoration: BoxDecoration(color: cor.withValues(alpha: .12), borderRadius: BorderRadius.circular(10)),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icone, size: 20, color: cor),
        const SizedBox(width: 8),
        Expanded(child: Text(texto, style: const TextStyle(height: 1.4))),
      ],
    ),
  );
}

class _Carregando extends StatelessWidget {
  const _Carregando(this.texto, {required this.estilo});

  final String texto;
  final TextStyle estilo;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 14),
    child: Row(
      children: [
        const SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2.5)),
        const SizedBox(width: 14),
        Expanded(child: Text(texto, style: estilo)),
      ],
    ),
  );
}

class _Linha extends StatelessWidget {
  const _Linha(this.rotulo, this.valor);

  final String rotulo;
  final String valor;

  @override
  Widget build(BuildContext context) {
    final cores = CoresGerentAll.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 200,
            child: Text(rotulo, style: TextStyle(color: cores.textoSuave)),
          ),
          Expanded(
            child: SelectableText(valor, style: const TextStyle(fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }
}

String _quando(DateTime d) {
  String dois(int n) => n.toString().padLeft(2, '0');
  return '${dois(d.day)}/${dois(d.month)}/${d.year} ${dois(d.hour)}:${dois(d.minute)}';
}

String _tamanho(int bytes) => bytes >= 1048576
    ? '${(bytes / 1048576).toStringAsFixed(1).replaceAll('.', ',')} MB'
    : '${(bytes / 1024).ceil()} KB';
