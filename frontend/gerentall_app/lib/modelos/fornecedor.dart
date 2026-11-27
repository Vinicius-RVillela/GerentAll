/// Um fornecedor, do jeito que a API devolve (o FornecedorDto do C#).
class Fornecedor {
  const Fornecedor({
    required this.id,
    required this.cnpj,
    required this.cnpjFormatado,
    required this.razaoSocial,
    this.nomeFantasia,
    this.telefone,
    this.email,
    required this.ativo,
  });

  final String id;
  final String cnpj;
  final String cnpjFormatado;
  final String razaoSocial;
  final String? nomeFantasia;
  final String? telefone;
  final String? email;
  final bool ativo;

  /// O nome para mostrar na tela: o fantasia, se houver; senão, a razão social.
  String get nomeExibicao => nomeFantasia ?? razaoSocial;

  /// A API usa camelCase no JSON: "razaoSocial", "cnpjFormatado"...
  factory Fornecedor.fromJson(Map<String, dynamic> json) => Fornecedor(
        id: json['id'] as String,
        cnpj: json['cnpj'] as String,
        cnpjFormatado: json['cnpjFormatado'] as String,
        razaoSocial: json['razaoSocial'] as String,
        nomeFantasia: json['nomeFantasia'] as String?,
        telefone: json['telefone'] as String?,
        email: json['email'] as String?,
        ativo: json['ativo'] as bool,
      );
}
