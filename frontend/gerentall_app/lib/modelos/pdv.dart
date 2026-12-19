import 'estoque.dart';
import 'fiscal.dart';
import 'produto.dart';

/// Como o cliente pagou. A tecla é a que escolhe a forma na tela de pagamento.
enum FormaDePagamento implements ValorDaApi {
  dinheiro('Dinheiro', 'Dinheiro', '1'),
  pix('Pix', 'Pix', '2'),
  debito('Debito', 'Débito', '3'),
  credito('Credito', 'Crédito', '4'),
  vale('Vale', 'Vale', '5'),
  // Fica devendo: vira uma conta a receber do cliente (só com cliente identificado).
  fiado('Fiado', 'Fiado', '6');

  const FormaDePagamento(this.api, this.rotulo, this.tecla);
  @override
  final String api;
  @override
  final String rotulo;
  final String tecla;
}

/// O turno aberto do caixa.
class SessaoDeCaixa {
  const SessaoDeCaixa({
    required this.id,
    required this.caixa,
    required this.abertaEm,
    required this.valorAbertura,
    required this.vendas,
    required this.totalVendido,
    this.totalSangrias = 0,
    this.dinheiroDisponivel = 0,
    this.totalSuprimentos = 0,
  });

  final String id;
  final String caixa;
  final DateTime abertaEm;
  final double valorAbertura;
  final int vendas;
  final double totalVendido;
  final double totalSangrias;
  final double dinheiroDisponivel;
  final double totalSuprimentos;

  factory SessaoDeCaixa.fromJson(Map<String, dynamic> j) => SessaoDeCaixa(
    id: j['id'] as String,
    caixa: j['caixa'] as String,
    abertaEm: DateTime.parse(j['abertaEm'] as String).toLocal(),
    valorAbertura: (j['valorAbertura'] as num).toDouble(),
    vendas: j['vendas'] as int,
    totalVendido: (j['totalVendido'] as num).toDouble(),
    totalSangrias: (j['totalSangrias'] as num?)?.toDouble() ?? 0,
    dinheiroDisponivel: (j['dinheiroDisponivel'] as num?)?.toDouble() ?? 0,
    totalSuprimentos: (j['totalSuprimentos'] as num?)?.toDouble() ?? 0,
  );
}

/// Dinheiro que sai (sangria) ou entra (suprimento) na gaveta durante o turno, sem ser venda.
class MovimentoDaGaveta {
  const MovimentoDaGaveta({
    required this.id,
    required this.valor,
    required this.motivo,
    required this.usuario,
    required this.ocorridaEm,
  });

  final String id;
  final double valor;
  final String motivo;
  final String usuario;
  final DateTime ocorridaEm;

  factory MovimentoDaGaveta.fromJson(Map<String, dynamic> j) => MovimentoDaGaveta(
    id: j['id'] as String,
    valor: (j['valor'] as num).toDouble(),
    motivo: j['motivo'] as String,
    usuario: j['usuario'] as String,
    ocorridaEm: DateTime.parse(j['ocorridaEm'] as String).toLocal(),
  );
}

/// Retirada de dinheiro da gaveta (Ctrl+S): depósito, pagamento de entrega...
typedef SangriaDoCaixa = MovimentoDaGaveta;

/// Reforço de troco (Ctrl+U): dinheiro que entra na gaveta sem ser venda.
typedef SuprimentoDoCaixa = MovimentoDaGaveta;

/// O resumo do turno que acabou de fechar.
class FechamentoDeCaixa {
  const FechamentoDeCaixa({
    required this.caixa,
    required this.vendas,
    required this.totalVendido,
    required this.porForma,
    required this.dinheiroEsperado,
    required this.valorContado,
    required this.diferenca,
    this.totalSangrias = 0,
    this.totalSuprimentos = 0,
    this.recebimentosEmDinheiro = 0,
    this.impressao = const [],
  });

  final String caixa;
  final int vendas;
  final double totalVendido;
  final Map<FormaDePagamento, double> porForma;
  final double dinheiroEsperado;
  final double valorContado;
  final double diferenca;
  final double totalSangrias;
  final double totalSuprimentos;

  /// O fiado que os clientes pagaram em dinheiro neste turno (entra no esperado).
  final double recebimentosEmDinheiro;

