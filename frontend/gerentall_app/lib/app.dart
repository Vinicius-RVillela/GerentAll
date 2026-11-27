import 'package:flutter/material.dart';

import 'api/api_cliente.dart';
import 'tema.dart';
import 'telas/em_construcao_tela.dart';
import 'telas/fornecedores_tela.dart';

class GerentAllApp extends StatelessWidget {
  const GerentAllApp({super.key, required this.api});

  final ApiCliente api;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'GerentAll',
      debugShowCheckedModeBanner: false,
      theme: temaClaro(),
      darkTheme: temaEscuro(),
      themeMode: ThemeMode.system,
      home: ShellPrincipal(api: api),
    );
  }
}

/// A moldura do app: menu lateral à esquerda e a tela escolhida à direita.
class ShellPrincipal extends StatefulWidget {
  const ShellPrincipal({super.key, required this.api});

  final ApiCliente api;

  @override
  State<ShellPrincipal> createState() => _ShellPrincipalState();
}

class _ShellPrincipalState extends State<ShellPrincipal> {
  int _selecionado = 0;

  @override
  Widget build(BuildContext context) {
    final telas = <Widget>[
      FornecedoresTela(api: widget.api),
      const EmConstrucaoTela(titulo: 'Categorias'),
      const EmConstrucaoTela(titulo: 'Produtos'),
    ];

    return Scaffold(
      body: Row(
        children: [
          NavigationRail(
            selectedIndex: _selecionado,
            onDestinationSelected: (i) => setState(() => _selecionado = i),
            labelType: NavigationRailLabelType.all,
            leading: const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: _Logo(),
            ),
            destinations: const [
              NavigationRailDestination(
                icon: Icon(Icons.local_shipping_outlined),
                selectedIcon: Icon(Icons.local_shipping),
                label: Text('Fornecedores'),
              ),
              NavigationRailDestination(
                icon: Icon(Icons.category_outlined),
                selectedIcon: Icon(Icons.category),
                label: Text('Categorias'),
              ),
              NavigationRailDestination(
                icon: Icon(Icons.inventory_2_outlined),
                selectedIcon: Icon(Icons.inventory_2),
                label: Text('Produtos'),
              ),
            ],
          ),
          const VerticalDivider(width: 1),
          Expanded(child: telas[_selecionado]),
        ],
      ),
    );
  }
}

class _Logo extends StatelessWidget {
  const _Logo();

  @override
  Widget build(BuildContext context) {
    final cores = Theme.of(context).colorScheme;
    return Column(
      children: [
        CircleAvatar(
          radius: 22,
          backgroundColor: cores.primary,
          child: Icon(Icons.storefront, color: cores.onPrimary),
        ),
        const SizedBox(height: 6),
        Text(
          'GerentAll',
          style: Theme.of(context)
              .textTheme
              .labelMedium
              ?.copyWith(fontWeight: FontWeight.w800, color: cores.primary),
        ),
      ],
    );
  }
}
