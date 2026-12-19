import 'package:flutter/material.dart';

import '../api/api_cliente.dart';
import '../modelos/estoque.dart';
import '../modelos/fiscal.dart';
import '../modelos/inventario.dart';
import '../modelos/produto.dart';
import '../tema.dart';
import 'devolucoes.dart' show lerContagem;

/// A contagem do estoque no computador: abre o inventário, conta produto por produto, confere
/// as diferenças e só então aplica (cada diferença vira um ajuste de estoque).
/// Enquanto está aberto o estoque não muda, e as vendas feitas no meio da contagem não são desfeitas.
class ContagemDeEstoqueDialogo extends StatefulWidget {
  const ContagemDeEstoqueDialogo({super.key, required this.api});

  final ApiCliente api;

  @override
  State<ContagemDeEstoqueDialogo> createState() => _ContagemDeEstoqueDialogoState();
}

class _ContagemDeEstoqueDialogoState extends State<ContagemDeEstoqueDialogo> {
  final _busca = TextEditingController();
  final _observacao = TextEditingController();
  final _quantidade = TextEditingController();
  final _focoBusca = FocusNode();
  final _focoQuantidade = FocusNode();

  List<Inventario>? _lista;
  List<SaldoDeEstoque> _achados = [];
  SaldoDeEstoque? _produto;
  bool _ocupado = false;
  String? _erro;
  String? _aviso;

  Inventario? get _aberto => _lista?.where((i) => i.aberto).firstOrNull;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  @override
  void dispose() {
    _busca.dispose();
    _observacao.dispose();
    _quantidade.dispose();
    _focoBusca.dispose();
    _focoQuantidade.dispose();
    super.dispose();
  }

  Future<void> _carregar() async {
    try {
      final lista = await widget.api.listarInventarios();
      if (mounted) setState(() => _lista = lista);
    } on ApiException catch (e) {
      if (mounted) setState(() => _erro = e.mensagem);
    }
  }

