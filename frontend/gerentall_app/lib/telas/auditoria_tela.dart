import 'package:flutter/material.dart';

import '../api/api_cliente.dart';
import '../modelos/fiscal.dart';
import '../modelos/gestao.dart';
import '../modelos/usuario.dart';
import '../tema.dart';
import 'cabecalho_de_tela.dart';
import 'relatorios_tela.dart' show TabelaDeRelatorio, cabecalhoDeRelatorio, celulaDeRelatorio, etiquetaDeRelatorio;

/// Quem fez o quê e quando (só o Admin). Os registros ficam encadeados por um
/// código de conferência: "Conferir a cadeia" refaz a conta inteira e avisa
/// se alguém mexeu no banco por fora do sistema (RN-5.2).
class AuditoriaTela extends StatefulWidget {
  const AuditoriaTela({super.key, required this.api, this.aoSessaoExpirar, this.hoje});

  final ApiCliente api;
  final VoidCallback? aoSessaoExpirar;

  /// Para os testes; normalmente é o dia de hoje.
  final DateTime? hoje;

  @override
  State<AuditoriaTela> createState() => _AuditoriaTelaState();
}

class _AuditoriaTelaState extends State<AuditoriaTela> {
  final _texto = TextEditingController();
  DateTimeRange? _periodo;
  String? _grupo;
  String? _usuario;
  List<UsuarioDoSistema> _usuarios = [];

  PaginaDaAuditoria? _pagina;
  int _numero = 1;
  bool _carregando = true;
  String? _erro;

  ConferenciaDaAuditoria? _conferencia;
  bool _conferindo = false;

  @override
  void initState() {
    super.initState();
    _carregar();
    _carregarUsuarios();
  }

  @override
  void dispose() {
    _texto.dispose();
    super.dispose();
  }

  Future<void> _carregarUsuarios() async {
    try {
      final u = await widget.api.listarUsuarios();
      if (mounted) setState(() => _usuarios = u);
    } on Object {
      // sem a lista, o filtro por pessoa só não aparece
    }
  }

