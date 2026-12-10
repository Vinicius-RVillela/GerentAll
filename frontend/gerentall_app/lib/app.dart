import 'dart:io';

import 'package:flutter/material.dart';

import 'api/api_cliente.dart';
import 'aparencia.dart';
import 'modelos/sessao.dart';
import 'servidores.dart';
import 'tema.dart';
import 'telas/categorias_tela.dart';
import 'telas/clientes_tela.dart';
import 'telas/configuracoes_tela.dart';
import 'telas/contas_a_pagar_tela.dart';
import 'telas/em_construcao_tela.dart';
import 'telas/fornecedores_tela.dart';
import 'telas/login_tela.dart';
import 'telas/estoque_tela.dart';
import 'telas/notas_tela.dart';
import 'telas/painel_tela.dart';
import 'telas/pedidos_tela.dart';
import 'telas/produtos_tela.dart';
import 'telas/relatorios_tela.dart';
import 'telas/shell_celular.dart';
import 'telas/usuarios_tela.dart';
import 'widgets/fundo.dart';
import 'widgets/leitor_de_codigo.dart';
import 'widgets/relogio.dart';

class GerentAllApp extends StatefulWidget {
  const GerentAllApp({
    super.key,
    required this.api,
    this.relogioAoVivo = true,
    this.sessaoInicial,
    this.servidor,
    this.avisoInicial,
    this.celular,
    this.abrirLeitor = abrirCamera,
    this.lerQr = lerQrCode,
  });

  final ApiCliente api;

  /// Servidor escolhido e endereço do servidor de teste (salvos no computador).
  /// Sem isso (testes), começa no servidor principal e não salva nada.
  final PreferenciasDeServidor? servidor;

  /// Nos testes, abre o app já logado.
  final Sessao? sessaoInicial;

  /// false nos testes, para o relógio não ficar redesenhando a tela.
  final bool relogioAoVivo;

  /// Mensagem para mostrar ao abrir (ex.: resultado da última atualização).
  final String? avisoInicial;

  /// true: o app de coletor (Início, Estoque, Conferir e Inventário, com a
  /// câmera). Sem valor, decide pelo aparelho: Android e iPhone são celular;
  /// Linux e Windows ficam com as telas grandes de sempre.
  final bool? celular;

  /// No celular, lê o QR code do computador para conectar à loja.
  final LerQrCode lerQr;

  /// A câmera que lê o código de barras; nos testes, códigos prontos.
  final AbrirLeitor abrirLeitor;

  @override
  State<GerentAllApp> createState() => _GerentAllAppState();
}

class _GerentAllAppState extends State<GerentAllApp> {
  final _aparencia = AparenciaController();
  final _mensagens = GlobalKey<ScaffoldMessengerState>();
  final _navegador = GlobalKey<NavigatorState>();
  late final _servidor = widget.servidor ?? PreferenciasDeServidor();
  Sessao? _sessao;

