import 'dart:convert';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../api/api_cliente.dart';
import '../modelos/importacao.dart';
import '../tema.dart';

/// Abre o seletor de arquivos e devolve o nome e o texto da planilha (ou null se cancelou).
typedef EscolherPlanilha = Future<({String nome, String texto})?> Function();

/// Windows-1252: os bytes 0x80 a 0x9F não são controle como no Latin-1, são "aspas curvas", travessão, reticências, euro...
/// (o Excel troca aspas e traços por estes ao digitar). 0 = sem caractere.
const _windows1252 = <int, int>{
  0x80: 0x20AC, 0x82: 0x201A, 0x83: 0x0192, 0x84: 0x201E, 0x85: 0x2026, 0x86: 0x2020, 0x87: 0x2021, 0x88: 0x02C6,
  0x89: 0x2030, 0x8A: 0x0160, 0x8B: 0x2039, 0x8C: 0x0152, 0x8E: 0x017D, 0x91: 0x2018, 0x92: 0x2019, 0x93: 0x201C,
  0x94: 0x201D, 0x95: 0x2022, 0x96: 0x2013, 0x97: 0x2014, 0x98: 0x02DC, 0x99: 0x2122, 0x9A: 0x0161, 0x9B: 0x203A,
  0x9C: 0x0153, 0x9E: 0x017E, 0x9F: 0x0178,
};

/// Lê o arquivo como texto. "Texto Unicode" do Excel é UTF-16 (começa com FF FE); o CSV em UTF-8 vale como está; o
/// CSV do Excel em português costuma estar em Windows-1252 (ANSI): se não for UTF-8 válido, lê assim.
String decodificarPlanilha(List<int> bytes) {
  if (bytes.length >= 2 && ((bytes[0] == 0xFF && bytes[1] == 0xFE) || (bytes[0] == 0xFE && bytes[1] == 0xFF))) {
    final pequeno = bytes[0] == 0xFF;
    return String.fromCharCodes([
      for (var i = 2; i + 1 < bytes.length; i += 2)
        pequeno ? bytes[i] | (bytes[i + 1] << 8) : (bytes[i] << 8) | bytes[i + 1],
    ]);
  }
  try {
    return utf8.decode(bytes);
  } on FormatException {
    return String.fromCharCodes([
      for (final b in bytes) b >= 0x80 && b <= 0x9F ? (_windows1252[b] ?? 0xFFFD) : b,
    ]);
  }
}

Future<({String nome, String texto})?> escolherPlanilhaNoComputador() async {
  final arquivo = await openFile(
    acceptedTypeGroups: [
      const XTypeGroup(label: 'Planilha (CSV)', extensions: ['csv', 'CSV', 'txt', 'TXT']),
    ],
  );
  if (arquivo == null) return null;
  return (nome: arquivo.name, texto: decodificarPlanilha(await arquivo.readAsBytes()));
}

/// Importa produtos ou clientes de uma planilha CSV: escolhe o arquivo, confere sem gravar nada, mostra o que
/// vai entrar e o que está errado (linha por linha) e só então importa.
class ImportarPlanilha extends StatefulWidget {
  const ImportarPlanilha({
    super.key,
    required this.api,
    required this.tipo,
    required this.nomeDoArquivo,
    required this.texto,
  });

  final ApiCliente api;
  final TipoDeImportacao tipo;
  final String nomeDoArquivo;
  final String texto;

  /// Pede o arquivo e abre a conferência. Devolve true se importou alguma coisa (a lista deve recarregar).
  static Future<bool> abrir(
    BuildContext context,
    ApiCliente api,
    TipoDeImportacao tipo,
    EscolherPlanilha escolher,
  ) async {
    final ({String nome, String texto})? arquivo;
    try {
      arquivo = await escolher();
    } on Object catch (e) {
      if (!context.mounted) return false;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Não deu para ler o arquivo: $e')));
      return false;
    }
    if (arquivo == null || !context.mounted) return false;
    return await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (_) =>
              ImportarPlanilha(api: api, tipo: tipo, nomeDoArquivo: arquivo!.nome, texto: arquivo.texto),
        ) ??
        false;
  }

  @override
  State<ImportarPlanilha> createState() => _ImportarPlanilhaState();
}

class _ImportarPlanilhaState extends State<ImportarPlanilha> {
  PreviaDaPlanilha? _previa;
  ResultadoDaImportacao? _resultado;
  Map<String, String?>? _mapa;
  bool _trabalhando = false;
  bool _desatualizada = false;
  String? _erro;

  // Produtos.
  bool _criarCategorias = true;
  bool _lancarEstoque = true;

  // Clientes: o endereço de quem não tem endereço na planilha.
  final _cep = TextEditingController();
  final _rua = TextEditingController();
  final _numero = TextEditingController(text: 'S/N');
  final _bairro = TextEditingController();
  final _cidade = TextEditingController();
  final _uf = TextEditingController();

