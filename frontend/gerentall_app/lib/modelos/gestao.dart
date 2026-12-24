import 'fiscal.dart';

/// Leitura dos textos que a API manda nas telas de gestão da 2.0.
///
/// Horas vêm em UTC; sem o "Z" no fim contam como UTC do mesmo jeito (o banco
/// guarda UTC), para a hora na tela não andar conforme o jeito que veio.
DateTime _hora(Object? v) {
  final t = v as String;
  final comFuso = t.endsWith('Z') || RegExp(r'[+-]\d\d:\d\d$').hasMatch(t);
  return DateTime.parse(comFuso ? t : '${t}Z').toLocal();
}

DateTime? _horaOuNula(Object? v) => v == null ? null : _hora(v);

/// Datas puras ("2026-12-17") ficam como dia, sem fuso.
DateTime _dia(Object? v) => DateTime.parse(v as String);

double _n(Object? v) => (v as num).toDouble();

// ------------------------------------------------------------------ ramo e módulos

/// Os ramos que o GerentAll conhece (a API manda o nome do ramo pelo id).
enum RamoDoNegocio implements ValorDaApi {
  mercado('Mercado', 'Mercado'),
  varejo('Varejo', 'Varejo'),
  materialDeConstrucao('MaterialDeConstrucao', 'Material de construção'),
  farmacia('Farmacia', 'Farmácia'),
  restaurante('Restaurante', 'Restaurante'),
  servicos('Servicos', 'Serviços'),
  distribuidora('Distribuidora', 'Distribuidora'),
  outro('Outro', 'Outro');

  const RamoDoNegocio(this.api, this.rotulo);
  @override
  final String api;
  @override
  final String rotulo;
}

/// Um módulo da empresa. [impedimento] é o motivo de não poder desligar
/// (ex.: há caixa aberto); vem escrito pela API.
class ModuloDaEmpresa {
  const ModuloDaEmpresa({
    required this.codigo,
    required this.nome,
    required this.descricao,
    required this.ativo,
    required this.ligadoNoRamo,
    this.impedimento,
  });

  final String codigo;
  final String nome;
  final String descricao;
  final bool ativo;

  /// O ramo atual liga este módulo por padrão.
  final bool ligadoNoRamo;
  final String? impedimento;

  factory ModuloDaEmpresa.fromJson(Map<String, dynamic> j) => ModuloDaEmpresa(
        codigo: j['codigo'] as String,
        nome: j['nome'] as String,
        descricao: j['descricao'] as String? ?? '',
        ativo: j['ativo'] as bool,
        ligadoNoRamo: j['ligadoNoRamo'] as bool? ?? false,
        impedimento: j['impedimento'] as String?,
      );
}

class ModulosDaEmpresa {
  const ModulosDaEmpresa({required this.ramo, required this.nomeDoRamo, required this.modulos});

  final RamoDoNegocio? ramo;
  final String nomeDoRamo;
  final List<ModuloDaEmpresa> modulos;

  /// Se o módulo está ligado. Módulo que a API não listou conta como desligado.
  bool ligado(String codigo) => modulos.any((m) => m.codigo == codigo && m.ativo);

  factory ModulosDaEmpresa.fromJson(Map<String, dynamic> j) => ModulosDaEmpresa(
        ramo: deApi(RamoDoNegocio.values, j['ramo']),
        nomeDoRamo: j['nomeDoRamo'] as String? ?? '',
        modulos: (j['modulos'] as List<dynamic>)
            .map((m) => ModuloDaEmpresa.fromJson(m as Map<String, dynamic>))
            .toList(),
      );
}

/// O que trocar de ramo mudaria nos módulos, se os padrões forem aplicados.
class PreviaDoRamo {
  const PreviaDoRamo({required this.nomeDoRamo, required this.ligar, required this.desligar});

  final String nomeDoRamo;
  final List<ModuloDaEmpresa> ligar;
  final List<ModuloDaEmpresa> desligar;

  factory PreviaDoRamo.fromJson(Map<String, dynamic> j) => PreviaDoRamo(
        nomeDoRamo: j['nomeDoRamo'] as String? ?? '',
        ligar: (j['ligar'] as List<dynamic>).map((m) => ModuloDaEmpresa.fromJson(m as Map<String, dynamic>)).toList(),
        desligar:
            (j['desligar'] as List<dynamic>).map((m) => ModuloDaEmpresa.fromJson(m as Map<String, dynamic>)).toList(),
      );
}