  @override
  void initState() {
    super.initState();
    _sessao = widget.sessaoInicial;
    widget.api.token = _sessao?.token;
    widget.api.sessao = _sessao;
    widget.api.aoSessaoExpirar = _sessaoExpirou;
    if (widget.avisoInicial case final aviso?) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _mensagens.currentState?.showSnackBar(
            SnackBar(content: Text(aviso), duration: const Duration(seconds: 8)),
          ));
    }
  }

  void _sair() {
    widget.api.sair();
    setState(() => _sessao = null);
  }

  // A API recusou o token no meio do uso: fecha diálogos abertos e volta ao login.
  void _sessaoExpirou() {
    if (_sessao == null) return;
    _navegador.currentState?.popUntil((rota) => rota.isFirst);
    _sair();
    _mensagens.currentState?.showSnackBar(
      const SnackBar(content: Text('Sua sessão expirou ou a senha foi trocada. Entre de novo.')),
    );
  }

  @override
  void dispose() {
    _aparencia.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // ListenableBuilder reconstrói o MaterialApp quando o modo escuro muda.
    return ListenableBuilder(
      listenable: _aparencia,
      builder: (context, _) => Aparencia(
        controller: _aparencia,
        child: MaterialApp(
          scaffoldMessengerKey: _mensagens,
          navigatorKey: _navegador,
          title: 'GerentAll',
          debugShowCheckedModeBanner: false,
          theme: temaClaro(cores: _aparencia.branco ? CoresGerentAll.branco : CoresGerentAll.claro),
          darkTheme: temaEscuro(),
          themeMode: _aparencia.modoEscuro ? ThemeMode.dark : ThemeMode.light,
          home: _sessao == null
              ? LoginTela(
                  api: widget.api,
                  servidor: _servidor,
                  aoEntrar: (sessao) => setState(() => _sessao = sessao),
                  lerQrCode: (widget.celular ?? _ehCelular) ? widget.lerQr : null,
                )
              : (widget.celular ?? _ehCelular)
                  ? ShellCelular(api: widget.api, sessao: _sessao!, aoSair: _sair, abrirLeitor: widget.abrirLeitor)
                  : ShellPrincipal(
                      api: widget.api,
                      sessao: _sessao!,
                      servidor: _servidor,
                      aoSair: _sair,
                      relogioAoVivo: widget.relogioAoVivo,
                    ),
        ),
      ),
    );
  }
}

// Platform (o sistema de verdade), não defaultTargetPlatform: no flutter test
// ele finge ser Android, e os testes das telas de computador virariam celular.
bool get _ehCelular => Platform.isAndroid || Platform.isIOS;

enum _Acesso { todos, gestao, admin }

/// Uma entrada do menu lateral.
class _Destino {
  const _Destino(this.titulo, this.icone, this.iconeSelecionado,
      {this.area = 'Cadastros', this.acesso = _Acesso.todos});

  final String titulo;

  /// Quem vê no menu (a API também recusa quem não pode).
  final _Acesso acesso;

  bool liberadoPara(Sessao s) => switch (acesso) {
        _Acesso.todos => true,
        _Acesso.gestao => s.ehGestao,
        _Acesso.admin => s.ehAdministrador,
      };

  /// Grupo do menu ("Cadastros", "Estoque").
  final String area;
  final IconData icone;
  final IconData iconeSelecionado;
}

const _destinos = [
  _Destino('Início', Icons.space_dashboard_outlined, Icons.space_dashboard, area: 'Visão geral'),
  _Destino('Fornecedores', Icons.local_shipping_outlined, Icons.local_shipping),
  _Destino('Categorias', Icons.category_outlined, Icons.category),
  _Destino('Produtos', Icons.inventory_2_outlined, Icons.inventory_2),
  // O Operador consulta (para o caixa); cadastrar e devolver é de Gestão.
  _Destino('Clientes', Icons.people_alt_outlined, Icons.people_alt),
  _Destino('Estoque', Icons.warehouse_outlined, Icons.warehouse, area: 'Estoque'),
  // A nota mostra o custo de cada item: só Gestão, até para consultar.
  _Destino('Notas de entrada', Icons.receipt_long_outlined, Icons.receipt_long, area: 'Estoque', acesso: _Acesso.gestao),
  _Destino('Relatórios', Icons.insights_outlined, Icons.insights, area: 'Gestão', acesso: _Acesso.gestao),
  _Destino('Contas a pagar', Icons.payments_outlined, Icons.payments, area: 'Gestão', acesso: _Acesso.gestao),
  _Destino('Pedidos de compra', Icons.shopping_cart_outlined, Icons.shopping_cart, area: 'Gestão', acesso: _Acesso.gestao),
  _Destino('Usuários', Icons.group_outlined, Icons.group, area: 'Gestão', acesso: _Acesso.admin),
];

/// Posição da tela de Estoque no menu (os alertas do Início levam para lá).
const _estoque = 5;

/// Posição de Contas a pagar no menu (o indicador do Início leva para lá).
const _contas = 8;

/// A moldura do app, no estilo do quadro do Jira: menu lateral à
/// esquerda, barra superior com os controles e o relógio, e o conteúdo.
class ShellPrincipal extends StatefulWidget {
  const ShellPrincipal({
    super.key,
    required this.api,
    required this.sessao,
    required this.servidor,
    required this.aoSair,
    this.relogioAoVivo = true,
  });

