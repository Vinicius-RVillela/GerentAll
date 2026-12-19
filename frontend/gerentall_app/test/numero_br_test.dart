import 'package:flutter_test/flutter_test.dart';
import 'package:gerentall_app/modelos/produto.dart';

void main() {
  test('numeroBr: dinheiro fixo mantém os centavos, preço com 4 casas nunca fica abaixo de 2', () {
    expect(numeroBr(150), '150');
    expect(numeroBr(150, fixo: true), '150,00');
    expect(numeroBr(6.5, casas: 4), '6,5');
    expect(numeroBr(6.5, casas: 4, casasMinimas: 2), '6,50');
    expect(numeroBr(6.1234, casas: 4, casasMinimas: 2), '6,1234');
    expect(numeroBr(7, casas: 4, casasMinimas: 2), '7,00');
  });
}
