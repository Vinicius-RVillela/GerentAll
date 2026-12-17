import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Onde o PDV guarda o token do terminal (RN-6.1) e as configurações que não
/// podem ficar soltas num arquivo qualquer. Atrás de uma interface para os
/// testes usarem a versão em memória.
abstract class ArmazenamentoDoTerminal {
  Future<String?> ler(String chave);
  Future<void> gravar(String chave, String valor);
  Future<void> apagar(String chave);
}

class ArmazenamentoEmMemoria implements ArmazenamentoDoTerminal {
  final Map<String, String> valores = {};

  @override
  Future<String?> ler(String chave) async => valores[chave];

  @override
  Future<void> gravar(String chave, String valor) async => valores[chave] = valor;

  @override
  Future<void> apagar(String chave) async => valores.remove(chave);
}

/// O armazenamento seguro do sistema: Secret Service (libsecret) no Linux e
/// Credential Manager no Windows.
class ArmazenamentoSeguro implements ArmazenamentoDoTerminal {
  ArmazenamentoSeguro([FlutterSecureStorage? armazenamento])
    : _a = armazenamento ?? const FlutterSecureStorage();

  final FlutterSecureStorage _a;

  @override
  Future<String?> ler(String chave) => _a.read(key: chave);

  @override
  Future<void> gravar(String chave, String valor) => _a.write(key: chave, value: valor);

  @override
  Future<void> apagar(String chave) => _a.delete(key: chave);
}

/// O que o PDV guarda neste computador.
class DadosDoTerminal {
  DadosDoTerminal(this._a);

  final ArmazenamentoDoTerminal _a;

  static const _token = 'pdv.token';
  static const _nome = 'pdv.nome';
  static const _caixa = 'pdv.caixa';
  static const _principal = 'pdv.urlPrincipal';
  static const _reserva = 'pdv.urlReserva';

  Future<String?> token() => _a.ler(_token);
  Future<String?> nome() => _a.ler(_nome);
  Future<int?> caixa() async => int.tryParse(await _a.ler(_caixa) ?? '');
  Future<String?> urlPrincipal() => _a.ler(_principal);
  Future<String?> urlReserva() => _a.ler(_reserva);

  Future<void> guardarTerminal({required String token, required String nome, required int caixa}) async {
    await _a.gravar(_token, token);
    await _a.gravar(_nome, nome);
    await _a.gravar(_caixa, '$caixa');
  }

  /// O terminal foi revogado: apaga o token e volta ao pareamento.
  Future<void> esquecerTerminal() async {
    await _a.apagar(_token);
    await _a.apagar(_nome);
    await _a.apagar(_caixa);
  }

  Future<void> guardarEnderecos({required String principal, String? reserva}) async {
    await _a.gravar(_principal, principal);
    if (reserva == null || reserva.trim().isEmpty) {
      await _a.apagar(_reserva);
    } else {
      await _a.gravar(_reserva, reserva.trim());
    }
  }
}
