import 'dart:async';

import 'package:flutter/material.dart';

import '../api/api_cliente.dart';
import '../modelos/cliente.dart';
import '../modelos/contas_a_receber.dart';
import '../modelos/fiscal.dart';
import '../modelos/produto.dart';
import '../tema.dart';
import 'cabecalho_de_tela.dart';
import '../modelos/caixa.dart';
import 'cobranca_do_fiado.dart';

/// Contas a receber: o fiado que os clientes devem. Recebe em partes, cobra multa e juros do atraso
/// (o gerente pode dispensar) e estorna um recebimento errado no mesmo dia.
class ContasAReceberTela extends StatefulWidget {
  const ContasAReceberTela({super.key, required this.api, this.aoSessaoExpirar});

  final ApiCliente api;
  final VoidCallback? aoSessaoExpirar;

  @override
  State<ContasAReceberTela> createState() => _ContasAReceberTelaState();
}

class _ContasAReceberTelaState extends State<ContasAReceberTela> {
  final _busca = TextEditingController();
  Timer? _espera;
  var _filtro = FiltroDeContaAReceber.emAberto;
  List<ContaAReceber> _contas = [];
  ResumoDeContasAReceber? _resumo;
  bool _carregando = true;
  String? _erro;
  String? _mensagem;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  @override
  void dispose() {
    _espera?.cancel();
    _busca.dispose();
    super.dispose();
  }

  Future<void> _carregar() async {
    setState(() => _carregando = true);
    try {
      final lista = await widget.api.listarContasAReceber(filtro: _filtro, busca: _busca.text);
      final resumo = await widget.api.resumoDeContasAReceber();
      if (mounted) {
        setState(() {
          _contas = lista;
          _resumo = resumo;
          _erro = null;
        });
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.sessaoExpirada && widget.aoSessaoExpirar != null) {
        widget.aoSessaoExpirar!();
        return;
      }
      setState(() => _erro = e.mensagem);
    } finally {
      if (mounted) setState(() => _carregando = false);
    }
  }

  void _buscarDepois(String _) {
    _espera?.cancel();
    _espera = Timer(const Duration(milliseconds: 350), _carregar);
  }

  Future<void> _abrir(ContaAReceber c) async {
    final mudou = await showDialog<bool>(
      context: context,
      builder: (_) => _DetalheDaContaAReceber(api: widget.api, id: c.id),
    );
    if (mudou == true && mounted) _carregar();
  }

