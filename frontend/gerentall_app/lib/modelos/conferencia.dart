import 'nota.dart';

/// A conferência de uma nota que chegou: quanto de cada item foi contado
/// na mão, em unidades da loja (as mesmas de "quantidade na loja").
///
/// Só existe no celular, enquanto a pessoa confere. A entrada no estoque
/// continua sendo a da nota (POST /api/notas/{id}/receber); a conferência
/// serve para ver a diferença antes de aceitar a mercadoria.
class ConferenciaDaNota {
  ConferenciaDaNota(this.nota) : itens = nota.itens ?? const [];

  final Nota nota;
  final List<ItemDaNota> itens;
  final Map<int, double> _contado = {};

  double contado(ItemDaNota item) => _contado[item.numeroItem] ?? 0;

  /// Positivo: sobrou; negativo: faltou; zero: bateu.
  double diferenca(ItemDaNota item) => contado(item) - item.quantidadeNaLoja;

  bool bateu(ItemDaNota item) => diferenca(item).abs() < 0.0005;

  void somar(ItemDaNota item, double quantidade) => definir(item, contado(item) + quantidade);

  void definir(ItemDaNota item, double quantidade) => _contado[item.numeroItem] = quantidade < 0 ? 0 : quantidade;

  bool get comecou => _contado.values.any((q) => q > 0);
  int get itensQueBateram => itens.where(bateu).length;
  List<ItemDaNota> get divergentes => itens.where((i) => !bateu(i)).toList();

  /// O item pelo código impresso na caixa (o cEAN da nota). Na nota em
  /// caixas, cada leitura vale uma caixa inteira ([ItemDaNota.fator]).
  ItemDaNota? pelaCaixa(String codigo) =>
      _primeiroQueFalta(itens.where((i) => i.gtin != null && mesmoCodigo(i.gtin!, codigo)));

  /// O item pelo produto do cadastro (achado pelo EAN da unidade).
  ItemDaNota? peloProduto(String produtoId) => _primeiroQueFalta(itens.where((i) => i.produtoId == produtoId));

  // O mesmo produto pode vir em duas linhas (lotes diferentes): conta na
  // primeira que ainda não completou, para não sobrar numa e faltar na outra.
  ItemDaNota? _primeiroQueFalta(Iterable<ItemDaNota> candidatos) {
    final lista = candidatos.toList();
    if (lista.isEmpty) return null;
    return lista.firstWhere((i) => diferenca(i) < 0, orElse: () => lista.first);
  }
}

/// O leitor devolve o UPC-A com 12 dígitos e a nota pode trazer o mesmo
/// código com 13 ou 14 (zeros à esquerda): compara sem eles.
bool mesmoCodigo(String a, String b) {
  String limpo(String s) => s.trim().replaceFirst(RegExp(r'^0+'), '');
  return limpo(a) == limpo(b);
}
