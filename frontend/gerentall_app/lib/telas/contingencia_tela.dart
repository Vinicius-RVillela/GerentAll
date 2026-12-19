import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../api/api_cliente.dart';
import '../modelos/fiscal.dart';
import '../modelos/gestao.dart';
import '../tema.dart';
import '../widgets/fundo.dart';
import 'cabecalho_de_tela.dart';
import 'relatorios_tela.dart' show etiquetaDeRelatorio;

/// Lê o pacote da reserva (o texto do arquivo) ou devolve null se a pessoa desistiu.
typedef EscolherPacote = Future<String?> Function();

/// Grava o pacote num arquivo à escolha da pessoa. Devolve o caminho, ou null se desistiu.
typedef SalvarPacote = Future<String?> Function(String nomeSugerido, String conteudo);

Future<String?> _escolherPacoteNoComputador() async {
  final arquivo = await openFile(acceptedTypeGroups: [
    const XTypeGroup(label: 'Pacote da contingência (JSON)', extensions: ['json']),
  ]);
  return arquivo?.readAsString();
}

Future<String?> _salvarPacoteNoComputador(String nomeSugerido, String conteudo) async {
  final local = await getSaveLocation(
    suggestedName: nomeSugerido,
    acceptedTypeGroups: [const XTypeGroup(label: 'Pacote da contingência (JSON)', extensions: ['json'])],
  );
  if (local == null) return null;
  var caminho = local.path;
  if (!caminho.toLowerCase().endsWith('.json')) caminho = '$caminho.json';
  await File(caminho).writeAsString(conteudo);
  return caminho;
}

/// Contingência (RN-6): o que a API reserva gravou enquanto a principal estava
/// fora e a conferência na principal. O Admin leva o pacote da reserva para a
/// principal; o sistema faz um backup antes e importa pela chave de cada venda
/// (rodar de novo não duplica). O que não bateu vira pendência para resolver.
class ContingenciaTela extends StatefulWidget {
  const ContingenciaTela({
    super.key,
    required this.api,
    this.aoSessaoExpirar,
    this.escolherPacote = _escolherPacoteNoComputador,
    this.salvarPacote = _salvarPacoteNoComputador,
  });

  final ApiCliente api;
  final VoidCallback? aoSessaoExpirar;
  final EscolherPacote escolherPacote;
  final SalvarPacote salvarPacote;

  @override
  State<ContingenciaTela> createState() => _ContingenciaTelaState();
}

class _ContingenciaTelaState extends State<ContingenciaTela> {
  SituacaoDaContingencia? _situacao;
  List<PendenciaDaConferencia> _pendencias = [];
  bool _soAbertas = true;
  bool _carregando = true;
  bool _apiNoWindows = false;
  String? _erro;

  bool _ocupado = false;
  ResultadoDaConferencia? _resultado;
  String? _aviso;

  bool get _admin => widget.api.sessao?.ehAdministrador ?? false;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar() async {
    setState(() {
      _carregando = true;
      _erro = null;
    });
    try {
      try {
        _apiNoWindows = (await widget.api.versaoDaApi()).sistema == 'Windows';
      } on Object {
        // Sem a versão a tela funciona como sempre.
      }
      final (situacao, pendencias) = await (
        widget.api.situacaoDaContingencia(),
        widget.api.listarPendencias(abertas: _soAbertas),
      ).wait;
      if (mounted) {
        setState(() {
          _situacao = situacao;
          _pendencias = pendencias;
        });
      }
    } on ParallelWaitError<(SituacaoDaContingencia?, List<PendenciaDaConferencia>?), (AsyncError?, AsyncError?)> catch (e) {
      final erro = e.errors.$1?.error ?? e.errors.$2?.error;
      if (!mounted) return;
      if (erro is ApiException && erro.sessaoExpirada && widget.aoSessaoExpirar != null) {
        widget.aoSessaoExpirar!();
        return;
      }
      setState(() => _erro = erro is ApiException ? erro.mensagem : 'Não deu para carregar a contingência.');
    } finally {
      if (mounted) setState(() => _carregando = false);
    }
  }

