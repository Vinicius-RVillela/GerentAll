import 'dart:async';

import 'package:flutter/material.dart';

import '../api/api_cliente.dart';
import '../modelos/fiscal.dart';
import '../modelos/produto.dart' show lerNumeroBr, numeroBr;
import '../modelos/fornecedor.dart';
import '../tema.dart';
import '../widgets/fundo.dart';
import 'tabela_fornecedor.dart';

/// Cadastro e edição de fornecedor, com a parte fiscal e um resumo ao
/// lado que a API recalcula a cada mudança. Devolve true se salvou.
class FornecedorFormulario extends StatefulWidget {
  const FornecedorFormulario({super.key, required this.api, this.fornecedor});

  final ApiCliente api;

  /// null = cadastro novo.
  final Fornecedor? fornecedor;

  static Future<bool> abrir(
    BuildContext context,
    ApiCliente api, [
    Fornecedor? fornecedor,
  ]) async =>
      await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => FornecedorFormulario(api: api, fornecedor: fornecedor),
      ) ??
      false;

  @override
  State<FornecedorFormulario> createState() => _FornecedorFormularioState();
}

class _FornecedorFormularioState extends State<FornecedorFormulario> {
  late TipoDeFornecedor _tipo;
  SituacaoCadastral? _situacao;
  DateTime? _consultadaEm;
  RegimeTributario? _regime;
  ContribuinteIcms? _contribuinte;
  String? _uf;
  late Fornecimento _fornecimento;
  bool _ibsCbsRegular = false;
  bool _retemIr = false, _retemCsrf = false, _retemInss = false;

  final _documento = TextEditingController();
  final _razao = TextEditingController();
  final _fantasia = TextEditingController();
  final _telefone = TextEditingController();
  final _email = TextEditingController();
  final _ie = TextEditingController();
  final _im = TextEditingController();
  final _municipio = TextEditingController();
  final _codigoMunicipio = TextEditingController();
  final _creditoIcms = TextEditingController();
  final _codigoServico = TextEditingController();
  final _aliquotaIss = TextEditingController();

  String? _atividade;
  bool _consultando = false;
  String? _mensagemConsulta;

  Timer? _esperaResumo;
  List<AvisoFiscal> _avisos = [];
  String? _erroResumo;
  bool _calculando = false;
  int _pedidoDoResumo = 0;

  bool _salvando = false;
  String? _erroSalvar;

  bool get _editando => widget.fornecedor != null;

  @override
  void initState() {
    super.initState();
    final f = widget.fornecedor;
    final d = f?.fiscal ?? const DadosFiscais();
    _tipo = f?.tipo ?? TipoDeFornecedor.empresa;
    _situacao = f?.situacao;
    _consultadaEm = f?.situacaoConsultadaEm;
    _regime = d.regime;
    _contribuinte = d.contribuinteIcms;
    _uf = d.uf;
    _fornecimento = d.fornecimento;
    _ibsCbsRegular = d.ibsCbsRegimeRegular;
    _retemIr = d.retemIr;
    _retemCsrf = d.retemCsrf;
    _retemInss = d.retemInss;
    _documento.text = f?.documentoFormatado ?? '';
    _razao.text = f?.razaoSocial ?? '';
    _fantasia.text = f?.nomeFantasia ?? '';
    _telefone.text = f?.telefone ?? '';
    _email.text = f?.email ?? '';
    _ie.text = d.inscricaoEstadual ?? '';
    _im.text = d.inscricaoMunicipal ?? '';
    _municipio.text = d.municipio ?? '';
    _codigoMunicipio.text = d.codigoMunicipio ?? '';
    _creditoIcms.text = _numero(d.aliquotaCreditoIcms);
    _codigoServico.text = d.codigoServico ?? '';
    _aliquotaIss.text = _numero(d.aliquotaIss);
    _calcularResumo();
  }

