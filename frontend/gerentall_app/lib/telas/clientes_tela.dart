import 'dart:async';

import 'package:flutter/material.dart';

import '../api/api_cliente.dart';
import '../modelos/cliente.dart';
import '../modelos/estoque.dart' show quantidade;
import '../modelos/fiscal.dart';
import '../modelos/importacao.dart';
import '../modelos/produto.dart';
import '../tema.dart';
import '../widgets/fundo.dart';
import 'cliente_formulario.dart';
import 'devolucao_cliente.dart';
import 'extrato_do_cliente.dart';
import 'importar_planilha.dart';

/// Clientes: o cadastro (com o código de 4 letras/números para o caixa) e,
/// para Gerente e Admin, as devoluções de cliente.
class ClientesTela extends StatelessWidget {
  const ClientesTela({
    super.key,
    required this.api,
    this.aoSessaoExpirar,
    this.escolherPlanilha = escolherPlanilhaNoComputador,
  });

  final ApiCliente api;

  /// Nos testes, entra uma planilha pronta no lugar do seletor de arquivos.
  final EscolherPlanilha escolherPlanilha;

  /// Chamado quando a API recusa o token (401): o app volta para o login.
  final VoidCallback? aoSessaoExpirar;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);
    final gestao = api.sessao?.ehGestao ?? false;

    final cabecalho = [
      Text('Clientes', style: tema.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
      const SizedBox(height: 2),
      Text(
        gestao ? 'Quem compra no mercadinho, e o que voltou para o estoque' : 'Quem compra no mercadinho',
        style: tema.textTheme.bodyMedium?.copyWith(color: cores.textoSuave),
      ),
    ];
    final cadastro = _Cadastro(api: api, aoSessaoExpirar: aoSessaoExpirar, escolherPlanilha: escolherPlanilha);

    // O Operador só consulta o cadastro: devolução mexe no estoque e no dinheiro.
    if (!gestao) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(24, 22, 24, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [...cabecalho, const SizedBox(height: 18), Expanded(child: cadastro)],
        ),
      );
    }
    return DefaultTabController(
      length: 2,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 22, 24, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ...cabecalho,
            const SizedBox(height: 8),
            const TabBar(
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              tabs: [
                Tab(key: Key('abaCadastro'), icon: Icon(Icons.badge_outlined, size: 18), text: 'Cadastro'),
                Tab(key: Key('abaDevolucoes'), icon: Icon(Icons.assignment_return_outlined, size: 18), text: 'Devoluções'),
              ],
            ),
            const SizedBox(height: 16),
            Expanded(
              child: TabBarView(
                children: [cadastro, _Devolucoes(api: api, aoSessaoExpirar: aoSessaoExpirar)],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ cadastro

class _Cadastro extends StatefulWidget {
  const _Cadastro({required this.api, this.aoSessaoExpirar, required this.escolherPlanilha});

  final ApiCliente api;
  final VoidCallback? aoSessaoExpirar;
  final EscolherPlanilha escolherPlanilha;

  @override
  State<_Cadastro> createState() => _CadastroState();
}

class _CadastroState extends State<_Cadastro> with AutomaticKeepAliveClientMixin {
  bool get _gestao => widget.api.sessao?.ehGestao ?? false;

  final _busca = TextEditingController();
  Timer? _espera;
  FiltroDeCliente _filtro = FiltroDeCliente.todos;

  bool _carregando = true;
  String? _erro;
  List<Cliente> _clientes = [];

  @override
  bool get wantKeepAlive => true;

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
    setState(() {
      _carregando = true;
      _erro = null;
    });
    try {
      final lista = await widget.api.listarClientes(busca: _busca.text, filtro: _filtro);
      if (mounted) setState(() => _clientes = lista);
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

  Future<void> _abrir([Cliente? cliente]) async {
    if (await ClienteFormulario.abrir(context, widget.api, cliente)) _carregar();
  }

  Future<void> _importarPlanilha() async {
    if (await ImportarPlanilha.abrir(context, widget.api, TipoDeImportacao.clientes, widget.escolherPlanilha)) {
      _carregar();
    }
  }

  /// Espera a pessoa parar de digitar por 400 ms antes de buscar.
  void _aoDigitar(String _) {
    _espera?.cancel();
    _espera = Timer(const Duration(milliseconds: 400), _carregar);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: 340,
              child: TextField(
                key: const Key('buscaCliente'),
                controller: _busca,
                onChanged: _aoDigitar,
                decoration: const InputDecoration(
                  hintText: 'Buscar por nome, CPF completo ou código…',
                  prefixIcon: Icon(Icons.search, size: 20),
                ),
              ),
            ),
            for (final f in FiltroDeCliente.values)
              ChoiceChip(
                key: Key('filtroCliente-${f.api}'),
                label: Text(f.rotulo),
                selected: _filtro == f,
                onSelected: (_) {
                  setState(() => _filtro = f);
                  _carregar();
                },
              ),
            if (!_carregando && _erro == null) _Contador(quantidade: _clientes.length),
            if (_gestao)
              OutlinedButton.icon(
                key: const Key('importarPlanilhaClientes'),
                onPressed: _importarPlanilha,
                icon: const Icon(Icons.upload_file, size: 18),
                label: const Text('Importar planilha'),
              ),
            if (_gestao)
              FilledButton.icon(
                key: const Key('novoCliente'),
                onPressed: () => _abrir(),
                icon: const Icon(Icons.person_add_alt, size: 18),
                label: const Text('Novo cliente'),
              ),
          ],
        ),
        const SizedBox(height: 18),
        Expanded(child: _conteudo()),
      ],
    );
  }

  Widget _conteudo() {
    if (_carregando) return Center(child: CircularProgressIndicator(color: Paleta.destaque));
    if (_erro != null) {
      return _Aviso(
        icone: Icons.cloud_off,
        titulo: 'Não deu para carregar',
        texto: _erro!,
        acao: FilledButton.icon(
          onPressed: _carregar,
          icon: const Icon(Icons.refresh),
          label: const Text('Tentar de novo'),
        ),
      );
    }
    if (_clientes.isEmpty) {
      final semBusca = _busca.text.trim().isEmpty && _filtro == FiltroDeCliente.todos;
      return _Aviso(
        icone: semBusca ? Icons.people_outline : Icons.search_off,
        titulo: semBusca ? 'Nenhum cliente cadastrado' : 'Nenhum cliente encontrado',
        texto: semBusca
            ? (_gestao ? 'Cadastre o primeiro em “Novo cliente”.' : 'Peça a um gerente para cadastrar.')
            : 'Tente outra busca ou outro filtro.',
      );
    }
    return GridView.builder(
      padding: const EdgeInsets.only(bottom: 24),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 380,
        mainAxisExtent: 132,
        crossAxisSpacing: 12,
        mainAxisSpacing: 12,
      ),
      itemCount: _clientes.length,
      itemBuilder: (_, i) => _CartaoCliente(
        cliente: _clientes[i],
        aoClicar: _gestao ? () => _abrir(_clientes[i]) : null,
        aoExtrato: _gestao
            ? () => showDialog<void>(
                context: context,
                builder: (_) => ExtratoDoClienteDialogo(api: widget.api, clienteId: _clientes[i].id, nome: _clientes[i].nome))
            : null,
      ),
    );
  }
}

