import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/api_cliente.dart';
import '../modelos/cliente.dart';
import '../modelos/fiscal.dart';
import '../modelos/produto.dart' show lerNumeroBr, numeroBr;
import '../tema.dart';
import '../widgets/fundo.dart';

/// Cadastro e edição de cliente (só Gerente e Admin). No cadastro novo a
/// API sorteia o código de 4 letras/números, que aparece no fim para
/// anotar ou copiar. Devolve true se salvou ou apagou.
class ClienteFormulario extends StatefulWidget {
  const ClienteFormulario({super.key, required this.api, this.cliente});

  final ApiCliente api;

  /// null = cadastro novo.
  final Cliente? cliente;

  static Future<bool> abrir(BuildContext context, ApiCliente api, [Cliente? cliente]) async =>
      await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => ClienteFormulario(api: api, cliente: cliente),
      ) ??
      false;

  @override
  State<ClienteFormulario> createState() => _ClienteFormularioState();
}

/// Descontos de um toque; null é "Outro" (digitado).
const _descontosProntos = <double>[0, 10, 15, 20];

class _ClienteFormularioState extends State<ClienteFormulario> {
  final _nome = TextEditingController();
  final _cpf = TextEditingController();
  final _cep = TextEditingController();
  final _logradouro = TextEditingController();
  final _numero = TextEditingController();
  final _complemento = TextEditingController();
  final _bairro = TextEditingController();
  final _municipio = TextEditingController();
  final _motivo = TextEditingController();
  final _outroDesconto = TextEditingController();
  final _limite = TextEditingController(text: '0,00');
  final _prazo = TextEditingController(text: '30');
  String? _uf;
  bool _bloqueado = false;
  bool _fiado = false;

  /// Um dos [_descontosProntos], ou null para "Outro".
  double? _desconto = 0;

  bool _salvando = false;
  String? _erro;

  /// Depois de cadastrar: o cliente com o código sorteado.
  Cliente? _criado;

  bool get _editando => widget.cliente != null;

  @override
  void initState() {
    super.initState();
    final c = widget.cliente;
    if (c == null) return;
    _nome.text = c.nome;
    _cpf.text = c.cpf ?? '';
    final e = c.endereco;
    if (e != null) {
      _cep.text = e.cepFormatado;
      _logradouro.text = e.logradouro;
      _numero.text = e.numero;
      _complemento.text = e.complemento ?? '';
      _bairro.text = e.bairro;
      _municipio.text = e.municipio;
      _uf = e.uf;
    }
    _bloqueado = c.bloqueado;
    _fiado = c.fiadoLiberado;
    _limite.text = numeroBr(c.limiteDeCredito, fixo: true);
    _prazo.text = '${c.prazoDias}';
    _motivo.text = c.motivoBloqueio ?? '';
    if (_descontosProntos.contains(c.descontoPercentual)) {
      _desconto = c.descontoPercentual;
    } else {
      _desconto = null;
      _outroDesconto.text = numeroBr(c.descontoPercentual);
    }
  }

