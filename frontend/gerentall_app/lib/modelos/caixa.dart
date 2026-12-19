/// Um caixa da loja (Caixa 1, Balcão...). `aberto`: tem turno aberto agora; `terminais`: computadores registrados nele.
class Caixa {
  const Caixa({required this.id, required this.nome, required this.ativo, required this.aberto, required this.terminais});

  final int id;
  final String nome;
  final bool ativo;
  final bool aberto;
  final int terminais;

  factory Caixa.fromJson(Map<String, dynamic> j) => Caixa(
    id: j['id'] as int,
    nome: j['nome'] as String,
    ativo: j['ativo'] as bool,
    aberto: j['aberto'] as bool,
    terminais: j['terminais'] as int,
  );
}

/// Um caixa com turno aberto: onde o fiado recebido em dinheiro pode entrar.
class CaixaAberto {
  const CaixaAberto({required this.caixaId, required this.caixa, required this.sessaoId});

  final int caixaId;
  final String caixa;
  final String sessaoId;

  factory CaixaAberto.fromJson(Map<String, dynamic> j) => CaixaAberto(
    caixaId: j['caixaId'] as int,
    caixa: j['caixa'] as String,
    sessaoId: j['sessaoId'] as String,
  );
}