  final ApiCliente api;
  final Sessao sessao;
  final PreferenciasDeServidor servidor;
  final VoidCallback aoSair;
  final bool relogioAoVivo;

  @override
  State<ShellPrincipal> createState() => _ShellPrincipalState();
}

class _ShellPrincipalState extends State<ShellPrincipal> {
  /// Item do menu aberto; -1 é a tela de Configurações (fora do menu).
  static const _configuracoes = -1;
  int _selecionado = 0;

  Widget _tela() => switch (_selecionado) {
    _configuracoes => ConfiguracoesTela(
      api: widget.api,
      sessao: widget.sessao,
      servidor: widget.servidor,
      aoTrocarServidor: widget.aoSair,
    ),
    0 => PainelTela(
      api: widget.api,
      aoSessaoExpirar: widget.aoSair,
      aoAbrirEstoque: () => setState(() => _selecionado = _estoque),
      mostrarContas: widget.sessao.ehGestao,
      aoAbrirContas: () => setState(() => _selecionado = _contas),
    ),
    1 => FornecedoresTela(api: widget.api, aoSessaoExpirar: widget.aoSair),
    2 => CategoriasTela(api: widget.api, aoSessaoExpirar: widget.aoSair),
    3 => ProdutosTela(api: widget.api, aoSessaoExpirar: widget.aoSair),
    4 => ClientesTela(api: widget.api, aoSessaoExpirar: widget.aoSair),
    _estoque => EstoqueTela(api: widget.api, sessao: widget.sessao, aoSessaoExpirar: widget.aoSair),
    6 => NotasTela(api: widget.api, aoSessaoExpirar: widget.aoSair),
    7 => RelatoriosTela(api: widget.api, aoSessaoExpirar: widget.aoSair),
    _contas => ContasAPagarTela(api: widget.api, aoSessaoExpirar: widget.aoSair),
    9 => PedidosTela(api: widget.api, aoSessaoExpirar: widget.aoSair),
    10 => UsuariosTela(api: widget.api, aoSessaoExpirar: widget.aoSair),
    _ => EmConstrucaoTela(titulo: _destinos[_selecionado].titulo),
  };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          const Positioned.fill(child: Fundo()),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: _corpo()),
                const SizedBox(height: 10),
                _BoasVindas(sessao: widget.sessao),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _corpo() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _MenuLateral(
          selecionado: _selecionado,
          aoSelecionar: (i) => setState(() => _selecionado = i),
          sessao: widget.sessao,
          aoSair: widget.aoSair,
          aoAbrirConfiguracoes: () =>
              setState(() => _selecionado = _configuracoes),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _BarraSuperior(
                area: _selecionado == _configuracoes ? 'Sistema' : _destinos[_selecionado].area,
                secao: _selecionado == _configuracoes
                    ? 'Configurações'
                    : _destinos[_selecionado].titulo,
                relogioAoVivo: widget.relogioAoVivo,
                servidorDeTeste: widget.api.servidorDeTeste,
              ),
              const SizedBox(height: 14),
              Expanded(child: Painel(child: _tela())),
            ],
          ),
        ),
      ],
    );
  }
}

/// A frase de boas-vindas, centralizada embaixo de tudo.
class _BoasVindas extends StatelessWidget {
  const _BoasVindas({required this.sessao});

  final Sessao sessao;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final quem = sessao.ehAdministrador
        ? 'Administrador'
        : sessao.nome.split(' ').first;
    return Text(
      // "Boas-vindas" serve para qualquer pessoa ("bem-vindo" é só masculino).
      'Boas-vindas, $quem',
      textAlign: TextAlign.center,
      style: tema.textTheme.titleSmall?.copyWith(
        fontWeight: FontWeight.w600,
        color: CoresGerentAll.of(context).textoSuave,
        letterSpacing: 0.3,
      ),
    );
  }
}

class _MenuLateral extends StatelessWidget {
  const _MenuLateral({
    required this.selecionado,
    required this.aoSelecionar,
    required this.sessao,
    required this.aoSair,
    required this.aoAbrirConfiguracoes,
  });