  @override
  void dispose() {
    _esperaResumo?.cancel();
    for (final c in [
      _documento,
      _razao,
      _fantasia,
      _telefone,
      _email,
      _ie,
      _im,
      _municipio,
      _codigoMunicipio,
      _creditoIcms,
      _codigoServico,
      _aliquotaIss,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  // ------------------------------------------------------------- dados

  // Alíquota tem até 4 casas (1,2500% de crédito do Simples).
  static String _numero(double? v) => v == null ? '' : numeroBr(v, casas: 4);

  static String? _texto(TextEditingController c) =>
      c.text.trim().isEmpty ? null : c.text.trim();

  // O que não se aplica ao tipo e ao regime nem vai para a API.
  bool get _simples => _regime == RegimeTributario.simplesNacional;
  bool get _mei => _tipo == TipoDeFornecedor.mei;
  bool get _pf => _tipo == TipoDeFornecedor.pessoaFisica;
  bool get _podeReterIrCsrf => !_mei && !_simples;

  DadosFiscais get _fiscal => DadosFiscais(
    regime: _pf ? null : (_mei ? RegimeTributario.mei : _regime),
    contribuinteIcms: _contribuinte,
    inscricaoEstadual: _contribuinte == ContribuinteIcms.isento
        ? null
        : _texto(_ie),
    inscricaoMunicipal: _texto(_im),
    uf: _uf,
    municipio: _texto(_municipio),
    codigoMunicipio: _texto(_codigoMunicipio),
    fornecimento: _fornecimento,
    aliquotaCreditoIcms: _fornecimento.vendeMercadorias && _simples
        ? lerNumeroBr(_creditoIcms.text)
        : null,
    ibsCbsRegimeRegular:
        _fornecimento.vendeMercadorias && _simples && _ibsCbsRegular,
    codigoServico: _fornecimento.prestaServicos ? _texto(_codigoServico) : null,
    aliquotaIss: _fornecimento.prestaServicos && !_mei
        ? lerNumeroBr(_aliquotaIss.text)
        : null,
    retemIr: _fornecimento.prestaServicos && _podeReterIrCsrf && _retemIr,
    retemCsrf:
        _fornecimento.prestaServicos && _podeReterIrCsrf && !_pf && _retemCsrf,
    retemInss: _fornecimento.prestaServicos && !_mei && _retemInss,
  );

  Map<String, Object?> get _pedido => {
    'tipo': _tipo.api,
    'documento': _documento.text.trim(),
    'razaoSocial': _razao.text.trim(),
    'nomeFantasia': _texto(_fantasia),
    'telefone': _texto(_telefone),
    'email': _texto(_email),
    'situacao': _pf ? null : _situacao?.api,
    'situacaoConsultadaEm': _pf || _situacao == null || _consultadaEm == null
        ? null
        : dataIso(_consultadaEm!),
    'fiscal': _fiscal.toJson(),
  };

  /// Qualquer mudança: redesenha e pede o resumo de novo, meio segundo depois.
  void _mudou([VoidCallback? mudanca]) {
    setState(() => mudanca?.call());
    _esperaResumo?.cancel();
    _esperaResumo = Timer(const Duration(milliseconds: 500), _calcularResumo);
  }

  Future<void> _calcularResumo() async {
    final numero = ++_pedidoDoResumo;
    setState(() => _calculando = true);
    try {
      final avisos = await widget.api.resumoFiscal(_pedido);
      if (!mounted || numero != _pedidoDoResumo) return;
      setState(() {
        _avisos = avisos;
        _erroResumo = null;
      });
    } on ApiException catch (e) {
      if (!mounted || numero != _pedidoDoResumo) return;
      setState(() => _erroResumo = e.mensagem);
    } finally {
      if (mounted && numero == _pedidoDoResumo) {
        setState(() => _calculando = false);
      }
    }
  }

  Future<void> _consultarReceita() async {
    setState(() {
      _consultando = true;
      _mensagemConsulta = null;
    });
    try {
      final r = await widget.api.consultarCnpj(_documento.text);
      if (!mounted) return;
      _mudou(() {
        _tipo = r.tipo;
        _razao.text = r.razaoSocial;
        if (_fantasia.text.trim().isEmpty) {
          _fantasia.text = r.nomeFantasia ?? '';
        }
        if (_telefone.text.trim().isEmpty) _telefone.text = r.telefone ?? '';
        if (_email.text.trim().isEmpty) _email.text = r.email ?? '';
        _situacao = r.situacao;
        _consultadaEm = r.consultadoEm;
        if (r.regime != null) _regime = r.regime;
        if (r.uf != null) _uf = r.uf;
        _municipio.text = r.municipio ?? _municipio.text;
        _codigoMunicipio.text = r.codigoMunicipio ?? _codigoMunicipio.text;
        _atividade = r.atividadePrincipal;
        _mensagemConsulta =
            'Preenchido com os dados da Receita. Confira o regime e a inscrição estadual: '
            'a Receita não informa a IE, e o regime de quem não é do Simples pode estar desatualizado.';
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _mensagemConsulta = e.mensagem);
    } finally {
      if (mounted) setState(() => _consultando = false);
    }
  }

  Future<void> _salvar() async {
    setState(() {
      _salvando = true;
      _erroSalvar = null;
    });
    try {
      if (_editando) {
        await widget.api.atualizarFornecedor(widget.fornecedor!.id, _pedido);
      } else {
        await widget.api.criarFornecedor(_pedido);
      }
      if (mounted) Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (mounted) setState(() => _erroSalvar = e.mensagem);
    } finally {
      if (mounted) setState(() => _salvando = false);
    }
  }

  Future<void> _ativarOuDesativar() async {
    final f = widget.fornecedor!;
    try {
      if (f.ativo) {
        await widget.api.desativarFornecedor(f.id);
      } else {
        await widget.api.ativarFornecedor(f.id);
      }
      if (mounted) Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (mounted) setState(() => _erroSalvar = e.mensagem);
    }
  }

  /// Pedido do titular para apagar os dados (LGPD). A API recusa se houver nota importada.
  Future<void> _apagar() async {
    final f = widget.fornecedor!;
    final confirmou = await showDialog<bool>(
      context: context,
      builder: (contexto) => AlertDialog(
        title: const Text('Apagar o fornecedor?'),
        content: Text(
          'Os dados de ${f.nomeFantasia ?? f.razaoSocial} saem do cadastro e não voltam. '
          'Use quando o próprio fornecedor pedir. Com nota importada não dá: aí, desative.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(contexto).pop(false), child: const Text('Cancelar')),
          FilledButton(
            key: const Key('confirmarApagar'),
            onPressed: () => Navigator.of(contexto).pop(true),
            child: const Text('Apagar'),
          ),
        ],
      ),
    );
    if (confirmou != true) return;
    try {
      await widget.api.apagarFornecedor(f.id);
      if (mounted) Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (mounted) setState(() => _erroSalvar = e.mensagem);
    }
  }

  // -------------------------------------------------------------- tela

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);
    final tamanho = MediaQuery.sizeOf(context);

    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.all(24),
      child: SizedBox(
        width: tamanho.width < 1240 ? tamanho.width - 48 : 1180,
        height: tamanho.height < 868 ? tamanho.height - 48 : 820,
        child: Painel(
          padding: const EdgeInsets.fromLTRB(26, 16, 16, 18),
          // Material transparente por cima do painel: sem ele, o efeito de
          // toque dos ListTile (retenções, IBS/CBS) ficaria escondido.
          child: Material(
            type: MaterialType.transparency,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        _editando ? 'Editar fornecedor' : 'Novo fornecedor',
                        style: tema.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    if ((widget.fornecedor?.codigo ?? 0) > 0)
                      Container(
                        key: const Key('codigoFornecedor'),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: Paleta.laranja.withValues(alpha: .15),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          'Código #${widget.fornecedor!.codigo}',
                          style: const TextStyle(
                            color: Paleta.laranja,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    IconButton(
                      tooltip: 'Fechar',
                      onPressed: () => Navigator.of(context).pop(false),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: LayoutBuilder(
                    builder: (_, c) {
                      final largo = c.maxWidth >= 900;
                      final formulario = _formulario(largo);
                      if (!largo) {
                        return ListView(
                          padding: const EdgeInsets.only(right: 10),
                          children: [
                            ...formulario,
                            const SizedBox(height: 16),
                            _ResumoFiscal(estado: this, rolavel: false),
                          ],
                        );
                      }
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(
                            child: ListView(
                              padding: const EdgeInsets.only(right: 18),
                              children: formulario,
                            ),
                          ),
                          SizedBox(
                            width: 380,
                            child: _ResumoFiscal(estado: this, rolavel: true),
                          ),
                        ],
                      );
                    },
                  ),
                ),
                if (_editando) ...[
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    key: const Key('tabelaFornecedor'),
                    onPressed: () => TabelaDoFornecedor.abrir(context, widget.api, widget.fornecedor!),
                    style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(44)),
                    icon: const Icon(Icons.table_chart_outlined, size: 18),
                    label: const Text('Tabela do fornecedor: produtos que ele vende'),
                  ),
                ],
                const SizedBox(height: 12),
                Row(
                  children: [
                    if (_editando)
                      TextButton.icon(
                        onPressed: _ativarOuDesativar,
                        icon: Icon(
                          widget.fornecedor!.ativo
                              ? Icons.block
                              : Icons.check_circle_outline,
                          size: 18,
                        ),
                        label: Text(
                          widget.fornecedor!.ativo ? 'Desativar' : 'Reativar',
                        ),
                      ),
                    if (_editando && widget.api.sessao?.ehAdministrador == true)
                      TextButton.icon(
                        key: const Key('apagarFornecedor'),
                        onPressed: _apagar,
                        icon: const Icon(Icons.delete_outline, size: 18),
                        label: const Text('Apagar'),
                      ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _erroSalvar == null
                          ? const SizedBox()
                          : Text(
                              _erroSalvar!,
                              key: const Key('erroSalvar'),
                              style: TextStyle(color: tema.colorScheme.error),
                            ),
                    ),
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(false),
                      child: const Text('Cancelar'),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.icon(
                      key: const Key('salvarFornecedor'),
                      onPressed: _salvando ? null : _salvar,
                      icon: _salvando
                          ? SizedBox.square(
                              dimension: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: cores.textoSuave,
                              ),
                            )
                          : const Icon(Icons.check, size: 18),
                      label: const Text('Salvar'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _formulario(bool largo) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);
    final suave = TextStyle(
      color: cores.textoSuave,
      fontSize: 12,
      height: 1.35,
    );

    Widget linha(List<Widget> campos) => largo
        ? Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < campos.length; i++) ...[
                if (i > 0) const SizedBox(width: 12),
                Expanded(child: campos[i]),
              ],
            ],
          )
        : Column(
            children: [
              for (var i = 0; i < campos.length; i++) ...[
                if (i > 0) const SizedBox(height: 12),
                campos[i],
              ],
            ],
          );

    TextField campo(
      TextEditingController c,
      String rotulo, {
      Key? key,
      String? dica,
      String? ajuda,
      bool ativo = true,
      TextInputType? teclado,
    }) => TextField(
      key: key,
      controller: c,
      enabled: ativo,
      keyboardType: teclado,
      onChanged: (_) => _mudou(),
      decoration: InputDecoration(
        labelText: rotulo,
        hintText: dica,
        helperText: ajuda,
        helperMaxLines: 2,
      ),
    );

    Widget lista<T>(
      String rotulo,
      T? valor,
      Map<T?, String> opcoes,
      ValueChanged<T?> mudar, {
      Key? key,
      bool ativo = true,
    }) =>
        // A chave muda com o valor para a lista mostrar o que a consulta preencher.
        KeyedSubtree(
          key: key,
          child: DropdownButtonFormField<T>(
            key: ValueKey(valor),
            initialValue: valor,
            isExpanded: true,
            decoration: InputDecoration(labelText: rotulo),
            items: [
              for (final o in opcoes.entries)
                DropdownMenuItem(value: o.key, child: Text(o.value)),
            ],
            onChanged: ativo ? (v) => _mudou(() => mudar(v)) : null,
          ),
        );

    return [
      // ------------------------------------------------ Identificação
      const _Secao(icone: Icons.badge_outlined, titulo: 'Identificação'),
      SegmentedButton<TipoDeFornecedor>(
        key: const Key('tipoFornecedor'),
        showSelectedIcon: false,
        segments: const [
          ButtonSegment(
            value: TipoDeFornecedor.empresa,
            label: Text('Empresa (CNPJ)'),
          ),
          ButtonSegment(value: TipoDeFornecedor.mei, label: Text('MEI')),
          ButtonSegment(
            value: TipoDeFornecedor.pessoaFisica,
            label: Text('Pessoa física (CPF)'),
          ),
        ],
        selected: {_tipo},
        onSelectionChanged: (s) => _mudou(() {
          _tipo = s.first;
          if (_tipo == TipoDeFornecedor.mei) _regime = RegimeTributario.mei;
          if (_tipo == TipoDeFornecedor.empresa &&
              _regime == RegimeTributario.mei) {
            _regime = null;
          }
          if (_pf) _regime = null;
        }),
      ),
      const SizedBox(height: 14),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: campo(
              _documento,
              _pf ? 'CPF' : 'CNPJ',
              key: const Key('documento'),
              dica: _pf ? '000.000.000-00' : '00.000.000/0000-00',
              ajuda: _pf
                  ? null
                  : 'Aceita o CNPJ novo com letras (ex.: 12.ABC.345/01DE-35).',
            ),
          ),
          if (!_pf) ...[
            const SizedBox(width: 12),
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: OutlinedButton.icon(
                key: const Key('consultarReceita'),
                onPressed: _consultando ? null : _consultarReceita,
                icon: _consultando
                    ? const SizedBox.square(
                        dimension: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.travel_explore, size: 18),
                label: const Text('Consultar na Receita'),
              ),
            ),
          ],
        ],
      ),
      if (_mensagemConsulta != null) ...[
        const SizedBox(height: 6),
        Text(_mensagemConsulta!, style: suave),
      ],
      const SizedBox(height: 12),
      linha([
        campo(
          _razao,
          _pf ? 'Nome completo' : 'Razão social',
          key: const Key('razaoSocial'),
        ),
        campo(_fantasia, 'Nome fantasia'),
      ]),
      const SizedBox(height: 12),
      linha([
        campo(_telefone, 'Telefone', teclado: TextInputType.phone),
        campo(_email, 'E-mail', teclado: TextInputType.emailAddress),
      ]),
      if (_atividade != null) ...[
        const SizedBox(height: 8),
        Text('Atividade principal (CNAE): $_atividade', style: suave),
      ],