  Future<void> _carregar({int? pagina}) async {
    setState(() {
      _carregando = true;
      _erro = null;
      if (pagina != null) _numero = pagina;
    });
    try {
      final p = await widget.api.listarAuditoria(
        de: _periodo?.start,
        ate: _periodo?.end,
        usuario: _usuario,
        grupo: _grupo,
        texto: _texto.text,
        pagina: _numero,
      );
      if (mounted) setState(() => _pagina = p);
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.sessaoExpirada && widget.aoSessaoExpirar != null) {
        widget.aoSessaoExpirar!();
        return;
      }
      setState(() => _erro = e.mensagem);
    } on Object {
      if (mounted) setState(() => _erro = 'Não deu para carregar a auditoria.');
    } finally {
      if (mounted) setState(() => _carregando = false);
    }
  }

  /// Nova busca: volta para a primeira página.
  void _pesquisar() => _carregar(pagina: 1);

  Future<void> _escolherPeriodo() async {
    final h = widget.hoje ?? DateTime.now();
    final hoje = DateTime(h.year, h.month, h.day);
    final i = await showDateRangePicker(
      context: context,
      firstDate: DateTime(hoje.year - 5),
      lastDate: hoje,
      initialDateRange: _periodo,
      helpText: 'Período da auditoria',
    );
    if (i == null) return;
    setState(() => _periodo = i);
    _pesquisar();
  }

  Future<void> _conferir() async {
    setState(() {
      _conferindo = true;
      _conferencia = null;
    });
    try {
      final c = await widget.api.conferirAuditoria();
      if (mounted) setState(() => _conferencia = c);
    } on Object catch (e) {
      if (mounted) avisarErro(context, e, 'Não deu para conferir a cadeia agora.');
    } finally {
      if (mounted) setState(() => _conferindo = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cores = CoresGerentAll.of(context);
    final p = _pagina;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 22, 24, 0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        CabecalhoDeTela(
          titulo: 'Auditoria',
          subtitulo: 'Quem fez o quê e quando, do mais novo para o mais velho',
          acoes: [
            OutlinedButton.icon(
              key: const Key('conferirAuditoria'),
              onPressed: _conferindo ? null : _conferir,
              icon: _conferindo
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.verified_outlined, size: 18),
              label: const Text('Conferir a cadeia'),
            ),
          ],
        ),
        if (_conferencia != null) ...[_FaixaDaConferencia(conferencia: _conferencia!), const SizedBox(height: 12)],
        Wrap(spacing: 12, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
          SizedBox(
            width: 240,
            child: TextField(
              key: const Key('textoDaAuditoria'),
              controller: _texto,
              onSubmitted: (_) => _pesquisar(),
              decoration: const InputDecoration(hintText: 'Buscar no texto…', prefixIcon: Icon(Icons.search, size: 20), isDense: true),
            ),
          ),
          DropdownButton<String?>(
            key: const Key('grupoDaAuditoria'),
            value: _grupo,
            hint: const Text('Todos os grupos'),
            items: [
              const DropdownMenuItem<String?>(value: null, child: Text('Todos os grupos')),
              for (final g in gruposDaAuditoria.entries) DropdownMenuItem<String?>(value: g.key, child: Text(g.value)),
            ],
            onChanged: (g) {
              setState(() => _grupo = g);
              _pesquisar();
            },
          ),
          if (_usuarios.isNotEmpty)
            DropdownButton<String?>(
              key: const Key('usuarioDaAuditoria'),
              value: _usuario,
              hint: const Text('Todas as pessoas'),
              items: [
                const DropdownMenuItem<String?>(value: null, child: Text('Todas as pessoas')),
                for (final u in _usuarios) DropdownMenuItem<String?>(value: u.id, child: Text(u.nome)),
              ],
              onChanged: (u) {
                setState(() => _usuario = u);
                _pesquisar();
              },
            ),
          OutlinedButton.icon(
            key: const Key('periodoDaAuditoria'),
            onPressed: _escolherPeriodo,
            icon: const Icon(Icons.event, size: 18),
            label: Text(_periodo == null ? 'Qualquer data' : '${dataBr(_periodo!.start)} a ${dataBr(_periodo!.end)}'),
          ),
          if (_periodo != null)
            TextButton(
              onPressed: () {
                setState(() => _periodo = null);
                _pesquisar();
              },
              child: const Text('Limpar datas'),
            ),
          FilledButton(key: const Key('pesquisarAuditoria'), onPressed: _pesquisar, child: const Text('Pesquisar')),
        ]),
        const SizedBox(height: 14),
        Expanded(
          child: _carregando && p == null
              ? Center(child: CircularProgressIndicator(color: Paleta.destaque))
              : _erro != null
                  ? Center(
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Text(_erro!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                        const SizedBox(height: 10),
                        FilledButton(onPressed: _carregar, child: const Text('Tentar de novo')),
                      ]),
                    )
                  : _tabela(p!, cores),
        ),
      ]),
    );
  }

  Widget _tabela(PaginaDaAuditoria p, CoresGerentAll cores) {
    final cab = cabecalhoDeRelatorio(context);
    return ListView(padding: const EdgeInsets.only(bottom: 20), children: [
      TabelaDeRelatorio(
        vazio: 'Nenhum registro com esse filtro.',
        cabecalho: [
          celulaDeRelatorio('QUANDO', 130, estilo: cab),
          celulaDeRelatorio('QUEM', 150, estilo: cab),
          celulaDeRelatorio('GRUPO', 100, estilo: cab),
          celulaDeRelatorio('O QUE ACONTECEU', null, estilo: cab),
          const SizedBox(width: 80),
        ],
        linhas: [
          for (final l in p.itens)
            Row(key: Key('auditoria-${l.id}'), children: [
              celulaDeRelatorio(dataHoraBr(l.quando), 130),
              celulaDeRelatorio(l.usuario ?? l.origem, 150, estilo: const TextStyle(fontWeight: FontWeight.w600)),
              SizedBox(
                width: 100,
                child: Align(alignment: Alignment.centerLeft, child: etiquetaDeRelatorio(gruposDaAuditoria[l.grupo] ?? l.grupo, Paleta.destaque)),
              ),
              celulaDeRelatorio(l.descricao, null),
              SizedBox(
                width: 80,
                child: TextButton(
                  key: Key('detalheAuditoria-${l.id}'),
                  onPressed: () => showDialog<void>(context: context, builder: (_) => _DetalheDaAuditoria(linha: l)),
                  child: const Text('Detalhes'),
                ),
              ),
            ]),
        ],
      ),
      const SizedBox(height: 10),
      Row(children: [
        Text('${p.total} registro(s) · página ${p.pagina} de ${p.paginas}', style: TextStyle(color: cores.textoSuave)),
        const Spacer(),
        IconButton(
          key: const Key('paginaAnterior'),
          tooltip: 'Página anterior',
          onPressed: p.pagina > 1 && !_carregando ? () => _carregar(pagina: p.pagina - 1) : null,
          icon: const Icon(Icons.chevron_left),
        ),
        IconButton(
          key: const Key('proximaPagina'),
          tooltip: 'Próxima página',
          onPressed: p.pagina < p.paginas && !_carregando ? () => _carregar(pagina: p.pagina + 1) : null,
          icon: const Icon(Icons.chevron_right),
        ),
      ]),
    ]);
  }
}