  final int selecionado;
  final ValueChanged<int> aoSelecionar;
  final Sessao sessao;
  final VoidCallback aoSair;
  final VoidCallback aoAbrirConfiguracoes;

  /// O item abre um grupo novo se o último item visível antes dele é de outro grupo.
  bool _primeiroDoGrupo(int i) {
    for (var j = i - 1; j >= 0; j--) {
      if (_destinos[j].liberadoPara(sessao)) return _destinos[j].area != _destinos[i].area;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);

    return SizedBox(
      width: 236,
      child: Painel(
        padding: const EdgeInsets.fromLTRB(12, 18, 12, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Cabeçalho: logo + nome do sistema, como o "Beyond Gravity" do Jira.
            Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(10),
                    gradient: const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [Paleta.laranja, Paleta.pessego],
                    ),
                  ),
                  child: const Icon(
                    Icons.storefront,
                    color: Colors.white,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'GerentAll',
                        style: tema.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        'Mercadinho',
                        style: tema.textTheme.bodySmall?.copyWith(
                          color: cores.textoSuave,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 26),
            for (var i = 0; i < _destinos.length; i++)
              if (_destinos[i].liberadoPara(sessao)) ...[
              // Título do grupo quando ele começa (o anterior visível pode ser de outro grupo).
              if (_primeiroDoGrupo(i))
                Padding(
                  padding: EdgeInsets.only(left: 10, bottom: 8, top: i == 0 ? 0 : 18),
                  child: Text(
                    _destinos[i].area,
                    style: tema.textTheme.labelMedium?.copyWith(
                      color: cores.textoSuave,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              _ItemMenu(
                destino: _destinos[i],
                selecionado: i == selecionado,
                aoTocar: () => aoSelecionar(i),
              ),
            ],
            const Spacer(),
            _Usuario(
              sessao: sessao,
              aoSair: aoSair,
              aoAbrirConfiguracoes: aoAbrirConfiguracoes,
            ),
          ],
        ),
      ),
    );
  }
}

class _ItemMenu extends StatelessWidget {
  const _ItemMenu({
    required this.destino,
    required this.selecionado,
    required this.aoTocar,
  });

