import 'fiscal.dart';
import 'produto.dart';

/// Situação para filtrar a lista de clientes.
enum FiltroDeCliente implements ValorDaApi {
  todos('Todos', 'Todos'),
  bloqueados('Bloqueados', 'Bloqueados'),
  comDesconto('ComDesconto', 'Com desconto');

  const FiltroDeCliente(this.api, this.rotulo);
  @override
  final String api;
  @override
  final String rotulo;
}

/// Endereço completo do cliente. O CEP vem só com números.
class EnderecoDoCliente {
  const EnderecoDoCliente({
    required this.cep,
    required this.logradouro,
    required this.numero,
    this.complemento,
    required this.bairro,
    required this.municipio,
    required this.uf,
  });

  final String cep;
  final String logradouro;
  final String numero;
  final String? complemento;
  final String bairro;
  final String municipio;
  final String uf;

  /// 01001000 vira 01001-000.
  String get cepFormatado => cep.length == 8 ? '${cep.substring(0, 5)}-${cep.substring(5)}' : cep;

  /// "Praça da Sé, 100 - Apto 12 · Sé · São Paulo/SP · 01001-000".
  String get resumo => [
    ['$logradouro, $numero', ?complemento].join(' - '),
    bairro,
    '$municipio/$uf',
    cepFormatado,
  ].join(' · ');

  factory EnderecoDoCliente.fromJson(Map<String, dynamic> j) => EnderecoDoCliente(
    cep: j['cep'] as String,
    logradouro: j['logradouro'] as String,
    numero: j['numero'] as String,
    complemento: j['complemento'] as String?,
    bairro: j['bairro'] as String,
    municipio: j['municipio'] as String,
    uf: j['uf'] as String,
  );

  Map<String, Object?> toJson() => {
    'cep': cep,
    'logradouro': logradouro,
    'numero': numero,
    'complemento': complemento,
    'bairro': bairro,
    'municipio': municipio,
    'uf': uf,
  };
}

/// Um cliente, do jeito que a API devolve (o ClienteDto do C#). Para o
/// Operador a API manda o CPF mascarado e sem endereço nem motivo do bloqueio.
class Cliente {
  const Cliente({
    required this.id,
    required this.codigo,
    required this.nome,
    this.cpf,
    required this.cidade,
    this.endereco,
    this.bloqueado = false,
    this.motivoBloqueio,
    this.descontoPercentual = 0,
    this.fiadoLiberado = false,
    this.limiteDeCredito = 0,
    this.prazoDias = 30,
    this.fiadoSuspenso = false,
  });

  final String id;

  /// 4 letras/números sorteados no cadastro: é como o caixa acha o cliente.
  final String codigo;
  final String nome;

  /// Já formatado (529.982.247-25), ou mascarado para o Operador.
  final String? cpf;

  /// "São Paulo/SP".
  final String cidade;
  final EnderecoDoCliente? endereco;
  final bool bloqueado;
  final String? motivoBloqueio;
  final double descontoPercentual;

  /// Fiado (2.5): liberado, limite em reais, prazo em dias e se está suspenso por conta vencida.
  final bool fiadoLiberado;
  final double limiteDeCredito;
  final int prazoDias;
  final bool fiadoSuspenso;

  bool get temDesconto => descontoPercentual > 0;

  factory Cliente.fromJson(Map<String, dynamic> j) => Cliente(
    id: j['id'] as String,
    codigo: j['codigo'] as String,
    nome: j['nome'] as String,
    cpf: j['cpf'] as String?,
    cidade: j['cidade'] as String? ?? '',
    endereco: j['endereco'] == null ? null : EnderecoDoCliente.fromJson(j['endereco'] as Map<String, dynamic>),
    bloqueado: j['bloqueado'] as bool? ?? false,
    motivoBloqueio: j['motivoBloqueio'] as String?,
    descontoPercentual: (j['descontoPercentual'] as num?)?.toDouble() ?? 0,
    fiadoLiberado: j['fiadoLiberado'] as bool? ?? false,
    limiteDeCredito: (j['limiteDeCredito'] as num?)?.toDouble() ?? 0,
    prazoDias: j['prazoDias'] as int? ?? 30,
    fiadoSuspenso: j['fiadoSuspenso'] as bool? ?? false,
  );
}