      // ---------------------------------------- Situação na Receita
      if (!_pf) ...[
        const _Secao(
          icone: Icons.verified_outlined,
          titulo: 'Situação na Receita',
        ),
        linha([
          lista<SituacaoCadastral>(
            'Situação cadastral',
            _situacao,
            {
              null: 'Não conferida',
              for (final s in SituacaoCadastral.values) s: s.rotulo,
            },
            (v) {
              _situacao = v;
              _consultadaEm = null; // escolhida à mão, não veio da consulta
            },
            key: const Key('situacao'),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: Text(
              _situacao == null
                  ? 'Use "Consultar na Receita" para conferir.'
                  : _consultadaEm == null
                  ? 'Informada à mão.'
                  : 'Consultada em ${dataBr(_consultadaEm!)}.',
              style: suave,
            ),
          ),
        ]),
      ],

      // -------------------------------------------- Endereço fiscal
      const _Secao(icone: Icons.place_outlined, titulo: 'Endereço fiscal'),
      linha([
        lista<String>(
          'UF',
          _uf,
          {null: '—', for (final u in ufs) u: u},
          (v) => _uf = v,
          key: const Key('uf'),
        ),
        campo(_municipio, 'Município'),
        campo(
          _codigoMunicipio,
          'Código IBGE do município',
          ajuda: '7 números. A consulta na Receita preenche.',
          teclado: TextInputType.number,
        ),
      ]),

