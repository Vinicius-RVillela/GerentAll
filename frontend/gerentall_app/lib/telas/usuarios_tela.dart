import 'package:flutter/material.dart';

import '../api/api_cliente.dart';
import '../modelos/fiscal.dart';
import '../modelos/usuario.dart';
import '../tema.dart';
import '../widgets/fundo.dart';

/// Quem usa o sistema (só o Admin): criar, trocar o perfil, desativar quem
/// saiu e definir uma senha nova para quem esqueceu.
class UsuariosTela extends StatefulWidget {
  const UsuariosTela({super.key, required this.api, this.aoSessaoExpirar});

  final ApiCliente api;
  final VoidCallback? aoSessaoExpirar;

  @override
  State<UsuariosTela> createState() => _UsuariosTelaState();
}

class _UsuariosTelaState extends State<UsuariosTela> {
  List<UsuarioDoSistema> _usuarios = [];
  bool _carregando = true;
  String? _erro;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar() async {
    setState(() {
      _carregando = true;
      _erro = null;
    });
    try {
      final lista = await widget.api.listarUsuarios();
      if (mounted) setState(() => _usuarios = lista);
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.sessaoExpirada && widget.aoSessaoExpirar != null) {
        widget.aoSessaoExpirar!();
        return;
      }
      setState(() => _erro = e.mensagem);
    } finally {
      if (mounted) setState(() => _carregando = false);
    }
  }

  Future<void> _abrir([UsuarioDoSistema? usuario]) async {
    final mudou = await showDialog<bool>(
      context: context,
      builder: (_) => _UsuarioDialogo(api: widget.api, usuario: usuario),
    );
    if (mudou == true) _carregar();
  }

  Future<void> _definirSenha(UsuarioDoSistema u) async {
    final mudou = await showDialog<bool>(
      context: context,
      builder: (_) => _SenhaDialogo(api: widget.api, usuario: u),
    );
    if (mudou == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('Senha nova de ${u.nome} definida. Passe para a pessoa; os logins abertos dela foram encerrados.'),
      ));
      _carregar();
    }
  }

  Future<void> _ativarOuDesativar(UsuarioDoSistema u) async {
    if (u.ativo) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text('Desativar ${u.nome}?'),
          content: const Text('A pessoa não consegue mais entrar e sai na hora de todos os computadores. '
              'O que ela fez continua registrado, e dá para reativar depois.'),
          actions: [
            TextButton(onPressed: () => Navigator.of(c).pop(false), child: const Text('Cancelar')),
            FilledButton(
              key: const Key('confirmarDesativar'),
              onPressed: () => Navigator.of(c).pop(true),
              child: const Text('Desativar'),
            ),
          ],
        ),
      );
      if (ok != true) return;
    }
    try {
      u.ativo ? await widget.api.desativarUsuario(u.id) : await widget.api.ativarUsuario(u.id);
      _carregar();
    } on ApiException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.mensagem)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 22, 24, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            Text('Usuários', style: tema.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
            const Spacer(),
            FilledButton.icon(
              key: const Key('novoUsuario'),
              onPressed: () => _abrir(),
              icon: const Icon(Icons.person_add_alt, size: 18),
              label: const Text('Novo usuário'),
            ),
          ]),
          const SizedBox(height: 2),
          Text('Quem entra no sistema e o que cada um pode fazer',
              style: tema.textTheme.bodyMedium?.copyWith(color: cores.textoSuave)),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final p in PerfilDeUsuario.values)
              Chip(
                avatar: Icon(_icone(p), size: 16, color: Paleta.destaque),
                label: Text('${p.rotulo}: ${p.descricao}', style: const TextStyle(fontSize: 12)),
              ),
          ]),
          const SizedBox(height: 14),
          Expanded(child: _conteudo()),
        ],
      ),
    );
  }

  Widget _conteudo() {
    final cores = CoresGerentAll.of(context);
    if (_carregando && _usuarios.isEmpty) {
      return Center(child: CircularProgressIndicator(color: Paleta.destaque));
    }
    if (_erro != null) {
      return Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(_erro!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          const SizedBox(height: 10),
          FilledButton(onPressed: _carregar, child: const Text('Tentar de novo')),
        ]),
      );
    }
    final cab = TextStyle(color: cores.textoSuave, fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: .4);
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Cartao(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 2, 4, 10),
            child: Row(children: [
              Expanded(flex: 3, child: Text('NOME', style: cab)),
              Expanded(flex: 3, child: Text('E-MAIL / CÓDIGO DO PDV', style: cab)),
              SizedBox(width: 130, child: Text('PERFIL', style: cab)),
              SizedBox(width: 150, child: Text('ÚLTIMO ACESSO', style: cab)),
              SizedBox(width: 110, child: Text('SITUAÇÃO', style: cab)),
              const SizedBox(width: 48),
            ]),
          ),
          const Divider(height: 1),
          Expanded(
            child: ListView.separated(
              itemCount: _usuarios.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (_, i) => _linha(_usuarios[i]),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _linha(UsuarioDoSistema u) {
    final cores = CoresGerentAll.of(context);
    final erro = Theme.of(context).colorScheme.error;
    final (situacao, cor) = !u.ativo
        ? ('Inativo', cores.textoSuave)
        : u.bloqueado
            ? ('Bloqueado', erro)
            : ('Ativo', Paleta.destaque);
    return InkWell(
      key: Key('usuario-${u.chave}'),
      onTap: () => _abrir(u),
      child: Opacity(
        opacity: u.ativo ? 1 : .55,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
          child: Row(children: [
            Expanded(
              flex: 3,
              child: Text(u.nome, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
            ),
            Expanded(
              flex: 3,
              child: u.codigoPdv != null
                  ? Row(children: [
                      Icon(Icons.point_of_sale, size: 16, color: cores.textoSuave),
                      const SizedBox(width: 6),
                      Text('PDV ${u.codigoPdv}',
                          key: Key('codigoPdv-${u.codigoPdv}'), style: const TextStyle(fontWeight: FontWeight.w700)),
                    ])
                  : Text(u.email ?? '', overflow: TextOverflow.ellipsis, style: TextStyle(color: cores.textoSuave)),
            ),
            SizedBox(
              width: 130,
              child: Row(children: [
                Icon(_icone(u.perfil), size: 16, color: Paleta.destaque),
                const SizedBox(width: 6),
                Flexible(child: Text(u.perfil.rotulo, overflow: TextOverflow.ellipsis)),
              ]),
            ),
            SizedBox(
              width: 150,
              child: Text(u.ultimoAcessoEm == null ? 'Nunca entrou' : dataHoraBr(u.ultimoAcessoEm!),
                  style: TextStyle(color: cores.textoSuave, fontSize: 12.5)),
            ),
            SizedBox(
              width: 110,
              child: Align(
                alignment: Alignment.centerLeft,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(color: cor.withValues(alpha: .15), borderRadius: BorderRadius.circular(5)),
                  child: Text(situacao, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: cor)),
                ),
              ),
            ),
            SizedBox(
              width: 48,
              child: PopupMenuButton<String>(
                key: Key('acoes-${u.chave}'),
                tooltip: 'Ações',
                onSelected: (acao) => switch (acao) {
                  'editar' => _abrir(u),
                  'senha' => _definirSenha(u),
                  _ => _ativarOuDesativar(u),
                },
                itemBuilder: (_) => [
                  PopupMenuItem(
                      value: 'editar',
                      child: Text(u.perfil == PerfilDeUsuario.operador ? 'Editar o nome' : 'Editar nome, e-mail e perfil')),
                  // O Operador não tem senha: entra no PDV só com o código.
                  if (u.perfil != PerfilDeUsuario.operador)
                    const PopupMenuItem(value: 'senha', child: Text('Definir senha nova')),
                  PopupMenuItem(value: 'ativo', child: Text(u.ativo ? 'Desativar' : 'Reativar')),
                ],
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

IconData _icone(PerfilDeUsuario p) => switch (p) {
      PerfilDeUsuario.admin => Icons.admin_panel_settings_outlined,
      PerfilDeUsuario.gerente => Icons.manage_accounts_outlined,
      PerfilDeUsuario.operador => Icons.person_outline,
    };

/// Criar (com a senha inicial) ou editar nome, e-mail e perfil.
class _UsuarioDialogo extends StatefulWidget {
  const _UsuarioDialogo({required this.api, this.usuario});

  final ApiCliente api;
  final UsuarioDoSistema? usuario;

  @override
  State<_UsuarioDialogo> createState() => _UsuarioDialogoState();
}

class _UsuarioDialogoState extends State<_UsuarioDialogo> {
  late final _nome = TextEditingController(text: widget.usuario?.nome ?? '');
  late final _email = TextEditingController(text: widget.usuario?.email ?? '');
  final _senha = TextEditingController();
  final _confirmacao = TextEditingController();
  late var _perfil = widget.usuario?.perfil ?? PerfilDeUsuario.operador;
  bool _salvando = false;
  String? _erro;

  bool get _novo => widget.usuario == null;
  bool get _operador => _perfil == PerfilDeUsuario.operador;

  /// Operador (código do PDV) e conta do gerenciamento são cadastros diferentes:
  /// ao editar, o perfil só troca entre Admin e Gerente.
  List<PerfilDeUsuario> get _perfisPossiveis => _novo
      ? PerfilDeUsuario.values
      : widget.usuario!.perfil == PerfilDeUsuario.operador
          ? const [PerfilDeUsuario.operador]
          : const [PerfilDeUsuario.admin, PerfilDeUsuario.gerente];

  @override
  void dispose() {
    for (final c in [_nome, _email, _senha, _confirmacao]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _salvar() async {
    final nome = _nome.text.trim();
    final email = _email.text.trim();
    String? problema;
    if (nome.isEmpty) problema = 'Informe o nome.';
    if (!_operador) {
      if (problema == null && !email.contains('@')) problema = 'Informe um e-mail válido.';
      if (problema == null && _novo && _senha.text.length < 8) problema = 'A senha precisa ter pelo menos 8 caracteres.';
      if (problema == null && _novo && _senha.text != _confirmacao.text) problema = 'As duas senhas não são iguais.';
    }
    if (problema != null) {
      setState(() => _erro = problema);
      return;
    }

    setState(() {
      _salvando = true;
      _erro = null;
    });
    try {
      if (_novo && _operador) {
        final criado = await widget.api.criarUsuario(nome: nome, perfil: _perfil);
        if (!mounted) return;
        // O código sai em sequência: o Admin passa para a pessoa.
        await showDialog<void>(
          context: context,
          builder: (c) => AlertDialog(
            icon: const Icon(Icons.point_of_sale, size: 36),
            title: Text('Código de ${criado.nome}'),
            content: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(criado.codigoPdv ?? '',
                  key: const Key('codigoCriado'),
                  style: Theme.of(c).textTheme.displaySmall?.copyWith(fontWeight: FontWeight.w900, letterSpacing: 8)),
              const SizedBox(height: 10),
              const Text('Passe este código para o operador. Ele entra no programa GerentAll PDV, digitando este código.',
                  textAlign: TextAlign.center),
            ]),
            actions: [FilledButton(onPressed: () => Navigator.pop(c), child: const Text('Entendi'))],
          ),
        );
      } else if (_novo) {
        await widget.api.criarUsuario(nome: nome, email: email, perfil: _perfil, senha: _senha.text);
      } else {
        await widget.api.alterarUsuario(widget.usuario!.id,
            nome: nome, email: _operador ? null : email, perfil: _perfil);
      }
      if (mounted) Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (mounted) setState(() => _erro = e.mensagem);
    } finally {
      if (mounted) setState(() => _salvando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cores = CoresGerentAll.of(context);
    return AlertDialog(
      title: Text(_novo ? 'Novo usuário' : 'Editar ${widget.usuario!.nome}'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              key: const Key('nomeUsuario'),
              controller: _nome,
              autofocus: true,
              decoration: const InputDecoration(labelText: 'Nome'),
            ),
            const SizedBox(height: 10),
            DropdownButtonFormField<PerfilDeUsuario>(
              key: const Key('perfilUsuario'),
              initialValue: _perfil,
              decoration: const InputDecoration(labelText: 'Perfil'),
              items: [
                for (final p in _perfisPossiveis) DropdownMenuItem(value: p, child: Text(p.rotulo)),
              ],
              onChanged: _perfisPossiveis.length < 2 ? null : (p) => setState(() => _perfil = p ?? _perfil),
            ),
            const SizedBox(height: 4),
            Text(_perfil.descricao, style: TextStyle(color: cores.textoSuave, fontSize: 12)),
            if (_operador) ...[
              const SizedBox(height: 10),
              Text(
                _novo
                    ? 'O Operador não tem e-mail nem senha: ganha o próximo código do PDV (0001, 0002...) '
                        'e entra só no caixa, no programa GerentAll PDV, com o código.'
                    : 'Código do PDV: ${widget.usuario!.codigoPdv ?? '-'}',
                key: const Key('avisoOperador'),
                style: TextStyle(color: cores.textoSuave, fontSize: 12.5),
              ),
            ] else ...[
              const SizedBox(height: 10),
              TextField(
                key: const Key('emailUsuario'),
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(labelText: 'E-mail (é o login)'),
              ),
            ],
            if (_novo && !_operador) ...[
              const SizedBox(height: 10),
              TextField(
                key: const Key('senhaUsuario'),
                controller: _senha,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'Senha inicial (mín. 8)'),
              ),
              const SizedBox(height: 10),
              TextField(
                key: const Key('confirmacaoUsuario'),
                controller: _confirmacao,
                obscureText: true,
                onSubmitted: (_) => _salvar(),
                decoration: const InputDecoration(labelText: 'Repita a senha'),
              ),
              const SizedBox(height: 6),
              Text('Passe a senha para a pessoa. Ela pode trocar depois pelo "Esqueci minha senha".',
                  style: TextStyle(color: cores.textoSuave, fontSize: 12)),
            ] else if (!_novo && _perfil != widget.usuario!.perfil) ...[
              const SizedBox(height: 8),
              Text('Trocar o perfil encerra os logins abertos dessa pessoa.',
                  style: TextStyle(color: cores.textoSuave, fontSize: 12)),
            ],
            if (_erro != null) ...[
              const SizedBox(height: 8),
              Text(_erro!, key: const Key('erroUsuario'), style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancelar')),
        FilledButton(
          key: const Key('salvarUsuario'),
          onPressed: _salvando ? null : _salvar,
          child: const Text('Salvar'),
        ),
      ],
    );
  }
}

/// O Admin define uma senha nova para quem esqueceu (também destrava o login).
class _SenhaDialogo extends StatefulWidget {
  const _SenhaDialogo({required this.api, required this.usuario});

  final ApiCliente api;
  final UsuarioDoSistema usuario;

  @override
  State<_SenhaDialogo> createState() => _SenhaDialogoState();
}

class _SenhaDialogoState extends State<_SenhaDialogo> {
  final _senha = TextEditingController();
  final _confirmacao = TextEditingController();
  bool _salvando = false;
  String? _erro;

  @override
  void dispose() {
    _senha.dispose();
    _confirmacao.dispose();
    super.dispose();
  }

  Future<void> _salvar() async {
    if (_senha.text.length < 8) {
      setState(() => _erro = 'A senha precisa ter pelo menos 8 caracteres.');
      return;
    }
    if (_senha.text != _confirmacao.text) {
      setState(() => _erro = 'As duas senhas não são iguais.');
      return;
    }
    setState(() {
      _salvando = true;
      _erro = null;
    });
    try {
      await widget.api.definirSenhaDoUsuario(widget.usuario.id, _senha.text);
      if (mounted) Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (mounted) setState(() => _erro = e.mensagem);
    } finally {
      if (mounted) setState(() => _salvando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Senha nova de ${widget.usuario.nome}'),
      content: SizedBox(
        width: 380,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          TextField(
            key: const Key('novaSenhaUsuario'),
            controller: _senha,
            obscureText: true,
            autofocus: true,
            decoration: const InputDecoration(labelText: 'Senha nova (mín. 8)'),
          ),
          const SizedBox(height: 10),
          TextField(
            key: const Key('confirmaSenhaUsuario'),
            controller: _confirmacao,
            obscureText: true,
            onSubmitted: (_) => _salvar(),
            decoration: const InputDecoration(labelText: 'Repita a senha'),
          ),
          if (_erro != null) ...[
            const SizedBox(height: 8),
            Text(_erro!, key: const Key('erroSenha'), style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ],
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancelar')),
        FilledButton(
          key: const Key('salvarSenha'),
          onPressed: _salvando ? null : _salvar,
          child: const Text('Definir senha'),
        ),
      ],
    );
  }
}