// ------------------------------------------------------------------ unidades

/// Uma linha do cadastro de unidades. A sigla e o id não mudam depois de criados.
class UnidadeCadastrada {
  const UnidadeCadastrada({
    required this.id,
    required this.sigla,
    required this.nome,
    required this.casasDecimais,
    required this.ativa,
    required this.doSistema,
    required this.produtosUsando,
  });

  final int id;
  final String sigla;
  final String nome;
  final int casasDecimais;
  final bool ativa;
  final bool doSistema;
  final int produtosUsando;

  factory UnidadeCadastrada.fromJson(Map<String, dynamic> j) => UnidadeCadastrada(
        id: j['id'] as int,
        sigla: j['sigla'] as String,
        nome: j['nome'] as String,
        casasDecimais: j['casasDecimais'] as int,
        ativa: j['ativa'] as bool,
        doSistema: j['doSistema'] as bool,
        produtosUsando: j['produtosUsando'] as int? ?? 0,
      );
}

// ------------------------------------------------------------------ terminais

class TerminalDoPdv {
  const TerminalDoPdv({
    required this.id,
    required this.nome,
    required this.caixaId,
    required this.situacao,
    required this.criadoEm,
    this.codigoExpiraEm,
    this.pareadoEm,
    this.revogadoEm,
    this.caixa,
  });

  final String id;
  final String nome;
  final int caixaId;

  /// O nome do caixa (Caixa 1, Balcão...).
  final String? caixa;

  /// "Ativo", "Aguardando pareamento", "Código vencido" ou "Revogado".
  final String situacao;
  final DateTime criadoEm;
  final DateTime? codigoExpiraEm;
  final DateTime? pareadoEm;
  final DateTime? revogadoEm;

  bool get ativo => situacao == 'Ativo';
  bool get revogado => revogadoEm != null || situacao == 'Revogado';

  factory TerminalDoPdv.fromJson(Map<String, dynamic> j) => TerminalDoPdv(
        id: j['id'] as String,
        nome: j['nome'] as String,
        caixaId: j['caixaId'] as int,
        situacao: j['situacao'] as String,
        criadoEm: _hora(j['criadoEm']),
        codigoExpiraEm: _horaOuNula(j['codigoExpiraEm']),
        pareadoEm: _horaOuNula(j['pareadoEm']),
        revogadoEm: _horaOuNula(j['revogadoEm']),
        caixa: j['caixa'] as String?,
      );
}

/// O código de 6 números, que só aparece na resposta que o criou.
class CodigoDePareamento {
  const CodigoDePareamento({required this.terminalId, required this.nome, required this.codigo, required this.expiraEm});

  final String terminalId;
  final String nome;
  final String codigo;
  final DateTime expiraEm;

  factory CodigoDePareamento.fromJson(Map<String, dynamic> j) => CodigoDePareamento(
        terminalId: j['terminalId'] as String,
        nome: j['nome'] as String,
        codigo: j['codigo'] as String,
        expiraEm: _hora(j['expiraEm']),
      );
}

// ------------------------------------------------------------------ auditoria

class LinhaDaAuditoria {
  const LinhaDaAuditoria({
    required this.id,
    required this.quando,
    this.usuarioId,
    this.usuario,
    required this.origem,
    required this.grupo,
    required this.acao,
    required this.descricao,
    required this.entidade,
    this.referente,
    this.antes,
    this.depois,
    this.ip,
  });

  final int id;
  final DateTime quando;
  final String? usuarioId;
  final String? usuario;
  final String origem;
  final String grupo;
  final String acao;
  final String descricao;
  final String entidade;
  final String? referente;
  final String? antes;
  final String? depois;
  final String? ip;

  factory LinhaDaAuditoria.fromJson(Map<String, dynamic> j) => LinhaDaAuditoria(
        id: j['id'] as int,
        quando: _hora(j['quando']),
        usuarioId: j['usuarioId'] as String?,
        usuario: j['usuario'] as String?,
        origem: j['origem'] as String? ?? '',
        grupo: j['grupo'] as String? ?? '',
        acao: j['acao'] as String? ?? '',
        descricao: j['descricao'] as String? ?? '',
        entidade: j['entidade'] as String? ?? '',
        referente: j['referente'] as String?,
        antes: j['antes'] as String?,
        depois: j['depois'] as String?,
        ip: j['ip'] as String?,
      );
}

