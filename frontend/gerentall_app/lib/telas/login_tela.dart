import 'package:flutter/material.dart';

import '../api/api_cliente.dart';
import '../modelos/sessao.dart';
import '../servidores.dart';
import '../tema.dart';
import '../widgets/fundo.dart';
import 'redefinir_senha_dialogo.dart';

class LoginTela extends StatefulWidget {
  const LoginTela({
    super.key,
    required this.api,
    required this.servidor,
    required this.aoEntrar,
  });

  final ApiCliente api;
  final PreferenciasDeServidor servidor;
  final ValueChanged<Sessao> aoEntrar;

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

  @override
  void initState() {
    super.initState();
    widget.api.usarServidor(
      widget.servidor.urlAtual,
      teste: widget.servidor.usarTeste,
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
    widget.api.usarServidor(widget.servidor.urlAtual, teste: _usarTeste);
    return true;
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
                              gradient: const LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [Paleta.laranja, Paleta.pessego],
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
                          Text(
                            _erro!,
                            style: TextStyle(color: tema.colorScheme.error),
                          ),
                        ],
                        if (_aviso != null) ...[
                          const SizedBox(height: 12),
                          Text(
                            _aviso!,
                            style: const TextStyle(color: Paleta.pessego),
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
                        const SizedBox(height: 8),
                        Divider(color: cores.controleBorda, height: 1),
                        const SizedBox(height: 8),
                        _servidorDeTeste(tema, cores),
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
              'Esse endereço não passa pelo Tailscale: a senha iria aberta pela rede.',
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