  Future<void> _lancar() async {
    final feita = await showDialog<ContaAReceber>(context: context, builder: (_) => _LancarContaAReceber(api: widget.api));
    if (feita == null || !mounted) return;
    setState(() => _mensagem = 'Conta de ${feita.cliente} lançada.');
    _carregar();
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);
    final resumo = _resumo;

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 22, 24, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CabecalhoDeTela(
            titulo: 'Contas a receber',
            subtitulo: 'O fiado dos clientes: o que vence, o que já passou e o que foi pago.',
            acoes: [
              IconButton(tooltip: 'Atualizar', onPressed: _carregando ? null : _carregar, icon: const Icon(Icons.refresh)),
              const SizedBox(width: 6),
              OutlinedButton.icon(
                key: const Key('cobrarFiado'),
                onPressed: () => showDialog<void>(context: context, builder: (_) => CobrancaDoFiadoDialogo(api: widget.api)),
                icon: const Icon(Icons.campaign_outlined),
                label: const Text('Cobrar vencidos'),
              ),
              const SizedBox(width: 6),
              FilledButton.icon(
                key: const Key('lancarContaAReceber'),
                onPressed: _lancar,
                icon: const Icon(Icons.add),
                label: const Text('Lançar conta'),
              ),
            ],
          ),
          if (resumo != null)
            Wrap(
              spacing: 12,
              runSpacing: 8,
              children: [
                _Indicador('Em aberto', dinheiro(resumo.emAberto), '${resumo.clientesComFiado} cliente(s)'),
                _Indicador('Vencido', dinheiro(resumo.vencido), '${resumo.contasVencidas} conta(s)',
                    alerta: resumo.vencido > 0),
              ],
            ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: const Key('buscaContaAReceber'),
                  controller: _busca,
                  onChanged: _buscarDepois,
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search),
                    hintText: 'Cliente, descrição ou número',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              SegmentedButton<FiltroDeContaAReceber>(
                segments: [for (final f in FiltroDeContaAReceber.values) ButtonSegment(value: f, label: Text(f.rotulo))],
                selected: {_filtro},
                onSelectionChanged: (s) {
                  setState(() => _filtro = s.first);
                  _carregar();
                },
              ),
            ],
          ),
          if (_mensagem != null)
            Padding(padding: const EdgeInsets.only(top: 8), child: Text(_mensagem!, key: const Key('mensagemContaAReceber'))),
          if (_erro != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(_erro!, style: TextStyle(color: tema.colorScheme.error)),
            ),
          const SizedBox(height: 8),
          if (_carregando) const LinearProgressIndicator(),
          Expanded(
            child: _contas.isEmpty && !_carregando
                ? Center(child: Text('Nenhuma conta aqui.', style: TextStyle(color: cores.textoSuave)))
                : ListView.separated(
                    itemCount: _contas.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (_, i) {
                      final c = _contas[i];
                      return ListTile(
                        key: Key('contaAReceber-${c.numero}'),
                        onTap: () => _abrir(c),
                        title: Text('${c.cliente} · ${c.descricao}'),
                        subtitle: Text(
                          c.vencida
                              ? 'Venceu em ${dataBr(c.vencimento)} (${c.diasDeAtraso} dias de atraso)'
                              : 'Vence em ${dataBr(c.vencimento)}',
                          style: TextStyle(color: c.vencida ? tema.colorScheme.error : cores.textoSuave),
                        ),
                        trailing: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(dinheiro(c.quitada ? c.valor : c.saldo),
                                style: const TextStyle(fontWeight: FontWeight.w800)),
                            Text(c.situacao, style: tema.textTheme.bodySmall),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _Indicador extends StatelessWidget {
  const _Indicador(this.titulo, this.valor, this.detalhe, {this.alerta = false});

  final String titulo;
  final String valor;
  final String detalhe;
  final bool alerta;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        border: Border.all(color: alerta ? tema.colorScheme.error : tema.dividerColor),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(titulo, style: tema.textTheme.labelMedium),
          Text(valor, style: tema.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
          Text(detalhe, style: tema.textTheme.bodySmall),
        ],
      ),
    );
  }
}

/// A conta aberta: os recebimentos, receber (com a simulação de multa e juros) e estornar.
class _DetalheDaContaAReceber extends StatefulWidget {
  const _DetalheDaContaAReceber({required this.api, required this.id});

  final ApiCliente api;
  final String id;

  @override
  State<_DetalheDaContaAReceber> createState() => _DetalheDaContaAReceberState();
}

class _DetalheDaContaAReceberState extends State<_DetalheDaContaAReceber> {
  ContaAReceber? _conta;
  final _valor = TextEditingController();
  var _forma = FormaDeRecebimento.dinheiro;
  var _dispensar = false;
  SimulacaoDeRecebimento? _simulacao;
  List<CaixaAberto> _caixasAbertos = [];
  int? _caixaEscolhido;
  bool _mudou = false;
  bool _enviando = false;
  String? _erro;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  @override
  void dispose() {
    _valor.dispose();
    super.dispose();
  }

  Future<void> _carregar() async {
    try {
      final c = await widget.api.buscarContaAReceber(widget.id);
      if (!mounted) return;
      setState(() {
        _conta = c;
        _valor.text = c.saldo > 0 ? numeroBr(c.saldo, fixo: true) : '';
      });
      await _carregarCaixasAbertos();
      await _simular();
    } on ApiException catch (e) {
      if (mounted) setState(() => _erro = e.mensagem);
    }
  }

  /// Com mais de um caixa aberto, o dinheiro precisa dizer em qual gaveta entrou.
  Future<void> _carregarCaixasAbertos() async {
    try {
      final abertos = await widget.api.caixasAbertosDoFiado();
      if (mounted) {
        setState(() {
          _caixasAbertos = abertos;
          if (!abertos.any((a) => a.caixaId == _caixaEscolhido)) _caixaEscolhido = null;
        });
      }
    } on Object {
      // sem a lista, o servidor escolhe (um caixa aberto) ou avisa
    }
  }

  Future<void> _simular() async {
    final c = _conta;
    final v = lerNumeroBr(_valor.text.trim());
    if (c == null || v == null || v <= 0 || v > c.saldo) {
      if (mounted) setState(() => _simulacao = null);
      return;
    }
    try {
      final s = await widget.api.simularRecebimento(c.id, v);
      if (mounted) setState(() => _simulacao = s);
    } on ApiException {
      if (mounted) setState(() => _simulacao = null);
    }
  }

  Future<void> _receber() async {
    final c = _conta;
    final v = lerNumeroBr(_valor.text.trim());
    if (c == null || v == null || v <= 0) {
      setState(() => _erro = 'Digite o valor recebido.');
      return;
    }
    final precisaDoCaixa = _forma == FormaDeRecebimento.dinheiro && _caixasAbertos.length > 1;
    if (precisaDoCaixa && _caixaEscolhido == null) {
      setState(() => _erro = 'Escolha em qual caixa o dinheiro entrou.');
      return;
    }
    setState(() {
      _enviando = true;
      _erro = null;
    });
    try {
      final nova = await widget.api.receberConta(c.id, v, _forma,
          dispensarEncargos: _dispensar, caixaId: precisaDoCaixa ? _caixaEscolhido : null);
      _mudou = true;
      if (mounted) {
        setState(() => _conta = nova);
        await _carregar();
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _erro = e.mensagem);
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  Future<void> _estornar(Recebimento r) async {
    final motivo = TextEditingController();
    String? semMotivo;
    // O motivo é conferido dentro da janela: vazio não fecha nada, só avisa ali mesmo.
    final texto = await showDialog<String>(
      context: context,
      builder: (c) => StatefulBuilder(builder: (c, atualizar) {
        void confirmar() {
          final t = motivo.text.trim();
          if (t.isEmpty) {
            atualizar(() => semMotivo = 'Diga o motivo do estorno.');
            return;
          }
          Navigator.pop(c, t);
        }

        return AlertDialog(
          title: const Text('Estornar o recebimento'),
          content: TextField(
            key: const Key('motivoDoEstorno'),
            controller: motivo,
            autofocus: true,
            decoration: InputDecoration(labelText: 'Motivo (obrigatório)', errorText: semMotivo),
            onChanged: (_) {
              if (semMotivo != null) atualizar(() => semMotivo = null);
            },
            onSubmitted: (_) => confirmar(),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: const Text('Voltar')),
            FilledButton(onPressed: confirmar, child: const Text('Estornar')),
          ],
        );
      }),
    );
    // Sem dispose aqui: a janela ainda está saindo da tela e o campo usaria o controle já descartado.
    if (texto == null || !mounted) return;
    setState(() => _erro = null);
    try {
      await widget.api.estornarRecebimento(widget.id, r.id, texto);
      _mudou = true;
      await _carregar();
    } on ApiException catch (e) {
      if (mounted) setState(() => _erro = e.mensagem);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final c = _conta;
    return AlertDialog(
      title: Text(c == null ? 'Conta a receber' : 'Conta nº ${c.numero} · ${c.cliente}'),
      content: SizedBox(
        width: 520,
        child: c == null
            ? Padding(
                padding: const EdgeInsets.all(16),
                child: _erro != null ? Text(_erro!) : const LinearProgressIndicator(),
              )
            : SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(c.descricao, style: tema.textTheme.titleSmall),
                    Text('Valor ${dinheiro(c.valor)}'
                        '${c.devolvido > 0 ? ' · devolvido ${dinheiro(c.devolvido)}' : ''}'
                        ' · já pago ${dinheiro(c.abatido)} · saldo ${dinheiro(c.saldo)}'),
                    Text('Vencimento ${dataBr(c.vencimento)}'
                        '${c.vencida ? ' (${c.diasDeAtraso} dias de atraso)' : ''}'),
                    const Divider(height: 24),
                    for (final r in c.recebimentos)
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          '${dataHoraBr(r.recebidoEm)} · ${r.forma.rotulo} · ${dinheiro(r.totalCobrado)}'
                          '${r.estornado ? ' (estornado)' : ''}',
                          style: TextStyle(decoration: r.estornado ? TextDecoration.lineThrough : null),
                        ),
                        subtitle: Text(r.estornado
                            ? 'Motivo: ${r.motivoDoEstorno}'
                            : 'Principal ${dinheiro(r.valorPrincipal)} · multa ${dinheiro(r.multa)} · '
                                'juros ${dinheiro(r.juros)}${r.desconto > 0 ? ' · dispensado ${dinheiro(r.desconto)}' : ''}'),
                        trailing: r.estornado
                            ? null
                            : TextButton(onPressed: () => _estornar(r), child: const Text('Estornar')),
                      ),
                    if (c.saldo > 0) ...[
                      const SizedBox(height: 8),
                      TextField(
                        key: const Key('valorRecebido'),
                        controller: _valor,
                        onChanged: (_) => _simular(),
                        decoration: const InputDecoration(labelText: 'Valor recebido (da dívida)', prefixText: 'R\$ '),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        children: [
                          for (final f in FormaDeRecebimento.values)
                            ChoiceChip(
                              label: Text(f.rotulo),
                              selected: _forma == f,
                              onSelected: (_) => setState(() => _forma = f),
                            ),
                        ],
                      ),
                      if (_forma == FormaDeRecebimento.dinheiro && _caixasAbertos.length > 1) ...[
                        const SizedBox(height: 8),
                        DropdownButtonFormField<int>(
                          key: const Key('caixaDoDinheiro'),
                          initialValue: _caixaEscolhido,
                          decoration: const InputDecoration(labelText: 'Em qual caixa entrou o dinheiro?'),
                          items: [for (final a in _caixasAbertos) DropdownMenuItem(value: a.caixaId, child: Text(a.caixa))],
                          onChanged: (v) => setState(() => _caixaEscolhido = v),
                        ),
                      ],
                      if (_simulacao case final s? when s.diasDeAtraso > 0) ...[
                        const SizedBox(height: 8),
                        Text(
                          'Atraso de ${s.diasDeAtraso} dias: multa ${dinheiro(s.multa)} + juros ${dinheiro(s.juros)}'
                          ' = cobrar ${dinheiro(s.total)}',
                          key: const Key('simulacaoDeEncargos'),
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          value: _dispensar,
                          onChanged: (v) => setState(() => _dispensar = v ?? false),
                          title: const Text('Dispensar multa e juros'),
                        ),
                      ],
                    ],
                    if (_erro != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(_erro!, style: TextStyle(color: tema.colorScheme.error)),
                      ),
                    if (_enviando) const Padding(padding: EdgeInsets.only(top: 8), child: LinearProgressIndicator()),
                  ],
                ),
              ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, _mudou), child: const Text('Fechar')),
        if (c != null && c.saldo > 0)
          FilledButton(key: const Key('receberConta'), onPressed: _enviando ? null : _receber, child: const Text('Receber')),
      ],
    );
  }
}