class PaginaDaAuditoria {
  const PaginaDaAuditoria({required this.pagina, required this.tamanho, required this.total, required this.itens});

  final int pagina;
  final int tamanho;
  final int total;
  final List<LinhaDaAuditoria> itens;

  int get paginas => total == 0 ? 1 : (total + tamanho - 1) ~/ tamanho;

  factory PaginaDaAuditoria.fromJson(Map<String, dynamic> j) => PaginaDaAuditoria(
        pagina: j['pagina'] as int,
        tamanho: j['tamanho'] as int,
        total: j['total'] as int,
        itens: (j['itens'] as List<dynamic>).map((l) => LinhaDaAuditoria.fromJson(l as Map<String, dynamic>)).toList(),
      );
}

/// A conferência da cadeia de hash (RN-5.2).
class ConferenciaDaAuditoria {
  const ConferenciaDaAuditoria({
    required this.em,
    required this.conferidas,
    required this.integra,
    this.primeiraLinhaComProblema,
    this.quando,
    this.problema,
  });

  final DateTime em;
  final int conferidas;
  final bool integra;
  final int? primeiraLinhaComProblema;
  final DateTime? quando;
  final String? problema;

  factory ConferenciaDaAuditoria.fromJson(Map<String, dynamic> j) => ConferenciaDaAuditoria(
        em: _hora(j['em']),
        conferidas: j['conferidas'] as int,
        integra: j['integra'] as bool,
        primeiraLinhaComProblema: j['primeiraLinhaComProblema'] as int?,
        quando: _horaOuNula(j['quando']),
        problema: j['problema'] as String?,
      );
}

/// Os grupos do filtro da auditoria (o texto da API, o que aparece na tela).
const gruposDaAuditoria = <String, String>{
  'PRODUTOS': 'Produtos',
  'ESTOQUE': 'Estoque',
  'CAIXA': 'Caixa',
  'DESCONTOS': 'Descontos',
  'PESSOAS': 'Pessoas',
  'SISTEMA': 'Sistema',
};

// ------------------------------------------------------------------ resultado (DRE)

class DespesaDoPeriodo {
  const DespesaDoPeriodo({required this.descricao, required this.valor});

  final String descricao;
  final double valor;

  factory DespesaDoPeriodo.fromJson(Map<String, dynamic> j) =>
      DespesaDoPeriodo(descricao: j['descricao'] as String, valor: _n(j['valor']));
}

class TaxaDaForma {
  const TaxaDaForma({required this.forma, required this.recebido, required this.taxaPercentual, required this.taxa});

  final String forma;
  final double recebido;
  final double taxaPercentual;
  final double taxa;

  factory TaxaDaForma.fromJson(Map<String, dynamic> j) => TaxaDaForma(
        forma: j['forma'] as String,
        recebido: _n(j['recebido']),
        taxaPercentual: _n(j['taxaPercentual']),
        taxa: _n(j['taxa']),
      );
}

/// O resultado do período (DRE gerencial, por competência).
class ResultadoDoPeriodo {
  const ResultadoDoPeriodo({
    required this.de,
    required this.ate,
    required this.vendas,
    required this.receitaBruta,
    required this.descontos,
    required this.devolucoes,
    required this.receitaLiquida,
    required this.custoDasMercadorias,
    required this.lucroBruto,
    this.margemBrutaPercentual,
    required this.despesas,
    required this.totalDeDespesas,
    required this.taxas,
    required this.totalDeTaxas,
    required this.resultado,
    required this.itensComCustoDoCadastro,
    required this.avisos,
    this.encargosDoFiado = 0,
    this.vendidoNoFiado = 0,
    this.recebidoDoFiado = 0,
  });

  final DateTime de;
  final DateTime ate;
  final int vendas;
  final double receitaBruta;
  final double descontos;
  final double devolucoes;
  final double receitaLiquida;
  final double custoDasMercadorias;
  final double lucroBruto;
  final double? margemBrutaPercentual;
  final List<DespesaDoPeriodo> despesas;
  final double totalDeDespesas;
  final List<TaxaDaForma> taxas;
  final double totalDeTaxas;
  final double resultado;