  bool get _produtos => widget.tipo == TipoDeImportacao.produtos;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _conferir());
  }

  @override
  void dispose() {
    for (final c in [_cep, _rua, _numero, _bairro, _cidade, _uf]) {
      c.dispose();
    }
    super.dispose();
  }

  Map<String, Object?> get _opcoes {
    if (_produtos) return {'criarCategorias': _criarCategorias, 'lancarEstoque': _lancarEstoque};
    final preenchido = [_cep, _rua, _bairro, _cidade, _uf].any((c) => c.text.trim().isNotEmpty);
    if (!preenchido) return const {};
    return {
      'enderecoPadrao': {
        'cep': _cep.text.trim(),
        'logradouro': _rua.text.trim(),
        'numero': _numero.text.trim().isEmpty ? 'S/N' : _numero.text.trim(),
        'bairro': _bairro.text.trim(),
        'municipio': _cidade.text.trim(),
        'uf': _uf.text.trim(),
      },
    };
  }

  Future<void> _conferir() async {
    setState(() {
      _trabalhando = true;
      _erro = null;
    });
    try {
      final previa = await widget.api.previaDaPlanilha(
        widget.tipo,
        widget.texto,
        mapeamento: _mapa,
        opcoes: _opcoes,
      );
      if (!mounted) return;
      setState(() {
        _previa = previa;
        _mapa = Map.of(previa.mapeamento);
        _desatualizada = false;
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _erro = e.mensagem);
    } finally {
      if (mounted) setState(() => _trabalhando = false);
    }
  }

  Future<void> _importar() async {
    setState(() {
      _trabalhando = true;
      _erro = null;
    });
    try {
      final resultado = await widget.api.importarPlanilha(
        widget.tipo,
        widget.texto,
        mapeamento: _mapa,
        opcoes: _opcoes,
      );
      if (mounted) setState(() => _resultado = resultado);
    } on ApiException catch (e) {
      if (mounted) setState(() => _erro = e.mensagem);
    } finally {
      if (mounted) setState(() => _trabalhando = false);
    }
  }

  void _trocouColuna(String campo, String? coluna) {
    _mapa = {...?_mapa, campo: coluna};
    _conferir();
  }

  bool get _podeImportar {
    final p = _previa;
    return p != null && !_trabalhando && !_desatualizada && p.camposQueFaltam.isEmpty && p.novas > 0;
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);
    final terminou = _resultado != null;

    return Dialog(
      key: const Key('importacaoDialogo'),
      insetPadding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 980, maxHeight: 780),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Importar ${widget.tipo.plural} de planilha',
                style: tema.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 2),
              Text(
                'Arquivo: ${widget.nomeDoArquivo}',
                key: const Key('arquivoDaImportacao'),
                style: TextStyle(color: cores.textoSuave),
              ),
              const SizedBox(height: 12),
              Flexible(
                child: SingleChildScrollView(
                  child: terminou ? _resumoFinal(cores) : _conferencia(tema, cores),
                ),
              ),
              if (_erro != null) ...[
                const SizedBox(height: 8),
                Text(_erro!, key: const Key('erroDaImportacao'), style: TextStyle(color: tema.colorScheme.error)),
              ],
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  if (_trabalhando)
                    Padding(
                      padding: const EdgeInsets.only(right: 16),
                      child: SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2.5, color: Paleta.destaque),
                      ),
                    ),
                  if (terminou)
                    FilledButton(
                      key: const Key('fecharImportacao'),
                      onPressed: () => Navigator.of(context).pop(_resultado!.criados > 0),
                      child: const Text('Fechar'),
                    )
                  else ...[
                    TextButton(
                      key: const Key('cancelarImportacao'),
                      onPressed: _trabalhando ? null : () => Navigator.of(context).pop(false),
                      child: const Text('Cancelar'),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      key: const Key('confirmarImportacao'),
                      onPressed: _podeImportar ? _importar : null,
                      child: Text(
                        _previa == null || _previa!.novas == 0
                            ? 'Nada para importar'
                            : 'Importar ${_previa!.novas} ${_previa!.novas == 1 ? widget.tipo.singular : widget.tipo.plural}',
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ------------------------------------------------------------------ conferência

  Widget _conferencia(ThemeData tema, CoresGerentAll cores) {
    final p = _previa;
    if (p == null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 40),
        child: Center(
          child: _erro == null
              ? CircularProgressIndicator(color: Paleta.destaque)
              : TextButton(onPressed: _conferir, child: const Text('Tentar de novo')),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Colunas do arquivo', style: tema.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
        const SizedBox(height: 2),
        Text(
          'O sistema tentou ligar cada campo a uma coluna pelo nome. Confira e corrija se precisar.',
          style: TextStyle(color: cores.textoSuave),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [for (final c in widget.tipo.campos) _campo(c, p)],
        ),
        if (p.camposQueFaltam.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(
            'Falta escolher a coluna de: ${[for (final c in widget.tipo.campos) if (p.camposQueFaltam.contains(c.chave)) c.rotulo].join(', ')}.',
            key: const Key('camposQueFaltam'),
            style: TextStyle(color: tema.colorScheme.error, fontWeight: FontWeight.w700),
          ),
        ],
        const SizedBox(height: 14),
        ..._opcoesDoTipo(tema, cores),
        const SizedBox(height: 14),
        Text('O que a conferência achou', style: tema.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 10,
          runSpacing: 8,
          children: [
            _Contagem('contagemNovas', '${p.novas}', p.novas == 1 ? 'vai entrar' : 'vão entrar', Colors.green),
            _Contagem('contagemJaExistem', '${p.jaExistem}', 'já existem (pulados)', Colors.blueGrey),
            _Contagem('contagemComErro', '${p.comErro}', 'com problema (não entram)', Colors.red),
            if (_produtos && p.categoriasNovas > 0)
              _Contagem('contagemCategorias', '${p.categoriasNovas}', 'categorias novas', Colors.indigo),
          ],
        ),
        if (_desatualizada) ...[
          const SizedBox(height: 8),
          Text(
            'Você mudou as opções: confira de novo antes de importar.',
            key: const Key('previaDesatualizada'),
            style: TextStyle(color: tema.colorScheme.error, fontWeight: FontWeight.w700),
          ),
        ],
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            key: const Key('conferirDeNovo'),
            onPressed: _trabalhando ? null : _conferir,
            icon: const Icon(Icons.refresh, size: 18),
            label: const Text('Conferir de novo'),
          ),
        ),
        if (p.amostra.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text(
            'As primeiras ${p.amostra.length} de ${p.totalDeLinhas} linhas',
            style: tema.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 6),
          for (final l in p.amostra) _linha(l, tema, cores),
        ],
        if (p.erros.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text('Linhas com problema', style: tema.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          _listaDeErros(p.erros, tema, 'problemaDaLinha'),
          if (p.comErro > p.erros.length)
            Text('… e mais ${p.comErro - p.erros.length}.', style: TextStyle(color: cores.textoSuave)),
        ],
      ],
    );
  }

  Widget _campo(CampoDaPlanilha c, PreviaDaPlanilha p) {
    return SizedBox(
      width: 270,
      child: DropdownButtonFormField<String?>(
        key: Key('mapa-${c.chave}'),
        initialValue: _mapa?[c.chave],
        isExpanded: true,
        decoration: InputDecoration(labelText: c.obrigatorio ? '${c.rotulo} *' : c.rotulo),
        items: [
          const DropdownMenuItem<String?>(value: null, child: Text('— não importar —')),
          for (final coluna in p.colunas)
            DropdownMenuItem<String?>(value: coluna, child: Text(coluna, overflow: TextOverflow.ellipsis)),
        ],
        onChanged: _trabalhando ? null : (v) => _trocouColuna(c.chave, v),
      ),
    );
  }

  List<Widget> _opcoesDoTipo(ThemeData tema, CoresGerentAll cores) {
    if (_produtos) {
      return [
        CheckboxListTile(
          key: const Key('opcaoCriarCategorias'),
          dense: true,
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          value: _criarCategorias,
          onChanged: _trabalhando
              ? null
              : (v) {
                  _criarCategorias = v ?? true;
                  _conferir();
                },
          title: const Text('Criar as categorias que ainda não existem'),
          subtitle: const Text('Desmarcado, o produto de uma categoria nova é recusado.'),
        ),
        CheckboxListTile(
          key: const Key('opcaoLancarEstoque'),
          dense: true,
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          value: _lancarEstoque,
          onChanged: _trabalhando ? null : (v) => setState(() => _lancarEstoque = v ?? true),
          title: const Text('Lançar o estoque da planilha como entrada de estoque inicial'),
          subtitle: const Text('Desmarcado, os produtos entram com o estoque zerado.'),
        ),
      ];
    }
    SizedBox campo(String chave, String rotulo, TextEditingController c, double largura) => SizedBox(
      width: largura,
      child: TextField(
        key: Key(chave),
        controller: c,
        onChanged: (_) => setState(() => _desatualizada = true),
        decoration: InputDecoration(labelText: rotulo),
      ),
    );
    return [
      Text(
        'Endereço para quem não tem endereço na planilha (opcional)',
        style: tema.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
      ),
      const SizedBox(height: 2),
      Text(
        'O cadastro de cliente exige endereço. Sem este, o cliente sem endereço na planilha é recusado.',
        style: TextStyle(color: cores.textoSuave),
      ),
      const SizedBox(height: 8),
      Wrap(
        spacing: 12,
        runSpacing: 10,
        children: [
          campo('padraoCep', 'CEP', _cep, 130),
          campo('padraoRua', 'Rua', _rua, 260),
          campo('padraoNumero', 'Número', _numero, 90),
          campo('padraoBairro', 'Bairro', _bairro, 180),
          campo('padraoCidade', 'Cidade', _cidade, 180),
          campo('padraoUf', 'UF', _uf, 70),
        ],
      ),
    ];
  }

  Widget _linha(LinhaDaPlanilha l, ThemeData tema, CoresGerentAll cores) {
    final cor = switch (l.situacao) {
      'Erro' => Colors.red,
      'JaExiste' => Colors.blueGrey,
      _ => Colors.green,
    };
    final rotulo = switch (l.situacao) {
      'Erro' => 'Problema',
      'JaExiste' => 'Já existe',
      _ => 'Novo',
    };
    return Container(
      key: Key('linhaDaPlanilha-${l.linha}'),
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      decoration: BoxDecoration(
        color: cores.cartaoSolido,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: cores.bordaSolida),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 56, child: Text('L${l.linha}', style: TextStyle(color: cores.textoSuave))),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(l.nome.isEmpty ? '(sem nome)' : l.nome, style: const TextStyle(fontWeight: FontWeight.w700)),
                if (l.detalhe.isNotEmpty) Text(l.detalhe, style: TextStyle(color: cores.textoSuave)),
                for (final problema in l.problemas) Text(problema, style: TextStyle(color: tema.colorScheme.error)),
                for (final aviso in l.avisos) Text(aviso, style: const TextStyle(color: Colors.orange)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(rotulo, style: TextStyle(color: cor, fontWeight: FontWeight.w800)),
        ],
      ),
    );
  }

  Widget _listaDeErros(List<ErroDeLinha> erros, ThemeData tema, String prefixo) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final e in erros)
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Text(
            'Linha ${e.linha}: ${e.mensagem}',
            key: Key('$prefixo-${e.linha}'),
            style: TextStyle(color: tema.colorScheme.error),
          ),
        ),
    ],
  );

  // ------------------------------------------------------------------ depois de importar

  Widget _resumoFinal(CoresGerentAll cores) {
    final r = _resultado!;
    final tema = Theme.of(context);
    return Column(
      key: const Key('resultadoDaImportacao'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          r.criados == 0
              ? 'Nada foi importado.'
              : '${r.criados} ${r.criados == 1 ? widget.tipo.singular : widget.tipo.plural} '
                    '${r.criados == 1 ? 'importado' : 'importados'}.',
          key: const Key('resumoDaImportacao'),
          style: tema.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 10,
          runSpacing: 8,
          children: [
            _Contagem('resultadoCriados', '${r.criados}', 'criados', Colors.green),
            _Contagem('resultadoJaExistiam', '${r.jaExistiam}', 'já existiam (pulados)', Colors.blueGrey),
            _Contagem('resultadoComErro', '${r.comErro}', 'com problema', Colors.red),
            if (_produtos) _Contagem('resultadoEstoque', '${r.estoqueLancado}', 'com estoque lançado', Colors.teal),
            if (_produtos && r.categoriasCriadas > 0)
              _Contagem('resultadoCategorias', '${r.categoriasCriadas}', 'categorias criadas', Colors.indigo),
          ],
        ),
        if (r.interrompida) ...[
          const SizedBox(height: 10),
          Text(
            'A importação parou no meio: ${r.motivoDaInterrupcao ?? 'erro no banco de dados'}. '
            'O que já entrou ficou. Corrija e importe de novo: o que já existe é pulado.',
            key: const Key('importacaoInterrompida'),
            style: TextStyle(color: tema.colorScheme.error, fontWeight: FontWeight.w700),
          ),
        ],
        if (r.erros.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text('Linhas com problema', style: tema.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          _listaDeErros(r.erros, tema, 'erroDeLinha'),
          if (r.comErro > r.erros.length)
            Text('… e mais ${r.comErro - r.erros.length}.', style: TextStyle(color: cores.textoSuave)),
        ],
      ],
    );
  }
}

class _Contagem extends StatelessWidget {
  const _Contagem(this.chave, this.numero, this.texto, this.cor) : super(key: null);

  final String chave;
  final String numero;
  final String texto;
  final Color cor;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: Key(chave),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: cor.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: cor.withValues(alpha: 0.5)),
      ),
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: numero,
              style: const TextStyle(fontWeight: FontWeight.w900),
            ),
            TextSpan(text: ' $texto'),
          ],
        ),
      ),
    );
  }
}