  Future<void> _salvarPacoteDaReserva() async {
    setState(() {
      _ocupado = true;
      _aviso = null;
    });
    try {
      final pacote = await widget.api.exportarContingencia();
      final caminho = await widget.salvarPacote('contingencia-${dataIso(DateTime.now())}.json', jsonEncode(pacote));
      if (mounted && caminho != null) setState(() => _aviso = 'Pacote salvo em $caminho. Leve para a API principal e use "Conferir pacote".');
    } on Object catch (e) {
      if (mounted) avisarErro(context, e, 'Não deu para gerar o pacote desta API.');
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  Future<void> _conferirPacote() async {
    final texto = await widget.escolherPacote();
    if (texto == null || !mounted) return;
    final Map<String, dynamic> pacote;
    try {
      pacote = jsonDecode(texto) as Map<String, dynamic>;
    } on Object {
      setState(() => _aviso = 'Esse arquivo não é um pacote da contingência (o texto não é um JSON válido).');
      return;
    }
    final sim = await confirmar(
      context,
      titulo: 'Conferir o pacote na principal?',
      texto: 'Antes de importar, o sistema faz um backup desta API (o ponto de retorno se algo der errado). '
          'Depois cada venda entra pela chave dela: o que já existe é ignorado, então dá para repetir sem duplicar. '
          'O que não bater vira pendência.',
      confirmar: 'Conferir',
    );
    if (!sim || !mounted) return;
    setState(() {
      _ocupado = true;
      _aviso = null;
      _resultado = null;
    });
    try {
      final r = await widget.api.conferirContingencia(pacote);
      if (mounted) setState(() => _resultado = r);
      await _carregar();
    } on Object catch (e) {
      if (mounted) avisarErro(context, e, 'A conferência não rodou.');
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  Future<void> _resolver(PendenciaDaConferencia p) async {
    final observacao = await showDialog<String>(context: context, builder: (_) => _ResolverDialogo(pendencia: p));
    if (observacao == null) return;
    try {
      await widget.api.resolverPendencia(p.id, observacao: observacao.isEmpty ? null : observacao);
      await _carregar();
    } on Object catch (e) {
      if (mounted) avisarErro(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 22, 24, 0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const CabecalhoDeTela(
          titulo: 'Contingência',
          subtitulo: 'Vendas feitas na API reserva e a conferência na principal',
        ),
        Expanded(
          child: _carregando && _situacao == null
              ? Center(child: CircularProgressIndicator(color: Paleta.destaque))
              : _erro != null
                  ? Center(
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Text(_erro!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                        const SizedBox(height: 10),
                        FilledButton(onPressed: _carregar, child: const Text('Tentar de novo')),
                      ]),
                    )
                  : _conteudo(),
        ),
      ]),
    );
  }

  Widget _conteudo() {
    final cores = CoresGerentAll.of(context);
    final erro = Theme.of(context).colorScheme.error;
    final s = _situacao!;
    return ListView(padding: const EdgeInsets.only(bottom: 20), children: [
      Cartao(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Icon(s.ativa ? Icons.warning_amber_rounded : Icons.check_circle_outline, color: s.ativa ? erro : Paleta.destaque),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                key: const Key('situacaoDaContingencia'),
                s.ativa
                    ? 'Esta é a API reserva e está em contingência desde ${s.iniciadaEm == null ? '?' : dataHoraBr(s.iniciadaEm!)}.'
                    : s.bancoProprio
                        ? 'Esta é a API reserva, mas não está em contingência: ainda não gravou nada à parte.'
                        : 'Esta é a API principal. Nenhuma contingência acontece aqui.',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ]),
          if (_apiNoWindows)
            const Padding(
              key: Key('contingenciaSoNoLinux'),
              padding: EdgeInsets.only(top: 10),
              child: Text('A API deste computador roda no Windows, onde não há API reserva nem contingência. '
                  'Isso só existe no servidor Linux.'),
            ),
          if (_admin && !_apiNoWindows) ...[
            const SizedBox(height: 12),
            Wrap(spacing: 12, runSpacing: 10, children: [
              Tooltip(
                message: s.ativa ? '' : 'Só a API reserva em contingência tem um pacote para salvar.',
                child: OutlinedButton.icon(
                  key: const Key('salvarPacote'),
                  onPressed: _ocupado || !s.ativa ? null : _salvarPacoteDaReserva,
                  icon: const Icon(Icons.save_alt, size: 18),
                  label: const Text('Salvar pacote desta API'),
                ),
              ),
              Tooltip(
                message: s.bancoProprio ? 'Conferir só na API principal.' : '',
                child: FilledButton.icon(
                  key: const Key('conferirPacote'),
                  onPressed: _ocupado || s.bancoProprio ? null : _conferirPacote,
                  icon: const Icon(Icons.fact_check_outlined, size: 18),
                  label: const Text('Conferir pacote…'),
                ),
              ),
            ]),
          ],
          if (_aviso != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(_aviso!, key: const Key('avisoDaContingencia'))),
        ]),
      ),
      if (_resultado != null) ...[const SizedBox(height: 14), _CartaoDoResultado(resultado: _resultado!)],
      const SizedBox(height: 18),
      Row(children: [
        const Text('Pendências da conferência', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
        const Spacer(),
        FilterChip(
          key: const Key('soPendenciasAbertas'),
          label: const Text('Só as abertas'),
          selected: _soAbertas,
          onSelected: (v) {
            setState(() => _soAbertas = v);
            _carregar();
          },
        ),
      ]),
      const SizedBox(height: 10),
      if (_pendencias.isEmpty)
        Cartao(child: Text(_soAbertas ? 'Nenhuma pendência aberta.' : 'Nenhuma pendência.', style: TextStyle(color: cores.textoSuave)))
      else
        for (final p in _pendencias) ...[_CartaoDaPendencia(pendencia: p, aoResolver: () => _resolver(p)), const SizedBox(height: 8)],
    ]);
  }
}