  /// RN-4.1: itens que usaram o custo do cadastro porque o lote não tinha o dele.
  final int itensComCustoDoCadastro;
  final List<String> avisos;

  /// Multa e juros do fiado recebidos: entram no resultado.
  final double encargosDoFiado;

  /// Só informação: a venda no fiado já está na receita.
  final double vendidoNoFiado;
  final double recebidoDoFiado;

  factory ResultadoDoPeriodo.fromJson(Map<String, dynamic> j) => ResultadoDoPeriodo(
        de: _dia(j['de']),
        ate: _dia(j['ate']),
        vendas: j['vendas'] as int,
        receitaBruta: _n(j['receitaBruta']),
        descontos: _n(j['descontos']),
        devolucoes: _n(j['devolucoes']),
        receitaLiquida: _n(j['receitaLiquida']),
        custoDasMercadorias: _n(j['custoDasMercadorias']),
        lucroBruto: _n(j['lucroBruto']),
        margemBrutaPercentual: (j['margemBrutaPercentual'] as num?)?.toDouble(),
        despesas: (j['despesas'] as List<dynamic>)
            .map((d) => DespesaDoPeriodo.fromJson(d as Map<String, dynamic>))
            .toList(),
        totalDeDespesas: _n(j['totalDeDespesas']),
        taxas: (j['taxas'] as List<dynamic>).map((t) => TaxaDaForma.fromJson(t as Map<String, dynamic>)).toList(),
        totalDeTaxas: _n(j['totalDeTaxas']),
        resultado: _n(j['resultado']),
        itensComCustoDoCadastro: j['itensComCustoDoCadastro'] as int? ?? 0,
        avisos: (j['avisos'] as List<dynamic>? ?? const []).cast<String>(),
        encargosDoFiado: _n(j['encargosDoFiado'] ?? 0),
        vendidoNoFiado: _n(j['vendidoNoFiado'] ?? 0),
        recebidoDoFiado: _n(j['recebidoDoFiado'] ?? 0),
      );
}

// ------------------------------------------------------------------ fluxo de caixa

class LancamentoDoFluxo {
  const LancamentoDoFluxo({required this.dia, required this.tipo, required this.descricao, required this.valor});

  final DateTime dia;
  final String tipo;
  final String descricao;
  final double valor;

  factory LancamentoDoFluxo.fromJson(Map<String, dynamic> j) => LancamentoDoFluxo(
        dia: _dia(j['dia']),
        tipo: j['tipo'] as String,
        descricao: j['descricao'] as String,
        valor: _n(j['valor']),
      );
}

class DiaDoFluxo {
  const DiaDoFluxo({
    required this.dia,
    required this.entradas,
    required this.saidas,
    required this.saldo,
    required this.negativo,
    this.causa,
  });

  final DateTime dia;
  final double entradas;
  final double saidas;
  final double saldo;
  final bool negativo;

  /// Com o saldo negativo: a maior saída do dia, a conta que abre o buraco (RN-4.4).
  final String? causa;

  factory DiaDoFluxo.fromJson(Map<String, dynamic> j) => DiaDoFluxo(
        dia: _dia(j['dia']),
        entradas: _n(j['entradas']),
        saidas: _n(j['saidas']),
        saldo: _n(j['saldo']),
        negativo: j['negativo'] as bool? ?? false,
        causa: j['causa'] as String?,
      );
}

class FluxoRealizado {
  const FluxoRealizado({
    required this.de,
    required this.ate,
    required this.entradas,
    required this.saidas,
    required this.saldo,
    required this.dias,
  });

  final DateTime de;
  final DateTime ate;
  final double entradas;
  final double saidas;
  final double saldo;
  final List<DiaDoFluxo> dias;

  factory FluxoRealizado.fromJson(Map<String, dynamic> j) => FluxoRealizado(
        de: _dia(j['de']),
        ate: _dia(j['ate']),
        entradas: _n(j['entradas']),
        saidas: _n(j['saidas']),
        saldo: _n(j['saldo']),
        dias: (j['dias'] as List<dynamic>).map((d) => DiaDoFluxo.fromJson(d as Map<String, dynamic>)).toList(),
      );
}