/// Lançamento manual (RN-3.17): um serviço a prazo, por exemplo. O cliente se acha pelo código.
class _LancarContaAReceber extends StatefulWidget {
  const _LancarContaAReceber({required this.api});

  final ApiCliente api;

  @override
  State<_LancarContaAReceber> createState() => _LancarContaAReceberState();
}

class _LancarContaAReceberState extends State<_LancarContaAReceber> {
  final _codigo = TextEditingController();
  final _descricao = TextEditingController();
  final _valor = TextEditingController();
  final _dias = TextEditingController(text: '30');
  String? _erro;
  String? _aviso;
  // O que o gerente já viu e confirmou passar do limite (cliente + valor).
  String? _excessoConfirmado;
  bool _enviando = false;

  @override
  void dispose() {
    _codigo.dispose();
    _descricao.dispose();
    _valor.dispose();
    _dias.dispose();
    super.dispose();
  }

  Future<void> _lancar() async {
    final valor = lerNumeroBr(_valor.text.trim());
    final dias = int.tryParse(_dias.text.trim());
    if (_codigo.text.trim().isEmpty || _descricao.text.trim().isEmpty || valor == null || valor <= 0 || dias == null) {
      setState(() => _erro = 'Preencha o código do cliente, a descrição, o valor e os dias para vencer.');
      return;
    }
    setState(() {
      _enviando = true;
      _erro = null;
      _aviso = null;
    });
    try {
      final Cliente cliente = await widget.api.buscarClientePorCodigo(_codigo.text.trim());
      // O gerente pode passar do limite, mas tem que saber que está passando (no PDV o operador precisaria da senha dele).
      final credito = await widget.api.creditoDoCliente(cliente.id);
      final limite = (credito['limite'] as num?)?.toDouble() ?? 0;
      final emAberto = (credito['emAberto'] as num?)?.toDouble() ?? 0;
      final excesso = emAberto + valor - limite;
      final chave = '${cliente.id}|$valor';
      if (excesso > 0.004 && _excessoConfirmado != chave) {
        if (mounted) {
          setState(() {
            _excessoConfirmado = chave;
            _aviso = 'Isso passa o limite de ${cliente.nome} em ${dinheiro(excesso)} '
                '(limite ${dinheiro(limite)}, já em aberto ${dinheiro(emAberto)}). '
                'Aperte Lançar de novo para confirmar.';
          });
        }
        return;
      }
      final hoje = DateTime.now();
      final conta = await widget.api.lancarContaAReceber(
        clienteId: cliente.id,
        descricao: _descricao.text.trim(),
        valor: valor,
        vencimento: DateTime(hoje.year, hoje.month, hoje.day).add(Duration(days: dias)),
      );
      if (mounted) Navigator.pop(context, conta);
    } on ApiException catch (e) {
      if (mounted) setState(() => _erro = e.mensagem);
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Lançar conta a receber'),
    content: SizedBox(
      width: 420,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            key: const Key('codigoDoClienteConta'),
            controller: _codigo,
            autofocus: true,
            textCapitalization: TextCapitalization.characters,
            decoration: const InputDecoration(labelText: 'Código do cliente (4 letras e números)'),
          ),
          TextField(
            key: const Key('descricaoDaContaAReceber'),
            controller: _descricao,
            decoration: const InputDecoration(labelText: 'Descrição (ex.: entrega a prazo)'),
          ),
          TextField(
            key: const Key('valorDaContaAReceber'),
            controller: _valor,
            decoration: const InputDecoration(labelText: 'Valor', prefixText: 'R\$ '),
          ),
          TextField(controller: _dias, decoration: const InputDecoration(labelText: 'Vence em quantos dias')),
          const Padding(
            padding: EdgeInsets.only(top: 12),
            child: Text(
              'Fica registrada no sistema, mas não conta como venda no resultado. '
              'Venda de hoje se passa no PDV, no fiado.',
              key: Key('avisoForaDoResultado'),
              style: TextStyle(fontSize: 12),
            ),
          ),
          if (_aviso != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(_aviso!, key: const Key('avisoDeLimiteDaConta'), style: const TextStyle(color: Color(0xFFB45309))),
            ),
          if (_erro != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(_erro!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Voltar')),
      FilledButton(key: const Key('lancarContaConfirmar'), onPressed: _enviando ? null : _lancar, child: const Text('Lançar')),
    ],
  );
}
