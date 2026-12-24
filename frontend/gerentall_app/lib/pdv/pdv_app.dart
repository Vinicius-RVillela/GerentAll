import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/api_cliente.dart';
import '../aparencia.dart';
import '../impressora.dart';
import '../modelos/sessao.dart';
import '../servidores.dart';
import '../tema.dart';
import '../telas/login_tela.dart' show CodigoDoOperadorDialogo;
import '../telas/pdv_tela.dart';
import '../versao.dart';
import '../widgets/fundo.dart';
import 'armazenamento_do_terminal.dart';
import 'configuracao_do_pdv.dart';
import 'controlador_de_api.dart';

/// O programa **GerentAll PDV** (9.1): só o caixa. Não tem as telas de gestão,
/// então o Operador não tem por onde chegar nelas.
///
/// Sem terminal pareado, abre o pareamento (RN-6.1). Com ele, abre a entrada
/// pelo código do operador e, depois dela, o caixa. A API principal e a
/// reserva ficam a cargo do [ControladorDeApi].
class PdvApp extends StatefulWidget {
  const PdvApp({
    super.key,
    required this.api,
    required this.dados,
    required this.aparencia,
    this.imprimir = imprimirNaPadrao,
    this.relogioAoVivo = true,
    this.versao = versaoDoApp,
    this.criarControlador,
  });

  final ApiCliente api;
  final DadosDoTerminal dados;
  final AparenciaController aparencia;
  final Impressora imprimir;
  final bool relogioAoVivo;
  final String versao;

  /// Os testes trocam por um controlador com relógio e sondagem de mentira.
  final ControladorDeApi Function(ApiCliente api, String urlPrincipal, String? urlReserva)? criarControlador;

  @override
  State<PdvApp> createState() => _PdvAppState();
}

class _PdvAppState extends State<PdvApp> {
  final _mensagens = GlobalKey<ScaffoldMessengerState>();
  final _navegador = GlobalKey<NavigatorState>();

  ControladorDeApi? _controlador_;
  bool _carregando = true;
  ChaveiroIndisponivel? _semChaveiro;
  String? _nomeDoTerminal;
  int? _caixaDoTerminal;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar() async {
    try {
      await widget.dados.verificarChaveiro();
    } on ChaveiroIndisponivel catch (e) {
      if (mounted) {
        setState(() {
          _semChaveiro = e;
          _carregando = false;
        });
      }
      return;
    }
    final principal = await widget.dados.urlPrincipal() ?? urlPrincipal;
    final reserva = await widget.dados.urlReserva();
    _criarControlador(principal, reserva);
    final token = await widget.dados.token();
    if (token != null) {
      widget.api.tokenDoTerminal = token;
      _nomeDoTerminal = await widget.dados.nome();
      _caixaDoTerminal = await widget.dados.caixa();
      _controlador_!.iniciar();
    }
    widget.api.versaoDoPdv = widget.versao;
    if (mounted) {
      setState(() {
        _semChaveiro = null;
        _carregando = false;
      });
    }
  }

  void _criarControlador(String principal, String? reserva) {
    _controlador_?.dispose();
    final novo = widget.criarControlador?.call(widget.api, principal, reserva) ??
        ControladorDeApi(api: widget.api, urlPrincipal: principal, urlReserva: reserva);
    widget.api.aoFalharSemResposta = novo.aoFalharSemResposta;
    widget.api.trocarEndereco(principal);
    _controlador_ = novo;
  }

  @override
  void dispose() {
    _controlador_?.dispose();
    super.dispose();
  }

  /// Pareou: guarda o token no armazenamento seguro e passa para a entrada do operador.
  Future<void> _pareou({required String token, required String nome, required int caixa, required String principal, String? reserva}) async {
    await widget.dados.guardarTerminal(token: token, nome: nome, caixa: caixa);
    await widget.dados.guardarEnderecos(principal: principal, reserva: reserva);
    widget.api.tokenDoTerminal = token;
    _criarControlador(principal, reserva);
    _controlador_!.iniciar();
    if (mounted) {
      setState(() {
        _nomeDoTerminal = nome;
        _caixaDoTerminal = caixa;
      });
    }
  }