class FluxoProjetado {
  const FluxoProjetado({
    required this.de,
    required this.ate,
    required this.saldoInicial,
    required this.entradas,
    required this.saidas,
    required this.saldoFinal,
    required this.atrasadas,
    required this.dias,
    required this.lancamentos,
    this.primeiroDiaNegativo,
  });

  final DateTime de;
  final DateTime ate;
  final double saldoInicial;
  final double entradas;
  final double saidas;
  final double saldoFinal;

  /// RN-4.3: venceram e não foram pagas; entram no primeiro dia como saída atrasada.
  final List<LancamentoDoFluxo> atrasadas;
  final List<DiaDoFluxo> dias;
  final List<LancamentoDoFluxo> lancamentos;
  final DateTime? primeiroDiaNegativo;

  factory FluxoProjetado.fromJson(Map<String, dynamic> j) => FluxoProjetado(
        de: _dia(j['de']),
        ate: _dia(j['ate']),
        saldoInicial: _n(j['saldoInicial']),
        entradas: _n(j['entradas']),
        saidas: _n(j['saidas']),
        saldoFinal: _n(j['saldoFinal']),
        atrasadas: (j['atrasadas'] as List<dynamic>)
            .map((l) => LancamentoDoFluxo.fromJson(l as Map<String, dynamic>))
            .toList(),
        dias: (j['dias'] as List<dynamic>).map((d) => DiaDoFluxo.fromJson(d as Map<String, dynamic>)).toList(),
        lancamentos: (j['lancamentos'] as List<dynamic>)
            .map((l) => LancamentoDoFluxo.fromJson(l as Map<String, dynamic>))
            .toList(),
        primeiroDiaNegativo: j['primeiroDiaNegativo'] == null ? null : _dia(j['primeiroDiaNegativo']),
      );
}

class FluxoDeCaixa {
  const FluxoDeCaixa({required this.realizado, required this.projetado});

  final FluxoRealizado realizado;
  final FluxoProjetado projetado;

  factory FluxoDeCaixa.fromJson(Map<String, dynamic> j) => FluxoDeCaixa(
        realizado: FluxoRealizado.fromJson(j['realizado'] as Map<String, dynamic>),
        projetado: FluxoProjetado.fromJson(j['projetado'] as Map<String, dynamic>),
      );
}

// ------------------------------------------------------------------ operadores e fechamentos

class AutorizacaoDoPeriodo {
  const AutorizacaoDoPeriodo({required this.gerente, required this.quantidade, required this.valor});

  final String gerente;
  final int quantidade;
  final double valor;

  factory AutorizacaoDoPeriodo.fromJson(Map<String, dynamic> j) => AutorizacaoDoPeriodo(
        gerente: j['gerente'] as String,
        quantidade: j['quantidade'] as int,
        valor: _n(j['valor']),
      );
}

class TurnoDoOperador {
  const TurnoDoOperador({
    required this.id,
    required this.caixa,
    required this.abertaEm,
    this.fechadaEm,
    this.esperado,
    this.contado,
    this.diferenca,
    required this.acimaDaTolerancia,
    this.justificativa,
  });

  final String id;
  final String caixa;
  final DateTime abertaEm;
  final DateTime? fechadaEm;
  final double? esperado;
  final double? contado;
  final double? diferenca;
  final bool acimaDaTolerancia;
  final String? justificativa;

  factory TurnoDoOperador.fromJson(Map<String, dynamic> j) => TurnoDoOperador(
        id: j['id'] as String,
        caixa: j['caixa'] as String? ?? '',
        abertaEm: _hora(j['abertaEm']),
        fechadaEm: _horaOuNula(j['fechadaEm']),
        esperado: (j['esperado'] as num?)?.toDouble(),
        contado: (j['contado'] as num?)?.toDouble(),
        diferenca: (j['diferenca'] as num?)?.toDouble(),
        acimaDaTolerancia: j['acimaDaTolerancia'] as bool? ?? false,
        justificativa: j['justificativa'] as String?,
      );
}

class RelatorioDoOperador {
  const RelatorioDoOperador({
    required this.operador,
    required this.sessoes,
    required this.vendas,
    required this.total,
    required this.ticketMedio,
    required this.itensPorVenda,
    required this.porForma,
    required this.descontos,
    required this.autorizacoes,
    required this.sangrias,
    required this.totalSangrias,
    required this.suprimentos,
    required this.totalSuprimentos,
    required this.diferenca,
    required this.sessoesAcimaDaTolerancia,
    required this.turnos,
  });

