import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/api_cliente.dart';
import '../modelos/conexao_celular.dart';
import '../modelos/sessao.dart';
import '../servidores.dart';
import '../tema.dart';
import '../versao.dart';
import '../widgets/fundo.dart';
import '../widgets/leitor_de_codigo.dart';
import 'redefinir_senha_dialogo.dart';

class LoginTela extends StatefulWidget {
  const LoginTela({
    super.key,
    required this.api,
    required this.servidor,
    required this.aoEntrar,
    this.aoEntrarNoPdv,
    this.lerQrCode,
  });

  final ApiCliente api;
  final PreferenciasDeServidor servidor;
  final ValueChanged<Sessao> aoEntrar;

  /// O Operador entrou no PDV com o código. null (no celular): sem o botão PDV.
  final ValueChanged<Sessao>? aoEntrarNoPdv;

  /// Só no celular: lê o QR code do computador para conectar à loja.
  final LerQrCode? lerQrCode;

  @override
  State<LoginTela> createState() => _LoginTelaState();
}

class _LoginTelaState extends State<LoginTela> {
  final _login = TextEditingController();
  final _senha = TextEditingController();
  bool _mostrarSenha = false;
  bool _entrando = false;
  String? _erro;
  String? _aviso;

  late final _urlTeste = TextEditingController(text: widget.servidor.urlTeste);
  late bool _usarTeste = widget.servidor.usarTeste;
  bool _testando = false;
  String? _resultadoTeste;
  bool _conectando = false;

  @override
  void initState() {
    super.initState();
    widget.api.usarServidor(
      widget.servidor.urlAtual,
      teste: widget.servidor.usarTeste,
      certificado: widget.servidor.certificadoAtual,
    );
  }

  @override
  void dispose() {
    _login.dispose();
    _senha.dispose();
    _urlTeste.dispose();
    super.dispose();
  }

  /// Aponta o cliente para o servidor escolhido. Devolve false se o
  /// endereço de teste for inválido (e mostra o erro).
  bool _aplicarServidor() {
    if (_usarTeste) {
      final erro = validarUrl(_urlTeste.text);
      if (erro != null) {
        setState(() => _erro = erro);
        return false;
      }
    }
    widget.servidor
      ..usarTeste = _usarTeste
      ..urlTeste = _urlTeste.text.trim();
    widget.api.usarServidor(
      widget.servidor.urlAtual,
      teste: _usarTeste,
      certificado: widget.servidor.certificadoAtual,
    );
    return true;
  }

  /// Celular: lê o QR code do computador e procura a API em cada endereço,
  /// aceitando só o certificado do QR code.
  Future<void> _conectarLoja() async {
    final texto = await widget.lerQrCode!(context);
    if (texto == null || !mounted) return;
    final convite = ConviteDaLoja.ler(texto);
    if (convite == null) {
      setState(() => _erro = 'Esse QR code não é do GerentAll. No computador, abra '
          'Configurações → Conectar celular.');
      return;
    }
    setState(() {
      _conectando = true;
      _erro = null;
      _aviso = null;
    });
    String? achou;
    for (final url in convite.enderecos) {
      widget.api.usarServidor(url, teste: false, certificado: convite.certificado);
      if (await widget.api.testarConexao()) {
        achou = url;
        break;
      }
    }
    if (!mounted) return;
    if (achou == null) {
      // Volta para o servidor salvo antes (não o que está digitado na tela).
      widget.api.usarServidor(
        widget.servidor.urlAtual,
        teste: widget.servidor.usarTeste,
        certificado: widget.servidor.certificadoAtual,
      );
      setState(() {
        _conectando = false;
        _erro = 'O celular não achou o computador da loja. Confira se os dois estão no '
            'mesmo Wi-Fi e se o GerentAll está aberto no computador.';
      });
      return;
    }
    widget.servidor.conectarLoja(achou, convite.certificado);
    await widget.servidor.salvar();
    if (!mounted) return;
    setState(() {
      _conectando = false;
      _usarTeste = false;
      _aviso = 'Conectado à loja (${Uri.parse(achou!).host}). Agora é só entrar.';
    });
  }