/// 10 vira "10%"; 12.5 vira "12,5%".
String percentual(double v) => '${numeroBr(v, casas: 2)}%';

/// Como o cliente recebeu de volta o que pagou.
enum FormaDeRessarcimento implements ValorDaApi {
  dinheiro('Dinheiro', 'Dinheiro'),
  pix('Pix', 'Pix'),
  troca('Troca', 'Troca por outro produto'),
  credito('Credito', 'Crédito na loja');

  const FormaDeRessarcimento(this.api, this.rotulo);
  @override
  final String api;
  @override
  final String rotulo;
}

/// Uma devolução já feita, para o histórico.
class DevolucaoFeita {
  const DevolucaoFeita({
    required this.id,
    required this.numero,
    required this.vendaNumero,
    required this.ressarcimento,
    required this.valor,
    required this.motivo,
    this.usuario,
    required this.ocorridaEm,
    required this.itens,
    this.abatidoNoFiado = 0,
    this.saiuDoCaixa,
  });

  final String id;
  final int numero;
  final int vendaNumero;
  final FormaDeRessarcimento ressarcimento;
  final double valor;
  final String motivo;
  final String? usuario;
  final DateTime ocorridaEm;
  final List<ItemDevolvido> itens;

  /// A parte do [valor] que abateu o fiado da venda.
  final double abatidoNoFiado;

  /// O caixa de onde o dinheiro saiu (só na resposta de quem acabou de registrar).
  final String? saiuDoCaixa;

  /// O que voltou de fato para o cliente.
  double get reembolsado => ((valor - abatidoNoFiado) * 100).round() / 100;

  factory DevolucaoFeita.fromJson(Map<String, dynamic> j) => DevolucaoFeita(
    id: j['id'] as String,
    numero: j['numero'] as int,
    vendaNumero: j['vendaNumero'] as int,
    ressarcimento: deApi(FormaDeRessarcimento.values, j['ressarcimento']) ?? FormaDeRessarcimento.dinheiro,
    valor: (j['valor'] as num).toDouble(),
    motivo: j['motivo'] as String,
    usuario: j['usuario'] as String?,
    ocorridaEm: DateTime.parse(j['ocorridaEm'] as String).toLocal(),
    itens: [for (final i in j['itens'] as List<dynamic>) ItemDevolvido.fromJson(i as Map<String, dynamic>)],
    abatidoNoFiado: (j['abatidoNoFiado'] as num? ?? 0).toDouble(),
    saiuDoCaixa: j['saiuDoCaixa'] as String?,
  );
}

class ItemDevolvido {
  const ItemDevolvido({
    required this.produtoCodigo,
    required this.produtoNome,
    required this.unidade,
    required this.quantidade,
    this.loteCodigo,
  });

  final int produtoCodigo;
  final String produtoNome;
  final Unidade unidade;
  final double quantidade;
  final String? loteCodigo;

  factory ItemDevolvido.fromJson(Map<String, dynamic> j) => ItemDevolvido(
    produtoCodigo: j['produtoCodigo'] as int,
    produtoNome: j['produtoNome'] as String,
    unidade: Unidade.daApi(j['unidade']),
    quantidade: (j['quantidade'] as num).toDouble(),
    loteCodigo: j['loteCodigo'] as String?,
  );
}

/// Na lista o CPF aparece mascarado (LGPD: a tela fica à vista de quem passa); o número inteiro só no editar.
/// O que já vier mascarado da API (perfil Operador) fica como está.
String cpfNaLista(String cpf) =>
    RegExp(r'^\d{3}\.\d{3}\.\d{3}-\d{2}$').hasMatch(cpf) ? '***.${cpf.substring(4, 11)}-**' : cpf;

