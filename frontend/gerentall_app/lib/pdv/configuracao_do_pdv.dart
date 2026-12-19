import 'package:flutter/material.dart';

import '../api/api_cliente.dart';
import '../impressora.dart';
import '../servidores.dart';

/// Pede o login e a senha do Gerente ou do Admin para abrir a configuração do PDV (9.3).
/// A conferência não entra no sistema: o operador que está no caixa continua logado.
class SenhaDoGestorDialogo extends StatefulWidget {
  const SenhaDoGestorDialogo({super.key, required this.api});

  final ApiCliente api;

  @override
  State<SenhaDoGestorDialogo> createState() => _SenhaDoGestorDialogoState();
}

class _SenhaDoGestorDialogoState extends State<SenhaDoGestorDialogo> {
  final _login = TextEditingController();
  final _senha = TextEditingController();
  final _focoDaSenha = FocusNode();
  bool _enviando = false;
  String? _erro;

  @override
  void dispose() {
    _login.dispose();
    _senha.dispose();
    _focoDaSenha.dispose();
    super.dispose();
  }

  Future<void> _entrar() async {
    if (_enviando) return;
    if (_login.text.trim().isEmpty || _senha.text.isEmpty) {
      return setState(() => _erro = 'Digite o login e a senha.');
    }
    setState(() {
      _enviando = true;
      _erro = null;
    });
    try {
      final gestor = await widget.api.conferirGestor(_login.text, _senha.text);
      if (mounted) Navigator.pop(context, gestor);
    } on ApiException catch (e) {
      if (mounted) {
        setState(() => _erro = e.mensagem);
        _senha.clear();
      }
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      icon: const Icon(Icons.lock_outline, size: 32),
      title: const Text('Configuração do PDV'),
      content: SizedBox(
        width: 340,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Só o Gerente ou o Administrador abre esta tela.', textAlign: TextAlign.center),
            const SizedBox(height: 12),
            TextField(
              key: const Key('loginDoGestor'),
              controller: _login,
              autofocus: true,
              enabled: !_enviando,
              decoration: const InputDecoration(labelText: 'Login'),
              onSubmitted: (_) => _focoDaSenha.requestFocus(),
            ),
            const SizedBox(height: 8),
            TextField(
              key: const Key('senhaDoGestor'),
              controller: _senha,
              focusNode: _focoDaSenha,
              enabled: !_enviando,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Senha'),
              onSubmitted: (_) => _entrar(),
            ),
            if (_erro != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_erro!, key: const Key('erroDoGestor'), style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: _enviando ? null : () => Navigator.pop(context), child: const Text('Voltar (Esc)')),
        FilledButton(onPressed: _enviando ? null : _entrar, child: const Text('Abrir (Enter)')),
      ],
    );
  }
}

/// O menu de configuração do PDV (9.3): versão, as duas APIs com **Testar**, o caixa e a impressora.
/// "Procurar atualização" depende do pacote `pdv` assinado, que chega com o instalador (fase 8).
class ConfiguracaoDoPdvDialogo extends StatefulWidget {
  const ConfiguracaoDoPdvDialogo({
    super.key,
    required this.api,
    required this.versao,
    required this.urlPrincipal,
    required this.imprimir,
    required this.aoSalvarEnderecos,
    required this.aoParearDeNovo,
    this.urlReserva,
    this.nomeDoTerminal,
    this.caixa,
  });

  final ApiCliente api;
  final String versao;
  final String urlPrincipal;
  final String? urlReserva;
  final String? nomeDoTerminal;
  final int? caixa;
  final Impressora imprimir;
  final Future<void> Function(String principal, String? reserva) aoSalvarEnderecos;
  final Future<void> Function() aoParearDeNovo;

  @override
  State<ConfiguracaoDoPdvDialogo> createState() => _ConfiguracaoDoPdvDialogoState();
}

class _ConfiguracaoDoPdvDialogoState extends State<ConfiguracaoDoPdvDialogo> {
  late final _principal = TextEditingController(text: widget.urlPrincipal);
  late final _reserva = TextEditingController(text: widget.urlReserva ?? '');
  String? _resultadoPrincipal;
  String? _resultadoReserva;
  String? _resultadoImpressora;
  String? _erro;

