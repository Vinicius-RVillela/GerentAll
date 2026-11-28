import 'fiscal.dart';

/// Um fornecedor, do jeito que a API devolve (o FornecedorDto do C#).
class Fornecedor {
  const Fornecedor({
    required this.id,
    this.codigo = 0,
    this.tipo = TipoDeFornecedor.empresa,
    required this.documento,
    required this.documentoFormatado,
    required this.razaoSocial,
    this.nomeFantasia,
    this.telefone,
    this.email,
    required this.ativo,
    this.situacao,
    this.situacaoConsultadaEm,
    this.fiscal = const DadosFiscais(),
  });

  final String id;

  /// Código para as pessoas (1, 2, 3...). O id é do sistema.
  final int codigo;
  final TipoDeFornecedor tipo;

  /// CNPJ (empresa e MEI) ou CPF (pessoa física), sem pontuação.
  final String documento;
  final String documentoFormatado;
  final String razaoSocial;
  final String? nomeFantasia;
  final String? telefone;
  final String? email;
  final bool ativo;
  final SituacaoCadastral? situacao;
  final DateTime? situacaoConsultadaEm;
  final DadosFiscais fiscal;

  /// O nome para mostrar na tela: o fantasia, se houver; senão, a razão social.
  String get nomeExibicao => nomeFantasia ?? razaoSocial;

  /// A API usa camelCase no JSON: "razaoSocial", "documentoFormatado"...
  factory Fornecedor.fromJson(Map<String, dynamic> json) => Fornecedor(
    id: json['id'] as String,
    codigo: json['codigo'] as int? ?? 0,
    tipo:
        deApi(TipoDeFornecedor.values, json['tipo']) ??
        TipoDeFornecedor.empresa,
    documento: json['documento'] as String,
    documentoFormatado: json['documentoFormatado'] as String,
    razaoSocial: json['razaoSocial'] as String,
    nomeFantasia: json['nomeFantasia'] as String?,
    telefone: json['telefone'] as String?,
    email: json['email'] as String?,
    ativo: json['ativo'] as bool,
    situacao: deApi(SituacaoCadastral.values, json['situacao']),
    situacaoConsultadaEm: json['situacaoConsultadaEm'] == null
        ? null
        : DateTime.parse(json['situacaoConsultadaEm'] as String),
    fiscal: json['fiscal'] == null
        ? const DadosFiscais()
        : DadosFiscais.fromJson(json['fiscal'] as Map<String, dynamic>),
  );
}