class _CartaoCliente extends StatelessWidget {
  const _CartaoCliente({required this.cliente, this.aoClicar, this.aoExtrato});

  final Cliente cliente;

  /// Só a gestão vê o histórico de compras do cliente.
  final VoidCallback? aoExtrato;

  /// null: o Operador só consulta, o cartão não abre o cadastro.
  final VoidCallback? aoClicar;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);
    final c = cliente;
    final erro = tema.colorScheme.error;

    return InkWell(
      key: Key('cartaoCliente-${c.codigo}'),
      onTap: aoClicar,
      borderRadius: BorderRadius.circular(12),
      child: Cartao(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    c.nome,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: tema.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
                if (aoExtrato != null)
                  InkResponse(
                    key: Key('extratoCliente-${c.codigo}'),
                    onTap: aoExtrato,
                    radius: 16,
                    child: Tooltip(message: 'Extrato do cliente', child: Icon(Icons.receipt_long_outlined, size: 18, color: cores.textoSuave)),
                  ),
                const SizedBox(width: 8),
                Semantics(
                  label: 'Código ${c.codigo.split('').join(' ')}',
                  child: ExcludeSemantics(
                    child: Text(
                      c.codigo,
                      style: TextStyle(
                        color: Paleta.destaque,
                        fontWeight: FontWeight.w900,
                        fontSize: 16,
                        letterSpacing: 2,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                _Etiqueta(
                  texto: c.bloqueado ? 'Bloqueado' : 'Liberado',
                  fundo: c.bloqueado ? erro.withValues(alpha: .18) : cores.etiquetaAtivo,
                  cor: c.bloqueado ? erro : cores.etiquetaAtivoTexto,
                ),
                if (c.temDesconto)
                  _Etiqueta(
                    texto: '${percentual(c.descontoPercentual)} de desconto',
                    fundo: Paleta.destaque.withValues(alpha: .16),
                    cor: Paleta.destaque,
                  ),
              ],
            ),
            if (c.bloqueado && c.motivoBloqueio != null) ...[
              const SizedBox(height: 4),
              Text(
                c.motivoBloqueio!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: tema.textTheme.bodySmall?.copyWith(color: erro),
              ),
            ],
            const Spacer(),
            Text(
              [if (c.cidade.isNotEmpty) c.cidade, if (c.cpf != null) 'CPF ${cpfNaLista(c.cpf!)}'].join(' · '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: tema.textTheme.bodySmall?.copyWith(
                color: cores.textoSuave,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Etiqueta extends StatelessWidget {
  const _Etiqueta({required this.texto, required this.fundo, required this.cor});

  final String texto;
  final Color fundo;
  final Color cor;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
    decoration: BoxDecoration(color: fundo, borderRadius: BorderRadius.circular(5)),
    child: Text(texto, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: cor)),
  );
}

// ---------------------------------------------------------------- devoluções

/// Período do histórico de devoluções.
enum _Periodo {
  hoje('Hoje', 0),
  semana('7 dias', 6),
  mes('30 dias', 29),
  trimestre('90 dias', 89);

  const _Periodo(this.rotulo, this.diasAntes);
  final String rotulo;
  final int diasAntes;
}

class _Devolucoes extends StatefulWidget {
  const _Devolucoes({required this.api, this.aoSessaoExpirar});

  final ApiCliente api;
  final VoidCallback? aoSessaoExpirar;

  @override
  State<_Devolucoes> createState() => _DevolucoesState();
}

class _DevolucoesState extends State<_Devolucoes> with AutomaticKeepAliveClientMixin {
  _Periodo _periodo = _Periodo.semana;
  bool _carregando = true;
  String? _erro;
  List<DevolucaoFeita> _devolucoes = [];

  @override
  bool get wantKeepAlive => true;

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
    final hoje = DateTime.now();
    try {
      final lista = await widget.api.listarDevolucoesDeClientes(hoje.subtract(Duration(days: _periodo.diasAntes)), hoje);
      if (mounted) setState(() => _devolucoes = lista);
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

  Future<void> _nova() async {
    if (await DevolucaoDeCliente.abrir(context, widget.api)) _carregar();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final cores = CoresGerentAll.of(context);
    final total = _devolucoes.fold(0.0, (s, d) => s + d.valor);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SegmentedButton<_Periodo>(
              key: const Key('periodoDevolucoes'),
              showSelectedIcon: false,
              segments: [for (final p in _Periodo.values) ButtonSegment(value: p, label: Text(p.rotulo))],
              selected: {_periodo},
              onSelectionChanged: (s) {
                setState(() => _periodo = s.first);
                _carregar();
              },
            ),
            if (!_carregando && _erro == null && _devolucoes.isNotEmpty)
              Text(
                '${_devolucoes.length} ${_devolucoes.length == 1 ? 'devolução' : 'devoluções'} · '
                '${dinheiro(total)} devolvidos',
                key: const Key('totalDevolucoes'),
                style: TextStyle(color: cores.textoSuave, fontWeight: FontWeight.w700),
              ),
            FilledButton.icon(
              key: const Key('novaDevolucao'),
              onPressed: _nova,
              icon: const Icon(Icons.assignment_return_outlined, size: 18),
              label: const Text('Nova devolução'),
            ),
          ],
        ),
        const SizedBox(height: 18),
        Expanded(child: _conteudo()),
      ],
    );
  }

  Widget _conteudo() {
    if (_carregando) return Center(child: CircularProgressIndicator(color: Paleta.destaque));
    if (_erro != null) {
      return _Aviso(
        icone: Icons.cloud_off,
        titulo: 'Não deu para carregar',
        texto: _erro!,
        acao: FilledButton.icon(
          onPressed: _carregar,
          icon: const Icon(Icons.refresh),
          label: const Text('Tentar de novo'),
        ),
      );
    }
    if (_devolucoes.isEmpty) {
      return _Aviso(
        icone: Icons.assignment_turned_in_outlined,
        titulo: 'Nenhuma devolução ${_periodo == _Periodo.hoje ? 'hoje' : 'nos últimos ${_periodo.rotulo}'}',
        texto: 'Quando um cliente devolver um produto, use “Nova devolução”.',
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.only(bottom: 24),
      itemCount: _devolucoes.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (_, i) => _CartaoDevolucao(devolucao: _devolucoes[i]),
    );
  }
}

class _CartaoDevolucao extends StatelessWidget {
  const _CartaoDevolucao({required this.devolucao});

  final DevolucaoFeita devolucao;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);
    final d = devolucao;
    final suave = tema.textTheme.bodySmall?.copyWith(color: cores.textoSuave);

    return Cartao(
      key: Key('devolucao-${d.numero}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Devolução nº ${d.numero} · venda nº ${d.vendaNumero}',
                  style: tema.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
                ),
              ),
              Text(
                dinheiro(d.valor),
                style: const TextStyle(
                  fontWeight: FontWeight.w900,
                  fontSize: 16,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            [dataHoraBr(d.ocorridaEm), d.ressarcimento.rotulo, if (d.usuario != null) 'por ${d.usuario}'].join(' · '),
            style: suave,
          ),
          if (d.abatidoNoFiado > 0)
            Text(
              '${dinheiro(d.abatidoNoFiado)} abatidos do fiado · '
              '${d.reembolsado > 0 ? '${dinheiro(d.reembolsado)} para o cliente' : 'nada voltou para o cliente'}',
              key: Key('abatidoDaDevolucao-${d.numero}'),
              style: suave,
            ),
          const SizedBox(height: 8),
          for (final i in d.itens)
            Text(
              [
                '${quantidade(i.quantidade)} ${i.unidade.api}',
                '${codigoInterno(i.produtoCodigo)} ${i.produtoNome}',
                if (i.loteCodigo != null) 'lote ${i.loteCodigo}',
              ].join(' · '),
              overflow: TextOverflow.ellipsis,
            ),
          const SizedBox(height: 6),
          Text('Motivo: ${d.motivo}', style: suave),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------------- comuns

class _Contador extends StatelessWidget {
  const _Contador({required this.quantidade});

  final int quantidade;

  @override
  Widget build(BuildContext context) {
    final cores = CoresGerentAll.of(context);
    return Container(
      key: const Key('contadorClientes'),
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
      decoration: BoxDecoration(
        color: cores.controleFundo,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: cores.controleBorda),
      ),
      child: Text(
        quantidade == 1 ? '1 cliente' : '$quantidade clientes',
        style: TextStyle(color: cores.textoSuave, fontWeight: FontWeight.w700),
      ),
    );
  }
}

class _Aviso extends StatelessWidget {
  const _Aviso({required this.icone, required this.titulo, required this.texto, this.acao});

  final IconData icone;
  final String titulo;
  final String texto;
  final Widget? acao;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icone, size: 52, color: cores.textoSuave),
          const SizedBox(height: 12),
          Text(titulo, style: tema.textTheme.titleLarge, textAlign: TextAlign.center),
          const SizedBox(height: 4),
          Text(texto, textAlign: TextAlign.center, style: TextStyle(color: cores.textoSuave)),
          if (acao != null) ...[const SizedBox(height: 16), acao!],
        ],
      ),
    );
  }
}