  Future<void> _esquecerTerminal() async {
    await widget.dados.esquecerTerminal();
    _controlador_?.parar();
    widget.api.tokenDoTerminal = null;
    widget.api.sair();
    _navegador.currentState?.popUntil((r) => r.isFirst);
    if (mounted) {
      setState(() {
        _nomeDoTerminal = null;
        _caixaDoTerminal = null;
      });
    }
  }

  Future<void> _novosEnderecos(String principal, String? reserva) async {
    await widget.dados.guardarEnderecos(principal: principal, reserva: reserva);
    _controlador_!
      ..urlPrincipal = principal
      ..urlReserva = reserva;
    if (!_controlador_!.naReserva) widget.api.trocarEndereco(principal);
  }

  /// O operador entrou com o código: o caixa abre na janela toda. Saiu: volta à entrada.
  Future<void> _entrouNoCaixa(Sessao sessao) async {
    widget.api.token = sessao.token;
    widget.api.sessao = sessao;
    widget.api.aoSessaoExpirar = () {
      _navegador.currentState?.popUntil((r) => r.isFirst);
      widget.api.sair();
      _mensagens.currentState?.showSnackBar(
        const SnackBar(content: Text('Sua sessão expirou ou a senha foi trocada. Entre de novo.')),
      );
    };
    await _navegador.currentState?.push(MaterialPageRoute<void>(
      builder: (_) => PdvTela(
        api: widget.api,
        sessao: sessao,
        relogioAoVivo: widget.relogioAoVivo,
        imprimir: widget.imprimir,
        controlador: _controlador_,
        aoConfigurar: _abrirConfiguracao,
      ),
    ));
    widget.api.sair();
  }

  Future<void> _abrirConfiguracao() async {
    final contexto = _navegador.currentContext;
    if (contexto == null) return;
    final gestor = await showDialog<Sessao>(
      context: contexto,
      builder: (_) => SenhaDoGestorDialogo(api: widget.api),
    );
    final contexto2 = _navegador.currentContext;
    if (gestor == null || contexto2 == null || !contexto2.mounted) return;
    await showDialog<void>(
      context: contexto2,
      builder: (_) => ConfiguracaoDoPdvDialogo(
        api: widget.api,
        tokenDoGestor: gestor.token,
        versao: widget.versao,
        nomeDoTerminal: _nomeDoTerminal,
        caixa: _caixaDoTerminal,
        urlPrincipal: _controlador_!.urlPrincipal,
        urlReserva: _controlador_!.urlReserva,
        imprimir: widget.imprimir,
        aoSalvarEnderecos: _novosEnderecos,
        aoParearDeNovo: _esquecerTerminal,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.aparencia,
      builder: (context, _) => Aparencia(
        controller: widget.aparencia,
        child: MaterialApp(
          scaffoldMessengerKey: _mensagens,
          navigatorKey: _navegador,
          title: 'GerentAll PDV',
          debugShowCheckedModeBanner: false,
          theme: temaDoApp(widget.aparencia),
          builder: (context, filho) => BackdropGroup(child: filho!),
          home: _carregando
              ? const Scaffold(body: Center(child: CircularProgressIndicator()))
              : _semChaveiro != null
              ? ChaveiroIndisponivelTela(
                  detalhe: _semChaveiro!.detalhe,
                  aoTentarDeNovo: () {
                    setState(() => _carregando = true);
                    _carregar();
                  },
                )
              : _nomeDoTerminal == null
                  ? PareamentoDoPdvTela(
                      api: widget.api,
                      principalInicial: _controlador_!.urlPrincipal,
                      reservaInicial: _controlador_!.urlReserva,
                      aoParear: _pareou,
                    )
                  : EntradaDoPdvTela(
                      api: widget.api,
                      controlador: _controlador_!,
                      terminal: _nomeDoTerminal!,
                      caixa: _caixaDoTerminal,
                      aoEntrar: _entrouNoCaixa,
                      aoConfigurar: _abrirConfiguracao,
                    ),
        ),
      ),
    );
  }
}

/// Aviso de abertura quando o chaveiro do sistema não está no ar (Linux sem Secret Service).
class ChaveiroIndisponivelTela extends StatelessWidget {
  const ChaveiroIndisponivelTela({super.key, required this.detalhe, required this.aoTentarDeNovo});

