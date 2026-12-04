/// Quem está logado. Vem do POST /api/autenticacao/entrar.
class Sessao {
  const Sessao({
    required this.token,
    required this.nome,
    required this.perfil,
    required this.expiraEm,
  });

  final String token;
  final String nome;
  final String perfil;
  final DateTime expiraEm;

  bool get ehAdministrador => perfil == 'Admin';

  /// Gestão (Admin e Gerente): cadastros, notas, movimentações de estoque e
  /// relatórios. O Operador só consulta, sem custo, margem e dados fiscais.
  bool get ehGestao => perfil == 'Admin' || perfil == 'Gerente';

  /// Ajuste de inventário: só Admin e Gerente.
  bool get podeAjustarEstoque => ehGestao;

  factory Sessao.fromJson(Map<String, dynamic> json) => Sessao(
        token: json['token'] as String,
        nome: json['nome'] as String,
        perfil: json['perfil'] as String,
        expiraEm: DateTime.parse(json['expiraEmUtc'] as String),
      );
}