  /// O relatório em 40 colunas, linha a linha, para a impressora do cupom (RN-4.8).
  final List<String> impressao;

  factory FechamentoDeCaixa.fromJson(Map<String, dynamic> j) => FechamentoDeCaixa(
    caixa: j['caixa'] as String,
    vendas: j['vendas'] as int,
    totalVendido: (j['totalVendido'] as num).toDouble(),
    porForma: {
      for (final f in (j['porForma'] as List<dynamic>).cast<Map<String, dynamic>>())
        ?deApi(FormaDePagamento.values, f['forma']): (f['valor'] as num).toDouble(),
    },
    dinheiroEsperado: (j['dinheiroEsperado'] as num).toDouble(),
    valorContado: (j['valorContado'] as num).toDouble(),
    diferenca: (j['diferenca'] as num).toDouble(),
    totalSangrias: (j['totalSangrias'] as num?)?.toDouble() ?? 0,
    totalSuprimentos: (j['totalSuprimentos'] as num?)?.toDouble() ?? 0,
    recebimentosEmDinheiro: (j['recebimentosEmDinheiro'] as num?)?.toDouble() ?? 0,
    impressao: (j['impressao'] as List<dynamic>? ?? const []).cast<String>(),
  );
}

/// Uma venda do turno, no relatório de vendas do caixa.
class VendaDoTurno {
  const VendaDoTurno({
    required this.numero,
    required this.finalizadaEm,
    this.cliente,
    required this.produtos,
    required this.subtotal,
    required this.desconto,
    required this.total,
    required this.formas,
  });

  final int numero;
  final DateTime finalizadaEm;
  final String? cliente;
  final int produtos;
  final double subtotal;
  final double desconto;
  final double total;
  final String formas;

  factory VendaDoTurno.fromJson(Map<String, dynamic> j) => VendaDoTurno(
    numero: j['numero'] as int,
    finalizadaEm: DateTime.parse(j['finalizadaEm'] as String).toLocal(),
    cliente: j['cliente'] as String?,
    produtos: j['produtos'] as int,
    subtotal: (j['subtotal'] as num).toDouble(),
    desconto: (j['desconto'] as num).toDouble(),
    total: (j['total'] as num).toDouble(),
    formas: j['formas'] as String,
  );
}

/// O relatório de vendas do turno aberto (ao sair do caixa).
class RelatorioDoTurno {
  const RelatorioDoTurno({
    required this.caixa,
    required this.abertaEm,
    required this.valorAbertura,
    required this.vendas,
    required this.totalVendido,
    required this.totalDeDescontos,
    required this.porForma,
    required this.dinheiroEsperado,
    required this.lista,
    this.totalSangrias = 0,
    this.sangrias = const [],
    this.totalSuprimentos = 0,
    this.suprimentos = const [],
    this.recebimentosEmDinheiro = 0,
  });

  final String caixa;
  final DateTime abertaEm;
  final double valorAbertura;
  final int vendas;
  final double totalVendido;
  final double totalDeDescontos;
  final Map<FormaDePagamento, double> porForma;
  final double dinheiroEsperado;
  final List<VendaDoTurno> lista;
  final double totalSangrias;
  final List<SangriaDoCaixa> sangrias;
  final double totalSuprimentos;
  final List<SuprimentoDoCaixa> suprimentos;
  final double recebimentosEmDinheiro;

  factory RelatorioDoTurno.fromJson(Map<String, dynamic> j) => RelatorioDoTurno(
    caixa: j['caixa'] as String,
    abertaEm: DateTime.parse(j['abertaEm'] as String).toLocal(),
    valorAbertura: (j['valorAbertura'] as num).toDouble(),
    vendas: j['vendas'] as int,
    totalVendido: (j['totalVendido'] as num).toDouble(),
    totalDeDescontos: (j['totalDeDescontos'] as num).toDouble(),
    porForma: {
      for (final f in (j['porForma'] as List<dynamic>).cast<Map<String, dynamic>>())
        ?deApi(FormaDePagamento.values, f['forma']): (f['valor'] as num).toDouble(),
    },
    dinheiroEsperado: (j['dinheiroEsperado'] as num).toDouble(),
    lista: [for (final v in j['lista'] as List<dynamic>) VendaDoTurno.fromJson(v as Map<String, dynamic>)],
    totalSangrias: (j['totalSangrias'] as num?)?.toDouble() ?? 0,
    sangrias: [
      for (final s in (j['sangrias'] as List<dynamic>? ?? const []))
        MovimentoDaGaveta.fromJson(s as Map<String, dynamic>),
    ],
    totalSuprimentos: (j['totalSuprimentos'] as num?)?.toDouble() ?? 0,
    suprimentos: [
      for (final s in (j['suprimentos'] as List<dynamic>? ?? const []))
        MovimentoDaGaveta.fromJson(s as Map<String, dynamic>),
    ],
    recebimentosEmDinheiro: (j['recebimentosEmDinheiro'] as num?)?.toDouble() ?? 0,
  );