class _CartaoDoResultado extends StatelessWidget {
  const _CartaoDoResultado({required this.resultado});

  final ResultadoDaConferencia resultado;

  @override
  Widget build(BuildContext context) {
    final r = resultado;
    final erro = Theme.of(context).colorScheme.error;
    Widget linha(String t, int v, {bool alerta = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(children: [
            Expanded(child: Text(t)),
            Text('$v', style: TextStyle(fontWeight: FontWeight.w800, color: alerta && v > 0 ? erro : null)),
          ]),
        );
    return Cartao(
      child: Column(key: const Key('resultadoDaConferencia'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Text('Resultado da conferência', style: TextStyle(fontWeight: FontWeight.w800)),
        const SizedBox(height: 6),
        linha('Vendas no pacote', r.vendasNoPacote),
        linha('Importadas agora', r.vendasImportadas),
        linha('Já existiam (ignoradas)', r.vendasJaExistiam),
        linha('Recusadas', r.vendasRecusadas, alerta: true),
        linha('Sangrias importadas', r.sangriasImportadas),
        linha('Suprimentos importados', r.suprimentosImportados),
        linha('Turnos fechados', r.turnosFechados),
        linha('Pendências criadas', r.pendencias, alerta: true),
        linha('Pendências críticas', r.pendenciasCriticas, alerta: true),
        if (r.backupAntes != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text('Backup feito antes: ${r.backupAntes}', style: TextStyle(color: CoresGerentAll.of(context).textoSuave, fontSize: 12)),
          ),
      ]),
    );
  }
}

class _CartaoDaPendencia extends StatelessWidget {
  const _CartaoDaPendencia({required this.pendencia, required this.aoResolver});

  final PendenciaDaConferencia pendencia;
  final VoidCallback aoResolver;

  @override
  Widget build(BuildContext context) {
    final cores = CoresGerentAll.of(context);
    final erro = Theme.of(context).colorScheme.error;
    final p = pendencia;
    final corGravidade = p.critica ? erro : (p.gravidade.toUpperCase() == 'ATENCAO' ? Paleta.pessego : cores.textoSuave);
    return Container(
      key: Key('pendencia-${p.id}'),
      child: Cartao(
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                Text(tiposDePendencia[p.tipo] ?? p.tipo, style: const TextStyle(fontWeight: FontWeight.w800)),
                etiquetaDeRelatorio(p.critica ? 'Crítica' : (p.gravidade.toUpperCase() == 'ATENCAO' ? 'Atenção' : 'Informação'), corGravidade),
                if (p.numero != null) Text('venda ${p.numero}', style: TextStyle(color: cores.textoSuave)),
                Text(dataHoraBr(p.criadaEm), style: TextStyle(color: cores.textoSuave, fontSize: 12)),
              ]),
              const SizedBox(height: 4),
              Text(p.descricao),
              if (p.detalhes != null && p.detalhes!.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(p.detalhes!, style: TextStyle(color: cores.textoSuave, fontSize: 12)),
                ),
              if (p.resolvida)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    'Resolvida em ${dataHoraBr(p.resolvidaEm!)}${p.resolvidaPor == null ? '' : ' por ${p.resolvidaPor}'}'
                    '${p.observacao == null ? '' : ': “${p.observacao}”'}',
                    style: TextStyle(color: Paleta.destaque, fontSize: 12),
                  ),
                ),
            ]),
          ),
          if (!p.resolvida)
            OutlinedButton(key: Key('resolverPendencia-${p.id}'), onPressed: aoResolver, child: const Text('Resolver')),
        ]),
      ),
    );
  }
}

class _ResolverDialogo extends StatefulWidget {
  const _ResolverDialogo({required this.pendencia});

  final PendenciaDaConferencia pendencia;

  @override
  State<_ResolverDialogo> createState() => _ResolverDialogoState();
}

class _ResolverDialogoState extends State<_ResolverDialogo> {
  final _observacao = TextEditingController();

  @override
  void dispose() {
    _observacao.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Marcar como resolvida'),
      content: SizedBox(
        width: 400,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(widget.pendencia.descricao),
          const SizedBox(height: 12),
          TextField(
            key: const Key('observacaoDaPendencia'),
            controller: _observacao,
            maxLines: 2,
            maxLength: 300,
            autofocus: true,
            decoration: const InputDecoration(labelText: 'O que foi feito (fica na auditoria)'),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Voltar')),
        FilledButton(
          key: const Key('confirmarResolucao'),
          onPressed: () => Navigator.pop(context, _observacao.text.trim()),
          child: const Text('Resolver'),
        ),
      ],
    );
  }
}
