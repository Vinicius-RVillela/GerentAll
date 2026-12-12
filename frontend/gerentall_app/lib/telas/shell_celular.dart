import 'package:flutter/material.dart';

import '../api/api_cliente.dart';
import '../modelos/sessao.dart';
import '../tema.dart';
import '../widgets/fundo.dart';
import '../widgets/leitor_de_codigo.dart';
import 'conferir_recebimento_tela.dart';
import 'estoque_tela.dart';
import 'inventario_tela.dart';
import 'leitor_do_caixa_tela.dart';
import 'painel_tela.dart';

/// Uma aba do celular.
class _Aba {
  const _Aba(this.titulo, this.icone, this.iconeSelecionado, {this.soGestao = false});

  final String titulo;
  final IconData icone;
  final IconData iconeSelecionado;

  /// Conferir e Inventário lançam no estoque: o Operador não vê (a API também recusa).
  final bool soGestao;
}

const _abas = [
  _Aba('Início', Icons.space_dashboard_outlined, Icons.space_dashboard),
  _Aba('Estoque', Icons.warehouse_outlined, Icons.warehouse),
  // O celular como pistola do caixa (todo perfil: o Operador fica no caixa).
  _Aba('Caixa', Icons.point_of_sale_outlined, Icons.point_of_sale),
  _Aba('Conferir', Icons.fact_check_outlined, Icons.fact_check, soGestao: true),
  _Aba('Inventário', Icons.qr_code_scanner_outlined, Icons.qr_code_scanner, soGestao: true),
];

/// O app no celular, como coletor de dados: só o que se faz andando pela
/// loja com o aparelho na mão. Cadastros, notas e relatórios ficam no
/// computador, onde há tela para as tabelas.
class ShellCelular extends StatefulWidget {
  const ShellCelular({
    super.key,
    required this.api,
    required this.sessao,
    required this.aoSair,
    this.abrirLeitor = abrirCamera,
  });

  final ApiCliente api;
  final Sessao sessao;
  final VoidCallback aoSair;

  /// Nos testes, entra no lugar da câmera.
  final AbrirLeitor abrirLeitor;

  @override
  State<ShellCelular> createState() => _ShellCelularState();
}

class _ShellCelularState extends State<ShellCelular> {
  late final _visiveis = [for (final a in _abas) if (!a.soGestao || widget.sessao.ehGestao) a];
  int _selecionada = 0;

  // Abas já abertas continuam vivas: trocar para o Início no meio da
  // conferência não perde a contagem. As outras só carregam quando abertas.
  final _abertas = <int>{0};

  void _ir(int i) => setState(() {
        _selecionada = i;
        _abertas.add(i);
      });

  void _abrir(String titulo) => _ir(_visiveis.indexWhere((a) => a.titulo == titulo));

  Widget _tela(int i) => switch (_visiveis[i].titulo) {
        'Estoque' => EstoqueTela(api: widget.api, sessao: widget.sessao, aoSessaoExpirar: widget.aoSair),
        'Conferir' => ConferirRecebimentoTela(api: widget.api, abrirLeitor: widget.abrirLeitor),
        'Inventário' => InventarioTela(api: widget.api, abrirLeitor: widget.abrirLeitor),
        'Caixa' => LeitorDoCaixaTela(api: widget.api, abrirLeitor: widget.abrirLeitor),
        _ => PainelTela(api: widget.api, aoSessaoExpirar: widget.aoSair, aoAbrirEstoque: () => _abrir('Estoque')),
      };

  @override
  Widget build(BuildContext context) {
    final cores = CoresGerentAll.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(_visiveis[_selecionada].titulo, style: const TextStyle(fontWeight: FontWeight.w800)),
        actions: [
          if (widget.api.servidorDeTeste)
            const Tooltip(
              message: 'Conectado ao servidor de teste',
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: 6),
                child: Chip(
                  label: Text('Teste', style: TextStyle(color: Color(0xFF5C3700), fontWeight: FontWeight.w800)),
                  backgroundColor: Paleta.pessego,
                  visualDensity: VisualDensity.compact,
                ),
              ),
            ),
          Center(
            child: Text(widget.sessao.nome.split(' ').first, style: TextStyle(color: cores.textoSuave)),
          ),
          IconButton(tooltip: 'Sair', onPressed: widget.aoSair, icon: const Icon(Icons.logout)),
        ],
      ),
      body: Stack(
        children: [
          const Positioned.fill(child: Fundo()),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
              child: Painel(
                child: IndexedStack(
                  index: _selecionada,
                  children: [
                    for (var i = 0; i < _visiveis.length; i++)
                      _abertas.contains(i) ? _tela(i) : const SizedBox.shrink(),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selecionada,
        onDestinationSelected: _ir,
        destinations: [
          for (final a in _visiveis)
            NavigationDestination(icon: Icon(a.icone), selectedIcon: Icon(a.iconeSelecionado), label: a.titulo),
        ],
      ),
    );
  }
}
