import 'fiscal.dart';
import 'nfce.dart';
import 'pdv.dart';
import 'produto.dart';

/// Um produto no cupom (os pedaços de lotes diferentes já vêm somados da API).
class ItemDoCupom {
  const ItemDoCupom({
    required this.nome,
    required this.quantidade,
    required this.unidade,
    required this.preco,
    required this.bruto,
    required this.desconto,
  });

  final String nome;
  final double quantidade;
  final Unidade unidade;
  final double preco;
  final double bruto;
  final double desconto;

  factory ItemDoCupom.fromJson(Map<String, dynamic> j) => ItemDoCupom(
    nome: j['nome'] as String,
    quantidade: (j['quantidade'] as num).toDouble(),
    unidade: Unidade.daApi(j['unidade']),
    preco: (j['preco'] as num).toDouble(),
    bruto: (j['bruto'] as num).toDouble(),
    desconto: (j['desconto'] as num).toDouble(),
  );
}

/// O cupom (comprovante NÃO fiscal) de uma venda já fechada, montado com o que
/// a API gravou: serve para reimprimir qualquer venda pelo número (Ctrl+R).
/// O texto tem largura fixa: cabe na impressora térmica de 40 colunas (80 mm).
/// A NFC-e (cupom fiscal) ainda não é emitida: o cupom diz isso no rodapé.
class CupomDaVenda {
  const CupomDaVenda({
    required this.numero,
    required this.finalizadaEm,
    required this.operador,
    this.cliente,
    this.loja,
    this.cnpj,
    required this.itens,
    required this.subtotal,
    required this.desconto,
    required this.total,
    required this.pagamentos,
    required this.troco,
    this.nfce,
  });

  final int numero;
  final DateTime finalizadaEm;
  final String operador;
  final String? cliente;
  final String? loja;
  final String? cnpj;
  final List<ItemDoCupom> itens;
  final double subtotal;
  final double desconto;
  final double total;
  final Map<FormaDePagamento, double> pagamentos;
  final double troco;

  /// A situação da NFC-e da venda, quando o módulo está ligado (senão null).
  final NfceDoCupom? nfce;

  static const largura = 40;

  factory CupomDaVenda.fromJson(Map<String, dynamic> j) => CupomDaVenda(
    numero: j['numero'] as int,
    finalizadaEm: DateTime.parse(j['finalizadaEm'] as String).toLocal(),
    operador: j['operador'] as String,
    cliente: j['cliente'] as String?,
    loja: j['loja'] as String?,
    cnpj: j['cnpj'] as String?,
    itens: [for (final i in j['itens'] as List<dynamic>) ItemDoCupom.fromJson(i as Map<String, dynamic>)],
    subtotal: (j['subtotal'] as num).toDouble(),
    desconto: (j['desconto'] as num).toDouble(),
    total: (j['total'] as num).toDouble(),
    pagamentos: {
      for (final p in (j['pagamentos'] as List<dynamic>).cast<Map<String, dynamic>>())
        ?deApi(FormaDePagamento.values, p['forma']): (p['valor'] as num).toDouble(),
    },
    troco: (j['troco'] as num).toDouble(),
    nfce: j['nfce'] == null ? null : NfceDoCupom.fromJson(j['nfce'] as Map<String, dynamic>),
  );

