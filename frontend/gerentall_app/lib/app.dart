import 'dart:io';

import 'package:flutter/material.dart';

import 'api/api_cliente.dart';
import 'aparencia.dart';
import 'modelos/sessao.dart';
import 'servidores.dart';
import 'tema.dart';
import 'telas/aparencia_opcoes.dart';
import 'telas/auditoria_tela.dart';
import 'telas/categorias_tela.dart';
import 'telas/clientes_tela.dart';
import 'telas/configuracoes_tela.dart';
import 'telas/contas_a_pagar_tela.dart';
import 'telas/contingencia_tela.dart';
import 'telas/em_construcao_tela.dart';
import 'telas/fornecedores_tela.dart';
import 'telas/login_tela.dart';
import 'telas/contas_a_receber_tela.dart';
import 'telas/modulos_tela.dart';
import 'telas/nfce_tela.dart';
import 'telas/estoque_tela.dart';
import 'telas/notas_tela.dart';
import 'telas/painel_tela.dart';
import 'telas/pdv_tela.dart';
import 'telas/pedidos_tela.dart';
import 'telas/produtos_tela.dart';
import 'telas/relatorios_tela.dart';
import 'telas/shell_celular.dart';
import 'telas/terminais_tela.dart';
import 'telas/unidades_tela.dart';
import 'telas/usuarios_tela.dart';
import 'widgets/fundo.dart';
import 'widgets/leitor_de_codigo.dart';
import 'versao.dart';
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
    this.aparencia,
    this.caixaNoApp = true,
  });

  final ApiCliente api;

  /// false no programa de gestão da 2.0: o caixa é o programa GerentAll PDV (9.1), que tem o terminal
  /// registrado. Os testes das telas do caixa ainda usam o caixa dentro deste app.
  final bool caixaNoApp;

  /// Tema, cor, fonte, tamanho da letra e vidro, salvos no computador.
  /// Sem isso (testes), começa no padrão e não salva nada.
  final AparenciaController? aparencia;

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
  late final _aparencia = widget.aparencia ?? AparenciaController();
  final _mensagens = GlobalKey<ScaffoldMessengerState>();
  final _navegador = GlobalKey<NavigatorState>();
  late final _servidor = widget.servidor ?? PreferenciasDeServidor();
  Sessao? _sessao;

  /// O Operador está no PDV (entrou pelo código, na tela de login).
  bool _noPdv = false;

  @override
  void initState() {
    super.initState();
    Paleta.destaque = _aparencia.cor.cor;
    _aparencia.addListener(_aoMudarAparencia);
    _sessao = widget.sessaoInicial;
    if (_sessao case final s?) _aparencia.usarDoUsuario(s.nome);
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
    _aparencia.sair();
    setState(() => _sessao = null);
  }

  // O mesmo tema enquanto modo, cor e fonte não mudam: um ThemeData novo a
  // cada setState (login, saída) redesenharia tudo e animaria a troca à toa.
  ThemeData? _tema;
  Object? _chaveDoTema;

  ThemeData _temaAtual() {
    final chave = (_aparencia.modo, _aparencia.cor, _aparencia.fonte);
    if (chave != _chaveDoTema || _tema == null) {
      _chaveDoTema = chave;
      _tema = temaDoApp(_aparencia);
    }
    return _tema!;
  }

  // A API recusou o token no meio do uso: fecha diálogos abertos e volta ao login.
  void _sessaoExpirou() {
    if (_sessao == null && !_noPdv) return;
    _navegador.currentState?.popUntil((rota) => rota.isFirst);
    if (_noPdv) {
      _noPdv = false;
      widget.api.sair();
    } else {
      _sair();
    }
    _mensagens.currentState?.showSnackBar(
      const SnackBar(content: Text('Sua sessão expirou ou a senha foi trocada. Entre de novo.')),
    );
  }

  /// A cor principal mudou: `Paleta.destaque` não avisa ninguém sozinha
  /// (é um valor comum, não um tema), então todo widget é redesenhado uma vez.
  /// Só acontece quando o usuário troca a cor; o resto do tempo não custa nada.
  void _aoMudarAparencia() {
    final cor = _aparencia.cor.cor;
    if (cor == Paleta.destaque) return;
    Paleta.destaque = cor;
    void redesenhar(Element e) {
      e.markNeedsBuild();
      e.visitChildren(redesenhar);
    }

    (context as Element).visitChildren(redesenhar);
  }

  void _entrou(Sessao sessao) {
    _aparencia.usarDoUsuario(sessao.nome);
    setState(() => _sessao = sessao);
  }

  /// O Operador entrou com o código: o caixa abre na janela toda, por cima do
  /// login. Saiu do caixa: volta ao login, sem passar pelo gerenciamento.
  Future<void> _entrouNoPdv(Sessao sessao) async {
    _noPdv = true;
    await _navegador.currentState?.push(MaterialPageRoute<void>(
      builder: (_) => PdvTela(api: widget.api, sessao: sessao, relogioAoVivo: widget.relogioAoVivo),
    ));
    if (_noPdv) {
      _noPdv = false;
      widget.api.sair();
    }
  }

  @override
  void dispose() {
    _aparencia.removeListener(_aoMudarAparencia);
    // Quem passou o controller (main, testes) cuida dele.
    if (widget.aparencia == null) _aparencia.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // ListenableBuilder reconstrói o MaterialApp quando a aparência muda.
    return ListenableBuilder(
      listenable: _aparencia,
      builder: (context, _) => Aparencia(
        controller: _aparencia,
        child: MaterialApp(
          scaffoldMessengerKey: _mensagens,
          navigatorKey: _navegador,
          title: 'GerentAll',
          debugShowCheckedModeBanner: false,
          theme: _temaAtual(),
          // O tamanho da letra escolhido multiplica o do sistema.
          builder: (context, filho) {
            final mq = MediaQuery.of(context);
            final escala = mq.textScaler.scale(100) / 100 * _aparencia.tamanhoDaLetra;
            return MediaQuery(
              data: mq.copyWith(textScaler: TextScaler.linear(escala)),
              // Os painéis de vidro dividem um desfoque só (ver Painel).
              child: BackdropGroup(child: filho!),
            );
          },
          home: _sessao == null
              ? LoginTela(
                  api: widget.api,
                  servidor: _servidor,
                  aoEntrar: _entrou,
                  aoEntrarNoPdv: (widget.celular ?? _ehCelular) || !widget.caixaNoApp ? null : _entrouNoPdv,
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
      {this.area = 'Cadastros', this.acesso = _Acesso.todos, this.modulo});

  final String titulo;

  /// Quem vê no menu (a API também recusa quem não pode).
  final _Acesso acesso;

  /// O módulo que precisa estar ligado para o item aparecer (null: sempre aparece).
  final String? modulo;

  bool liberadoPara(Sessao s, Set<String> modulosLigados) =>
      (modulo == null || modulosLigados.contains(modulo)) &&
      switch (acesso) {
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
  _Destino('Contas a receber', Icons.account_balance_wallet_outlined, Icons.account_balance_wallet, area: 'Gestão', acesso: _Acesso.gestao),
  _Destino('Pedidos de compra', Icons.shopping_cart_outlined, Icons.shopping_cart, area: 'Gestão', acesso: _Acesso.gestao),
  _Destino('Usuários', Icons.group_outlined, Icons.group, area: 'Gestão', acesso: _Acesso.admin),
  // A 2.0 (7b): o que só o Admin configura, e a conferência da contingência.
  _Destino('Ramo e módulos', Icons.tune_outlined, Icons.tune, area: 'Sistema', acesso: _Acesso.admin),
  _Destino('Unidades', Icons.straighten_outlined, Icons.straighten, area: 'Sistema', acesso: _Acesso.admin),
  _Destino('Terminais', Icons.point_of_sale_outlined, Icons.point_of_sale, area: 'Sistema', acesso: _Acesso.admin),
  _Destino('Auditoria', Icons.fact_check_outlined, Icons.fact_check, area: 'Sistema', acesso: _Acesso.admin),
  // Gestão vê e resolve as pendências; só o Admin leva o pacote da reserva para a principal.
  _Destino('Contingência', Icons.sync_problem_outlined, Icons.sync_problem, area: 'Sistema', acesso: _Acesso.gestao),
  // Só aparece com o módulo ligado (desligado de fábrica em todo ramo): a fila e a preparação da NFC-e.
  _Destino('NFC-e', Icons.receipt_outlined, Icons.receipt, area: 'Sistema', acesso: _Acesso.gestao, modulo: 'Nfce'),
];

/// Posição da tela de Estoque no menu (os alertas do Início levam para lá).
const _estoque = 5;

/// Posição de Contas a pagar no menu (o indicador do Início leva para lá).
const _contas = 8;

// Posições usadas pelos atalhos do Início (mudou o menu, confira aqui).
const _produtos = 3;
const _clientes = 4;
const _notas = 6;
const _receber = 9;
const _pedidos = 10;
const _relatorios = 7;
const _usuarios = 11;
const _modulos = 12;
const _unidades = 13;
const _terminais = 14;
const _auditoria = 15;
const _contingencia = 16;
const _nfce = 17;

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

  /// Os módulos ligados, para o menu mostrar só o que a empresa usa. Sem resposta da API: nenhum.
  Set<String> _modulosLigados = const {};

  @override
  void initState() {
    super.initState();
    // Depois do primeiro quadro: o Início pede os dados dele primeiro, o menu completa em seguida.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _carregarModulos();
    });
  }

  Future<void> _carregarModulos() async {
    // O menu só tem um item que depende de módulo (a NFC-e, da gestão).
    if (!widget.sessao.ehGestao) return;
    try {
      final modulos = await widget.api.listarModulos();
      if (!mounted) return;
      setState(() {
        _modulosLigados = {for (final m in modulos.modulos) if (m.ativo) m.codigo};
        // Desligou o módulo da tela que está aberta: volta para o início.
        if (_selecionado != _configuracoes && !_destinos[_selecionado].liberadoPara(widget.sessao, _modulosLigados)) {
          _selecionado = 0;
        }
      });
    } on Object {
      // Sem a lista, o menu fica como estava (sem os itens de módulo).
    }
  }

  void _selecionar(int i) {
    final saiuDosModulos = _selecionado == _modulos;
    setState(() => _selecionado = i);
    // Ligar ou desligar um módulo muda o menu: relê ao sair da tela de módulos.
    if (saiuDosModulos && i != _modulos) _carregarModulos();
  }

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
      // "Boas-vindas" serve para qualquer pessoa ("bem-vindo" é só masculino).
      saudacao: 'Boas-vindas, ${widget.sessao.ehAdministrador ? 'Administrador' : widget.sessao.nome.split(' ').first}',
      atalhos: _atalhos(),
    ),
    1 => FornecedoresTela(api: widget.api, aoSessaoExpirar: widget.aoSair),
    2 => CategoriasTela(api: widget.api, aoSessaoExpirar: widget.aoSair),
    _produtos => ProdutosTela(api: widget.api, aoSessaoExpirar: widget.aoSair),
    _clientes => ClientesTela(api: widget.api, aoSessaoExpirar: widget.aoSair),
    _estoque => EstoqueTela(api: widget.api, sessao: widget.sessao, aoSessaoExpirar: widget.aoSair),
    _notas => NotasTela(api: widget.api, aoSessaoExpirar: widget.aoSair),
    _relatorios => RelatoriosTela(api: widget.api, aoSessaoExpirar: widget.aoSair),
    _contas => ContasAPagarTela(api: widget.api, aoSessaoExpirar: widget.aoSair),
    _receber => ContasAReceberTela(api: widget.api, aoSessaoExpirar: widget.aoSair),
    _pedidos => PedidosTela(api: widget.api, aoSessaoExpirar: widget.aoSair),
    _usuarios => UsuariosTela(api: widget.api, aoSessaoExpirar: widget.aoSair),
    _modulos => ModulosTela(api: widget.api, aoSessaoExpirar: widget.aoSair),
    _unidades => UnidadesTela(api: widget.api, aoSessaoExpirar: widget.aoSair),
    _terminais => TerminaisTela(api: widget.api, aoSessaoExpirar: widget.aoSair),
    _auditoria => AuditoriaTela(api: widget.api, aoSessaoExpirar: widget.aoSair),
    _contingencia => ContingenciaTela(api: widget.api, aoSessaoExpirar: widget.aoSair),
    _nfce => NfceTela(api: widget.api, aoSessaoExpirar: widget.aoSair),
    _ => EmConstrucaoTela(titulo: _destinos[_selecionado].titulo),
  };

  /// Os atalhos do Início ("comece por aqui"), só do que a pessoa pode abrir.
  List<AtalhoDoInicio> _atalhos() {
    // O título diz o que fazer (o nome da tela já está no menu).
    AtalhoDoInicio para(int destino, String titulo, String descricao) => AtalhoDoInicio(
          titulo: titulo,
          descricao: descricao,
          icone: _destinos[destino].icone,
          aoTocar: () => _selecionar(destino),
        );
    final gestao = widget.sessao.ehGestao;
    return [
      if (gestao) para(_notas, 'Dar entrada em nota', 'Importe o XML e lance no estoque.'),
      if (gestao) para(_pedidos, 'Fazer um pedido', 'Monte pela tabela do fornecedor.'),
      if (gestao) para(_contas, 'Pagar contas', 'Veja o que vence e registre pagamentos.'),
      para(_estoque, 'Conferir o estoque', 'Saldo, lotes, validade e inventário.'),
      if (!gestao) para(_produtos, 'Consultar produtos', 'Preço, código de barras e estoque mínimo.'),
      if (!gestao) para(_clientes, 'Achar um cliente', 'Pelo nome, CPF ou código.'),
    ];
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          const Positioned.fill(child: Fundo()),
          Padding(
            padding: const EdgeInsets.all(14),
            child: _corpo(),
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
          aoSelecionar: _selecionar,
          sessao: widget.sessao,
          modulosLigados: _modulosLigados,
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
                aoAbrirAparencia: () => showDialog<void>(context: context, builder: (_) => const AparenciaDialogo()),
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

class _MenuLateral extends StatelessWidget {
  const _MenuLateral({
    required this.selecionado,
    required this.aoSelecionar,
    required this.sessao,
    required this.modulosLigados,
    required this.aoSair,
    required this.aoAbrirConfiguracoes,
  });

  final int selecionado;
  final ValueChanged<int> aoSelecionar;
  final Sessao sessao;
  final Set<String> modulosLigados;
  final VoidCallback aoSair;
  final VoidCallback aoAbrirConfiguracoes;

  /// O item abre um grupo novo se o último item visível antes dele é de outro grupo.
  bool _primeiroDoGrupo(int i) {
    for (var j = i - 1; j >= 0; j--) {
      if (_destinos[j].liberadoPara(sessao, modulosLigados)) return _destinos[j].area != _destinos[i].area;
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
        menu: true,
        padding: const EdgeInsets.fromLTRB(10, 16, 10, 12),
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
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: cores.faixa,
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
                        'Versão $versaoDoApp',
                        key: const Key('versaoNoMenu'),
                        style: tema.textTheme.bodySmall?.copyWith(
                          color: cores.textoSuave,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            // O caixa (PDV) fica na tela de login: o Operador entra lá com o código.
            const SizedBox(height: 18),
            // Rola quando a letra está grande ou a janela é baixa.
            Expanded(
              child: ListView(
                children: [
                  for (var i = 0; i < _destinos.length; i++)
                    if (_destinos[i].liberadoPara(sessao, modulosLigados)) ...[
                      // Título do grupo quando ele começa (o anterior visível pode ser de outro grupo).
                      if (_primeiroDoGrupo(i))
                        Padding(
                          padding: EdgeInsets.only(left: 12, bottom: 6, top: i == 0 ? 0 : 16),
                          child: Text(
                            _destinos[i].area.toUpperCase(),
                            style: tema.textTheme.labelSmall?.copyWith(
                              color: cores.textoSuave,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.8,
                            ),
                          ),
                        ),
                      _ItemMenu(
                        destino: _destinos[i],
                        selecionado: i == selecionado,
                        aoTocar: () => aoSelecionar(i),
                      ),
                    ],
                ],
              ),
            ),
            const SizedBox(height: 8),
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
    final escuro = tema.brightness == Brightness.dark;
    // O item atual fica com a cor principal (no escuro, mais clara para ler bem).
    final corAtual = escuro ? cores.etiquetaAtivoTexto : Paleta.destaque;
    final corTexto = selecionado ? corAtual : tema.colorScheme.onSurface.withValues(alpha: 0.78);

    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Material(
        color: selecionado
            ? Paleta.destaque.withValues(alpha: escuro ? 0.22 : 0.12)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: aoTocar,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            child: Row(
              children: [
                Icon(
                  selecionado ? destino.iconeSelecionado : destino.icone,
                  size: 20,
                  color: selecionado ? corAtual : cores.textoSuave,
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
    required this.aoAbrirAparencia,
    this.servidorDeTeste = false,
  });

  final String area;
  final String secao;
  final bool relogioAoVivo;
  final bool servidorDeTeste;

  /// Abre a janela de Aparência (cor, fonte, tamanho da letra, vidro).
  final VoidCallback aoAbrirAparencia;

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
              // Cor, fonte, tamanho da letra e vidro ficam em Configurações.
              compacto
                  ? IconButton(
                      key: const Key('abrirAparencia'),
                      tooltip: 'Aparência',
                      onPressed: aoAbrirAparencia,
                      icon: const Icon(Icons.palette_outlined, size: 20),
                    )
                  : OutlinedButton.icon(
                      key: const Key('abrirAparencia'),
                      onPressed: aoAbrirAparencia,
                      icon: const Icon(Icons.palette_outlined, size: 18),
                      label: const Text('Aparência'),
                    ),
              const SizedBox(width: 14),
              Icon(
                aparencia.modoEscuro ? Icons.dark_mode : Icons.light_mode,
                size: 20,
                color: aparencia.modoEscuro ? Paleta.lavanda : Paleta.destaque,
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