  @override
  void dispose() {
    for (final c in [
      _nome, _cpf, _cep, _logradouro, _numero, _complemento, _bairro, _municipio, _motivo, _outroDesconto, _limite, _prazo, //
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  /// O que vai para a API, ou a mensagem do primeiro problema.
  ({Map<String, Object?>? dados, String? erro}) _montar() {
    String? vazio(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();
    // Diz de uma vez tudo o que falta, em vez de um erro por tentativa.
    final cep = _cep.text.replaceAll(RegExp(r'\D'), '');
    final faltam = [
      if (vazio(_nome) == null) 'o nome',
      if (cep.isEmpty) 'o CEP',
      if (vazio(_logradouro) == null) 'a rua',
      if (vazio(_numero) == null) 'o número (sem número, use S/N)',
      if (vazio(_bairro) == null) 'o bairro',
      if (vazio(_municipio) == null) 'a cidade',
      if (_uf == null) 'a UF',
    ];
    if (faltam.isNotEmpty) return (dados: null, erro: 'Falta preencher: ${faltam.join(', ')}.');
    if (cep.length != 8) return (dados: null, erro: 'O CEP precisa ter 8 números.');
    if (_bloqueado && vazio(_motivo) == null) return (dados: null, erro: 'Diga o motivo do bloqueio.');
    final desconto = _desconto ?? lerNumeroBr(_outroDesconto.text.trim().replaceAll('%', ''));
    if (desconto == null || desconto < 0 || desconto >= 100 || (_desconto == null && desconto == 0)) {
      return (dados: null, erro: 'O desconto personalizado vai de 0,01% a 99,99%.');
    }
    final limite = lerNumeroBr(_limite.text.trim());
    final prazo = int.tryParse(_prazo.text.trim());
    if (_fiado && (limite == null || limite < 0)) {
      return (dados: null, erro: 'Digite o limite de crédito do fiado (pode ser zero).');
    }
    if (_fiado && (prazo == null || prazo < 1 || prazo > 120)) {
      return (dados: null, erro: 'O prazo do fiado vai de 1 a 120 dias.');
    }
    return (
      dados: {
        // Só manda o fiado quando ele está (ou estava) ligado: quem não usa fiado não muda o que já é.
        if (_fiado || widget.cliente?.fiadoLiberado == true) ...{
          'fiadoLiberado': _fiado,
          if (limite != null && limite >= 0) 'limiteDeCredito': limite,
          if (prazo != null && prazo >= 1 && prazo <= 120) 'prazoDias': prazo,
        },
        'nome': vazio(_nome),
        'cpf': vazio(_cpf),
        'endereco': EnderecoDoCliente(
          cep: cep,
          logradouro: vazio(_logradouro)!,
          numero: vazio(_numero)!,
          complemento: vazio(_complemento),
          bairro: vazio(_bairro)!,
          municipio: vazio(_municipio)!,
          uf: _uf!,
        ).toJson(),
        'bloqueado': _bloqueado,
        'motivoBloqueio': _bloqueado ? vazio(_motivo) : null,
        'descontoPercentual': desconto,
      },
      erro: null,
    );
  }

  Future<void> _salvar() async {
    final montado = _montar();
    if (montado.erro != null) {
      setState(() => _erro = montado.erro);
      return;
    }
    setState(() {
      _salvando = true;
      _erro = null;
    });
    try {
      if (_editando) {
        await widget.api.atualizarCliente(widget.cliente!.id, montado.dados!);
        if (mounted) Navigator.of(context).pop(true);
      } else {
        final criado = await widget.api.criarCliente(montado.dados!);
        if (mounted) setState(() => _criado = criado);
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _erro = e.mensagem);
    } finally {
      if (mounted) setState(() => _salvando = false);
    }
  }

  Future<void> _apagar() async {
    final c = widget.cliente!;
    final confirmou = await showDialog<bool>(
      context: context,
      builder: (contexto) => AlertDialog(
        title: const Text('Apagar o cliente?'),
        content: Text(
          'Os dados de ${c.nome} saem do cadastro e não voltam, e o código ${c.codigo} deixa de valer. '
          'Use quando o próprio cliente pedir.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(contexto).pop(false), child: const Text('Cancelar')),
          FilledButton(
            key: const Key('confirmarApagarCliente'),
            onPressed: () => Navigator.of(contexto).pop(true),
            child: const Text('Apagar'),
          ),
        ],
      ),
    );
    if (confirmou != true) return;
    try {
      await widget.api.apagarCliente(c.id);
      if (mounted) Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (mounted) setState(() => _erro = e.mensagem);
    }
  }

  @override
  Widget build(BuildContext context) {
    final altura = MediaQuery.sizeOf(context).height * .92;
    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 720, maxHeight: altura),
        child: Painel(
          padding: const EdgeInsets.fromLTRB(26, 16, 16, 20),
          child: Material(
            type: MaterialType.transparency,
            child: _criado == null ? _formulario(context) : _CodigoCriado(cliente: _criado!),
          ),
        ),
      ),
    );
  }

  Widget _formulario(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);
    final c = widget.cliente;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                _editando ? 'Editar cliente' : 'Novo cliente',
                style: tema.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
              ),
            ),
            if (c != null) ...[_ChipDoCodigo(codigo: c.codigo), const SizedBox(width: 6)],
            IconButton(
              tooltip: 'Fechar',
              onPressed: _salvando ? null : () => Navigator.of(context).pop(false),
              icon: const Icon(Icons.close),
            ),
          ],
        ),
        if (!_editando)
          Text(
            'Ao salvar, o sistema cria um código de 4 letras/números para achar o cliente no caixa.',
            style: TextStyle(color: cores.textoSuave),
          ),
        const SizedBox(height: 14),
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.only(right: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: _Campo(
                        chave: 'nomeCliente',
                        controller: _nome,
                        rotulo: 'Nome completo',
                        maximo: 150,
                        autofocus: !_editando,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 2,
                      child: _Campo(
                        chave: 'cpfCliente',
                        controller: _cpf,
                        rotulo: 'CPF (opcional)',
                        dica: '000.000.000-00',
                        ajuda: 'Evita cadastro repetido',
                        teclado: TextInputType.number,
                        filtros: [FilteringTextInputFormatter.allow(RegExp(r'[\d.\-\s]'))],
                        maximo: 14,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                _Secao('Endereço (todos os campos, menos o complemento, são obrigatórios)'),
                Row(
                  children: [
                    SizedBox(
                      width: 150,
                      child: _Campo(
                        chave: 'cepCliente',
                        controller: _cep,
                        rotulo: 'CEP',
                        dica: '00000-000',
                        teclado: TextInputType.number,
                        filtros: [FilteringTextInputFormatter.allow(RegExp(r'[\d\-]'))],
                        maximo: 9,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _Campo(chave: 'logradouroCliente', controller: _logradouro, rotulo: 'Rua, avenida…', maximo: 150),
                    ),
                    const SizedBox(width: 12),
                    SizedBox(
                      width: 110,
                      child: _Campo(chave: 'numeroCliente', controller: _numero, rotulo: 'Número', dica: 'S/N', maximo: 10),
                    ),
                  ],
                ),
                Row(
                  children: [
                    Expanded(
                      child: _Campo(
                        chave: 'complementoCliente',
                        controller: _complemento,
                        rotulo: 'Complemento (opcional)',
                        dica: 'Apto, bloco, fundos…',
                        maximo: 60,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(child: _Campo(chave: 'bairroCliente', controller: _bairro, rotulo: 'Bairro', maximo: 80)),
                  ],
                ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: _Campo(chave: 'municipioCliente', controller: _municipio, rotulo: 'Cidade', maximo: 60)),
                    const SizedBox(width: 12),
                    SizedBox(
                      width: 110,
                      child: DropdownButtonFormField<String>(
                        key: const Key('ufCliente'),
                        initialValue: _uf,
                        decoration: const InputDecoration(labelText: 'UF', counterText: ''),
                        items: [for (final u in ufs) DropdownMenuItem(value: u, child: Text(u))],
                        onChanged: _salvando ? null : (u) => setState(() => _uf = u),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                _Secao('Situação'),
                SwitchListTile(
                  key: const Key('bloqueadoCliente'),
                  contentPadding: EdgeInsets.zero,
                  value: _bloqueado,
                  onChanged: _salvando ? null : (v) => setState(() => _bloqueado = v),
                  title: const Text('Bloqueado por motivo financeiro'),
                  subtitle: Text(
                    _bloqueado ? 'O caixa vai avisar que este cliente está bloqueado.' : 'Liberado para comprar.',
                    style: TextStyle(color: cores.textoSuave),
                  ),
                ),
                if (_bloqueado)
                  _Campo(
                    chave: 'motivoBloqueio',
                    controller: _motivo,
                    rotulo: 'Motivo do bloqueio',
                    dica: 'Ex.: conta em aberto desde outubro',
                    maximo: 200,
                  ),
                const SizedBox(height: 12),
                _Secao('Fiado'),
                SwitchListTile(
                  key: const Key('fiadoLiberadoCliente'),
                  contentPadding: EdgeInsets.zero,
                  value: _fiado,
                  onChanged: _salvando ? null : (v) => setState(() => _fiado = v),
                  title: const Text('Pode comprar no fiado'),
                  subtitle: Text(
                    widget.cliente?.fiadoSuspenso == true
                        ? 'Suspenso: há conta vencida além da tolerância.'
                        : 'Compra a prazo até o limite abaixo.',
                    style: TextStyle(color: cores.textoSuave),
                  ),
                ),
                if (_fiado)
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          key: const Key('limiteDeCredito'),
                          controller: _limite,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[\d,.]'))],
                          decoration: const InputDecoration(isDense: true, labelText: 'Limite de crédito', prefixText: 'R\$ '),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          key: const Key('prazoDoFiado'),
                          controller: _prazo,
                          keyboardType: TextInputType.number,
                          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                          decoration: const InputDecoration(isDense: true, labelText: 'Prazo', suffixText: 'dias'),
                        ),
                      ),
                    ],
                  ),
                const SizedBox(height: 12),
                _Secao('Desconto nas compras'),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    for (final d in [..._descontosProntos, null])
                      ChoiceChip(
                        key: Key('desconto-${d?.toInt() ?? 'outro'}'),
                        label: Text(d == null ? 'Outro' : (d == 0 ? 'Sem desconto' : '${d.toInt()}%')),
                        selected: _desconto == d,
                        onSelected: _salvando ? null : (_) => setState(() => _desconto = d),
                      ),
                    if (_desconto == null)
                      SizedBox(
                        width: 120,
                        child: TextField(
                          key: const Key('outroDesconto'),
                          controller: _outroDesconto,
                          autofocus: true,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[\d,.]'))],
                          decoration: const InputDecoration(isDense: true, labelText: 'Desconto', suffixText: '%'),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
        if (_erro != null)
          Padding(
            padding: const EdgeInsets.only(top: 12, right: 10),
            child: Semantics(
              liveRegion: true,
              child: Text(_erro!, key: const Key('erroCliente'), style: TextStyle(color: tema.colorScheme.error)),
            ),
          ),
        const SizedBox(height: 14),
        Padding(
          padding: const EdgeInsets.only(right: 10),
          child: Row(
            children: [
              if (_editando)
                TextButton.icon(
                  key: const Key('apagarCliente'),
                  onPressed: _salvando ? null : _apagar,
                  style: TextButton.styleFrom(foregroundColor: tema.colorScheme.error),
                  icon: const Icon(Icons.delete_outline, size: 18),
                  label: const Text('Apagar'),
                ),
              const Spacer(),
              TextButton(
                onPressed: _salvando ? null : () => Navigator.of(context).pop(false),
                child: const Text('Cancelar'),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                key: const Key('salvarCliente'),
                onPressed: _salvando ? null : _salvar,
                icon: const Icon(Icons.check, size: 18),
                label: Text(_salvando ? 'Salvando…' : 'Salvar'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Depois do cadastro: o código sorteado, grande, com botão de copiar.
class _CodigoCriado extends StatelessWidget {
  const _CodigoCriado({required this.cliente});

  final Cliente cliente;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);
    return Padding(
      padding: const EdgeInsets.only(right: 10, top: 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.check_circle_outline, size: 44, color: Paleta.destaque),
          const SizedBox(height: 8),
          Text('Cliente cadastrado: ${cliente.nome}', style: tema.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          Text('Código do cliente, para achar no caixa:', style: TextStyle(color: cores.textoSuave)),
          const SizedBox(height: 12),
          SelectableText(
            cliente.codigo,
            key: const Key('codigoCriado'),
            style: tema.textTheme.displaySmall?.copyWith(
              fontWeight: FontWeight.w900,
              letterSpacing: 8,
              color: Paleta.destaque,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              OutlinedButton.icon(
                key: const Key('copiarCodigo'),
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: cliente.codigo));
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('Código ${cliente.codigo} copiado.')),
                    );
                  }
                },
                icon: const Icon(Icons.copy, size: 18),
                label: const Text('Copiar código'),
              ),
              const SizedBox(width: 12),
              FilledButton(
                key: const Key('fecharCodigo'),
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text('Pronto'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// O código do cliente no cabeçalho da edição, com dica para copiar.
class _ChipDoCodigo extends StatelessWidget {
  const _ChipDoCodigo({required this.codigo});

  final String codigo;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: 'Copiar o código',
    child: ActionChip(
      key: const Key('chipCodigo'),
      avatar: const Icon(Icons.copy, size: 16),
      label: Text(codigo, style: const TextStyle(fontWeight: FontWeight.w900, letterSpacing: 2)),
      onPressed: () async {
        await Clipboard.setData(ClipboardData(text: codigo));
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Código $codigo copiado.')));
        }
      },
    ),
  );
}

class _Secao extends StatelessWidget {
  const _Secao(this.titulo);

  final String titulo;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Text(
      titulo.toUpperCase(),
      style: TextStyle(
        color: CoresGerentAll.of(context).textoSuave,
        fontWeight: FontWeight.w800,
        fontSize: 12,
        letterSpacing: .8,
      ),
    ),
  );
}

class _Campo extends StatelessWidget {
  const _Campo({
    required this.chave,
    required this.controller,
    required this.rotulo,
    this.dica,
    this.ajuda,
    this.teclado,
    this.filtros,
    this.maximo,
    this.autofocus = false,
  });

  final String chave;
  final TextEditingController controller;
  final String rotulo;
  final String? dica;
  final String? ajuda;
  final TextInputType? teclado;
  final List<TextInputFormatter>? filtros;
  final int? maximo;
  final bool autofocus;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: TextField(
      key: Key(chave),
      controller: controller,
      autofocus: autofocus,
      keyboardType: teclado,
      inputFormatters: filtros,
      maxLength: maximo,
      decoration: InputDecoration(labelText: rotulo, hintText: dica, helperText: ajuda, counterText: ''),
    ),
  );
}
