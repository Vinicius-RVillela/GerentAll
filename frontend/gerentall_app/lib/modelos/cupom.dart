import 'pdv.dart';
import 'produto.dart';

/// O cupom (comprovante NÃO fiscal) de uma venda do caixa, em texto de largura
/// fixa: serve na impressora térmica de 40 colunas (80 mm) e na comum.
/// A NFC-e (cupom fiscal) ainda não é emitida: o cupom diz isso no rodapé.
class CupomDaVenda {
  CupomDaVenda({required this.venda, required List<ItemDoCaixa> itens, required this.operador, this.loja, this.cnpj})
      : itens = List.unmodifiable(itens.map(LinhaDoCupom.de));

  final VendaFinalizada venda;
  final List<LinhaDoCupom> itens;
  final String operador;
  final String? loja;
  final String? cnpj;

  static const largura = 40;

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
    dois('Venda n ${venda.numero}', _dataHora(venda.finalizadaEm));
    linha('Operador: $operador');
    if (venda.cliente != null) linha('Cliente: ${venda.cliente}');
    linha(traco);
    var n = 0;
    for (final i in itens) {
      n++;
      linha('${n.toString().padLeft(3, '0')} ${i.nome}');
      dois('    ${i.quantidade} x ${_valor(i.preco)}', _valor(i.bruto));
      if (i.desconto > 0) dois('    desconto no item', '-${_valor(i.desconto)}');
    }
    linha(traco);
    dois('Subtotal', _valor(venda.subtotal));
    if (venda.desconto > 0) dois('Descontos', '-${_valor(venda.desconto)}');
    dois('TOTAL R\$', _valor(venda.total));
    for (final f in FormaDePagamento.values) {
      if (venda.pagamentos[f] case final v?) dois(f.rotulo, _valor(v));
    }
    if (venda.troco > 0) dois('Troco', _valor(venda.troco));
    linha(traco);
    centro('Obrigado pela preferencia!');
    centro('Sem valor fiscal');
    return _semAcentos(b.toString());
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

/// Uma linha do cupom, copiada do carrinho na hora da venda.
class LinhaDoCupom {
  const LinhaDoCupom(this.nome, this.quantidade, this.preco, this.bruto, this.desconto);

  factory LinhaDoCupom.de(ItemDoCaixa i) => LinhaDoCupom(i.produto.nome, i.quantidadeComUnidade, i.produto.preco,
      deCentavos(i.brutoEmCentavos), deCentavos(i.descontoEmCentavos));

  final String nome;
  final String quantidade;
  final double preco;
  final double bruto;
  final double desconto;
}

/// "10%" ou "2,50": o desconto digitado no F7, em centavos, sobre o valor do item.
/// null se não for número, se zerar o item ou se passar dele.
int? lerDescontoEmCentavos(String texto, int brutoEmCentavos) {
  final t = texto.trim().replaceAll('R\$', '').trim();
  if (t.isEmpty) return null;
  final int centavos;
  if (t.endsWith('%')) {
    final pct = lerNumeroBr(t.substring(0, t.length - 1).trim());
    if (pct == null || pct <= 0 || pct >= 100) return null;
    centavos = descontoEmCentavos(brutoEmCentavos, pct);
  } else {
    final v = lerNumeroBr(t);
    if (v == null) return null;
    centavos = emCentavos(v);
  }
  if (centavos <= 0 || centavos >= brutoEmCentavos) return null;
  return centavos;
}
