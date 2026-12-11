import 'package:flutter/material.dart';

import '../api/api_cliente.dart';
import '../modelos/fiscal.dart';
import '../modelos/produto.dart';
import '../tema.dart';
import '../widgets/fundo.dart';

/// Edita nome, CNPJ, inscrição estadual, endereço, regime, NFC-e e despesas da loja.
/// Devolve a loja salva, ou null se fechou sem salvar.
class LojaDialogo extends StatefulWidget {
  const LojaDialogo({super.key, required this.api, this.loja});

  final ApiCliente api;
  final Loja? loja;

  @override
  State<LojaDialogo> createState() => _LojaDialogoState();
}

class _LojaDialogoState extends State<LojaDialogo> {
  late final _nome = TextEditingController(text: widget.loja?.nome ?? '');
  late final _cnpj = TextEditingController(text: widget.loja?.cnpj ?? '');
  late final _municipio = TextEditingController(
    text: widget.loja?.municipio ?? '',
  );
  late final _codigo = TextEditingController(
    text: widget.loja?.codigoMunicipio ?? '',
  );
  late String? _uf = widget.loja?.uf;
  late RegimeTributario? _regime = widget.loja?.regime;
  late final _imposto = TextEditingController(text: _pct(widget.loja?.impostoVendaPercentual));
  late final _cartao = TextEditingController(text: _pct(widget.loja?.taxaCartaoPercentual));
  late final _fixas = TextEditingController(text: _pct(widget.loja?.despesasFixasPercentual));
  late final _diasValidade = TextEditingController(text: '${widget.loja?.diasAlertaValidade ?? 7}');
  late final _ie = TextEditingController(text: widget.loja?.inscricaoEstadual ?? '');
  late final _cep = TextEditingController(text: widget.loja?.cep ?? '');
  late final _logradouro = TextEditingController(text: widget.loja?.logradouro ?? '');
  late final _numero = TextEditingController(text: widget.loja?.numero ?? '');
  late final _complemento = TextEditingController(text: widget.loja?.complemento ?? '');
  late final _bairro = TextEditingController(text: widget.loja?.bairro ?? '');
  late final _serie = TextEditingController(text: '${widget.loja?.serieNfce ?? 1}');
  late final _cscId = TextEditingController(text: widget.loja?.cscId ?? '');
  // O CSC guardado nunca vem da API: o campo começa vazio e vazio mantém o que está lá.
  final _csc = TextEditingController();
  late AmbienteDaNfce _ambiente = widget.loja?.ambienteNfce ?? AmbienteDaNfce.homologacao;
  bool _verCsc = false;

  static String _pct(double? v) => v == null || v == 0 ? '' : numeroBr(v);
  String? _erro;
  bool _salvando = false;

