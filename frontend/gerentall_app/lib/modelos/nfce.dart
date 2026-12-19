import 'fiscal.dart';

/// Onde a nota está. Só "Autorizada" e "Cancelada" têm protocolo da SEFAZ; hoje nenhuma nota é
/// autorizada, porque a transmissão ainda não existe nesta versão.
enum SituacaoDaNota implements ValorDaApi {
  pendente('Pendente', 'Pendente'),
  autorizada('Autorizada', 'Autorizada'),
  rejeitada('Rejeitada', 'Rejeitada'),
  cancelada('Cancelada', 'Cancelada'),
  contingencia('Contingencia', 'Em contingência');

  const SituacaoDaNota(this.api, this.rotulo);
  @override
  final String api;
  @override
  final String rotulo;
}

SituacaoDaNota _situacao(Object? v) => deApi(SituacaoDaNota.values, v) ?? SituacaoDaNota.pendente;

/// O certificado digital A1 da loja, como o servidor o enxerga (o caminho e a senha nunca saem de lá).
class CertificadoFiscal {
  const CertificadoFiscal({required this.configurado, this.validoAte, this.problema});

  final bool configurado;
  final DateTime? validoAte;
  final String? problema;

  factory CertificadoFiscal.fromJson(Map<String, dynamic> j) => CertificadoFiscal(
        configurado: j['configurado'] as bool,
        validoAte: j['validoAte'] == null ? null : DateTime.parse(j['validoAte'] as String).toLocal(),
        problema: j['problema'] as String?,
      );
}

/// Quem fala com a SEFAZ. Hoje: "Não configurado".
class TransmissorFiscal {
  const TransmissorFiscal({required this.nome, required this.configurado, this.motivo});

  final String nome;
  final bool configurado;
  final String? motivo;

  factory TransmissorFiscal.fromJson(Map<String, dynamic> j) => TransmissorFiscal(
        nome: j['nome'] as String,
        configurado: j['configurado'] as bool,
        motivo: j['motivo'] as String?,
      );
}

class ContagemDeNfce {
  const ContagemDeNfce({
    required this.pendentes,
    required this.autorizadas,
    required this.rejeitadas,
    required this.canceladas,
    required this.emContingencia,
  });

  final int pendentes;
  final int autorizadas;
  final int rejeitadas;
  final int canceladas;
  final int emContingencia;

  factory ContagemDeNfce.fromJson(Map<String, dynamic> j) => ContagemDeNfce(
        pendentes: j['pendentes'] as int,
        autorizadas: j['autorizadas'] as int,
        rejeitadas: j['rejeitadas'] as int,
        canceladas: j['canceladas'] as int,
        emContingencia: j['emContingencia'] as int,
      );
}

/// O painel: o que a empresa já tem pronto para a NFC-e e o que ainda falta.
class SituacaoDaNfce {
  const SituacaoDaNfce({
    required this.ambiente,
    required this.serie,
    required this.cscConfigurado,
    required this.pendenciasDaLoja,
    required this.produtosSemNcm,
    required this.certificado,
    required this.transmissor,
    required this.prontaParaEmitir,
    required this.documentos,
  });

  final AmbienteDaNfce ambiente;
  final int serie;
  final bool cscConfigurado;
  final List<String> pendenciasDaLoja;
  final int produtosSemNcm;
  final CertificadoFiscal certificado;
  final TransmissorFiscal transmissor;
  final bool prontaParaEmitir;
  final ContagemDeNfce documentos;

  factory SituacaoDaNfce.fromJson(Map<String, dynamic> j) => SituacaoDaNfce(
        ambiente: deApi(AmbienteDaNfce.values, j['ambiente']) ?? AmbienteDaNfce.homologacao,
        serie: j['serie'] as int,
        cscConfigurado: j['cscConfigurado'] as bool,
        pendenciasDaLoja: (j['pendenciasDaLoja'] as List<dynamic>).cast<String>(),
        produtosSemNcm: j['produtosSemNcm'] as int,
        certificado: CertificadoFiscal.fromJson(j['certificado'] as Map<String, dynamic>),
        transmissor: TransmissorFiscal.fromJson(j['transmissor'] as Map<String, dynamic>),
        prontaParaEmitir: j['prontaParaEmitir'] as bool,
        documentos: ContagemDeNfce.fromJson(j['documentos'] as Map<String, dynamic>),
      );
}

/// Uma nota da fila. O CPF do consumidor já vem mascarado (***.456.789-**).
class DocumentoFiscal {
  const DocumentoFiscal({
    required this.id,
    required this.numeroDaVenda,
    required this.situacao,
    this.ambiente,
    this.serie,
    this.numero,
    this.chave,
    this.protocolo,
    this.mensagem,
    this.cpf,
    required this.tentativas,
    required this.criadoEm,
    this.autorizadoEm,
  });

  final String id;
  final int numeroDaVenda;
  final SituacaoDaNota situacao;
  final AmbienteDaNfce? ambiente;
  final int? serie;
  final int? numero;
  final String? chave;
  final String? protocolo;
  final String? mensagem;
  final String? cpf;
  final int tentativas;
  final DateTime criadoEm;
  final DateTime? autorizadoEm;

