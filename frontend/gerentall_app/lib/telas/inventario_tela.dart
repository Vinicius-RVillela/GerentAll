import 'package:flutter/material.dart';

import '../api/api_cliente.dart';
import '../modelos/estoque.dart';
import '../modelos/produto.dart';
import '../tema.dart';
import '../widgets/fundo.dart';
import '../widgets/leitor_de_codigo.dart';

/// Uma contagem já resolvida nesta visita à tela, para a lista de baixo.
class _Contado {
  const _Contado(this.nome, this.unidade, this.antes, this.contado);

  final String nome;
  final String unidade;
  final double antes;
  final double contado;
}

/// Celular como coletor: ler o código do produto na prateleira, ver o saldo
/// do sistema, digitar quanto tem de verdade e gravar o ajuste.
/// Só Gestão (a API recusa o ajuste do Operador).
class InventarioTela extends StatefulWidget {
  const InventarioTela({super.key, required this.api, this.abrirLeitor = abrirCamera});

  final ApiCliente api;

  /// Nos testes, entra um código pronto no lugar da câmera.
  final AbrirLeitor abrirLeitor;

  @override
  State<InventarioTela> createState() => _InventarioTelaState();
}

class _InventarioTelaState extends State<InventarioTela> {
  final _contagem = TextEditingController();
  final _focoContagem = FocusNode();

  bool _buscando = false;
  bool _gravando = false;
  String? _mensagem;

  /// O produto lido (ou vários, se o termo digitado achou mais de um).
  List<SaldoDeEstoque> _achados = [];
  SaldoDeEstoque? _produto;
  final _feitos = <_Contado>[];

  @override
  void dispose() {
    _contagem.dispose();
    _focoContagem.dispose();
    super.dispose();
  }

  Future<String> _buscar(String codigo) async {
    setState(() {
      _buscando = true;
      _mensagem = null;
      _produto = null;
      _achados = [];
    });
    try {
      // EAN completo acha um só; um número curto é o código interno; texto, o nome.
      final achados = await widget.api.listarEstoque(busca: codigo);
      if (!mounted) return '';
      setState(() {
        _achados = achados;
        if (achados.length == 1) _escolher(achados.first);
        if (achados.isEmpty) _mensagem = 'Nenhum produto com o código $codigo.';
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _mensagem = e.mensagem);
    } finally {
      if (mounted) setState(() => _buscando = false);
    }
    return _mensagem ?? '';
  }

  void _escolher(SaldoDeEstoque s) {
    _produto = s;
    _contagem.clear();
    // O teclado já abre na contagem: ler, digitar, gravar.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focoContagem.requestFocus();
    });
  }

  Future<void> _gravar() async {
    final p = _produto;
    if (p == null) return;
    final contado = lerNumeroBr(_contagem.text);
    if (contado == null || contado < 0) {
      setState(() => _mensagem = 'Digite quanto tem na prateleira (0 ou mais).');
      return;
    }
    if (p.unidade == Unidade.un && contado != contado.roundToDouble()) {
      setState(() => _mensagem = '${p.nome} é vendido por unidade: digite um número inteiro.');
      return;
    }

    // Igual ao sistema: não há ajuste a gravar (a API recusaria).
    if ((contado - p.saldo).abs() < 0.0005) {
      setState(() {
        _feitos.insert(0, _Contado(p.nome, p.unidade.api, p.saldo, contado));
        _mensagem = '${p.nome}: confere com o sistema, nada a ajustar.';
        _produto = null;
        _achados = [];
      });
      return;
    }

    setState(() => _gravando = true);
    try {
      await widget.api.movimentarEstoque(p.produtoId, 'ajuste', {
        'saldoContado': contado,
        'motivo': 'Inventário pelo celular',
      });
      if (!mounted) return;
      final dif = contado - p.saldo;
      setState(() {
        _feitos.insert(0, _Contado(p.nome, p.unidade.api, p.saldo, contado));
        _mensagem = '${p.nome}: saldo ajustado de ${quantidade(p.saldo)} para ${quantidade(contado)} '
            '(${dif > 0 ? '+' : '−'}${quantidade(dif.abs())} ${p.unidade.api}).';
        _produto = null;
        _achados = [];
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _mensagem = e.mensagem);
    } finally {
      if (mounted) setState(() => _gravando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);
    final p = _produto;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
      child: ListView(
        children: [
          Text('Inventário', style: tema.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(height: 2),
          Text('Leia o código do produto, conte e grave o que tem na prateleira',
              style: tema.textTheme.bodyMedium?.copyWith(color: cores.textoSuave)),
          const SizedBox(height: 14),
          CampoDeCodigo(
            rotulo: 'Código de barras ou código interno',
            habilitado: !_buscando && !_gravando,
            aoInformar: _buscar,
            aoAbrirCamera: () => widget.abrirLeitor(context, aoLer: _buscar),
          ),
          if (_buscando) const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator())),
          if (_mensagem != null) ...[
            const SizedBox(height: 10),
            Text(_mensagem!, key: const Key('mensagemInventario'), style: const TextStyle(fontWeight: FontWeight.w700)),
          ],
          // Achou mais de um (busca pelo nome): a pessoa escolhe.
          if (p == null && _achados.length > 1) ...[
            const SizedBox(height: 10),
            for (final s in _achados)
              ListTile(
                key: Key('escolher-${s.produtoId}'),
                title: Text(s.nome),
                subtitle: Text('Código ${codigoInterno(s.codigo)}'),
                onTap: () => setState(() => _escolher(s)),
              ),
          ],
          if (p != null) ...[
            const SizedBox(height: 14),
            Cartao(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(p.nome, key: const Key('produtoLido'),
                      style: tema.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                  Text('Código ${codigoInterno(p.codigo)}${p.categoriaNome == null ? '' : ' · ${p.categoriaNome}'}',
                      style: tema.textTheme.bodySmall?.copyWith(color: cores.textoSuave)),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      const Text('No sistema: '),
                      Text('${quantidade(p.saldo)} ${p.unidade.api}',
                          key: const Key('saldoDoSistema'), style: const TextStyle(fontWeight: FontWeight.w800)),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    key: const Key('contagem'),
                    controller: _contagem,
                    focusNode: _focoContagem,
                    keyboardType: TextInputType.numberWithOptions(decimal: p.unidade != Unidade.un),
                    textInputAction: TextInputAction.done,
                    decoration: InputDecoration(labelText: 'Contei (${p.unidade.api})'),
                    onSubmitted: (_) => _gravar(),
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    key: const Key('gravarContagem'),
                    onPressed: _gravando ? null : _gravar,
                    icon: _gravando
                        ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.check),
                    label: const Text('Gravar contagem'),
                  ),
                ],
              ),
            ),
          ],
          if (_feitos.isNotEmpty) ...[
            const SizedBox(height: 18),
            Text('Contados agora', style: tema.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
            for (final f in _feitos)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(f.nome),
                trailing: f.antes == f.contado
                    // Bateu com o sistema: ícone de verdade, não um caractere ✓.
                    ? Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('${quantidade(f.contado)} ${f.unidade}'),
                          const SizedBox(width: 6),
                          Icon(Icons.check_circle, size: 18, color: tema.colorScheme.primary,
                              semanticLabel: 'confere com o sistema'),
                        ],
                      )
                    : Text('${quantidade(f.antes)} → ${quantidade(f.contado)} ${f.unidade}'),
              ),
          ],
        ],
      ),
    );
  }
}
