import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/api_cliente.dart';
import '../modelos/contas.dart';
import '../modelos/fiscal.dart';
import '../modelos/fornecedor.dart';
import '../modelos/nota.dart';
import '../modelos/pedidos.dart';
import '../modelos/produto.dart';
import '../tema.dart';
import '../widgets/fundo.dart';

/// Algarismos da mesma largura: os valores ficam alinhados na coluna.
const _numeros = [FontFeature.tabularFigures()];

const _corPaga = Color(0xFF3FB27F);

/// Hoje sem a hora (o vencimento é só a data).
DateTime _hoje() {
  final agora = DateTime.now();
  return DateTime(agora.year, agora.month, agora.day);
}

/// Contas a pagar: as parcelas das notas (criadas na importação) e as
/// lançadas à mão. Paga em partes, com a forma usada em cada pagamento.
class ContasAPagarTela extends StatefulWidget {
  const ContasAPagarTela({super.key, required this.api, this.aoSessaoExpirar});

  final ApiCliente api;
  final VoidCallback? aoSessaoExpirar;

  @override
  State<ContasAPagarTela> createState() => _ContasAPagarTelaState();
}

class _ContasAPagarTelaState extends State<ContasAPagarTela> {
  final _busca = TextEditingController();
  Timer? _espera;
  FiltroDeContas _filtro = FiltroDeContas.emAberto;
  List<ContaAPagar> _contas = [];
  ResumoDeContas? _resumo;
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
      final lista = await widget.api.listarContas(filtro: _filtro, busca: _busca.text);
      final resumo = await widget.api.resumoDeContas();
      if (mounted) {
        setState(() {
          _contas = lista;
          _resumo = resumo;
          _erro = null;
        });
      }
    } on ApiException catch (e) {
      _tratar(e);
    } finally {
      if (mounted) setState(() => _carregando = false);
    }
  }

  void _tratar(ApiException e) {
    if (!mounted) return;
    if (e.sessaoExpirada && widget.aoSessaoExpirar != null) {
      widget.aoSessaoExpirar!();
      return;
    }
    setState(() => _erro = e.mensagem);
  }

  void _buscarDepois(String _) {
    _espera?.cancel();
    _espera = Timer(const Duration(milliseconds: 350), _carregar);
  }

  Future<void> _lancar() async {
    final salva = await FormularioDeConta.abrir(context, widget.api);
    if (salva == null || !mounted) return;
    setState(() => _mensagem = 'Conta "${salva.descricao}" lançada.');
    _carregar();
  }

  Future<void> _abrir(ContaAPagar c) async {
    final mudou = await DetalheDaConta.abrir(context, widget.api, c.id);
    if (mudou && mounted) _carregar();
  }

  Future<void> _pagar(ContaAPagar c) async {
    final paga = await PagamentoDialogo.abrir(context, widget.api, c);
    if (paga == null || !mounted) return;
    setState(
      () => _mensagem = paga.saldo <= 0
          ? 'Conta "${paga.descricao}" paga.'
          : 'Pagamento registrado. Falta ${dinheiro(paga.saldo)} de "${paga.descricao}".',
    );
    _carregar();
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 22, 24, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text('Contas a pagar', style: tema.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
              const Spacer(),
              IconButton(
                tooltip: 'Atualizar',
                onPressed: _carregando ? null : _carregar,
                icon: const Icon(Icons.refresh),
              ),
              const SizedBox(width: 6),
              FilledButton.icon(
                key: const Key('lancarConta'),
                onPressed: _lancar,
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Lançar conta'),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            'As parcelas das notas entram sozinhas na importação; aluguel, luz e o resto você lança aqui',
            style: tema.textTheme.bodyMedium?.copyWith(color: cores.textoSuave),
          ),
          const SizedBox(height: 14),
          if (_resumo case final r?) _Totais(resumo: r),
          const SizedBox(height: 14),
          Row(
            children: [
              SegmentedButton<FiltroDeContas>(
                showSelectedIcon: false,
                segments: [for (final f in FiltroDeContas.values) ButtonSegment(value: f, label: Text(f.rotulo))],
                selected: {_filtro},
                onSelectionChanged: (s) {
                  setState(() => _filtro = s.first);
                  _carregar();
                },
              ),
              const SizedBox(width: 14),
              SizedBox(
                width: 280,
                child: TextField(
                  key: const Key('buscaContas'),
                  controller: _busca,
                  onChanged: _buscarDepois,
                  decoration: const InputDecoration(
                    isDense: true,
                    prefixIcon: Icon(Icons.search, size: 18),
                    hintText: 'Descrição, fornecedor, nº da nota ou do pedido',
                  ),
                ),
              ),
              const SizedBox(width: 14),
              if (_mensagem != null)
                Expanded(
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      _mensagem!,
                      key: const Key('mensagemContas'),
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: Paleta.destaque, fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          Expanded(child: _tabela()),
        ],
      ),
    );
  }

  Widget _tabela() {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);
    if (_carregando && _contas.isEmpty) {
      return Center(child: CircularProgressIndicator(color: Paleta.destaque));
    }
    if (_erro != null) {
      return Center(
        child: Text(_erro!, style: TextStyle(color: tema.colorScheme.error)),
      );
    }
    if (_contas.isEmpty) {
      return Center(
        child: Text(
          _filtro == FiltroDeContas.emAberto && _busca.text.trim().isEmpty
              ? 'Nenhuma conta em aberto.'
              : 'Nenhuma conta neste filtro.',
          style: TextStyle(color: cores.textoSuave),
        ),
      );
    }
    final estilo = TextStyle(color: cores.textoSuave, fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: .4);
    Widget cab(String t, double? w, {bool direita = false}) {
      final texto = Text(t.toUpperCase(), style: estilo, textAlign: direita ? TextAlign.right : TextAlign.left);
      return w == null ? Expanded(child: texto) : SizedBox(width: w, child: texto);
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Cartao(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 2, 4, 10),
              child: Row(
                children: [
                  cab('Vencimento', 110),
                  cab('Conta', null),
                  cab('Forma', 110),
                  cab('Valor', 110, direita: true),
                  cab('Falta', 110, direita: true),
                  const SizedBox(width: 18),
                  cab('Situação', 200),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: ListView.separated(
                itemCount: _contas.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (_, i) => _LinhaDaConta(
                  conta: _contas[i],
                  aoAbrir: () => _abrir(_contas[i]),
                  aoPagar: () => _pagar(_contas[i]),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Vencidas, de hoje, da semana e o total em aberto.
class _Totais extends StatelessWidget {
  const _Totais({required this.resumo});
  final ResumoDeContas resumo;

  @override
  Widget build(BuildContext context) {
    final erro = Theme.of(context).colorScheme.error;
    Widget total(String chave, String titulo, TotalDeContas t, {Color? cor}) => SizedBox(
      width: 220,
      child: Cartao(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(titulo, style: TextStyle(color: CoresGerentAll.of(context).textoSuave, fontSize: 12)),
            Text(
              dinheiro(t.valor),
              key: Key(chave),
              style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: t.quantidade > 0 ? cor : null),
            ),
            Text(
              t.quantidade == 1 ? '1 conta' : '${t.quantidade} contas',
              style: TextStyle(color: CoresGerentAll.of(context).textoSuave, fontSize: 12),
            ),
          ],
        ),
      ),
    );

    return Wrap(
      spacing: 12,
      runSpacing: 12,
      children: [
        total('totalVencidas', 'Vencidas', resumo.vencidas, cor: erro),
        total('totalHoje', 'Vencem hoje', resumo.vencemHoje, cor: Paleta.destaque),
        total('totalSemana', 'Próximos 7 dias', resumo.proximosSeteDias),
        total('totalAberto', 'Tudo em aberto', resumo.emAberto),
      ],
    );
  }
}

/// Etiqueta da situação: "Vence em 3 dias", "Venceu há 2 dias", "Paga".
String rotuloDoVencimento(ContaAPagar c) {
  if (c.situacao == SituacaoDaConta.paga) return 'Paga';
  final d = c.diasParaVencer;
  final quando = d == 0
      ? 'Vence hoje'
      : d == 1
      ? 'Vence amanhã'
      : d > 1
      ? 'Vence em $d dias'
      : d == -1
      ? 'Venceu ontem'
      : 'Venceu há ${-d} dias';
  return c.situacao == SituacaoDaConta.parcial || (c.totalPago > 0 && d < 0) ? '$quando · paga em parte' : quando;
}

Color? corDoVencimento(BuildContext context, ContaAPagar c) => switch (c.situacao) {
  SituacaoDaConta.paga => _corPaga,
  SituacaoDaConta.vencida => Theme.of(context).colorScheme.error,
  _ when c.diasParaVencer <= 3 => Paleta.destaque,
  _ => null,
};

class _LinhaDaConta extends StatelessWidget {
  const _LinhaDaConta({required this.conta, required this.aoAbrir, required this.aoPagar});
  final ContaAPagar conta;
  final VoidCallback aoAbrir;
  final VoidCallback aoPagar;

  @override
  Widget build(BuildContext context) {
    final cores = CoresGerentAll.of(context);
    final c = conta;
    final detalhe = [
      ?c.fornecedorNome,
      if (c.notaNumero != null) 'NF-e ${c.notaNumero}',
      if (c.pedidoNumero != null && c.notaNumero == null) 'pedido nº ${c.pedidoNumero}',
      if (c.parcela != null) 'parcela ${c.parcela}',
    ].join(' · ');
    return InkWell(
      key: Key('conta-${c.id}'),
      onTap: aoAbrir,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
        child: Row(
          children: [
            SizedBox(
              width: 110,
              child: Text(dataBr(c.vencimento), style: const TextStyle(fontWeight: FontWeight.w700)),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    c.descricao,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  if (detalhe.isNotEmpty)
                    Text(
                      detalhe,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: cores.textoSuave, fontSize: 12),
                    ),
                ],
              ),
            ),
            SizedBox(
              width: 110,
              child: Text(c.forma?.rotulo ?? '—', style: TextStyle(color: cores.textoSuave)),
            ),
            SizedBox(
              width: 110,
              child: Text(
                dinheiro(c.valor),
                textAlign: TextAlign.right,
                style: const TextStyle(fontFeatures: _numeros),
              ),
            ),
            SizedBox(
              width: 110,
              child: Text(
                dinheiro(c.saldo),
                textAlign: TextAlign.right,
                style: const TextStyle(fontWeight: FontWeight.w800, fontFeatures: _numeros),
              ),
            ),
            const SizedBox(width: 18),
            SizedBox(
              width: 200,
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      rotuloDoVencimento(c),
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: corDoVencimento(context, c), fontWeight: FontWeight.w600),
                    ),
                  ),
                  if (c.saldo > 0)
                    OutlinedButton(key: Key('pagar-${c.id}'), onPressed: aoPagar, child: const Text('Pagar')),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ diálogos

/// Moldura dos diálogos desta tela: título, fechar e o conteúdo.
class MolduraDeDialogo extends StatelessWidget {
  const MolduraDeDialogo({
    super.key,
    required this.titulo,
    this.subtitulo,
    required this.child,
    this.largura = 520,
    this.aoFechar,
  });
  final String titulo;
  final VoidCallback? aoFechar;
  final String? subtitulo;
  final Widget child;
  final double largura;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      child: SizedBox(
        width: largura,
        child: Painel(
          padding: const EdgeInsets.fromLTRB(26, 16, 16, 20),
          child: Material(
            type: MaterialType.transparency,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(titulo, style: tema.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
                    ),
                    IconButton(
                      tooltip: 'Fechar',
                      onPressed: aoFechar ?? () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
                if (subtitulo != null) Text(subtitulo!, style: TextStyle(color: CoresGerentAll.of(context).textoSuave)),
                const SizedBox(height: 14),
                Flexible(
                  child: SingleChildScrollView(padding: const EdgeInsets.only(right: 10), child: child),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Erro extends StatelessWidget {
  const _Erro(this.texto);
  final String? texto;

  @override
  Widget build(BuildContext context) => texto == null
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Semantics(
            liveRegion: true,
            child: Text(
              texto!,
              key: const Key('erroConta'),
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        );
}

/// Campo de data que abre o calendário.
class CampoData extends StatelessWidget {
  const CampoData({
    super.key,
    required this.chave,
    required this.rotulo,
    required this.data,
    required this.aoMudar,
    required this.primeira,
    required this.ultima,
  });
  final String chave;
  final String rotulo;
  final DateTime data;
  final ValueChanged<DateTime> aoMudar;
  final DateTime primeira;
  final DateTime ultima;

  @override
  Widget build(BuildContext context) => InkWell(
    key: Key(chave),
    onTap: () async {
      final escolhida = await showDatePicker(
        context: context,
        initialDate: data.isBefore(primeira) ? primeira : (data.isAfter(ultima) ? ultima : data),
        firstDate: primeira,
        lastDate: ultima,
      );
      if (escolhida != null) aoMudar(escolhida);
    },
    child: InputDecorator(
      decoration: InputDecoration(labelText: rotulo, suffixIcon: const Icon(Icons.event, size: 18)),
      child: Text(dataBr(data)),
    ),
  );
}

/// Lança uma conta nova ou altera uma existente. Com [pedido], a conta é
/// lançada para o pedido de compra (fornecedor e valor vêm dele). A conta à
/// mão pode ser ligada a uma nota já importada do fornecedor.
class FormularioDeConta extends StatefulWidget {
  const FormularioDeConta({super.key, required this.api, this.conta, required this.fornecedores, this.pedido});

  final ApiCliente api;
  final ContaAPagar? conta;
  final List<Fornecedor> fornecedores;
  final Pedido? pedido;

  /// Devolve a conta salva (ou null se cancelou).
  static Future<ContaAPagar?> abrir(BuildContext context, ApiCliente api, {ContaAPagar? conta, Pedido? pedido}) async {
    var fornecedores = <Fornecedor>[];
    try {
      fornecedores = await api.listarFornecedores();
    } on ApiException {
      // Sem a lista, lança sem fornecedor.
    }
    if (!context.mounted) return null;
    return showDialog<ContaAPagar>(
      context: context,
      barrierDismissible: false,
      builder: (_) => FormularioDeConta(api: api, conta: conta, fornecedores: fornecedores, pedido: pedido),
    );
  }

  @override
  State<FormularioDeConta> createState() => _FormularioDeContaState();
}

class _FormularioDeContaState extends State<FormularioDeConta> {
  late final _c = widget.conta;
  late final _pedido = widget.pedido;
  late final _descricao = TextEditingController(
    text: _c?.descricao ?? (_pedido == null ? '' : 'Pedido nº ${_pedido.numero} – ${_pedido.fornecedorNome}'),
  );
  late final _valor = TextEditingController(
    text: _c != null ? numeroBr(_c!.valor, fixo: true) : (_pedido == null ? '' : numeroBr(_pedido.valorEstimado, fixo: true)),
  );
  late final _parcela = TextEditingController(text: _c?.parcela ?? '');
  late final _codigo = TextEditingController(text: _c?.codigoPagamento ?? '');
  late final _observacao = TextEditingController(text: _c?.observacao ?? '');
  late DateTime _vencimento = _c?.vencimento ?? _hoje();
  late FormaDePagamento? _forma = _c?.forma;
  late String? _fornecedorId = _c?.fornecedorId ?? _pedido?.fornecedorId;
  late String? _notaId = _c?.notaEntradaId;
  List<Nota> _notas = [];
  bool _salvando = false;
  String? _erro;

  /// A parcela criada pela nota e a conta de pedido ficam com a nota e o fornecedor de origem.
  bool get _notaTravada => _c?.criadaPelaNota == true;

  @override
  void initState() {
    super.initState();
    _carregarNotas();
  }

  /// As notas do fornecedor escolhido, para ligar a conta a uma delas.
  Future<void> _carregarNotas() async {
    final fornecedor = _fornecedorId;
    if (fornecedor == null || _notaTravada || _pedido != null) {
      setState(() => _notas = []);
      return;
    }
    try {
      final notas = await widget.api.listarNotasDoFornecedor(fornecedor);
      if (mounted && fornecedor == _fornecedorId) setState(() => _notas = notas);
    } on ApiException {
      // Sem a lista, a conta fica como está.
    }
  }

  @override
  void dispose() {
    for (final c in [_descricao, _valor, _parcela, _codigo, _observacao]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _texto(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();

  Future<void> _salvar() async {
    final valor = lerNumeroBr(_valor.text);
    if (_descricao.text.trim().isEmpty) {
      setState(() => _erro = 'Descreva a conta (ex.: aluguel de dezembro).');
      return;
    }
    if (valor == null || valor <= 0) {
      setState(() => _erro = 'Informe o valor da conta.');
      return;
    }
    setState(() {
      _salvando = true;
      _erro = null;
    });
    try {
      final salva = await widget.api.salvarConta({
        'descricao': _descricao.text.trim(),
        'vencimento': dataIso(_vencimento),
        'valor': valor,
        'fornecedorId': _fornecedorId,
        'parcela': _texto(_parcela),
        'forma': _forma?.api,
        'codigoPagamento': _forma?.temCodigo == true ? _texto(_codigo) : null,
        'observacao': _texto(_observacao),
        if (!_notaTravada) 'notaEntradaId': _notaId,
        'pedidoCompraId': _c?.pedidoCompraId ?? _pedido?.id,
      }, id: _c?.id);
      if (mounted) Navigator.of(context).pop(salva);
    } on ApiException catch (e) {
      if (mounted) setState(() => _erro = e.mensagem);
    } finally {
      if (mounted) setState(() => _salvando = false);
    }
  }

  String? get _subtitulo {
    final partes = [
      if (_notaTravada) 'Parcela da NF-e ${_c!.notaNumero}',
      if (_c?.pedidoNumero != null) 'Pedido nº ${_c!.pedidoNumero}',
      if (_pedido != null) 'Quando a nota do pedido for importada, esta conta passa para ela.',
    ];
    return partes.isEmpty ? null : partes.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final hoje = _hoje();
    // Conta já lançada com fornecedor, ou de pedido, fica com o fornecedor de origem.
    final travaFornecedor = (_c != null && _c!.fornecedorId != null) || _pedido != null;
    final ativos = widget.fornecedores.where((f) => f.ativo || f.id == _fornecedorId).toList();
    return MolduraDeDialogo(
      titulo: _pedido != null
          ? 'Conta do pedido nº ${_pedido.numero}'
          : (_c == null ? 'Lançar conta' : 'Alterar conta'),
      subtitulo: _subtitulo,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const Key('descricaoConta'),
            controller: _descricao,
            autofocus: _c == null,
            maxLength: 200,
            decoration: const InputDecoration(labelText: 'Descrição', hintText: 'Aluguel de dezembro, conta de luz…'),
          ),
          Row(
            children: [
              Expanded(
                child: CampoData(
                  chave: 'vencimentoConta',
                  rotulo: 'Vencimento',
                  data: _vencimento,
                  primeira: hoje.subtract(const Duration(days: 365 * 2)),
                  ultima: hoje.add(const Duration(days: 365 * 5)),
                  aoMudar: (d) => setState(() => _vencimento = d),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  key: const Key('valorConta'),
                  controller: _valor,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'Valor', prefixText: r'R$ '),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String?>(
            key: const Key('fornecedorConta'),
            initialValue: _fornecedorId,
            isExpanded: true,
            decoration: InputDecoration(
              labelText: 'Fornecedor (opcional)',
              helperText: travaFornecedor ? 'O fornecedor não muda depois de lançada.' : null,
            ),
            items: [
              const DropdownMenuItem(value: null, child: Text('Sem fornecedor')),
              // O fornecedor da conta pode estar inativo (fora da lista): aparece com o nome guardado.
              if (_fornecedorId != null && !ativos.any((f) => f.id == _fornecedorId))
                DropdownMenuItem(
                  value: _fornecedorId,
                  child: Text(_c?.fornecedorNome ?? 'Fornecedor desta conta', overflow: TextOverflow.ellipsis),
                ),
              for (final f in ativos)
                DropdownMenuItem(
                  value: f.id,
                  child: Text('#${f.codigo} · ${f.nomeFantasia ?? f.razaoSocial}', overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: travaFornecedor
                ? null
                : (v) {
                    setState(() {
                      _fornecedorId = v;
                      _notaId = null;
                    });
                    _carregarNotas();
                  },
          ),
          if (!_notaTravada && _pedido == null && _fornecedorId != null) ...[
            const SizedBox(height: 12),
            DropdownButtonFormField<String?>(
              key: ValueKey('notaConta-$_fornecedorId-${_notas.length}'),
              initialValue: _notaId,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Nota fiscal (opcional)',
                helperText: 'Ligada à nota, a conta é abatida pela devolução dessa nota.',
              ),
              items: [
                const DropdownMenuItem(value: null, child: Text('Sem nota')),
                // A nota ligada pode não estar entre as 500 mais recentes.
                if (_notaId != null && !_notas.any((n) => n.id == _notaId))
                  DropdownMenuItem(value: _notaId, child: Text('NF-e ${_c?.notaNumero ?? ''}')),
                for (final n in _notas)
                  DropdownMenuItem(
                    value: n.id,
                    child: Text(
                      'NF-e ${n.numero} · ${dataBr(n.emissao)} · ${dinheiro(n.valorTotal)}',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (v) => setState(() => _notaId = v),
            ),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<FormaDePagamento?>(
                  key: const Key('formaConta'),
                  isExpanded: true,
                  initialValue: _forma,
                  decoration: const InputDecoration(labelText: 'Como vai pagar'),
                  items: [
                    const DropdownMenuItem(value: null, child: Text('Não sei ainda')),
                    for (final f in FormaDePagamento.escolhiveis) DropdownMenuItem(value: f, child: Text(f.rotulo)),
                  ],
                  onChanged: (v) => setState(() => _forma = v),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  key: const Key('parcelaConta'),
                  controller: _parcela,
                  maxLength: 60,
                  decoration: const InputDecoration(labelText: 'Parcela (opcional)', hintText: '1/3', counterText: ''),
                ),
              ),
            ],
          ),
          if (_forma?.temCodigo == true) ...[
            const SizedBox(height: 12),
            TextField(
              key: const Key('codigoConta'),
              controller: _codigo,
              maxLength: 500,
              maxLines: 2,
              minLines: 1,
              decoration: InputDecoration(
                labelText: _forma == FormaDePagamento.pix
                    ? 'PIX copia e cola (opcional)'
                    : 'Linha digitável do boleto (opcional)',
                counterText: '',
              ),
            ),
          ],
          const SizedBox(height: 12),
          TextField(
            key: const Key('observacaoConta'),
            controller: _observacao,
            maxLength: 500,
            decoration: const InputDecoration(labelText: 'Observação (opcional)', counterText: ''),
          ),
          _Erro(_erro),
          const SizedBox(height: 16),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton(
              key: const Key('salvarConta'),
              onPressed: _salvando ? null : _salvar,
              child: Text(_salvando ? 'Salvando…' : 'Salvar'),
            ),
          ),
        ],
      ),
    );
  }
}

/// Registra um pagamento (inteiro ou parcial) com a forma usada.
class PagamentoDialogo extends StatefulWidget {
  const PagamentoDialogo({super.key, required this.api, required this.conta});
  final ApiCliente api;
  final ContaAPagar conta;

  /// Devolve a conta depois do pagamento (ou null se cancelou).
  static Future<ContaAPagar?> abrir(BuildContext context, ApiCliente api, ContaAPagar conta) => showDialog<ContaAPagar>(
    context: context,
    builder: (_) => PagamentoDialogo(api: api, conta: conta),
  );

  @override
  State<PagamentoDialogo> createState() => _PagamentoDialogoState();
}

class _PagamentoDialogoState extends State<PagamentoDialogo> {
  late final _valor = TextEditingController(text: numeroBr(widget.conta.saldo, fixo: true));
  final _juros = TextEditingController();
  final _observacao = TextEditingController();
  DateTime _dia = _hoje();
  late FormaDePagamento _forma = widget.conta.forma ?? FormaDePagamento.pix;
  bool _salvando = false;
  String? _erro;

  @override
  void dispose() {
    for (final c in [_valor, _juros, _observacao]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pagar() async {
    final valor = lerNumeroBr(_valor.text);
    final juros = _juros.text.trim().isEmpty ? 0.0 : lerNumeroBr(_juros.text);
    if (valor == null || valor <= 0) {
      setState(() => _erro = 'Informe quanto foi pago.');
      return;
    }
    if (juros == null || juros < 0) {
      setState(() => _erro = 'Juros e multa: informe um valor (ou deixe vazio).');
      return;
    }
    if (valor > widget.conta.saldo + 0.001) {
      setState(() => _erro = 'Falta pagar ${dinheiro(widget.conta.saldo)}. Juros e multa vão no campo próprio.');
      return;
    }
    setState(() {
      _salvando = true;
      _erro = null;
    });
    try {
      final paga = await widget.api.pagarConta(widget.conta.id, {
        'pagoEm': dataIso(_dia),
        'valor': valor,
        'juros': juros,
        'forma': _forma.api,
        'observacao': _observacao.text.trim().isEmpty ? null : _observacao.text.trim(),
      });
      if (mounted) Navigator.of(context).pop(paga);
    } on ApiException catch (e) {
      if (mounted) setState(() => _erro = e.mensagem);
    } finally {
      if (mounted) setState(() => _salvando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.conta;
    final valor = lerNumeroBr(_valor.text) ?? 0;
    final resta = c.saldo - valor;
    final hoje = _hoje();
    return MolduraDeDialogo(
      titulo: 'Pagar conta',
      subtitulo: '${c.descricao} · falta ${dinheiro(c.saldo)} de ${dinheiro(c.valor)}',
      largura: 480,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (c.codigoPagamento case final codigo?) ...[
            _CodigoParaCopiar(forma: c.forma, codigo: codigo),
            const SizedBox(height: 12),
          ],
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: const Key('valorPagamento'),
                  controller: _valor,
                  autofocus: true,
                  onChanged: (_) => setState(() {}),
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: 'Valor pago',
                    prefixText: r'R$ ',
                    helperText: resta > 0.001 && valor > 0 ? 'Fica faltando ${dinheiro(resta)}' : null,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  key: const Key('jurosPagamento'),
                  controller: _juros,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'Juros e multa', prefixText: r'R$ ', hintText: '0,00'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: CampoData(
                  chave: 'diaPagamento',
                  rotulo: 'Pago em',
                  data: _dia,
                  primeira: hoje.subtract(const Duration(days: 365)),
                  ultima: hoje,
                  aoMudar: (d) => setState(() => _dia = d),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: DropdownButtonFormField<FormaDePagamento>(
                  key: const Key('formaPagamento'),
                  isExpanded: true,
                  initialValue: _forma,
                  decoration: const InputDecoration(labelText: 'Forma'),
                  items: [
                    for (final f in FormaDePagamento.escolhiveis) DropdownMenuItem(value: f, child: Text(f.rotulo)),
                  ],
                  onChanged: (v) => setState(() => _forma = v ?? _forma),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('observacaoPagamento'),
            controller: _observacao,
            maxLength: 500,
            decoration: const InputDecoration(labelText: 'Observação (opcional)', counterText: ''),
          ),
          _Erro(_erro),
          const SizedBox(height: 16),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton(
              key: const Key('confirmarPagamento'),
              onPressed: _salvando ? null : _pagar,
              child: Text(_salvando ? 'Registrando…' : 'Registrar pagamento'),
            ),
          ),
        ],
      ),
    );
  }
}

/// A linha digitável ou o PIX copia e cola, com o botão de copiar.
class _CodigoParaCopiar extends StatelessWidget {
  const _CodigoParaCopiar({required this.forma, required this.codigo});
  final FormaDePagamento? forma;
  final String codigo;

  @override
  Widget build(BuildContext context) {
    final cores = CoresGerentAll.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
      decoration: BoxDecoration(
        color: cores.controleFundo,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: cores.controleBorda),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  forma == FormaDePagamento.pix ? 'PIX copia e cola' : 'Linha digitável',
                  style: TextStyle(color: cores.textoSuave, fontSize: 12),
                ),
                SelectableText(codigo, style: const TextStyle(fontFamily: 'monospace', fontSize: 12.5)),
              ],
            ),
          ),
          IconButton(
            key: const Key('copiarCodigo'),
            tooltip: 'Copiar',
            icon: const Icon(Icons.copy, size: 18),
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: codigo));
              if (context.mounted) {
                ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content: Text('Código copiado.')));
              }
            },
          ),
        ],
      ),
    );
  }
}

/// A conta com os pagamentos: pagar, alterar, desfazer pagamento, excluir.
class DetalheDaConta extends StatefulWidget {
  const DetalheDaConta({super.key, required this.api, required this.conta});
  final ApiCliente api;
  final ContaAPagar conta;

  /// Devolve true se algo mudou (para recarregar a lista).
  static Future<bool> abrir(BuildContext context, ApiCliente api, String id) async {
    final ContaAPagar conta;
    try {
      conta = await api.buscarConta(id);
    } on ApiException catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(e.mensagem)));
      }
      return false;
    }
    if (!context.mounted) return false;
    return await showDialog<bool>(
          context: context,
          builder: (_) => DetalheDaConta(api: api, conta: conta),
        ) ??
        false;
  }

  @override
  State<DetalheDaConta> createState() => _DetalheDaContaState();
}

class _DetalheDaContaState extends State<DetalheDaConta> {
  late ContaAPagar _c = widget.conta;
  bool _mudou = false;
  bool _ocupado = false;
  String? _erro;

  void _atualizar(ContaAPagar c) => setState(() {
    _c = c;
    _mudou = true;
    _erro = null;
  });

  Future<void> _pagar() async {
    final paga = await PagamentoDialogo.abrir(context, widget.api, _c);
    if (paga != null && mounted) _atualizar(paga);
  }

  Future<void> _alterar() async {
    final salva = await FormularioDeConta.abrir(context, widget.api, conta: _c);
    if (salva == null || !mounted) return;
    // A resposta do PUT já vem com os pagamentos.
    _atualizar(salva);
  }

  Future<bool> _confirmar(String titulo, String texto, String acao) async =>
      await showDialog<bool>(
        context: context,
        builder: (_) => AlertDialog(
          title: Text(titulo),
          content: Text(texto),
          actions: [
            TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Voltar')),
            FilledButton(
              key: const Key('confirmarAcaoConta'),
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(acao),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _desfazer(PagamentoDaConta p) async {
    if (!await _confirmar(
      'Desfazer pagamento?',
      'O pagamento de ${dinheiro(p.valor)} em ${dataBr(p.pagoEm)} sai da conta e o saldo volta.',
      'Desfazer',
    )) {
      return;
    }
    await _rodar(() async => _atualizar(await widget.api.desfazerPagamento(_c.id, p.id)));
  }

  Future<void> _excluir() async {
    if (!await _confirmar('Excluir conta?', '"${_c.descricao}" sai da lista de contas a pagar.', 'Excluir')) return;
    await _rodar(() async {
      await widget.api.excluirConta(_c.id);
      if (mounted) Navigator.of(context).pop(true);
    });
  }

  Future<void> _rodar(Future<void> Function() acao) async {
    setState(() => _ocupado = true);
    try {
      await acao();
    } on ApiException catch (e) {
      if (mounted) setState(() => _erro = e.mensagem);
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cores = CoresGerentAll.of(context);
    final suave = TextStyle(color: cores.textoSuave, fontSize: 12.5);
    final pagamentos = _c.pagamentos ?? const <PagamentoDaConta>[];
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (saiu, _) {
        if (!saiu) Navigator.of(context).pop(_mudou);
      },
      child: MolduraDeDialogo(
        aoFechar: () => Navigator.of(context).pop(_mudou),
        titulo: _c.descricao,
        subtitulo: [
          ?_c.fornecedorNome,
          if (_c.notaNumero != null) 'NF-e ${_c.notaNumero}',
          if (_c.pedidoNumero != null) 'pedido nº ${_c.pedidoNumero}',
          if (_c.parcela != null) 'parcela ${_c.parcela}',
        ].join(' · '),
        largura: 600,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 24,
              runSpacing: 8,
              children: [
                DadoRotulado('Vencimento', dataBr(_c.vencimento)),
                DadoRotulado('Valor', dinheiro(_c.valor)),
                DadoRotulado('Pago', dinheiro(_c.totalPago)),
                DadoRotulado('Falta', dinheiro(_c.saldo), chave: 'saldoDetalhe'),
                if (_c.jurosPagos > 0) DadoRotulado('Juros e multa pagos', dinheiro(_c.jurosPagos)),
                DadoRotulado('Forma', _c.forma?.rotulo ?? '—'),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              rotuloDoVencimento(_c),
              style: TextStyle(color: corDoVencimento(context, _c), fontWeight: FontWeight.w700),
            ),
            if (_c.codigoPagamento case final codigo?) ...[
              const SizedBox(height: 12),
              _CodigoParaCopiar(forma: _c.forma, codigo: codigo),
            ],
            if (_c.observacao case final obs?) ...[const SizedBox(height: 10), Text(obs, style: suave)],
            const SizedBox(height: 16),
            Text('Pagamentos', style: const TextStyle(fontWeight: FontWeight.w800)),
            if (pagamentos.isEmpty) Text('Nenhum pagamento ainda.', style: suave),
            for (final p in pagamentos)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  p.ehDevolucao ? Icons.assignment_return_outlined : Icons.payments_outlined,
                  color: Paleta.destaque,
                ),
                title: Text('${dataBr(p.pagoEm)} · ${dinheiro(p.valor)} · ${p.forma.rotulo}'),
                subtitle: Text(
                  [
                    if (p.juros > 0) '+ ${dinheiro(p.juros)} de juros e multa',
                    if (p.ehDevolucao) 'Abatido pela devolução (sai cancelando a devolução)',
                    ?p.observacao,
                  ].join(' · '),
                ),
                trailing: p.ehDevolucao
                    ? null
                    : TextButton(
                        key: Key('desfazer-${p.id}'),
                        onPressed: _ocupado ? null : () => _desfazer(p),
                        child: const Text('Desfazer'),
                      ),
              ),
            _Erro(_erro),
            const SizedBox(height: 16),
            Row(
              children: [
                if (pagamentos.isEmpty)
                  TextButton.icon(
                    key: const Key('excluirConta'),
                    onPressed: _ocupado ? null : _excluir,
                    icon: Icon(Icons.delete_outline, size: 18, color: Theme.of(context).colorScheme.error),
                    label: Text('Excluir', style: TextStyle(color: Theme.of(context).colorScheme.error)),
                  ),
                const Spacer(),
                OutlinedButton(
                  key: const Key('alterarConta'),
                  onPressed: _ocupado ? null : _alterar,
                  child: const Text('Alterar'),
                ),
                const SizedBox(width: 10),
                if (_c.saldo > 0)
                  FilledButton(
                    key: const Key('pagarDetalhe'),
                    onPressed: _ocupado ? null : _pagar,
                    child: const Text('Pagar'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class DadoRotulado extends StatelessWidget {
  const DadoRotulado(this.titulo, this.valor, {super.key, this.chave});
  final String titulo;
  final String valor;
  final String? chave;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(titulo, style: TextStyle(color: CoresGerentAll.of(context).textoSuave, fontSize: 12)),
      Text(
        valor,
        key: chave == null ? null : Key(chave!),
        style: const TextStyle(fontWeight: FontWeight.w800),
      ),
    ],
  );
}