  /// "1/12": série e número, só depois de a nota ser numerada (na hora de transmitir).
  String? get numeracao => numero == null ? null : '${serie ?? 1}/$numero';

  factory DocumentoFiscal.fromJson(Map<String, dynamic> j) => DocumentoFiscal(
        id: j['id'] as String,
        numeroDaVenda: j['numeroDaVenda'] as int,
        situacao: _situacao(j['situacao']),
        ambiente: deApi(AmbienteDaNfce.values, j['ambiente']),
        serie: j['serie'] as int?,
        numero: j['numero'] as int?,
        chave: j['chave'] as String?,
        protocolo: j['protocolo'] as String?,
        mensagem: j['mensagem'] as String?,
        cpf: j['cpf'] as String?,
        tentativas: j['tentativas'] as int,
        criadoEm: DateTime.parse(j['criadoEm'] as String).toLocal(),
        autorizadoEm: j['autorizadoEm'] == null ? null : DateTime.parse(j['autorizadoEm'] as String).toLocal(),
      );
}

class PaginaDeNfce {
  const PaginaDeNfce({required this.pagina, required this.tamanho, required this.total, required this.itens});

  final int pagina;
  final int tamanho;
  final int total;
  final List<DocumentoFiscal> itens;

  int get paginas => total == 0 ? 1 : (total + tamanho - 1) ~/ tamanho;

  factory PaginaDeNfce.fromJson(Map<String, dynamic> j) => PaginaDeNfce(
        pagina: j['pagina'] as int,
        tamanho: j['tamanho'] as int,
        total: j['total'] as int,
        itens: [for (final d in j['itens'] as List<dynamic>) DocumentoFiscal.fromJson(d as Map<String, dynamic>)],
      );
}

/// Um item como iria na nota, com os códigos fiscais já resolvidos.
class ItemDaNfce {
  const ItemDaNfce({
    required this.nome,
    this.ncm,
    this.cfop,
    this.situacaoIcms,
    this.situacaoPisCofins,
    required this.quantidade,
    required this.unidade,
    required this.valorUnitario,
    required this.desconto,
    required this.valor,
    required this.pendencias,
  });

  final String nome;
  final String? ncm;
  final String? cfop;
  final String? situacaoIcms;
  final String? situacaoPisCofins;
  final double quantidade;
  final String unidade;
  final double valorUnitario;
  final double desconto;
  final double valor;
  final List<String> pendencias;

  factory ItemDaNfce.fromJson(Map<String, dynamic> j) => ItemDaNfce(
        nome: j['nome'] as String,
        ncm: j['ncm'] as String?,
        cfop: j['cfop'] as String?,
        situacaoIcms: j['situacaoIcms'] as String?,
        situacaoPisCofins: j['situacaoPisCofins'] as String?,
        quantidade: (j['quantidade'] as num).toDouble(),
        unidade: j['unidade'] as String,
        valorUnitario: (j['valorUnitario'] as num).toDouble(),
        desconto: (j['desconto'] as num).toDouble(),
        valor: (j['valor'] as num).toDouble(),
        pendencias: (j['pendencias'] as List<dynamic>).cast<String>(),
      );
}

/// O que iria na nota de uma venda e o que falta no cadastro para ela poder sair.
class PreviaDaNfce {
  const PreviaDaNfce({
    required this.numeroDaVenda,
    required this.finalizadaEm,
    required this.total,
    required this.itens,
    required this.pendencias,
    required this.completa,
    this.documento,
  });

  final int numeroDaVenda;
  final DateTime finalizadaEm;
  final double total;
  final List<ItemDaNfce> itens;
  final List<String> pendencias;
  final bool completa;
  final DocumentoFiscal? documento;

  factory PreviaDaNfce.fromJson(Map<String, dynamic> j) => PreviaDaNfce(
        numeroDaVenda: j['numeroDaVenda'] as int,
        finalizadaEm: DateTime.parse(j['finalizadaEm'] as String).toLocal(),
        total: (j['total'] as num).toDouble(),
        itens: [for (final i in j['itens'] as List<dynamic>) ItemDaNfce.fromJson(i as Map<String, dynamic>)],
        pendencias: (j['pendencias'] as List<dynamic>).cast<String>(),
        completa: j['completa'] as bool,
        documento: j['documento'] == null ? null : DocumentoFiscal.fromJson(j['documento'] as Map<String, dynamic>),
      );
}

/// O que o cupom do caixa diz da nota da venda (sem CPF e sem a chave inteira).
class NfceDoCupom {
  const NfceDoCupom({required this.situacao, required this.texto, this.protocolo});

  final SituacaoDaNota situacao;
  final String texto;
  final String? protocolo;

  factory NfceDoCupom.fromJson(Map<String, dynamic> j) => NfceDoCupom(
        situacao: _situacao(j['situacao']),
        texto: j['texto'] as String,
        protocolo: j['protocolo'] as String?,
      );
}