  final String operador;
  final int sessoes;
  final int vendas;
  final double total;
  final double ticketMedio;
  final double itensPorVenda;
  final Map<String, double> porForma;

  /// Nos itens + do cliente + na venda.
  final double descontos;
  final List<AutorizacaoDoPeriodo> autorizacoes;
  final int sangrias;
  final double totalSangrias;
  final int suprimentos;
  final double totalSuprimentos;

  /// Contado − esperado, somado nos turnos fechados (negativo é falta).
  final double diferenca;
  final int sessoesAcimaDaTolerancia;
  final List<TurnoDoOperador> turnos;

  factory RelatorioDoOperador.fromJson(Map<String, dynamic> j) => RelatorioDoOperador(
        operador: j['operador'] as String,
        sessoes: j['sessoes'] as int,
        vendas: j['vendas'] as int,
        total: _n(j['total']),
        ticketMedio: _n(j['ticketMedio']),
        itensPorVenda: _n(j['itensPorVenda']),
        porForma: {
          for (final f in (j['porForma'] as List<dynamic>? ?? const []))
            (f as Map<String, dynamic>)['forma'] as String: _n(f['valor']),
        },
        descontos: _n(j['descontosNosItens']) + _n(j['descontosDoCliente']) + _n(j['descontosNaVenda']),
        autorizacoes: (j['autorizacoes'] as List<dynamic>? ?? const [])
            .map((a) => AutorizacaoDoPeriodo.fromJson(a as Map<String, dynamic>))
            .toList(),
        sangrias: j['sangrias'] as int,
        totalSangrias: _n(j['totalSangrias']),
        suprimentos: j['suprimentos'] as int,
        totalSuprimentos: _n(j['totalSuprimentos']),
        diferenca: _n(j['diferenca']),
        sessoesAcimaDaTolerancia: j['sessoesAcimaDaTolerancia'] as int,
        turnos: (j['turnos'] as List<dynamic>? ?? const [])
            .map((t) => TurnoDoOperador.fromJson(t as Map<String, dynamic>))
            .toList(),
      );
}

enum PeriodoDoRelatorio implements ValorDaApi {
  dia('Dia', 'Dia'),
  semana('Semana', 'Semana'),
  mes('Mes', 'Mês');

  const PeriodoDoRelatorio(this.api, this.rotulo);
  @override
  final String api;
  @override
  final String rotulo;
}

class RelatorioDosOperadores {
  const RelatorioDosOperadores({
    required this.de,
    required this.ate,
    required this.tolerancia,
    required this.operadores,
  });

  final DateTime de;
  final DateTime ate;
  final double tolerancia;
  final List<RelatorioDoOperador> operadores;

  factory RelatorioDosOperadores.fromJson(Map<String, dynamic> j) => RelatorioDosOperadores(
        de: _dia(j['de']),
        ate: _dia(j['ate']),
        tolerancia: _n(j['tolerancia']),
        operadores: (j['operadores'] as List<dynamic>)
            .map((o) => RelatorioDoOperador.fromJson(o as Map<String, dynamic>))
            .toList(),
      );
}

/// Um caixa fechado na lista de Fechamentos.
class FechamentoDaLista {
  const FechamentoDaLista({
    required this.sessaoId,
    required this.caixa,
    required this.operador,
    required this.abertaEm,
    required this.fechadaEm,
    required this.diferenca,
    required this.acimaDaTolerancia,
    required this.temFotografia,
  });

  final String sessaoId;
  final String caixa;
  final String operador;
  final DateTime abertaEm;
  final DateTime fechadaEm;
  final double diferenca;
  final bool acimaDaTolerancia;

  /// Sem fotografia (fechado antes da 2.0) não há como reimprimir.
  final bool temFotografia;

  factory FechamentoDaLista.fromJson(Map<String, dynamic> j) => FechamentoDaLista(
        sessaoId: j['sessaoId'] as String,
        caixa: j['caixa'] as String? ?? '',
        operador: j['operador'] as String? ?? '',
        abertaEm: _hora(j['abertaEm']),
        fechadaEm: _hora(j['fechadaEm']),
        diferenca: _n(j['diferenca']),
        acimaDaTolerancia: j['acimaDaTolerancia'] as bool? ?? false,
        temFotografia: j['temFotografia'] as bool? ?? false,
      );
}

