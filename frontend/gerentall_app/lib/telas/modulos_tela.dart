import 'package:flutter/material.dart';

import '../api/api_cliente.dart';
import '../modelos/gestao.dart';
import '../tema.dart';
import '../widgets/fundo.dart';
import 'cabecalho_de_tela.dart';
import 'relatorios_tela.dart' show Carregavel;

/// Ramo do negócio e módulos da empresa (só o Admin muda). O ramo só define
/// os padrões; cada módulo pode ser ligado ou desligado à parte. Desligar um
/// módulo esconde as telas dele, mas nunca apaga dado.
class ModulosTela extends StatefulWidget {
  const ModulosTela({super.key, required this.api, this.aoSessaoExpirar});

  final ApiCliente api;
  final VoidCallback? aoSessaoExpirar;

  @override
  State<ModulosTela> createState() => _ModulosTelaState();
}

class _ModulosTelaState extends State<ModulosTela> with Carregavel<ModulosTela, ModulosDaEmpresa> {
  /// O módulo que está sendo mudado agora (a chave não aceita outro toque até a API responder).
  String? _mudando;

  @override
  VoidCallback? get aoSessaoExpirar => widget.aoSessaoExpirar;

  @override
  String get falhaGenerica => 'Não deu para carregar os módulos.';

  @override
  void initState() {
    super.initState();
    carregar();
  }

  @override
  Future<ModulosDaEmpresa> buscar() => widget.api.listarModulos();

  Future<void> _ligarOuDesligar(ModuloDaEmpresa m, bool ligar) async {
    setState(() => _mudando = m.codigo);
    try {
      final novo = await widget.api.alterarModulos({m.codigo: ligar});
      if (mounted) setState(() => dados = novo);
    } on Object catch (e) {
      if (mounted) {
        avisarErro(context, e, 'Não deu para mudar o módulo.');
        await carregar();
      }
    } finally {
      if (mounted) setState(() => _mudando = null);
    }
  }

  Future<void> _trocarRamo(RamoDoNegocio ramo) async {
    final PreviaDoRamo previa;
    try {
      previa = await widget.api.previaDoRamo(ramo);
    } on Object catch (e) {
      if (mounted) avisarErro(context, e, 'Não deu para ver o que o ramo muda.');
      return;
    }
    if (!mounted) return;
    final aplicar = await showDialog<bool>(
      context: context,
      builder: (_) => _TrocaDeRamoDialogo(ramo: ramo, previa: previa),
    );
    if (aplicar == null) return;
    try {
      final novo = await widget.api.alterarRamo(ramo, aplicarPadroes: aplicar);
      if (mounted) setState(() => dados = novo);
    } on Object catch (e) {
      if (mounted) avisarErro(context, e, 'Não deu para trocar o ramo.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 22, 24, 0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const CabecalhoDeTela(
          titulo: 'Ramo e módulos',
          subtitulo: 'O que a empresa usa. Desligar esconde a tela, mas não apaga nada.',
        ),
        Expanded(child: estado(_conteudo)),
      ]),
    );
  }

  Widget _conteudo(ModulosDaEmpresa d) {
    final cores = CoresGerentAll.of(context);
    return ListView(padding: const EdgeInsets.only(bottom: 20), children: [
      Cartao(
        child: Row(children: [
          const Icon(Icons.storefront_outlined),
          const SizedBox(width: 12),
          const Text('Ramo do negócio', style: TextStyle(fontWeight: FontWeight.w800)),
          const SizedBox(width: 16),
          DropdownButton<RamoDoNegocio>(
            key: const Key('ramoDoNegocio'),
            value: d.ramo,
            hint: Text(d.nomeDoRamo),
            items: [for (final r in RamoDoNegocio.values) DropdownMenuItem(value: r, child: Text(r.rotulo))],
            onChanged: (r) {
              if (r != null && r != d.ramo) _trocarRamo(r);
            },
          ),
          const Spacer(),
          Flexible(
            child: Text('O ramo só sugere os módulos; depois você ajusta.',
                textAlign: TextAlign.right, style: TextStyle(color: cores.textoSuave, fontSize: 12)),
          ),
        ]),
      ),
      const SizedBox(height: 14),
      Cartao(
        child: Column(children: [
          for (var i = 0; i < d.modulos.length; i++) ...[
            if (i > 0) const Divider(height: 1),
            _LinhaDoModulo(
              modulo: d.modulos[i],
              ocupado: _mudando != null,
              aoMudar: (v) => _ligarOuDesligar(d.modulos[i], v),
            ),
          ],
        ]),
      ),
    ]);
  }
}