  Future<void> _testarConexao() async {
    if (!_aplicarServidor()) return;
    setState(() {
      _testando = true;
      _resultadoTeste = null;
    });
    final ok = await widget.api.testarConexao();
    if (!mounted) return;
    setState(() {
      _testando = false;
      _resultadoTeste = ok
          ? 'A API respondeu.'
          : 'A API não respondeu nesse endereço.';
    });
  }

  Future<void> _entrar() async {
    if (_login.text.trim().isEmpty || _senha.text.isEmpty) {
      setState(() => _erro = 'Preencha o usuário e a senha.');
      return;
    }
    if (!_aplicarServidor()) return;
    setState(() {
      _entrando = true;
      _erro = null;
      _aviso = null;
    });
    try {
      final sessao = await widget.api.entrar(_login.text.trim(), _senha.text);
      await widget.servidor.salvar();
      widget.aoEntrar(sessao);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _erro = e.mensagem);
    } finally {
      if (mounted) setState(() => _entrando = false);
    }
  }

  /// Botão PDV: o Operador digita o código (0001 a 9999) e vai direto ao caixa.
  Future<void> _entrarNoPdv() async {
    if (!_aplicarServidor()) return;
    final sessao = await showDialog<Sessao>(context: context, builder: (_) => CodigoDoOperadorDialogo(api: widget.api));
    if (sessao == null || !mounted) return;
    await widget.servidor.salvar();
    widget.aoEntrarNoPdv?.call(sessao);
  }

  Future<void> _esqueciSenha() async {
    if (!_aplicarServidor()) return;
    final trocou = await showDialog<bool>(
      context: context,
      builder: (_) => RedefinirSenhaDialogo(
        api: widget.api,
        loginInicial: _login.text.trim(),
      ),
    );
    if (trocou == true && mounted) {
      _senha.clear();
      setState(() {
        _erro = null;
        _aviso = 'Senha alterada. Entre com a senha nova.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);

    return Scaffold(
      body: Stack(
        children: [
          const Positioned.fill(child: Fundo()),
          Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: SizedBox(
                width: 400,
                child: Painel(
                  padding: const EdgeInsets.fromLTRB(32, 32, 32, 24),
                  child: AutofillGroup(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Center(
                          child: Container(
                            width: 56,
                            height: 56,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(16),
                              gradient: LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [Paleta.destaque, Paleta.pessego],
                              ),
                            ),
                            child: const Icon(
                              Icons.storefront,
                              color: Colors.white,
                              size: 30,
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          'GerentAll',
                          textAlign: TextAlign.center,
                          style: tema.textTheme.headlineSmall?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          'Entre para continuar',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: cores.textoSuave),
                        ),
                        const SizedBox(height: 28),
                        TextField(
                          key: const Key('login'),
                          controller: _login,
                          autofocus: true,
                          autofillHints: const [AutofillHints.username],
                          textInputAction: TextInputAction.next,
                          decoration: const InputDecoration(
                            labelText: 'Usuário ou e-mail',
                            prefixIcon: Icon(Icons.person_outline, size: 20),
                          ),
                        ),
                        const SizedBox(height: 14),
                        TextField(
                          key: const Key('senha'),
                          controller: _senha,
                          obscureText: !_mostrarSenha,
                          autofillHints: const [AutofillHints.password],
                          onSubmitted: (_) => _entrar(),
                          decoration: InputDecoration(
                            labelText: 'Senha',
                            prefixIcon: const Icon(
                              Icons.lock_outline,
                              size: 20,
                            ),
                            suffixIcon: IconButton(
                              tooltip: _mostrarSenha
                                  ? 'Esconder senha'
                                  : 'Mostrar senha',
                              onPressed: () => setState(
                                () => _mostrarSenha = !_mostrarSenha,
                              ),
                              icon: Icon(
                                _mostrarSenha
                                    ? Icons.visibility_off
                                    : Icons.visibility,
                                size: 20,
                              ),
                            ),
                          ),
                        ),
                        if (_erro != null) ...[
                          const SizedBox(height: 12),
                          // liveRegion: o leitor de tela anuncia o erro (ex.: depois de ler o QR code).
                          Semantics(
                            liveRegion: true,
                            child: Text(
                              _erro!,
                              style: TextStyle(color: tema.colorScheme.error),
                            ),
                          ),
                        ],
                        if (_aviso != null) ...[
                          const SizedBox(height: 12),
                          Semantics(
                            liveRegion: true,
                            child: Text(
                              _aviso!,
                              style: const TextStyle(color: Paleta.pessego),
                            ),
                          ),
                        ],
                        const SizedBox(height: 22),
                        FilledButton(
                          onPressed: _entrando ? null : _entrar,
                          style: FilledButton.styleFrom(
                            minimumSize: const Size.fromHeight(46),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          child: _entrando
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Text('Entrar'),
                        ),
                        const SizedBox(height: 8),
                        TextButton(
                          onPressed: _entrando ? null : _esqueciSenha,
                          child: const Text('Esqueci minha senha'),
                        ),
                        if (widget.aoEntrarNoPdv != null) ...[
                          const SizedBox(height: 8),
                          Divider(color: cores.controleBorda, height: 1),
                          const SizedBox(height: 16),
                          // O caixa: o Operador entra só com o código, sem o gerenciamento.
                          OutlinedButton.icon(
                            key: const Key('entrarNoPdv'),
                            onPressed: _entrando ? null : _entrarNoPdv,
                            icon: const Icon(Icons.point_of_sale, size: 22),
                            label: const Text('PDV · Frente de caixa'),
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size.fromHeight(50),
                              textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Operador: entre com o código que o Admin passou.',
                            textAlign: TextAlign.center,
                            style: tema.textTheme.bodySmall?.copyWith(color: cores.textoSuave),
                          ),
                          const SizedBox(height: 8),
                        ],
                        const SizedBox(height: 8),
                        Divider(color: cores.controleBorda, height: 1),
                        const SizedBox(height: 8),
                        if (widget.lerQrCode != null) ...[
                          _conexaoDaLoja(cores),
                          const SizedBox(height: 4),
                        ],
                        _servidorDeTeste(tema, cores),
                        const SizedBox(height: 10),
                        Text(
                          'GerentAll $versaoDoApp · © 2026 Vinícius Ribeiro Villela · Apache 2.0',
                          key: const Key('versaoNoLogin'),
                          textAlign: TextAlign.center,
                          style: tema.textTheme.bodySmall?.copyWith(color: cores.textoSuave, fontSize: 11),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Celular: a qual computador da loja está conectado e o botão do QR code.
  Widget _conexaoDaLoja(CoresGerentAll cores) {
    final loja = widget.servidor.urlLoja;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(Icons.storefront_outlined, size: 18, color: cores.textoSuave),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                loja == null ? 'Celular ainda não conectado à loja' : 'Loja: ${Uri.parse(loja).host}',
                key: const Key('situacaoLoja'),
                style: TextStyle(color: cores.textoSuave),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        OutlinedButton.icon(
          key: const Key('conectarLoja'),
          onPressed: _entrando || _conectando ? null : _conectarLoja,
          icon: _conectando
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.qr_code_scanner, size: 18),
          label: Text(loja == null ? 'Conectar à loja (ler QR code)' : 'Ler outro QR code'),
        ),
      ],
    );
  }

  /// Opção reserva: usar a API do servidor de teste (pelo Tailscale).
  Widget _servidorDeTeste(ThemeData tema, CoresGerentAll cores) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(Icons.dns_outlined, size: 18, color: cores.textoSuave),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Usar servidor de teste',
                style: tema.textTheme.bodyMedium?.copyWith(
                  color: cores.textoSuave,
                ),
              ),
            ),
            Switch(
              key: const Key('usarServidorTeste'),
              value: _usarTeste,
              onChanged: _entrando
                  ? null
                  : (v) => setState(() {
                      _usarTeste = v;
                      _resultadoTeste = null;
                      _erro = null;
                    }),
            ),
          ],
        ),
        if (_usarTeste) ...[
          const SizedBox(height: 8),
          TextField(
            key: const Key('urlTeste'),
            controller: _urlTeste,
            onChanged: (_) => setState(() => _resultadoTeste = null),
            decoration: const InputDecoration(
              labelText: 'Endereço do servidor de teste',
              hintText: 'http://100.x.y.z:8090',
              prefixIcon: Icon(Icons.link, size: 20),
            ),
          ),
          if (semCriptografia(_urlTeste.text)) ...[
            const SizedBox(height: 6),
            Text(
              mensagemSemCriptografia,
              style: TextStyle(color: tema.colorScheme.error, fontSize: 12),
            ),
          ],
          Row(
            children: [
              TextButton.icon(
                onPressed: _testando ? null : _testarConexao,
                icon: const Icon(Icons.wifi_tethering, size: 18),
                label: const Text('Testar conexão'),
              ),
              if (_testando)
                const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              if (_resultadoTeste != null)
                Flexible(
                  child: Text(
                    _resultadoTeste!,
                    style: TextStyle(color: cores.textoSuave, fontSize: 12),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

/// O código do Operador para entrar no PDV (até 4 números: "7" é o 0007).
/// Devolve a sessão do caixa, ou null se a pessoa desistiu (Esc).
class CodigoDoOperadorDialogo extends StatefulWidget {
  const CodigoDoOperadorDialogo({super.key, required this.api});

  final ApiCliente api;

  @override
  State<CodigoDoOperadorDialogo> createState() => _CodigoDoOperadorDialogoState();
}

class _CodigoDoOperadorDialogoState extends State<CodigoDoOperadorDialogo> {
  final _codigo = TextEditingController();
  final _foco = FocusNode();
  bool _entrando = false;
  String? _erro;

  @override
  void dispose() {
    _codigo.dispose();
    _foco.dispose();
    super.dispose();
  }

  Future<void> _entrar() async {
    final codigo = _codigo.text.trim();
    if (codigo.isEmpty || _entrando) {
      _foco.requestFocus();
      return;
    }
    setState(() {
      _entrando = true;
      _erro = null;
    });
    try {
      final sessao = await widget.api.entrarNoPdv(codigo);
      if (mounted) Navigator.pop(context, sessao);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _erro = e.mensagem);
      _codigo.clear();
      _foco.requestFocus();
    } finally {
      if (mounted) setState(() => _entrando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    return AlertDialog(
      icon: const Icon(Icons.point_of_sale, size: 36),
      title: const Text('Entrar no PDV'),
      content: SizedBox(
        width: 320,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Digite o seu código de operador.', textAlign: TextAlign.center),
            const SizedBox(height: 16),
            TextField(
              key: const Key('codigoDoOperador'),
              controller: _codigo,
              focusNode: _foco,
              autofocus: true,
              enabled: !_entrando,
              keyboardType: TextInputType.number,
              textAlign: TextAlign.center,
              maxLength: 4,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              style: tema.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w800, letterSpacing: 10),
              decoration: const InputDecoration(hintText: '0000', counterText: ''),
              onSubmitted: (_) => _entrar(),
            ),
            if (_erro != null) ...[
              const SizedBox(height: 10),
              Semantics(
                liveRegion: true,
                child: Text(_erro!,
                    key: const Key('erroDoCodigo'),
                    textAlign: TextAlign.center,
                    style: TextStyle(color: tema.colorScheme.error)),
              ),
            ],
            if (_entrando) const Padding(padding: EdgeInsets.only(top: 12), child: LinearProgressIndicator()),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: _entrando ? null : () => Navigator.pop(context), child: const Text('Voltar')),
        FilledButton(onPressed: _entrando ? null : _entrar, child: const Text('Entrar')),
      ],
    );
  }
}