// ------------------------------------------------------------------ contingência

/// O que esta API diz sobre a contingência (na principal: nunca ativa).
class SituacaoDaContingencia {
  const SituacaoDaContingencia({required this.bancoProprio, required this.ativa, this.iniciadaEm});

  final bool bancoProprio;
  final bool ativa;
  final DateTime? iniciadaEm;

  factory SituacaoDaContingencia.fromJson(Map<String, dynamic> j) => SituacaoDaContingencia(
        bancoProprio: j['bancoProprio'] as bool? ?? false,
        ativa: j['ativa'] as bool? ?? false,
        iniciadaEm: _horaOuNula(j['iniciadaEm']),
      );
}

/// O que a conferência fez com o pacote da reserva.
class ResultadoDaConferencia {
  const ResultadoDaConferencia({
    required this.vendasNoPacote,
    required this.vendasImportadas,
    required this.vendasJaExistiam,
    required this.vendasRecusadas,
    required this.sangriasImportadas,
    required this.suprimentosImportados,
    required this.turnosFechados,
    required this.pendencias,
    required this.pendenciasCriticas,
    this.backupAntes,
  });

  final int vendasNoPacote;
  final int vendasImportadas;
  final int vendasJaExistiam;
  final int vendasRecusadas;
  final int sangriasImportadas;
  final int suprimentosImportados;
  final int turnosFechados;
  final int pendencias;
  final int pendenciasCriticas;
  final String? backupAntes;

  factory ResultadoDaConferencia.fromJson(Map<String, dynamic> j) => ResultadoDaConferencia(
        vendasNoPacote: j['vendasNoPacote'] as int,
        vendasImportadas: j['vendasImportadas'] as int,
        vendasJaExistiam: j['vendasJaExistiam'] as int,
        vendasRecusadas: j['vendasRecusadas'] as int,
        sangriasImportadas: j['sangriasImportadas'] as int,
        suprimentosImportados: j['suprimentosImportados'] as int,
        turnosFechados: j['turnosFechados'] as int,
        pendencias: j['pendencias'] as int,
        pendenciasCriticas: j['pendenciasCriticas'] as int,
        backupAntes: j['backupAntes'] as String?,
      );
}

class PendenciaDaConferencia {
  const PendenciaDaConferencia({
    required this.id,
    required this.criadaEm,
    required this.tipo,
    required this.gravidade,
    this.numero,
    required this.descricao,
    this.detalhes,
    this.resolvidaEm,
    this.resolvidaPor,
    this.observacao,
  });

  final int id;
  final DateTime criadaEm;
  final String tipo;
  final String gravidade;
  final int? numero;
  final String descricao;
  final String? detalhes;
  final DateTime? resolvidaEm;
  final String? resolvidaPor;
  final String? observacao;

  bool get resolvida => resolvidaEm != null;
  bool get critica => gravidade.toUpperCase() == 'CRITICA' || gravidade.toUpperCase() == 'CRÍTICA';

  factory PendenciaDaConferencia.fromJson(Map<String, dynamic> j) => PendenciaDaConferencia(
        id: j['id'] as int,
        criadaEm: _hora(j['criadaEm']),
        tipo: j['tipo'] as String,
        gravidade: j['gravidade'] as String,
        numero: j['numero'] as int?,
        descricao: j['descricao'] as String,
        detalhes: j['detalhes'] as String?,
        resolvidaEm: _horaOuNula(j['resolvidaEm']),
        resolvidaPor: j['resolvidaPor'] as String?,
        observacao: j['observacao'] as String?,
      );
}

/// O texto de cada tipo de pendência (a API manda o código).
const tiposDePendencia = <String, String>{
  'ESTOQUE': 'Estoque insuficiente',
  'PRECO': 'Preço diferente',
  'CHAVE_CONFLITANTE': 'Chave repetida com outra venda',
  'NAO_IMPORTADA': 'Venda não importada',
  'TURNO_FECHADO': 'Turno já fechado',
  'FECHAMENTO_NA_RESERVA': 'Fechamento feito na reserva',
  'NUMERO_REPETIDO': 'Número repetido',
};