  /// O texto pronto para imprimir.
  String texto() {
    final b = StringBuffer();
    void linha([String t = '']) => b.writeln(t.length > largura ? t.substring(0, largura) : t);
    void centro(String t) => linha(t.length >= largura ? t : '${' ' * ((largura - t.length) ~/ 2)}$t');
    void dois(String esquerda, String direita) {
      final espaco = largura - direita.length - 1;
      final e = esquerda.length > espaco ? esquerda.substring(0, espaco) : esquerda;
      linha('${e.padRight(espaco)} $direita');
    }

    final traco = '-' * largura;
    centro((loja == null || loja!.trim().isEmpty) ? 'GerentAll' : loja!.trim().toUpperCase());
    if (cnpj != null && cnpj!.trim().isNotEmpty) centro('CNPJ ${cnpj!.trim()}');
    centro('CUPOM NAO FISCAL');
    linha(traco);
    dois('Venda n $numero', _dataHora(finalizadaEm));
    linha('Operador: $operador');
    if (cliente != null) linha('Cliente: $cliente');
    linha(traco);
    var n = 0;
    for (final i in itens) {
      n++;
      linha('${n.toString().padLeft(3, '0')} ${i.nome}');
      dois('    ${quantidade3(i.quantidade)} ${i.unidade.api} x ${_valor(i.preco)}', _valor(i.bruto));
      if (i.desconto > 0) dois('    desconto no item', '-${_valor(i.desconto)}');
    }
    linha(traco);
    dois('Subtotal', _valor(subtotal));
    if (desconto > 0) dois('Descontos', '-${_valor(desconto)}');
    dois('TOTAL R\$', _valor(total));
    for (final f in FormaDePagamento.values) {
      if (pagamentos[f] case final v?) dois(f.rotulo, _valor(v));
    }
    if (troco > 0) dois('Troco', _valor(troco));
    linha(traco);
    centro('Obrigado pela preferencia!');
    centro('Sem valor fiscal');
    if (nfce case final n?) {
      // O cupom continua sem valor fiscal: só avisa em que pé está a nota da venda.
      for (final l in _quebrar(n.texto)) {
        centro(l);
      }
      if (n.protocolo != null) centro('Protocolo ${n.protocolo}');
    }
    return _semAcentos(b.toString());
  }

  /// Quebra o texto em linhas que cabem na largura do cupom, sem cortar palavra.
  static List<String> _quebrar(String texto) {
    final linhas = <String>[];
    var atual = '';
    for (final p in texto.split(RegExp(r'\s+')).where((p) => p.isNotEmpty)) {
      if (atual.isNotEmpty && atual.length + 1 + p.length > largura) {
        linhas.add(atual);
        atual = p;
      } else {
        atual = atual.isEmpty ? p : '$atual $p';
      }
    }
    if (atual.isNotEmpty) linhas.add(atual);
    return linhas;
  }

  static String _valor(double v) => dinheiro(v).replaceFirst('R\$', '').trim();

  static String _dois(int n) => n.toString().padLeft(2, '0');
  static String _dataHora(DateTime d) => '${_dois(d.day)}/${_dois(d.month)}/${d.year} ${horaCurta(d)}';

  // Impressora térmica barata não sabe UTF-8: sem acento, o cupom sai legível em qualquer uma.
  static String _semAcentos(String t) {
    const de = 'áàâãäéèêëíìîïóòôõöúùûüçÁÀÂÃÄÉÈÊËÍÌÎÏÓÒÔÕÖÚÙÛÜÇºª';
    const para = 'aaaaaeeeeiiiiooooouuuucAAAAAEEEEIIIIOOOOOUUUUCoa';
    final b = StringBuffer();
    for (final r in t.runes) {
      final c = String.fromCharCode(r);
      final i = de.indexOf(c);
      b.write(i < 0 ? c : para[i]);
    }
    return b.toString();
  }
}

/// "10%" ou "2,50": o desconto digitado (F7 ou Ctrl+D), em centavos, sobre [baseEmCentavos].
/// null se não for número, se zerar o valor ou se passar dele.
int? lerDescontoEmCentavos(String texto, int baseEmCentavos) {
  final t = texto.trim().replaceAll('R\$', '').trim();
  if (t.isEmpty) return null;
  final int centavos;
  if (t.endsWith('%')) {
    final pct = lerNumeroBr(t.substring(0, t.length - 1).trim());
    if (pct == null || pct <= 0 || pct >= 100) return null;
    centavos = descontoEmCentavos(baseEmCentavos, pct);
  } else {
    final v = lerNumeroBr(t);
    if (v == null) return null;
    centavos = emCentavos(v);
  }
  if (centavos <= 0 || centavos >= baseEmCentavos) return null;
  return centavos;
}
