import 'package:flutter/material.dart';

import '../api/api_cliente.dart';
import '../modelos/sessao.dart';
import '../tema.dart';
import '../widgets/fundo.dart';
import 'redefinir_senha_dialogo.dart';

class LoginTela extends StatefulWidget {
  const LoginTela({super.key, required this.api, required this.aoEntrar});

  final ApiCliente api;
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

  @override
  void dispose() {
    _login.dispose();
    _senha.dispose();
    super.dispose();
  }

  Future<void> _entrar() async {
    if (_login.text.trim().isEmpty || _senha.text.isEmpty) {
      setState(() => _erro = 'Preencha o usuário e a senha.');
      return;
    }
    setState(() {
      _entrando = true;
      _erro = null;
      _aviso = null;
    });
    try {
      final sessao = await widget.api.entrar(_login.text.trim(), _senha.text);
      widget.aoEntrar(sessao);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _erro = e.mensagem);
    } finally {
      if (mounted) setState(() => _entrando = false);
    }
  }

  Future<void> _esqueciSenha() async {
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
                            child: const Icon(Icons.storefront, color: Colors.white, size: 30),
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text('GerentAll',
                            textAlign: TextAlign.center,
                            style: tema.textTheme.headlineSmall
                                ?.copyWith(fontWeight: FontWeight.w800)),
                        Text('Entre para continuar',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: cores.textoSuave)),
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
                            prefixIcon: const Icon(Icons.lock_outline, size: 20),
                            suffixIcon: IconButton(
                              tooltip: _mostrarSenha ? 'Esconder senha' : 'Mostrar senha',
                              onPressed: () => setState(() => _mostrarSenha = !_mostrarSenha),
                              icon: Icon(
                                _mostrarSenha ? Icons.visibility_off : Icons.visibility,
                                size: 20,
                              ),
                            ),
                          ),
                        ),
                        if (_erro != null) ...[
                          const SizedBox(height: 12),
                          Text(_erro!, style: TextStyle(color: tema.colorScheme.error)),
                        ],
                        if (_aviso != null) ...[
                          const SizedBox(height: 12),
                          Text(_aviso!, style: const TextStyle(color: Paleta.pessego)),
                        ],
                        const SizedBox(height: 22),
                        FilledButton(
                          onPressed: _entrando ? null : _entrar,
                          style: FilledButton.styleFrom(
                            minimumSize: const Size.fromHeight(46),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                          child: _entrando
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                )
                              : const Text('Entrar'),
                        ),
                        const SizedBox(height: 8),
                        TextButton(
                          onPressed: _entrando ? null : _esqueciSenha,
                          child: const Text('Esqueci minha senha'),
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
}