      // -------------------------------------------------- Tributação
      const _Secao(icone: Icons.account_balance_outlined, titulo: 'Tributação'),
      linha([
        if (_pf)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              'Pessoa física não tem regime tributário de empresa.',
              style: suave,
            ),
          )
        else
          lista<RegimeTributario>(
            'Regime tributário',
            _mei ? RegimeTributario.mei : _regime,
            _mei
                ? {RegimeTributario.mei: 'MEI'}
                : {
                    null: 'Não sei / não informado',
                    RegimeTributario.simplesNacional: 'Simples Nacional',
                    RegimeTributario.lucroPresumido: 'Lucro Presumido',
                    RegimeTributario.lucroReal: 'Lucro Real',
                  },
            (v) => _regime = v,
            key: const Key('regime'),
            ativo: !_mei,
          ),
        lista<ContribuinteIcms>(
          'Contribuinte de ICMS (indIEDest)',
          _contribuinte,
          {
            null: 'Não informado',
            for (final c in ContribuinteIcms.values) c: c.rotulo,
          },
          (v) => _contribuinte = v,
          key: const Key('contribuinte'),
        ),
      ]),
      const SizedBox(height: 12),
      linha([
        campo(
          _ie,
          'Inscrição estadual',
          key: const Key('ie'),
          ativo: _contribuinte != ContribuinteIcms.isento,
          ajuda: _contribuinte == ContribuinteIcms.contribuinte
              ? 'Obrigatória para contribuinte.'
              : null,
        ),
        campo(_im, 'Inscrição municipal', ajuda: 'De quem presta serviço.'),
      ]),

      // ------------------------------------------------ O que fornece
      const _Secao(
        icone: Icons.local_shipping_outlined,
        titulo: 'O que fornece',
      ),
      SegmentedButton<Fornecimento>(
        key: const Key('fornecimento'),
        showSelectedIcon: false,
        segments: [
          for (final f in Fornecimento.values)
            ButtonSegment(value: f, label: Text(f.rotulo)),
        ],
        selected: {_fornecimento},
        onSelectionChanged: (s) => _mudou(() => _fornecimento = s.first),
      ),

      if (_fornecimento.vendeMercadorias) ...[
        const _Secao(
          icone: Icons.inventory_2_outlined,
          titulo: 'Mercadorias (ICMS)',
        ),
        if (_simples) ...[
          linha([
            campo(
              _creditoIcms,
              'Crédito de ICMS informado na nota (%)',
              key: const Key('creditoIcms'),
              dica: 'ex.: 1,25',
              ajuda: 'O fornecedor do Simples informa quanto de crédito passa (LC 123, art. 23).',
              teclado: const TextInputType.numberWithOptions(decimal: true),
            ),
            const SizedBox(),
          ]),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _ibsCbsRegular,
            onChanged: (v) => _mudou(() => _ibsCbsRegular = v),
            title: const Text(
              'Recolhe IBS e CBS por fora do Simples (regime regular)',
            ),
            subtitle: Text(
              'Opção que vale a partir de 2027 e dá crédito integral a quem compra.',
              style: suave,
            ),
          ),
        ] else
          Text(
            _mei
                ? 'MEI não destaca ICMS e não transfere crédito.'
                : _pf
                ? 'Produtor rural pessoa física emite nota de produtor.'
                : 'No regime normal, o ICMS vem destacado em cada nota. Produtos com '
                      'substituição tributária (ST) são tratados no cadastro do produto.',
            style: suave,
          ),
      ],

      if (_fornecimento.prestaServicos) ...[
        const _Secao(
          icone: Icons.handyman_outlined,
          titulo: 'Serviços (ISS e retenções)',
        ),
        linha([
          campo(
            _codigoServico,
            'Item da lista da LC 116',
            key: const Key('codigoServico'),
            dica: 'ex.: 7.10',
            ajuda: 'Vem na nota de serviço. 7.10 limpeza, 14.01 manutenção, 17.05 mão de obra…',
          ),
          campo(
            _aliquotaIss,
            'Alíquota de ISS (%)',
            key: const Key('aliquotaIss'),
            ativo: !_mei,
            dica: '2 a 5',
            ajuda: _mei
                ? 'MEI paga ISS fixo no DAS.'
                : 'Do município onde o ISS é devido.',
            teclado: const TextInputType.numberWithOptions(decimal: true),
          ),
        ]),
        const SizedBox(height: 8),
        Text('Retenções federais na fonte', style: tema.textTheme.titleSmall),
        _Retencao(
          chave: 'retemIr',
          titulo: _pf
              ? 'IR (tabela progressiva)'
              : 'IR: 1,5% (ou 1% em limpeza e mão de obra)',
          marcado: _retemIr,
          ativo: _podeReterIrCsrf,
          porqueNao: _mei
              ? 'MEI não sofre retenção.'
              : 'Simples Nacional é dispensado (IN SRF 459/2004).',
          mudar: (v) => _mudou(() => _retemIr = v),
        ),
        _Retencao(
          chave: 'retemCsrf',
          titulo: 'PIS/Cofins/CSLL: 4,65%',
          marcado: _retemCsrf,
          ativo: _podeReterIrCsrf && !_pf,
          porqueNao: _pf
              ? 'Só vale entre empresas.'
              : _mei
              ? 'MEI não sofre retenção.'
              : 'Simples Nacional é dispensado (IN SRF 459/2004).',
          mudar: (v) => _mudou(() => _retemCsrf = v),
        ),
        _Retencao(
          chave: 'retemInss',
          titulo: 'INSS: 11% (cessão de mão de obra ou empreitada)',
          marcado: _retemInss,
          ativo: !_mei,
          porqueNao: 'MEI não sofre retenção.',
          mudar: (v) => _mudou(() => _retemInss = v),
        ),
      ],
      const SizedBox(height: 8),
    ];
  }
}