  @override
  void dispose() {
    for (final c in [
      _nome, _cnpj, _municipio, _codigo, _imposto, _cartao, _fixas, _diasValidade, //
      _ie, _cep, _logradouro, _numero, _complemento, _bairro, _serie, _cscId, _csc,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  static String? _texto(TextEditingController c) =>
      c.text.trim().isEmpty ? null : c.text.trim();

  Future<void> _salvar() async {
    final dias = int.tryParse(_diasValidade.text.trim());
    final serie = int.tryParse(_serie.text.trim());
    if (dias == null || serie == null) {
      setState(() => _erro = dias == null
          ? 'O aviso de validade é um número de dias (1 a 365).'
          : 'A série da NFC-e é um número (normalmente 1).');
      return;
    }
    setState(() {
      _salvando = true;
      _erro = null;
    });
    try {
      final salva = await widget.api.salvarLoja(
        Loja(
          nome: _nome.text.trim(),
          cnpj: _texto(_cnpj)?.replaceAll(RegExp(r'[./\-\s]'), ''),
          uf: _uf,
          municipio: _texto(_municipio),
          codigoMunicipio: _texto(_codigo),
          regime: _regime,
          impostoVendaPercentual: lerNumeroBr(_imposto.text) ?? 0,
          taxaCartaoPercentual: lerNumeroBr(_cartao.text) ?? 0,
          despesasFixasPercentual: lerNumeroBr(_fixas.text) ?? 0,
          diasAlertaValidade: dias,
          inscricaoEstadual: _texto(_ie),
          cep: _texto(_cep),
          logradouro: _texto(_logradouro),
          numero: _texto(_numero),
          complemento: _texto(_complemento),
          bairro: _texto(_bairro),
          ambienteNfce: _ambiente,
          serieNfce: serie,
          cscId: _texto(_cscId),
          csc: _texto(_csc),
        ),
      );
      if (mounted) Navigator.of(context).pop(salva);
    } on ApiException catch (e) {
      if (mounted) setState(() => _erro = e.mensagem);
    } finally {
      if (mounted) setState(() => _salvando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);

    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      child: SizedBox(
        width: 600,
        child: Painel(
          padding: const EdgeInsets.fromLTRB(28, 18, 18, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Dados da loja',
                      style: tema.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Fechar',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(right: 10, bottom: 14),
                child: Text(
                  'A UF, o município e o regime da loja definem, no cadastro de fornecedores, '
                  'se a compra é interna ou interestadual, onde o ISS é devido e se há crédito de ICMS.',
                  style: TextStyle(color: cores.textoSuave, height: 1.35),
                ),
              ),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.only(right: 10),
                  child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      key: const Key('nomeLoja'),
                      controller: _nome,
                      decoration: const InputDecoration(
                        labelText: 'Nome da loja',
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: TextField(
                            key: const Key('cnpjLoja'),
                            controller: _cnpj,
                            decoration: const InputDecoration(labelText: 'CNPJ da loja'),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextField(
                            key: const Key('ieLoja'),
                            controller: _ie,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(labelText: 'Inscrição estadual'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        SizedBox(
                          width: 100,
                          child: DropdownButtonFormField<String>(
                            key: const Key('ufLoja'),
                            initialValue: _uf,
                            decoration: const InputDecoration(labelText: 'UF'),
                            items: [
                              const DropdownMenuItem(
                                value: null,
                                child: Text('—'),
                              ),
                              for (final u in ufs)
                                DropdownMenuItem(value: u, child: Text(u)),
                            ],
                            onChanged: (v) => setState(() => _uf = v),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextField(
                            key: const Key('municipioLoja'),
                            controller: _municipio,
                            decoration: const InputDecoration(
                              labelText: 'Município',
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _codigo,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Código IBGE do município',
                        helperText: '7 números. Ex.: Belo Horizonte é 3106200.',
                      ),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<RegimeTributario>(
                      key: const Key('regimeLoja'),
                      initialValue: _regime,
                      decoration: const InputDecoration(
                        labelText: 'Regime tributário da loja',
                      ),
                      items: [
                        const DropdownMenuItem(
                          value: null,
                          child: Text('Não informado'),
                        ),
                        for (final r in RegimeTributario.values)
                          DropdownMenuItem(value: r, child: Text(r.rotulo)),
                      ],
                      onChanged: (v) => setState(() => _regime = v),
                    ),
                    const SizedBox(height: 16),
                    _titulo(tema, 'Endereço (vai na NFC-e)'),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(width: 130, child: _campo(_cep, 'CEP', 'cepLoja', numerico: true)),
                        const SizedBox(width: 12),
                        Expanded(child: _campo(_logradouro, 'Rua (logradouro)', 'logradouroLoja')),
                        const SizedBox(width: 12),
                        SizedBox(width: 90, child: _campo(_numero, 'Número', 'numeroLoja')),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: _campo(_bairro, 'Bairro', 'bairroLoja')),
                        const SizedBox(width: 12),
                        Expanded(child: _campo(_complemento, 'Complemento (opcional)', 'complementoLoja')),
                      ],
                    ),
                    const SizedBox(height: 16),
                    _titulo(tema, 'Nota fiscal do consumidor (NFC-e)'),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<AmbienteDaNfce>(
                            key: const Key('ambienteNfce'),
                            initialValue: _ambiente,
                            isExpanded: true,
                            decoration: const InputDecoration(labelText: 'Ambiente'),
                            items: [
                              for (final a in AmbienteDaNfce.values) DropdownMenuItem(value: a, child: Text(a.rotulo)),
                            ],
                            onChanged: (v) => setState(() => _ambiente = v ?? _ambiente),
                          ),
                        ),
                        const SizedBox(width: 12),
                        SizedBox(width: 110, child: _campo(_serie, 'Série', 'serieNfce', numerico: true)),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: 150,
                          child: _campo(_cscId, 'ID do CSC', 'cscIdLoja', numerico: true, ajuda: 'Ex.: 000001'),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextField(
                            key: const Key('cscLoja'),
                            controller: _csc,
                            obscureText: !_verCsc,
                            autocorrect: false,
                            enableSuggestions: false,
                            decoration: InputDecoration(
                              labelText: 'CSC (código de segurança)',
                              helperText: widget.loja?.cscConfigurado == true
                                  ? 'Já guardado. Deixe vazio para manter.'
                                  : 'A SEFAZ dá no credenciamento da NFC-e.',
                              suffixIcon: IconButton(
                                tooltip: _verCsc ? 'Esconder' : 'Mostrar',
                                onPressed: () => setState(() => _verCsc = !_verCsc),
                                icon: Icon(_verCsc ? Icons.visibility_off_outlined : Icons.visibility_outlined),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    _titulo(tema, 'Estoque'),
                    SizedBox(
                      width: 220,
                      child: _campo(_diasValidade, 'Aviso de validade', 'diasValidadeLoja',
                          numerico: true, sufixo: 'dias', ajuda: 'Lote que vence antes disso entra no alerta.'),
                    ),
                    const SizedBox(height: 16),
                    Text('O que sai de cada venda',
                        style: tema.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
                    const SizedBox(height: 8),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: _porcento(_imposto, 'Imposto', 'impostoLoja', 'No Simples, a alíquota efetiva do DAS.')),
                        const SizedBox(width: 10),
                        Expanded(child: _porcento(_cartao, 'Taxa de cartão', 'cartaoLoja', 'Média das maquininhas.')),
                        const SizedBox(width: 10),
                        Expanded(child: _porcento(_fixas, 'Despesas fixas', 'fixasLoja', 'Aluguel, salários, luz ÷ faturamento.')),
                      ],
                    ),
                  ],
                ),
                ),
              ),
              // Erro e Salvar ficam fora da rolagem: sempre à vista.
              Padding(
                padding: const EdgeInsets.only(right: 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_erro != null) ...[
                      const SizedBox(height: 10),
                      Text(
                        _erro!,
                        style: TextStyle(color: tema.colorScheme.error),
                      ),
                    ],
                    const SizedBox(height: 16),
                    FilledButton(
                      key: const Key('salvarLoja'),
                      onPressed: _salvando ? null : _salvar,
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(46),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      child: const Text('Salvar'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _titulo(ThemeData tema, String texto) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(texto, style: tema.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
      );

  Widget _campo(TextEditingController c, String rotulo, String chave,
          {bool numerico = false, String? ajuda, String? sufixo}) =>
      TextField(
        key: Key(chave),
        controller: c,
        keyboardType: numerico ? TextInputType.number : TextInputType.text,
        decoration: InputDecoration(labelText: rotulo, helperText: ajuda, suffixText: sufixo, helperMaxLines: 2),
      );

  Widget _porcento(TextEditingController c, String rotulo, String chave, String ajuda) => TextField(
        key: Key(chave),
        controller: c,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(labelText: rotulo, suffixText: '%', helperText: ajuda, helperMaxLines: 2),
      );
}