  /// As linhas da planilha (CSV): o resumo, cada venda e o dinheiro que entrou e saiu da gaveta.
  List<List<Object?>> paraPlanilha() => [
    ['Relatório de vendas do turno', caixa],
    ['Aberto em', _dataHora(abertaEm)],
    ['Troco inicial', valorAbertura],
    ['Vendas', vendas],
    ['Total vendido', totalVendido],
    ['Descontos dados', totalDeDescontos],
    for (final f in FormaDePagamento.values)
      if (porForma[f] case final v?) ['Recebido em ${f.rotulo.toLowerCase()}', v],
    if (totalSuprimentos > 0) ['Suprimentos (reforço de troco)', totalSuprimentos],
    if (totalSangrias > 0) ['Sangrias (retiradas)', totalSangrias],
    ['Dinheiro esperado na gaveta', dinheiroEsperado],
    [],
    ['Venda', 'Hora', 'Cliente', 'Produtos', 'Subtotal', 'Desconto', 'Total', 'Pagamento'],
    for (final v in lista)
      [v.numero, horaCurta(v.finalizadaEm), v.cliente ?? '', v.produtos, v.subtotal, v.desconto, v.total, v.formas],
    if (suprimentos.isNotEmpty || sangrias.isNotEmpty) ...[
      [],
      ['Gaveta', 'Hora', 'Quem', 'Motivo', 'Valor'],
      for (final m in suprimentos) ['Suprimento', horaCurta(m.ocorridaEm), m.usuario, m.motivo, m.valor],
      for (final m in sangrias) ['Sangria', horaCurta(m.ocorridaEm), m.usuario, m.motivo, -m.valor],
    ],
  ];
}

String _dois(int n) => n.toString().padLeft(2, '0');
/// "08:05": 24 horas, como no Brasil (o app não depende do idioma do sistema).
String horaCurta(DateTime d) => '${_dois(d.hour)}:${_dois(d.minute)}';
String _dataHora(DateTime d) => '${_dois(d.day)}/${_dois(d.month)}/${d.year} ${horaCurta(d)}';

/// Um produto achado pelo caixa: preço do cadastro e saldo de agora.
class ProdutoDoPdv {
  const ProdutoDoPdv({
    required this.id,
    required this.codigo,
    this.codigoBarras,
    required this.nome,
    required this.unidade,
    required this.preco,
    required this.saldo,
  });

  final String id;
  final int codigo;
  final String? codigoBarras;
  final String nome;
  final Unidade unidade;
  final double preco;
  final double saldo;

  /// O código de barras ou, sem ele, o código interno (00007).
  String get codigoParaMostrar => codigoBarras ?? codigoInterno(codigo);

  factory ProdutoDoPdv.fromJson(Map<String, dynamic> j) => ProdutoDoPdv(
    id: j['id'] as String,
    codigo: j['codigo'] as int,
    codigoBarras: j['codigoBarras'] as String?,
    nome: j['nome'] as String,
    unidade: Unidade.daApi(j['unidade']),
    preco: (j['preco'] as num).toDouble(),
    saldo: (j['saldo'] as num).toDouble(),
  );
}

/// O cliente identificado no caixa (CPF já vem mascarado).
class ClienteDoPdv {
  const ClienteDoPdv({
    required this.id,
    required this.codigo,
    required this.nome,
    this.cpf,
    required this.bloqueado,
    required this.descontoPercentual,
    this.fiadoDisponivel,
    this.motivoSemFiado,
  });

  final String id;
  final String codigo;
  final String nome;
  final String? cpf;
  final bool bloqueado;
  final double descontoPercentual;