class _Secao extends StatelessWidget {
  const _Secao({required this.icone, required this.titulo});

  final IconData icone;
  final String titulo;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 22, bottom: 12),
    child: Row(
      children: [
        Icon(icone, size: 19, color: Paleta.laranja),
        const SizedBox(width: 8),
        Text(
          titulo,
          style: Theme.of(context).textTheme.titleMedium
              ?.copyWith(fontWeight: FontWeight.w800),
        ),
      ],
    ),
  );
}

class _Retencao extends StatelessWidget {
  const _Retencao({
    required this.chave,
    required this.titulo,
    required this.marcado,
    required this.ativo,
    required this.porqueNao,
    required this.mudar,
  });

  final String chave;
  final String titulo;
  final bool marcado;
  final bool ativo;
  final String porqueNao;
  final ValueChanged<bool> mudar;

  @override
  Widget build(BuildContext context) => CheckboxListTile(
    key: Key(chave),
    dense: true,
    contentPadding: EdgeInsets.zero,
    controlAffinity: ListTileControlAffinity.leading,
    value: ativo && marcado,
    onChanged: ativo ? (v) => mudar(v ?? false) : null,
    title: Text(titulo),
    subtitle: ativo ? null : Text(porqueNao),
  );
}

/// A coluna da direita: o que a API diz sobre o cadastro como está agora.
class _ResumoFiscal extends StatelessWidget {
  const _ResumoFiscal({required this.estado, required this.rolavel});