  final String detalhe;
  final VoidCallback aoTentarDeNovo;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    return Scaffold(
      body: Stack(
        children: [
          const Positioned.fill(child: Fundo()),
          Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Icon(Icons.lock_outline, size: 48, color: tema.colorScheme.error),
                    const SizedBox(height: 16),
                    Text('Chaveiro do sistema indisponível',
                        key: const Key('chaveiro-titulo'),
                        textAlign: TextAlign.center,
                        style: tema.textTheme.headlineSmall),
                    const SizedBox(height: 12),
                    Text(ChaveiroIndisponivel.orientacao, key: const Key('chaveiro-orientacao')),
                    const SizedBox(height: 8),
                    Text('Detalhe técnico: $detalhe', style: tema.textTheme.bodySmall),
                    const SizedBox(height: 20),
                    FilledButton(
                      key: const Key('chaveiro-tentar'),
                      autofocus: true,
                      onPressed: aoTentarDeNovo,
                      child: const Text('Tentar de novo'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// RN-6.1: o Admin gera o código de 6 dígitos (válido por 10 minutos, uso único) e o PDV o digita aqui.
class PareamentoDoPdvTela extends StatefulWidget {
  const PareamentoDoPdvTela({
    super.key,
    required this.api,
    required this.principalInicial,
    required this.aoParear,
    this.reservaInicial,
  });

  final ApiCliente api;
  final String principalInicial;
  final String? reservaInicial;
  final Future<void> Function({
    required String token,
    required String nome,
    required int caixa,
    required String principal,
    String? reserva,
  }) aoParear;

  @override
  State<PareamentoDoPdvTela> createState() => _PareamentoDoPdvTelaState();
}

class _PareamentoDoPdvTelaState extends State<PareamentoDoPdvTela> {
  late final _principal = TextEditingController(text: widget.principalInicial);
  late final _reserva = TextEditingController(text: widget.reservaInicial ?? '');
  final _codigo = TextEditingController();
  final _focoDoCodigo = FocusNode();
  bool _enviando = false;
  String? _erro;

  @override
  void dispose() {
    _principal.dispose();
    _reserva.dispose();
    _codigo.dispose();
    _focoDoCodigo.dispose();
    super.dispose();
  }

  Future<void> _parear() async {
    if (_enviando) return;
    final principal = _principal.text.trim();
    final reserva = _reserva.text.trim();
    final erroDeEndereco = validarUrl(principal) ?? (reserva.isEmpty ? null : validarUrl(reserva));
    if (erroDeEndereco != null) return setState(() => _erro = erroDeEndereco);
    if (semCriptografia(principal) || (reserva.isNotEmpty && semCriptografia(reserva))) {
      return setState(() => _erro = mensagemSemCriptografia);
    }
    if (!RegExp(r'^\d{6}$').hasMatch(_codigo.text.trim())) {
      _focoDoCodigo.requestFocus();
      return setState(() => _erro = 'Digite o código de 6 números que o Admin gerou.');
    }
    setState(() {
      _enviando = true;
      _erro = null;
    });
    try {
      // Pareia na principal. O token fica guardado no sistema e vai em toda requisição do PDV.
      widget.api.trocarEndereco(principal);
      final terminal = await widget.api.parearTerminal(_codigo.text);
      await widget.aoParear(
        token: terminal.token,
        nome: terminal.nome,
        caixa: terminal.caixaId,
        principal: principal,
        reserva: reserva.isEmpty ? null : reserva,
      );
    } on ApiException catch (e) {
      if (mounted) {
        setState(() => _erro = e.mensagem);
        _codigo.clear();
        _focoDoCodigo.requestFocus();
      }
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    return Scaffold(
      body: Stack(
        children: [
          const Positioned.fill(child: Fundo()),
          Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Icon(Icons.point_of_sale, size: 52),
                    const SizedBox(height: 8),
                    Text('Registrar este computador', textAlign: TextAlign.center, style: tema.textTheme.headlineSmall),
                    const SizedBox(height: 6),
                    const Text(
                      'No GerentAll, o Admin abre Terminais, gera um código de 6 números (vale 10 minutos) e você o digita aqui.',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 20),
                    TextField(
                      key: const Key('enderecoPrincipal'),
                      controller: _principal,
                      enabled: !_enviando,
                      decoration: const InputDecoration(labelText: 'API principal'),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      key: const Key('enderecoReserva'),
                      controller: _reserva,
                      enabled: !_enviando,
                      decoration: const InputDecoration(labelText: 'API reserva (opcional)'),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      key: const Key('codigoDePareamento'),
                      controller: _codigo,
                      focusNode: _focoDoCodigo,
                      autofocus: true,
                      enabled: !_enviando,
                      keyboardType: TextInputType.number,
                      textAlign: TextAlign.center,
                      maxLength: 6,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      style: tema.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w800, letterSpacing: 8),
                      decoration: const InputDecoration(labelText: 'Código de pareamento', counterText: ''),
                      onSubmitted: (_) => _parear(),
                    ),
                    if (_erro != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(_erro!,
                            key: const Key('erroDoPareamento'),
                            textAlign: TextAlign.center,
                            style: TextStyle(color: tema.colorScheme.error)),
                      ),
                    const SizedBox(height: 14),
                    FilledButton(
                      key: const Key('parear'),
                      onPressed: _enviando ? null : _parear,
                      child: _enviando
                          ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                          : const Text('Registrar (Enter)'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A entrada do programa já pareado: o operador digita o código dele (Enter entra) e o caixa abre.
class EntradaDoPdvTela extends StatefulWidget {
  const EntradaDoPdvTela({
    super.key,
    required this.api,
    required this.controlador,
    required this.terminal,
    required this.aoEntrar,
    required this.aoConfigurar,
    this.caixa,
  });

  final ApiCliente api;
  final ControladorDeApi controlador;
  final String terminal;
  final int? caixa;
  final Future<void> Function(Sessao sessao) aoEntrar;
  final Future<void> Function() aoConfigurar;

  @override
  State<EntradaDoPdvTela> createState() => _EntradaDoPdvTelaState();
}

class _EntradaDoPdvTelaState extends State<EntradaDoPdvTela> {
  bool _aberta = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _pedirCodigo());
  }

  Future<void> _pedirCodigo() async {
    if (!mounted || _aberta) return;
    _aberta = true;
    final sessao = await showDialog<Sessao>(
      context: context,
      builder: (_) => CodigoDoOperadorDialogo(api: widget.api),
    );
    _aberta = false;
    if (sessao != null) {
      await widget.aoEntrar(sessao);
      if (mounted) WidgetsBinding.instance.addPostFrameCallback((_) => _pedirCodigo());
    }
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyG, control: true): () async {
          await widget.aoConfigurar();
        },
        const SingleActivator(LogicalKeyboardKey.enter): _pedirCodigo,
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          body: Stack(
            children: [
              const Positioned.fill(child: Fundo()),
              Column(
                children: [
                  ListenableBuilder(
                    listenable: widget.controlador,
                    builder: (_, _) => widget.controlador.naReserva
                        ? Container(
                            key: const Key('faixaDaReserva'),
                            width: double.infinity,
                            padding: const EdgeInsets.all(10),
                            color: Colors.amber.shade600,
                            child: const Text('Usando API reserva',
                                textAlign: TextAlign.center,
                                style: TextStyle(color: Colors.black87, fontWeight: FontWeight.w700)),
                          )
                        : const SizedBox.shrink(),
                  ),
                  Expanded(
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.point_of_sale, size: 56),
                          const SizedBox(height: 10),
                          Text('GerentAll PDV', style: tema.textTheme.headlineMedium),
                          Text(widget.terminal, key: const Key('nomeDoTerminal')),
                          const SizedBox(height: 18),
                          FilledButton(
                            key: const Key('entrarNoPdv'),
                            onPressed: _pedirCodigo,
                            child: const Text('Entrar com o código (Enter)'),
                          ),
                          TextButton(
                            key: const Key('configurarPdv'),
                            onPressed: widget.aoConfigurar,
                            child: const Text('Configuração (Ctrl+G)'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