  /// Roda uma chamada que devolve o inventário atualizado e troca na lista.
  Future<bool> _rodar(Future<Inventario> Function() chamada, {String? aviso}) async {
    setState(() {
      _ocupado = true;
      _erro = null;
      _aviso = null;
    });
    try {
      final novo = await chamada();
      if (!mounted) return true;
      setState(() {
        final lista = [..._lista ?? <Inventario>[]];
        final i = lista.indexWhere((x) => x.id == novo.id);
        i < 0 ? lista.insert(0, novo) : lista[i] = novo;
        _lista = lista;
        _aviso = aviso;
      });
      return true;
    } on ApiException catch (e) {
      if (mounted) setState(() => _erro = e.mensagem);
      return false;
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  Future<void> _iniciar() async {
    final texto = _observacao.text.trim();
    if (await _rodar(() => widget.api.abrirInventario(texto.isEmpty ? null : texto)) && mounted) {
      _observacao.clear();
      _focoBusca.requestFocus();
    }
  }

  Future<void> _procurar() async {
    final termo = _busca.text.trim();
    if (termo.isEmpty) return;
    setState(() {
      _erro = null;
      _aviso = null;
    });
    try {
      final achados = await widget.api.listarEstoque(busca: termo);
      if (!mounted) return;
      setState(() => _achados = achados);
      if (achados.length == 1) {
        _escolher(achados.single);
      } else if (achados.isEmpty) {
        setState(() => _erro = 'Nenhum produto com “$termo”.');
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _erro = e.mensagem);
    }
  }

  void _escolher(SaldoDeEstoque produto) {
    setState(() {
      _produto = produto;
      _achados = [];
      _quantidade.clear();
    });
    _focoQuantidade.requestFocus();
  }

  Future<void> _contar() async {
    final produto = _produto;
    final aberto = _aberto;
    if (produto == null || aberto == null) return;
    final contado = lerContagem(_quantidade.text);
    if (contado == null || contado < 0) {
      setState(() => _erro = 'Digite quanto tem na prateleira (0 ou mais).');
      return;
    }
    final ok = await _rodar(() => widget.api.contarNoInventario(aberto.id, produto.produtoId, contado),
        aviso: '${produto.nome}: ${quantidade(contado)} contado.');
    if (ok && mounted) {
      setState(() {
        _produto = null;
        _busca.clear();
      });
      _focoBusca.requestFocus();
    }
  }

  Future<bool> _confirmar(String titulo, String texto, String rotuloDoBotao) async {
    final sim = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(titulo),
        content: Text(texto),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Voltar')),
          FilledButton(key: const Key('confirmarInventario'), onPressed: () => Navigator.pop(c, true), child: Text(rotuloDoBotao)),
        ],
      ),
    );
    return sim ?? false;
  }

  Future<void> _aplicar(Inventario inv) async {
    final texto = inv.itensComDiferenca == 0
        ? 'Nenhum produto tem diferença: o estoque não vai mudar.'
        : '${inv.itensComDiferenca} produto(s) vão ganhar um ajuste no estoque (${dinheiro(inv.valorDaDiferenca)} pelo custo). '
            'Isso não tem volta.';
    if (!await _confirmar('Aplicar o inventário nº ${inv.numero}?', texto, 'Aplicar')) return;
    await _rodar(() => widget.api.aplicarInventario(inv.id), aviso: 'Inventário nº ${inv.numero} aplicado.');
  }

  Future<void> _cancelar(Inventario inv) async {
    if (!await _confirmar('Cancelar a contagem?', 'O estoque não muda e o que foi contado é descartado.', 'Cancelar contagem')) return;
    await _rodar(() => widget.api.cancelarInventario(inv.id), aviso: 'Contagem cancelada.');
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);
    final aberto = _aberto;
    return AlertDialog(
      title: Text(aberto == null ? 'Inventário' : 'Inventário nº ${aberto.numero}: contando'),
      content: SizedBox(
        width: 860,
        height: 560,
        child: _lista == null && _erro == null
            ? const Center(child: CircularProgressIndicator())
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_erro != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(_erro!, key: const Key('erroInventario'), style: TextStyle(color: tema.colorScheme.error)),
                    ),
                  if (_aviso != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(_aviso!, key: const Key('avisoInventario')),
                    ),
                  if (_lista != null) Expanded(child: aberto == null ? _semAberto(cores) : _contando(aberto, tema, cores)),
                ],
              ),
      ),
      actions: [
        if (aberto != null) ...[
          TextButton(key: const Key('cancelarInventario'), onPressed: _ocupado ? null : () => _cancelar(aberto), child: const Text('Cancelar contagem')),
          FilledButton(
            key: const Key('aplicarInventario'),
            onPressed: _ocupado || aberto.itensContados == 0 ? null : () => _aplicar(aberto),
            child: const Text('Aplicar ajustes'),
          ),
        ],
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Fechar')),
      ],
    );
  }

  Widget _semAberto(CoresGerentAll cores) {
    final lista = _lista!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Conte o estoque produto por produto. O estoque só muda quando você aplicar, e as vendas feitas durante a contagem continuam valendo.',
          style: TextStyle(color: cores.textoSuave),
        ),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
            child: TextField(
              key: const Key('observacaoInventario'),
              controller: _observacao,
              maxLength: 200,
              decoration: const InputDecoration(labelText: 'Observação (opcional)', counterText: ''),
            ),
          ),
          const SizedBox(width: 12),
          FilledButton.icon(
            key: const Key('iniciarInventario'),
            onPressed: _ocupado ? null : _iniciar,
            icon: const Icon(Icons.playlist_add_check),
            label: const Text('Iniciar contagem'),
          ),
        ]),
        const Divider(height: 28),
        Text('Contagens anteriores', style: TextStyle(color: cores.textoSuave, fontWeight: FontWeight.w600)),
        const SizedBox(height: 6),
        Expanded(
          child: lista.isEmpty
              ? Center(child: Text('Nenhuma contagem ainda.', key: const Key('inventarioVazio'), style: TextStyle(color: cores.textoSuave)))
              : ListView(children: [
                  for (final i in lista)
                    ListTile(
                      key: Key('historicoInventario-${i.numero}'),
                      dense: true,
                      title: Text('Inventário nº ${i.numero} · ${i.situacao.rotulo}'
                          '${i.observacao == null ? '' : ' · ${i.observacao}'}'),
                      subtitle: Text('${dataBr(i.abertoEm)}${i.abertoPor == null ? '' : ' · ${i.abertoPor}'}'
                          ' · ${i.itensContados} contados, ${i.itensComDiferenca} com diferença'),
                      trailing: i.situacao == SituacaoDoInventario.aplicado ? Text(dinheiro(i.valorDaDiferenca)) : null,
                    ),
                ]),
        ),
      ],
    );
  }

  Widget _contando(Inventario inv, ThemeData tema, CoresGerentAll cores) {
    final produto = _produto;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (inv.observacao != null) Padding(padding: const EdgeInsets.only(bottom: 6), child: Text(inv.observacao!, style: TextStyle(color: cores.textoSuave))),
        Row(children: [
          Expanded(
            child: TextField(
              key: const Key('buscaContagem'),
              controller: _busca,
              focusNode: _focoBusca,
              autofocus: true,
              onSubmitted: (_) => _procurar(),
              decoration: const InputDecoration(
                hintText: 'Leia o código de barras ou digite o nome ou código do produto',
                prefixIcon: Icon(Icons.qr_code_scanner, size: 20),
              ),
            ),
          ),
          const SizedBox(width: 12),
          OutlinedButton(key: const Key('procurarContagem'), onPressed: _procurar, child: const Text('Procurar')),
        ]),
        if (_achados.length > 1)
          SizedBox(
            height: 130,
            child: ListView(children: [
              for (final p in _achados)
                ListTile(
                  key: Key('resultadoContagem-${p.produtoId}'),
                  dense: true,
                  title: Text('${codigoInterno(p.codigo)} · ${p.nome}'),
                  trailing: Text('${quantidade(p.saldo)} ${p.unidade.api}'),
                  onTap: () => _escolher(p),
                ),
            ]),
          ),
        if (produto != null)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Row(children: [
              Expanded(
                child: Text('${produto.nome} (${produto.unidade.api})', style: const TextStyle(fontWeight: FontWeight.w700)),
              ),
              SizedBox(
                width: 150,
                child: TextField(
                  key: const Key('quantidadeContada'),
                  controller: _quantidade,
                  focusNode: _focoQuantidade,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  onSubmitted: (_) => _contar(),
                  decoration: InputDecoration(labelText: 'Contado', suffixText: produto.unidade.api),
                ),
              ),
              const SizedBox(width: 12),
              FilledButton(key: const Key('registrarContagem'), onPressed: _ocupado ? null : _contar, child: const Text('Registrar')),
            ]),
          ),
        const Divider(height: 24),
        Row(children: [
          Expanded(
            child: Text('${inv.itensContados} produto(s) contado(s) · ${inv.itensComDiferenca} com diferença',
                overflow: TextOverflow.ellipsis, style: TextStyle(color: cores.textoSuave)),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: Text('Diferença pelo custo: ${dinheiro(inv.valorDaDiferenca)}',
                key: const Key('valorDaDiferenca'),
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w700)),
          ),
        ]),
        const SizedBox(height: 6),
        Expanded(
          child: inv.itens.isEmpty
              ? Center(child: Text('Nada contado ainda.', key: const Key('contagemVazia'), style: TextStyle(color: cores.textoSuave)))
              : ListView.separated(
                  itemCount: inv.itens.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (_, i) {
                    final item = inv.itens[i];
                    final cor = item.diferenca == 0 ? null : (item.diferenca > 0 ? Colors.green.shade600 : tema.colorScheme.error);
                    return Padding(
                      key: Key('itemContado-${item.produtoId}'),
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(children: [
                        SizedBox(width: 60, child: Text(codigoInterno(item.produtoCodigo), style: TextStyle(color: cores.textoSuave))),
                        Expanded(child: Text(item.produtoNome, overflow: TextOverflow.ellipsis)),
                        SizedBox(width: 110, child: Text('Sistema ${quantidade(item.saldoNaContagem)}', textAlign: TextAlign.right, style: TextStyle(color: cores.textoSuave))),
                        SizedBox(width: 110, child: Text('Contado ${quantidade(item.contado)}', textAlign: TextAlign.right)),
                        SizedBox(
                          width: 110,
                          child: Text(
                            item.diferenca == 0 ? 'Bateu' : '${item.diferenca > 0 ? '+' : '−'}${quantidade(item.diferenca.abs())} ${item.unidade.api}',
                            textAlign: TextAlign.right,
                            style: TextStyle(color: cor, fontWeight: FontWeight.w700),
                          ),
                        ),
                        SizedBox(width: 90, child: Text(item.diferenca == 0 ? '' : dinheiro(item.valorDaDiferenca), textAlign: TextAlign.right)),
                        IconButton(
                          key: Key('removerItem-${item.produtoId}'),
                          tooltip: 'Tirar da contagem',
                          icon: const Icon(Icons.close, size: 18),
                          onPressed: _ocupado ? null : () => _rodar(() => widget.api.removerDoInventario(inv.id, item.produtoId)),
                        ),
                      ]),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
