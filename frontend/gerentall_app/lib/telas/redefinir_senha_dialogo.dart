import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/api_cliente.dart';
import '../tema.dart';
import '../widgets/fundo.dart';

/// Troca de senha em duas etapas: pedir o código e depois usar o código
/// que chegou no e-mail. Fecha devolvendo true quando a senha mudou.
class RedefinirSenhaDialogo extends StatefulWidget {
  const RedefinirSenhaDialogo({super.key, required this.api, this.loginInicial = ''});

  final ApiCliente api;
  final String loginInicial;

  @override
  State<RedefinirSenhaDialogo> createState() => _RedefinirSenhaDialogoState();
}

class _RedefinirSenhaDialogoState extends State<RedefinirSenhaDialogo> {
  static const _tamanhoMinimo = 8;

  late final _login = TextEditingController(text: widget.loginInicial);
  final _codigo = TextEditingController();
  final _nova = TextEditingController();
  final _confirmacao = TextEditingController();

  bool _codigoEnviado = false;
  bool _ocupado = false;
  String? _erro;

  @override
  void dispose() {
    for (final c in [_login, _codigo, _nova, _confirmacao]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _executar(Future<void> Function() acao) async {
    setState(() {
      _ocupado = true;
      _erro = null;
    });
    try {
      await acao();
    } on ApiException catch (e) {
      if (mounted) setState(() => _erro = e.mensagem);
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  Future<void> _enviarCodigo() async {
    if (_login.text.trim().isEmpty) {
      setState(() => _erro = 'Informe o usuário ou o e-mail.');
      return;
    }
    await _executar(() async {
      await widget.api.pedirCodigo(_login.text.trim());
      if (mounted) setState(() => _codigoEnviado = true);
    });
  }

  Future<void> _mudarSenha() async {
    String? erro;
    if (_codigo.text.trim().length != 6) {
      erro = 'O código tem 6 dígitos.';
    } else if (_nova.text.length < _tamanhoMinimo) {
      erro = 'A senha nova precisa ter pelo menos $_tamanhoMinimo caracteres.';
    } else if (_nova.text != _confirmacao.text) {
      erro = 'As duas senhas não são iguais.';
    }
    if (erro != null) {
      setState(() => _erro = erro);
      return;
    }
    await _executar(() async {
      await widget.api.redefinirSenha(
        login: _login.text.trim(),
        codigo: _codigo.text.trim(),
        novaSenha: _nova.text,
      );
      if (mounted) Navigator.of(context).pop(true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);

    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      child: SizedBox(
        width: 420,
        child: Painel(
          padding: const EdgeInsets.fromLTRB(28, 18, 18, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text('Mudar senha',
                        style: tema.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
                  ),
                  IconButton(
                    tooltip: 'Fechar',
                    onPressed: () => Navigator.of(context).pop(false),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(right: 10, bottom: 18),
                child: Text(
                  _codigoEnviado
                      ? 'Se o login existir, um código de 6 dígitos foi enviado para o '
                          'e-mail cadastrado. Ele vale por 15 minutos.'
                      : 'Vamos mandar um código para o e-mail cadastrado.',
                  style: TextStyle(color: cores.textoSuave),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(right: 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      key: const Key('loginRedefinir'),
                      controller: _login,
                      enabled: !_codigoEnviado,
                      decoration: const InputDecoration(
                        labelText: 'Usuário ou e-mail',
                        prefixIcon: Icon(Icons.person_outline, size: 20),
                      ),
                    ),
                    if (_codigoEnviado) ...[
                      const SizedBox(height: 14),
                      TextField(
                        key: const Key('codigo'),
                        controller: _codigo,
                        autofocus: true,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                          LengthLimitingTextInputFormatter(6),
                        ],
                        decoration: const InputDecoration(
                          labelText: 'Código do e-mail',
                          prefixIcon: Icon(Icons.pin_outlined, size: 20),
                        ),
                      ),
                      const SizedBox(height: 14),
                      TextField(
                        key: const Key('novaSenha'),
                        controller: _nova,
                        obscureText: true,
                        decoration: const InputDecoration(
                          labelText: 'Senha nova',
                          prefixIcon: Icon(Icons.lock_outline, size: 20),
                        ),
                      ),
                      const SizedBox(height: 14),
                      TextField(
                        key: const Key('confirmacao'),
                        controller: _confirmacao,
                        obscureText: true,
                        onSubmitted: (_) => _mudarSenha(),
                        decoration: const InputDecoration(
                          labelText: 'Repita a senha nova',
                          prefixIcon: Icon(Icons.lock_outline, size: 20),
                        ),
                      ),
                    ],
                    if (_erro != null) ...[
                      const SizedBox(height: 12),
                      Text(_erro!, style: TextStyle(color: tema.colorScheme.error)),
                    ],
                    const SizedBox(height: 20),
                    FilledButton(
                      onPressed: _ocupado ? null : (_codigoEnviado ? _mudarSenha : _enviarCodigo),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(46),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      child: Text(_codigoEnviado ? 'Mudar senha' : 'Enviar código'),
                    ),
                    if (_codigoEnviado)
                      TextButton(
                        onPressed: _ocupado ? null : _enviarCodigo,
                        child: const Text('Mandar outro código'),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