  /// Quanto ainda cabe no fiado do cliente; null quando ele não pode comprar no fiado (veja [motivoSemFiado]).
  final double? fiadoDisponivel;
  final String? motivoSemFiado;

  factory ClienteDoPdv.fromJson(Map<String, dynamic> j) => ClienteDoPdv(
    id: j['id'] as String,
    codigo: j['codigo'] as String,
    nome: j['nome'] as String,
    cpf: j['cpf'] as String?,
    bloqueado: j['bloqueado'] as bool,
    descontoPercentual: (j['descontoPercentual'] as num).toDouble(),
    fiadoDisponivel: (j['fiadoDisponivel'] as num?)?.toDouble(),
    motivoSemFiado: j['motivoSemFiado'] as String?,
  );
}

/// A venda que a API acabou de fechar.
class VendaFinalizada {
  const VendaFinalizada({
    required this.numero,
    required this.subtotal,
    required this.desconto,
    required this.total,
    required this.troco,
    this.cliente,
    required this.finalizadaEm,
  });

  final int numero;
  final double subtotal;
  final double desconto;
  final double total;
  final double troco;
  final String? cliente;
  final DateTime finalizadaEm;

  factory VendaFinalizada.fromJson(Map<String, dynamic> j) => VendaFinalizada(
    numero: j['numero'] as int,
    subtotal: (j['subtotal'] as num).toDouble(),
    desconto: (j['desconto'] as num).toDouble(),
    total: (j['total'] as num).toDouble(),
    troco: (j['troco'] as num).toDouble(),
    cliente: j['cliente'] as String?,
    finalizadaEm: DateTime.parse(j['finalizadaEm'] as String).toLocal(),
  );
}

/// A autorização do gerente para o desconto no item (F7): vale por alguns minutos.
class AutorizacaoDeDesconto {
  const AutorizacaoDeDesconto({required this.token, required this.gerente, required this.expiraEm});

  final String token;
  final String gerente;
  final DateTime expiraEm;

  bool get valeAinda => DateTime.now().isBefore(expiraEm.subtract(const Duration(seconds: 30)));

  factory AutorizacaoDeDesconto.fromJson(Map<String, dynamic> j) => AutorizacaoDeDesconto(
    token: j['token'] as String,
    gerente: j['gerente'] as String,
    expiraEm: DateTime.parse(j['expiraEm'] as String).toLocal(),
  );
}

// ------------------------------------------------------------------ contas

/// Reais em centavos inteiros: 5.99 vira 599 (sem erro de vírgula do double).
int emCentavos(double reais) => (reais * 100).round();

/// Quantidade em milésimos: 0.355 kg vira 355.
int emMilesimos(double quantidade) => (quantidade * 1000).round();

double deCentavos(int centavos) => centavos / 100;

/// O mesmo arredondamento da API (meio para cima): ROUND(qtd × preço, 2).
int totalDaLinha(int milesimos, int precoEmCentavos) => (milesimos * precoEmCentavos + 500) ~/ 1000;

/// Desconto do cliente sobre o subtotal, arredondado como na API.
int descontoEmCentavos(int subtotal, double percentual) {
  final centesimosDePorcento = (percentual * 100).round();   // 12,5% vira 1250
  return (subtotal * centesimosDePorcento + 5000) ~/ 10000;
}

/// Uma linha da venda: o mesmo produto passado de novo soma na mesma linha.
class ItemDoCaixa {
  ItemDoCaixa(this.produto, int milesimos) : _milesimos = milesimos;

  final ProdutoDoPdv produto;
  int _milesimos;

  /// Desconto no item (F7), em centavos. Some quando a quantidade muda.
  int descontoEmCentavos = 0;

  int get milesimos => _milesimos;
  set milesimos(int novo) {
    if (novo != _milesimos) descontoEmCentavos = 0;
    _milesimos = novo;
  }

  double get quantidade => milesimos / 1000;
  int get precoEmCentavos => emCentavos(produto.preco);

  /// Quantidade × preço, antes do desconto do item.
  int get brutoEmCentavos => totalDaLinha(milesimos, precoEmCentavos);

  /// O que o item custa já com o desconto dele (igual à coluna total do banco).
  int get totalEmCentavos => brutoEmCentavos - descontoEmCentavos;
  bool get fracionado => aceitaFracao(produto.unidade);