class _LinhaDoModulo extends StatelessWidget {
  const _LinhaDoModulo({required this.modulo, required this.ocupado, required this.aoMudar});

  final ModuloDaEmpresa modulo;
  final bool ocupado;
  final ValueChanged<bool> aoMudar;

  @override
  Widget build(BuildContext context) {
    final cores = CoresGerentAll.of(context);
    final impedido = modulo.impedimento != null;
    return Padding(
      key: Key('modulo-${modulo.codigo}'),
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Text(modulo.nome, style: const TextStyle(fontWeight: FontWeight.w800)),
              const SizedBox(width: 8),
              if (modulo.ligadoNoRamo)
                Text('padrão do ramo', style: TextStyle(color: cores.textoSuave, fontSize: 11)),
            ]),
            const SizedBox(height: 2),
            Text(modulo.descricao, style: TextStyle(color: cores.textoSuave)),
            if (impedido)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Row(children: [
                  Icon(Icons.lock_outline, size: 14, color: Theme.of(context).colorScheme.error),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(modulo.impedimento!,
                        key: Key('impedimento-${modulo.codigo}'),
                        style: TextStyle(color: Theme.of(context).colorScheme.error, fontSize: 12)),
                  ),
                ]),
              ),
          ]),
        ),
        Switch(
          key: Key('ligar-${modulo.codigo}'),
          value: modulo.ativo,
          // Com um impedimento a chave fica travada (a API recusaria e diz o motivo ao lado).
          onChanged: ocupado || impedido ? null : aoMudar,
        ),
      ]),
    );
  }
}

/// Mostra o que o novo ramo ligaria e desligaria, e deixa escolher se aplica os padrões.
class _TrocaDeRamoDialogo extends StatelessWidget {
  const _TrocaDeRamoDialogo({required this.ramo, required this.previa});

  final RamoDoNegocio ramo;
  final PreviaDoRamo previa;

  @override
  Widget build(BuildContext context) {
    final cores = CoresGerentAll.of(context);
    Widget lista(String titulo, List<ModuloDaEmpresa> modulos, IconData icone) => modulos.isEmpty
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(titulo, style: const TextStyle(fontWeight: FontWeight.w800)),
              for (final m in modulos)
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Row(children: [Icon(icone, size: 16), const SizedBox(width: 6), Text(m.nome)]),
                ),
            ]),
          );
    final nada = previa.ligar.isEmpty && previa.desligar.isEmpty;
    return AlertDialog(
      title: Text('Trocar o ramo para ${ramo.rotulo}?'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(nada
              ? 'Os módulos de hoje já são os padrões deste ramo.'
              : 'Se você aplicar os padrões do ramo, os módulos mudam assim:'),
          lista('Passam a ficar ligados', previa.ligar, Icons.toggle_on_outlined),
          lista('Passam a ficar desligados', previa.desligar, Icons.toggle_off_outlined),
          const SizedBox(height: 10),
          Text('Desligar nunca apaga dados: eles só deixam de aparecer.',
              style: TextStyle(color: cores.textoSuave, fontSize: 12)),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        OutlinedButton(
          key: const Key('soTrocarRamo'),
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Só trocar o ramo'),
        ),
        FilledButton(
          key: const Key('aplicarPadroesDoRamo'),
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Trocar e aplicar os padrões'),
        ),
      ],
    );
  }
}