  @override
  void dispose() {
    _principal.dispose();
    _reserva.dispose();
    super.dispose();
  }

  /// Tempo de resposta do `/health/ready` (a API e o banco dela).
  Future<String> _testar(String texto) async {
    final erro = validarUrl(texto);
    if (erro != null) return erro;
    final relogio = Stopwatch()..start();
    final pronta = await widget.api.estaPronta(url: texto, tempo: const Duration(seconds: 5));
    relogio.stop();
    return pronta ? 'Respondeu em ${relogio.elapsedMilliseconds} ms.' : 'Não respondeu (ou o banco dela está fora).';
  }

  Future<void> _salvar() async {
    final principal = _principal.text.trim();
    final reserva = _reserva.text.trim();
    final erro = validarUrl(principal) ?? (reserva.isEmpty ? null : validarUrl(reserva));
    if (erro != null) return setState(() => _erro = erro);
    if (semCriptografia(principal) || (reserva.isNotEmpty && semCriptografia(reserva))) {
      return setState(() => _erro = mensagemSemCriptografia);
    }
    await widget.aoSalvarEnderecos(principal, reserva.isEmpty ? null : reserva);
    if (mounted) Navigator.pop(context);
  }

  Future<void> _paginaDeTeste() async {
    final erro = await widget.imprimir('GerentAll PDV\n----------------------------------------\n'
        'Página de teste da impressora\nVersão ${widget.versao}\n${DateTime.now()}\n'
        '----------------------------------------\n\n\n');
    if (mounted) setState(() => _resultadoImpressora = erro ?? 'Enviada para a impressora.');
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    Widget linha(String rotulo, String valor) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(children: [Expanded(child: Text(rotulo)), Text(valor, style: const TextStyle(fontWeight: FontWeight.w700))]),
    );
    Widget endereco(String chave, String rotulo, TextEditingController c, String? resultado, VoidCallback testar) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(children: [
          Expanded(child: TextField(key: Key(chave), controller: c, decoration: InputDecoration(labelText: rotulo))),
          const SizedBox(width: 8),
          OutlinedButton(key: Key('testar_$chave'), onPressed: testar, child: const Text('Testar')),
        ]),
        if (resultado != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text(resultado, key: Key('resultado_$chave'))),
      ],
    );
    return AlertDialog(
      title: const Text('Configuração do PDV'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              linha('Versão instalada', widget.versao),
              linha('Terminal', widget.nomeDoTerminal ?? '—'),
              linha('Caixa', widget.caixa == null ? '—' : 'Caixa ${widget.caixa}'),
              const Divider(height: 24),
              endereco('urlPrincipal', 'API principal', _principal, _resultadoPrincipal, () async {
                final r = await _testar(_principal.text);
                if (mounted) setState(() => _resultadoPrincipal = r);
              }),
              const SizedBox(height: 10),
              endereco('urlReserva', 'API reserva (opcional, só com servidor Linux)', _reserva, _resultadoReserva, () async {
                if (_reserva.text.trim().isEmpty) return setState(() => _resultadoReserva = 'Sem API reserva.');
                final r = await _testar(_reserva.text);
                if (mounted) setState(() => _resultadoReserva = r);
              }),
              const Divider(height: 24),
              Row(children: [
                const Expanded(child: Text('Impressora do cupom e do relatório')),
                OutlinedButton(key: const Key('paginaDeTeste'), onPressed: _paginaDeTeste, child: const Text('Página de teste')),
              ]),
              if (_resultadoImpressora != null) Text(_resultadoImpressora!, key: const Key('resultadoDaImpressora')),
              const SizedBox(height: 10),
              const Text('Procurar atualização chega com o instalador (o PDV só atualiza com o caixa fechado).'),
              if (_erro != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_erro!, style: TextStyle(color: tema.colorScheme.error))),
              const SizedBox(height: 10),
              TextButton(
                key: const Key('parearDeNovo'),
                onPressed: () async {
                  Navigator.pop(context);
                  await widget.aoParearDeNovo();
                },
                child: const Text('Registrar este computador de novo'),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Voltar (Esc)')),
        FilledButton(key: const Key('salvarConfiguracao'), onPressed: _salvar, child: const Text('Salvar (Enter)')),
      ],
    );
  }
}