  /// "3 UN" ou "0,355 KG".
  String get quantidadeComUnidade => '${quantidade3(quantidade)} ${produto.unidade.api}';
}

/// 3 vira "3"; 0.355 vira "0,355".
String quantidade3(double v) => numeroBr(v, casas: 3);

/// O carrinho do caixa: os itens, o cliente e as contas, iguais às da API.
class CarrinhoDoCaixa {
  /// O mesmo máximo da API (Venda.QuantidadeMaxima = 9999), em milésimos.
  static const quantidadeMaximaEmMilesimos = 9999 * 1000;

  final List<ItemDoCaixa> itens = [];
  ClienteDoPdv? cliente;

  /// A autorização do gerente usada nos descontos (itens e venda toda) desta venda.
  AutorizacaoDeDesconto? autorizacao;

  // Desconto na venda toda (Ctrl+D): vale só enquanto o total de antes dele não
  // mudar. Passou outro produto, mudou quantidade ou cliente: sai (o gerente
  // autorizou aquele valor para aquela compra).
  int _descontoNaVenda = 0;
  int _baseDoDescontoNaVenda = -1;

  bool get vazio => itens.isEmpty;

  /// Soma dos descontos dados nos itens (F7).
  int get descontoEmCentavosDosItens => itens.fold(0, (s, i) => s + i.descontoEmCentavos);

  /// Volumes: quantas peças passaram (o que é pesado conta 1 por linha).
  int get volumes => itens.fold(0, (s, i) => s + (i.fracionado ? 1 : i.milesimos ~/ 1000));

  int get subtotalEmCentavos => itens.fold(0, (s, i) => s + i.totalEmCentavos);
  int get descontoEmCentavosDoCliente =>
      cliente == null ? 0 : descontoEmCentavos(subtotalEmCentavos, cliente!.descontoPercentual);
  /// O total antes do desconto na venda toda: é sobre ele que o Ctrl+D calcula.
  int get totalAntesDoDescontoNaVenda => subtotalEmCentavos - descontoEmCentavosDoCliente;

  int get descontoNaVendaEmCentavos =>
      _baseDoDescontoNaVenda == totalAntesDoDescontoNaVenda ? _descontoNaVenda : 0;

  /// Havia desconto na venda toda, mas a compra mudou e ele saiu.
  bool get descontoNaVendaSaiu => _descontoNaVenda > 0 && descontoNaVendaEmCentavos == 0;

  void darDescontoNaVenda(int centavos) {
    _descontoNaVenda = centavos;
    _baseDoDescontoNaVenda = totalAntesDoDescontoNaVenda;
  }

  int get totalEmCentavos => totalAntesDoDescontoNaVenda - descontoNaVendaEmCentavos;

  /// Quanto deste produto já está na venda (para não passar do saldo).
  int milesimosDe(String produtoId) =>
      itens.where((i) => i.produto.id == produtoId).fold(0, (s, i) => s + i.milesimos);

  /// Lança o produto. Já na venda: soma na linha dele (e o desconto dela sai). Devolve a linha.
  ItemDoCaixa adicionar(ProdutoDoPdv produto, int milesimos) {
    for (final i in itens) {
      if (i.produto.id == produto.id) {
        i.milesimos += milesimos;
        return i;
      }
    }
    final novo = ItemDoCaixa(produto, milesimos);
    itens.add(novo);
    return novo;
  }

  void limpar() {
    itens.clear();
    cliente = null;
    autorizacao = null;
    darDescontoNaVenda(0);
  }

  /// Leva os itens, o cliente e a autorização para outro carrinho (venda em espera) e fica vazio.
  CarrinhoDoCaixa separar() {
    final outro = CarrinhoDoCaixa()
      ..itens.addAll(itens)
      ..cliente = cliente
      ..autorizacao = autorizacao;
    outro.darDescontoNaVenda(descontoNaVendaEmCentavos);
    limpar();
    return outro;
  }

  /// Volta com a venda que estava em espera (o carrinho precisa estar vazio).
  void retomar(CarrinhoDoCaixa outro) {
    limpar();
    itens.addAll(outro.itens);
    cliente = outro.cliente;
    autorizacao = outro.autorizacao;
    darDescontoNaVenda(outro.descontoNaVendaEmCentavos);
  }