class _FaixaDaConferencia extends StatelessWidget {
  const _FaixaDaConferencia({required this.conferencia});

  final ConferenciaDaAuditoria conferencia;

  @override
  Widget build(BuildContext context) {
    final c = conferencia;
    final cor = c.integra ? Paleta.destaque : Theme.of(context).colorScheme.error;
    return Container(
      key: Key(c.integra ? 'cadeiaIntegra' : 'cadeiaQuebrada'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: cor.withValues(alpha: .12),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: cor.withValues(alpha: .6)),
      ),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(c.integra ? Icons.verified_outlined : Icons.gpp_bad_outlined, color: cor),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            c.integra
                ? 'Cadeia íntegra: ${c.conferidas} registro(s) conferidos em ${dataHoraBr(c.em)}. Nada foi alterado fora do sistema.'
                : 'CADEIA QUEBRADA no registro ${c.primeiraLinhaComProblema ?? '?'}'
                    '${c.quando == null ? '' : ' (${dataHoraBr(c.quando!)})'}. ${c.problema ?? ''} '
                    'Alguém pode ter mexido no banco por fora do sistema. Guarde um backup e avise o responsável.',
            style: TextStyle(color: cor, fontWeight: FontWeight.w700),
          ),
        ),
      ]),
    );
  }
}

class _DetalheDaAuditoria extends StatelessWidget {
  const _DetalheDaAuditoria({required this.linha});

  final LinhaDaAuditoria linha;

  @override
  Widget build(BuildContext context) {
    final cores = CoresGerentAll.of(context);
    final l = linha;
    Widget campo(String nome, String? v) => v == null || v.isEmpty
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(nome, style: TextStyle(color: cores.textoSuave, fontSize: 12)),
              SelectableText(v),
            ]),
          );
    return AlertDialog(
      title: Text('Registro ${l.id}'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            campo('Quando', dataHoraBr(l.quando)),
            campo('Quem', l.usuario ?? 'Sistema'),
            campo('Origem', l.origem),
            campo('Ação', '${l.acao} · ${l.entidade}'),
            campo('Referente a', l.referente),
            campo('O que aconteceu', l.descricao),
            campo('Antes', l.antes),
            campo('Depois', l.depois),
            campo('IP', l.ip),
          ]),
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Fechar'))],
    );
  }
}