  final _Destino destino;
  final bool selecionado;
  final VoidCallback aoTocar;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);
    final corTexto = selecionado
        ? tema.colorScheme.onSurface
        : cores.textoSuave;

    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Material(
        color: selecionado
            ? Paleta.laranja.withValues(alpha: 0.18)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: aoTocar,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              // A barrinha laranja à esquerda marca o item atual, como no Jira.
              border: Border(
                left: BorderSide(
                  color: selecionado ? Paleta.laranja : Colors.transparent,
                  width: 3,
                ),
              ),
            ),
            child: Row(
              children: [
                Icon(
                  selecionado ? destino.iconeSelecionado : destino.icone,
                  size: 20,
                  color: selecionado ? Paleta.laranja : cores.textoSuave,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    destino.titulo,
                    overflow: TextOverflow.ellipsis,
                    style: tema.textTheme.bodyMedium?.copyWith(
                      color: corTexto,
                      fontWeight: selecionado
                          ? FontWeight.w700
                          : FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _BarraSuperior extends StatelessWidget {
  const _BarraSuperior({
    required this.area,
    required this.secao,
    required this.relogioAoVivo,
    this.servidorDeTeste = false,
  });

  final String area;
  final String secao;
  final bool relogioAoVivo;
  final bool servidorDeTeste;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);
    final aparencia = Aparencia.of(context);

    return Painel(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
      child: LayoutBuilder(
        builder: (context, limites) {
          // Em janelas estreitas, os botões mostram só o ícone.
          final compacto = limites.maxWidth < 760;
          return Row(
            children: [
              Expanded(
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: '$area  /  ',
                        style: TextStyle(color: cores.textoSuave),
                      ),
                      TextSpan(
                        text: secao,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                  overflow: TextOverflow.ellipsis,
                  style: tema.textTheme.bodyMedium,
                ),
              ),
              if (servidorDeTeste) ...[
                Tooltip(
                  message: 'Conectado ao servidor de teste',
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: Paleta.pessego,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: const Text(
                      'Servidor de teste',
                      style: TextStyle(
                        color: Color(0xFF5C3700),
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 18),
              ],
              Tooltip(
                message: 'Estilo das janelas',
                child: SegmentedButton<bool>(
                  showSelectedIcon: false,
                  segments: [
                    ButtonSegment(
                      value: true,
                      icon: const Icon(Icons.blur_on, size: 18),
                      label: compacto ? null : const Text('Vidro'),
                      tooltip: compacto ? 'Vidro' : null,
                    ),
                    ButtonSegment(
                      value: false,
                      icon: const Icon(Icons.crop_square, size: 18),
                      label: compacto ? null : const Text('Comum'),
                      tooltip: compacto ? 'Comum' : null,
                    ),
                  ],
                  selected: {aparencia.vidro},
                  onSelectionChanged: (s) => aparencia.vidro = s.first,
                ),
              ),
              const SizedBox(width: 12),
              Tooltip(
                message: aparencia.branco ? 'Voltar ao visual colorido' : 'Visual todo branco',
                child: IconButton(
                  key: const Key('modoBranco'),
                  isSelected: aparencia.branco,
                  onPressed: () => aparencia.branco = !aparencia.branco,
                  icon: const Icon(Icons.crop_square_outlined, size: 20),
                  selectedIcon: const Icon(Icons.square_rounded, size: 20, color: Paleta.laranja),
                  style: IconButton.styleFrom(side: BorderSide(color: cores.controleBorda)),
                ),
              ),
              const SizedBox(width: 12),
              Icon(
                aparencia.modoEscuro ? Icons.dark_mode : Icons.light_mode,
                size: 20,
                color: aparencia.modoEscuro ? Paleta.lavanda : Paleta.laranja,
              ),
              const SizedBox(width: 6),
              Tooltip(
                message: 'Modo escuro',
                child: Switch(
                  value: aparencia.modoEscuro,
                  onChanged: (v) => aparencia.modoEscuro = v,
                ),
              ),
              const SizedBox(width: 18),
              Container(width: 1, height: 34, color: cores.controleBorda),
              const SizedBox(width: 18),
              Relogio(aoVivo: relogioAoVivo),
            ],
          );
        },
      ),
    );
  }
}

/// Rodapé do menu: quem está logado e o botão de sair. Clicar no nome
/// abre um balão com "Configurações".
class _Usuario extends StatelessWidget {
  const _Usuario({
    required this.sessao,
    required this.aoSair,
    required this.aoAbrirConfiguracoes,
  });

  final Sessao sessao;
  final VoidCallback aoSair;
  final VoidCallback aoAbrirConfiguracoes;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);
    return Row(
      children: [
        Expanded(
          child: PopupMenuButton<String>(
            key: const Key('menuUsuario'),
            tooltip: 'Opções da conta',
            position: PopupMenuPosition.over,
            offset: const Offset(0, -64),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            color: tema.colorScheme.surface,
            onSelected: (_) => aoAbrirConfiguracoes(),
            itemBuilder: (_) => const [
              PopupMenuItem(
                value: 'configuracoes',
                child: Row(
                  children: [
                    Icon(Icons.settings_outlined, size: 20),
                    SizedBox(width: 10),
                    Text('Configurações'),
                  ],
                ),
              ),
            ],
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 17,
                    backgroundColor: Paleta.ardosia,
                    child: Text(
                      sessao.nome.characters.first.toUpperCase(),
                      style: const TextStyle(
                        color: Paleta.pessego,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          sessao.nome,
                          overflow: TextOverflow.ellipsis,
                          style: tema.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          sessao.perfil,
                          style: tema.textTheme.bodySmall?.copyWith(
                            color: cores.textoSuave,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        IconButton(
          tooltip: 'Sair',
          onPressed: aoSair,
          icon: Icon(Icons.logout, size: 20, color: cores.textoSuave),
        ),
      ],
    );
  }
}