  Map<String, Object?> paraApi(Map<FormaDePagamento, int> pagamentosEmCentavos) => {
    'clienteId': cliente?.id,
    'itens': [
      for (final i in itens)
        {
          'produtoId': i.produto.id,
          'quantidade': i.quantidade,
          if (i.descontoEmCentavos > 0) 'desconto': deCentavos(i.descontoEmCentavos),
        },
    ],
    'pagamentos': [
      for (final p in pagamentosEmCentavos.entries)
        if (p.value > 0) {'forma': p.key.api, 'valor': deCentavos(p.value)},
    ],
    if (descontoNaVendaEmCentavos > 0) 'descontoNaVenda': deCentavos(descontoNaVendaEmCentavos),
    if (descontoEmCentavosDosItens > 0 || descontoNaVendaEmCentavos > 0) 'autorizacaoDeDesconto': autorizacao?.token,
  };
}

/// Quantidade digitada antes do código: "3*7891000100103" ou "0,355*12".
/// Sem asterisco, a quantidade é 1.
({double quantidade, String codigo})? lerEntradaDoCaixa(String texto) {
  final t = texto.trim();
  if (t.isEmpty) return null;
  final asterisco = t.indexOf('*');
  if (asterisco < 0) return (quantidade: 1, codigo: t);
  final qtd = lerNumeroBr(t.substring(0, asterisco));
  final codigo = t.substring(asterisco + 1).trim();
  if (qtd == null || qtd <= 0 || codigo.isEmpty) return null;
  return (quantidade: qtd, codigo: codigo);
}

/// A pistola "digita" o código e aperta Enter. Num campo de valor ou de
/// quantidade isso viraria R\$ 78.910.001.001,03: oito números ou mais, sem
/// vírgula, é código de barras, nunca valor ou quantidade de mercadinho.
bool pareceCodigoDeBarras(String texto) => RegExp(r'^\d{8,}$').hasMatch(texto.trim());

const avisoDeCodigoNoCampo = 'Isso é um código de barras, não um valor. Apague, ou volte (Esc) e leia o produto na venda.';

/// O celular leu um código e mandou ao caixa.
class LeituraEnviada {
  const LeituraEnviada({required this.caixa, required this.produto, required this.preco});

  final String caixa;
  final String produto;
  final double preco;

  factory LeituraEnviada.fromJson(Map<String, dynamic> j) => LeituraEnviada(
    caixa: j['caixa'] as String,
    produto: j['produto'] as String,
    preco: (j['preco'] as num).toDouble(),
  );
}

/// O que o caixa recebe do celular: os códigos novos e o número da última leitura.
class LeiturasDoCelular {
  const LeiturasDoCelular({required this.ultima, required this.codigos});

  final int ultima;
  final List<String> codigos;

  factory LeiturasDoCelular.fromJson(Map<String, dynamic> j) => LeiturasDoCelular(
    ultima: j['ultima'] as int,
    codigos: [for (final c in j['codigos'] as List<dynamic>) c as String],
  );
}
/// O terminal recém-pareado (RN-6.1). O [token] só aparece desta vez: o PDV o
/// guarda no armazenamento seguro do sistema.
class TerminalPareado {
  const TerminalPareado({required this.id, required this.nome, required this.token, required this.caixaId});

  final String id;
  final String nome;
  final String token;
  final int caixaId;

  factory TerminalPareado.fromJson(Map<String, dynamic> j) => TerminalPareado(
    id: j['id'] as String,
    nome: j['nome'] as String,
    token: j['token'] as String,
    caixaId: j['caixaId'] as int,
  );
}

/// A 2ª via do relatório de fechamento: as linhas de 40 colunas prontas para a impressora do cupom.
class SegundaViaDoFechamento {
  const SegundaViaDoFechamento({required this.impressao, required this.integro});

  final List<String> impressao;

  /// false: o conteúdo guardado não bate mais com o hash dele (a própria via avisa isso).
  final bool integro;

  String get texto => impressao.join('\n');

  factory SegundaViaDoFechamento.fromJson(Map<String, dynamic> j) => SegundaViaDoFechamento(
    impressao: (j['impressao'] as List<dynamic>? ?? const []).cast<String>(),
    integro: j['integro'] as bool? ?? false,
  );
}