  final _FornecedorFormularioState estado;

  /// Ao lado do formulário, rola sozinho; embaixo dele, rola junto.
  final bool rolavel;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);
    final avisos = estado._avisos;

    final porTema = <String, List<AvisoFiscal>>{};
    for (final a in avisos) {
      porTema.putIfAbsent(a.tema, () => []).add(a);
    }

    final itens = [
      for (final grupo in porTema.entries) ...[
        Padding(
          padding: const EdgeInsets.only(top: 6, bottom: 4),
          child: Text(
            grupo.key.toUpperCase(),
            style: TextStyle(
              color: cores.textoSuave,
              fontSize: 11,
              fontWeight: FontWeight.w800,
              letterSpacing: .8,
            ),
          ),
        ),
        for (final a in grupo.value) _ItemDoResumo(aviso: a),
      ],
    ];

    return Cartao(
      child: Column(
        mainAxisSize: rolavel ? MainAxisSize.max : MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(
                Icons.receipt_long_outlined,
                size: 20,
                color: Paleta.laranja,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Resumo fiscal',
                  style: tema.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              if (estado._calculando)
                const SizedBox.square(
                  dimension: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Atualiza enquanto você preenche.',
            style: TextStyle(color: cores.textoSuave, fontSize: 12),
          ),
          const SizedBox(height: 10),
          if (estado._erroResumo != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(
                'Corrija: ${estado._erroResumo}',
                key: const Key('erroResumo'),
                style: TextStyle(color: tema.colorScheme.error),
              ),
            ),
          if (rolavel) Expanded(child: ListView(children: itens)) else ...itens,
          const SizedBox(height: 8),
          Text(
            'Orientação automática pela LC 116/2003, LC 123/2006 e LC 214/2025. '
            'Confirme os casos especiais com o seu contador.',
            style: TextStyle(
              color: cores.textoSuave,
              fontSize: 11,
              height: 1.35,
            ),
          ),
        ],
      ),
    );
  }
}

class _ItemDoResumo extends StatelessWidget {
  const _ItemDoResumo({required this.aviso});

  final AvisoFiscal aviso;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);
    final (icone, cor) = switch (aviso.nivel) {
      NivelDoAviso.alerta => (Icons.report_outlined, tema.colorScheme.error),
      NivelDoAviso.atencao => (Icons.error_outline, Paleta.laranja),
      NivelDoAviso.info => (Icons.check_circle_outline, Paleta.lavanda),
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(icone, size: 18, color: cor),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  aviso.titulo,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 2),
                Text(
                  aviso.texto,
                  style: TextStyle(
                    color: cores.textoSuave,
                    fontSize: 12.5,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
