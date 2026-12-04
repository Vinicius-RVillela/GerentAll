/// Os três perfis, como a API escreve.
enum PerfilDeUsuario {
  admin('Admin', 'Admin', 'Tudo: usuários, dados da loja e atualização'),
  gerente('Gerente', 'Gerente', 'Cadastros, notas, estoque e relatórios'),
  operador('Operador', 'Operador', 'Só consulta: saldo, validade e fornecedores');

  const PerfilDeUsuario(this.api, this.rotulo, this.descricao);
  final String api;
  final String rotulo;
  final String descricao;

  static PerfilDeUsuario deApi(String? v) =>
      PerfilDeUsuario.values.firstWhere((p) => p.api == v, orElse: () => PerfilDeUsuario.operador);
}

/// Uma linha da tela de Usuários (só o Admin vê).
class UsuarioDoSistema {
  const UsuarioDoSistema({
    required this.id,
    required this.nome,
    required this.email,
    required this.perfil,
    required this.ativo,
    required this.criadoEm,
    this.ultimoAcessoEm,
    this.bloqueado = false,
  });

  final String id;
  final String nome;
  final String email;
  final PerfilDeUsuario perfil;
  final bool ativo;
  final DateTime criadoEm;
  final DateTime? ultimoAcessoEm;

  /// Errou a senha 5 vezes: o login está travado por 15 minutos.
  final bool bloqueado;

  factory UsuarioDoSistema.fromJson(Map<String, dynamic> j) => UsuarioDoSistema(
    id: j['id'] as String,
    nome: j['nome'] as String,
    email: j['email'] as String,
    perfil: PerfilDeUsuario.deApi(j['perfil'] as String?),
    ativo: j['ativo'] as bool,
    // A API grava em UTC; na tela vai a hora local.
    criadoEm: DateTime.parse(j['criadoEm'] as String).toLocal(),
    ultimoAcessoEm: j['ultimoAcessoEm'] == null ? null : DateTime.parse(j['ultimoAcessoEm'] as String).toLocal(),
    bloqueado: j['bloqueado'] as bool? ?? false,
  );
}
