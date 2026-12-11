import 'package:flutter/material.dart';

import '../api/api_cliente.dart';
import '../modelos/contas.dart';
import '../modelos/estoque.dart';
import '../modelos/fiscal.dart';
import '../modelos/produto.dart';
import '../modelos/relatorios.dart';
import '../tema.dart';
import '../widgets/fundo.dart';
import '../widgets/grafico_de_barras.dart';

/// Cor de "subiu" nos indicadores (o tema só tem laranja para ação e vermelho para erro).
const corDeAlta = Color(0xFF3FB27F);

/// A tela inicial: como está a loja hoje. Vendas (só Gerente e Admin), os
/// 30 últimos dias, os mais vendidos e o que precisa de atenção no estoque.
class PainelTela extends StatefulWidget {
  const PainelTela({
    super.key,
    required this.api,
    this.aoSessaoExpirar,
    this.aoAbrirEstoque,
    this.mostrarContas = false,
    this.aoAbrirContas,
    this.saudacao,
    this.atalhos = const [],
  });

  final ApiCliente api;

  /// "Boas-vindas, Ana" na faixa do topo; sem ela, "Início".
  final String? saudacao;

  /// Cartões que levam às telas mais usadas (o shell monta pelo perfil).
  final List<AtalhoDoInicio> atalhos;
  final VoidCallback? aoSessaoExpirar;

  /// Gestão vê as contas a pagar (o Operador não tem acesso a elas).
  final bool mostrarContas;

  /// Leva para a tela de Contas a pagar.
  final VoidCallback? aoAbrirContas;

  /// Leva para a tela de Estoque (os alertas são um atalho para lá).
  final VoidCallback? aoAbrirEstoque;

  @override
  State<PainelTela> createState() => _PainelTelaState();
}

class _PainelTelaState extends State<PainelTela> {
  ResumoDoPainel? _painel;
  ResumoDeContas? _contas;
  bool _carregando = true;
  String? _erro;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar() async {
    setState(() {
      _carregando = true;
      _erro = null;
    });
    try {
      final p = await widget.api.painel();
      if (mounted) setState(() => _painel = p);
      if (widget.mostrarContas) {
        // O painel não depende das contas: se falharem, o resto aparece igual.
        try {
          final c = await widget.api.resumoDeContas();
          if (mounted) setState(() => _contas = c);
        } on ApiException {
          if (mounted) setState(() => _contas = null);
        }
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.sessaoExpirada && widget.aoSessaoExpirar != null) {
        widget.aoSessaoExpirar!();
        return;
      }
      setState(() => _erro = e.mensagem);
    } on Object {
      // Resposta fora do formato esperado (API de outra versão, por exemplo).
      if (mounted) setState(() => _erro = 'Não foi possível montar o painel. A API está atualizada?');
    } finally {
      if (mounted) setState(() => _carregando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = _painel;

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Faixa(
            titulo: widget.saudacao ?? 'Início',
            subtitulo: p == null ? 'Como está a loja hoje' : 'Como está a loja hoje · ${dataBr(p.hoje)}',
            aoAtualizar: _carregando ? null : _carregar,
          ),
          const SizedBox(height: 16),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.only(bottom: 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Os atalhos aparecem mesmo se o painel não carregar.
                  if (widget.atalhos.isNotEmpty) ...[
                    _Atalhos(atalhos: widget.atalhos),
                    const SizedBox(height: 18),
                    Text('Hoje na loja',
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                    const SizedBox(height: 10),
                  ],
                  _conteudo(),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _conteudo() {
    if (_carregando && _painel == null) {
      return const Padding(
        padding: EdgeInsets.only(top: 40),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (_painel == null) {
      return Padding(
        padding: const EdgeInsets.only(top: 40),
        child: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(_erro ?? 'Painel indisponível.', style: TextStyle(color: Theme.of(context).colorScheme.error)),
            const SizedBox(height: 10),
            FilledButton(onPressed: _carregar, child: const Text('Tentar de novo')),
          ]),
        ),
      );
    }
    final p = _painel!;
    final v = p.vendas;

    return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              if (v != null) ...[
                Indicador(
                  chave: 'faturamentoHoje',
                  icone: Icons.point_of_sale,
                  titulo: 'Vendas de hoje',
                  valor: dinheiro(v.faturamentoHoje),
                  rodape: v.vendasHoje == 1 ? '1 venda no caixa' : '${v.vendasHoje} vendas no caixa',
                ),
                Indicador(
                  chave: 'faturamentoMes',
                  icone: Icons.calendar_month_outlined,
                  titulo: 'Vendas do mês',
                  valor: dinheiro(v.faturamentoMes),
                  rodapeWidget: _Variacao(v),
                ),
                Indicador(
                  chave: 'ticketMedio',
                  icone: Icons.receipt_outlined,
                  titulo: 'Ticket médio do mês',
                  valor: dinheiro(v.ticketMedioMes),
                  rodape: '${v.vendasMes} vendas no caixa',
                ),
              ],
              if (p.estoque.valorEmEstoque case final valor?)
                Indicador(
                  chave: 'valorEmEstoque',
                  icone: Icons.inventory_2_outlined,
                  titulo: 'Valor em estoque (custo)',
                  valor: dinheiro(valor),
                  rodape: '${p.estoque.produtosAtivos} produtos ativos',
                )
              else
                Indicador(
                  chave: 'produtosAtivos',
                  icone: Icons.inventory_2_outlined,
                  titulo: 'Produtos ativos',
                  valor: '${p.estoque.produtosAtivos}',
                ),
              if (_contas case final c?) _IndicadorDeContas(resumo: c, aoTocar: widget.aoAbrirContas),
            ],
          ),
          const SizedBox(height: 14),
          _Contadores(estoque: p.estoque, aoTocar: widget.aoAbrirEstoque),
          if (v != null) ...[
            const SizedBox(height: 14),
            _UltimosDias(vendas: v),
          ],
          const SizedBox(height: 14),
          LayoutBuilder(builder: (context, c) {
            final listas = [
              _ListaDeAlertas(
                chave: 'listaRepor',
                titulo: 'Precisa repor',
                icone: Icons.trending_down,
                vazio: 'Nenhum produto abaixo do mínimo.',
                linhas: [
                  for (final a in p.abaixoDoMinimo)
                    _LinhaDeAlerta(
                      codigo: a.codigo,
                      nome: a.nome,
                      detalhe: '${quantidade(a.saldo)} de ${quantidade(a.estoqueMinimo)} ${a.unidade.api}',
                      etiqueta: a.zerado ? 'Zerado' : 'Abaixo',
                      cor: a.zerado ? Theme.of(context).colorScheme.error : Paleta.destaque,
                    ),
                ],
                aoTocar: widget.aoAbrirEstoque,
              ),
              _ListaDeAlertas(
                chave: 'listaValidade',
                titulo: 'Validade',
                icone: Icons.event_busy_outlined,
                vazio: 'Nenhum lote vencendo.',
                linhas: [
                  for (final a in p.vencendo)
                    _LinhaDeAlerta(
                      codigo: a.codigo,
                      nome: a.nome,
                      detalhe: dataBr(a.validade),
                      etiqueta: a.diasParaVencer < 0
                          ? 'Vencido'
                          : a.diasParaVencer == 0
                              ? 'Vence hoje'
                              : '${a.diasParaVencer}d',
                      cor: a.diasParaVencer <= 0 ? Theme.of(context).colorScheme.error : Paleta.destaque,
                    ),
                ],
                aoTocar: widget.aoAbrirEstoque,
              ),
              if (v != null) _MaisVendidos(vendas: v),
            ];
            if (c.maxWidth < 900) {
              return Column(children: [
                for (final l in listas) Padding(padding: const EdgeInsets.only(bottom: 12), child: l),
              ]);
            }
            return IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < listas.length; i++) ...[
                    if (i > 0) const SizedBox(width: 12),
                    Expanded(child: listas[i]),
                  ],
                ],
              ),
            );
          }),
        ],
    );
  }
}

/// Um número grande com título e rodapé. Também usado na tela de relatórios.
class Indicador extends StatelessWidget {
  const Indicador({
    super.key,
    required this.chave,
    required this.icone,
    required this.titulo,
    required this.valor,
    this.rodape,
    this.rodapeWidget,
    this.cor,
    this.aoTocar,
    this.chaveDoToque,
  });

  /// Torna o indicador um atalho (o toque aparece por cima do fundo do cartão).
  final VoidCallback? aoTocar;
  final Key? chaveDoToque;
  final String chave;
  final IconData icone;
  final String titulo;
  final String valor;
  final String? rodape;
  final Widget? rodapeWidget;
  final Color? cor;

  @override
  Widget build(BuildContext context) {
    final cores = CoresGerentAll.of(context);
    return SizedBox(
      width: 250,
      child: Cartao(
        child: _tocavel(Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            IconeEmCaixa(icone, cor: cor ?? Paleta.destaque),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(titulo, style: TextStyle(color: cores.textoSuave, fontSize: 12)),
                  Text(valor, key: Key(chave), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                  if (rodapeWidget != null)
                    rodapeWidget!
                  else if (rodape != null)
                    Text(rodape!, style: TextStyle(color: cores.textoSuave, fontSize: 12)),
                ],
              ),
            ),
          ],
        )),
      ),
    );
  }

  Widget _tocavel(Widget conteudo) => aoTocar == null
      ? conteudo
      : Material(
          type: MaterialType.transparency,
          child: InkWell(key: chaveDoToque, onTap: aoTocar, borderRadius: BorderRadius.circular(8), child: conteudo),
        );
}

/// Ícone dentro de um quadradinho com a cor bem clara atrás.
class IconeEmCaixa extends StatelessWidget {
  const IconeEmCaixa(this.icone, {super.key, required this.cor, this.tamanho = 38});

  final IconData icone;
  final Color cor;
  final double tamanho;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: tamanho,
      height: tamanho,
      decoration: BoxDecoration(
        color: cor.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Icon(icone, color: cor, size: tamanho * 0.55),
    );
  }
}

/// Um atalho do Início: abre uma tela do menu.
class AtalhoDoInicio {
  const AtalhoDoInicio({required this.titulo, required this.descricao, required this.icone, required this.aoTocar});

  final String titulo;
  final String descricao;
  final IconData icone;
  final VoidCallback aoTocar;
}

/// A faixa colorida do topo do Início, no degradê da cor principal.
class _Faixa extends StatelessWidget {
  const _Faixa({required this.titulo, required this.subtitulo, required this.aoAtualizar});

  final String titulo;
  final String subtitulo;
  final VoidCallback? aoAtualizar;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(24, 20, 14, 20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        gradient: LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: cores.faixa,
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(titulo,
                    style: tema.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800, color: Colors.white)),
                const SizedBox(height: 4),
                Text(subtitulo,
                    style: tema.textTheme.bodyMedium?.copyWith(color: Colors.white.withValues(alpha: 0.88))),
              ],
            ),
          ),
          IconButton(
            key: const Key('atualizarPainel'),
            tooltip: 'Atualizar',
            onPressed: aoAtualizar,
            color: Colors.white,
            disabledColor: Colors.white54,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
    );
  }
}

/// "Comece por aqui": cartões que abrem as telas mais usadas.
class _Atalhos extends StatelessWidget {
  const _Atalhos({required this.atalhos});

  final List<AtalhoDoInicio> atalhos;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Atalhos', style: tema.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
        const SizedBox(height: 10),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            for (final a in atalhos)
              SizedBox(
                width: 250,
                child: Cartao(
                  child: Material(
                    type: MaterialType.transparency,
                    child: InkWell(
                      onTap: a.aoTocar,
                      borderRadius: BorderRadius.circular(8),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          IconeEmCaixa(a.icone, cor: Paleta.destaque),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(a.titulo, style: const TextStyle(fontWeight: FontWeight.w700)),
                                const SizedBox(height: 2),
                                Text(a.descricao, style: TextStyle(color: cores.textoSuave, fontSize: 12)),
                              ],
                            ),
                          ),
                          Icon(Icons.arrow_forward, size: 16, color: cores.textoSuave),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _Variacao extends StatelessWidget {
  const _Variacao(this.v);

  final VendasDoPainel v;

  @override
  Widget build(BuildContext context) {
    final cores = CoresGerentAll.of(context);
    final variacao = v.variacaoPercentual;
    if (variacao == null) {
      return Text('Sem vendas no mesmo período do mês passado',
          style: TextStyle(color: cores.textoSuave, fontSize: 12));
    }
    final subiu = variacao >= 0;
    final cor = subiu ? corDeAlta : Theme.of(context).colorScheme.error;
    return Tooltip(
      message: 'Do dia 1 até hoje no mês passado: ${dinheiro(v.faturamentoMesAnteriorAteHoje)}',
      child: Row(children: [
        Icon(subiu ? Icons.arrow_upward : Icons.arrow_downward, size: 14, color: cor),
        Flexible(
          child: Text(
            '${percentual(variacao.abs())} sobre o mês passado',
            key: const Key('variacaoMes'),
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: cor, fontSize: 12, fontWeight: FontWeight.w700),
          ),
        ),
      ]),
    );
  }
}

/// Atalhos para os filtros do estoque.
class _Contadores extends StatelessWidget {
  const _Contadores({required this.estoque, this.aoTocar});

  final EstoqueDoPainel estoque;
  final VoidCallback? aoTocar;

  @override
  Widget build(BuildContext context) {
    final erro = Theme.of(context).colorScheme.error;
    final itens = [
      ('Abaixo do mínimo', estoque.abaixoDoMinimo, Paleta.destaque),
      ('Zerados', estoque.zerados, erro),
      ('Com lote vencendo', estoque.comLoteVencendo, Paleta.destaque),
      ('Com lote vencido', estoque.comLoteVencido, erro),
    ];
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final (rotulo, n, cor) in itens)
          ActionChip(
            key: Key('contador$rotulo'),
            onPressed: aoTocar,
            avatar: CircleAvatar(
              backgroundColor: n == 0 ? Colors.transparent : cor.withValues(alpha: .2),
              child: Text('$n',
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: n == 0 ? null : cor)),
            ),
            label: Text(rotulo),
          ),
      ],
    );
  }
}

class _UltimosDias extends StatelessWidget {
  const _UltimosDias({required this.vendas});

  final VendasDoPainel vendas;

  @override
  Widget build(BuildContext context) {
    final cores = CoresGerentAll.of(context);
    final dias = vendas.ultimosDias;
    final total = dias.fold<double>(0, (t, d) => t + d.faturamento);
    String ddmm(DateTime d) => '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}';

    return Cartao(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            const Text('Últimos 30 dias', style: TextStyle(fontWeight: FontWeight.w800)),
            const Spacer(),
            Text(dinheiro(total), key: const Key('total30Dias'), style: const TextStyle(fontWeight: FontWeight.w800)),
          ]),
          if (vendas.temValorEstimado)
            Text(
              'Inclui ${vendas.vendasSemCupomMes} venda(s) lançada(s) à mão no estoque neste mês, '
              'com valor estimado pelo preço atual.',
              style: TextStyle(color: cores.textoSuave, fontSize: 12),
            ),
          const SizedBox(height: 12),
          GraficoDeBarras(
            altura: 120,
            barras: [
              for (var i = 0; i < dias.length; i++)
                Barra(
                  valor: dias[i].faturamento,
                  // Rótulo a cada 5 dias e no último (hoje), para não amontoar.
                  rotulo: (i % 5 == 4 || i == dias.length - 1) ? ddmm(dias[i].dia) : '',
                  dica: '${dataBr(dias[i].dia)}: ${dinheiro(dias[i].faturamento)}',
                  destaque: i == dias.length - 1,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ListaDeAlertas extends StatelessWidget {
  const _ListaDeAlertas({
    required this.chave,
    required this.titulo,
    required this.icone,
    required this.vazio,
    required this.linhas,
    this.aoTocar,
  });

  final String chave;
  final String titulo;
  final IconData icone;
  final String vazio;
  final List<_LinhaDeAlerta> linhas;
  final VoidCallback? aoTocar;

  @override
  Widget build(BuildContext context) {
    final cores = CoresGerentAll.of(context);
    return Cartao(
      key: Key(chave),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(children: [
            Icon(icone, size: 18, color: Paleta.destaque),
            const SizedBox(width: 8),
            Expanded(child: Text(titulo, style: const TextStyle(fontWeight: FontWeight.w800))),
            if (aoTocar != null && linhas.isNotEmpty)
              TextButton(onPressed: aoTocar, child: const Text('Ver no estoque')),
          ]),
          const SizedBox(height: 6),
          if (linhas.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Row(children: [
                const Icon(Icons.check_circle_outline, size: 18, color: corDeAlta),
                const SizedBox(width: 8),
                // Expanded: no celular a frase quebra a linha em vez de passar da borda.
                Expanded(child: Text(vazio, style: TextStyle(color: cores.textoSuave))),
              ]),
            )
          else
            ...linhas,
        ],
      ),
    );
  }
}

class _LinhaDeAlerta extends StatelessWidget {
  const _LinhaDeAlerta({
    required this.codigo,
    required this.nome,
    required this.detalhe,
    required this.etiqueta,
    required this.cor,
  });

  final int codigo;
  final String nome;
  final String detalhe;
  final String etiqueta;
  final Color cor;

  @override
  Widget build(BuildContext context) {
    final cores = CoresGerentAll.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(children: [
        SizedBox(
          width: 52,
          child: Text(codigoInterno(codigo),
              style: TextStyle(color: Paleta.destaque, fontWeight: FontWeight.w700, fontSize: 12.5)),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(nome, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
              Text(detalhe, style: TextStyle(color: cores.textoSuave, fontSize: 12)),
            ],
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(color: cor.withValues(alpha: .15), borderRadius: BorderRadius.circular(5)),
          child: Text(etiqueta, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: cor)),
        ),
      ]),
    );
  }
}

class _MaisVendidos extends StatelessWidget {
  const _MaisVendidos({required this.vendas});

  final VendasDoPainel vendas;

  @override
  Widget build(BuildContext context) {
    final cores = CoresGerentAll.of(context);
    final lista = vendas.maisVendidosMes;
    final maior = lista.isEmpty ? 0.0 : lista.first.faturamento;
    return Cartao(
      key: const Key('listaMaisVendidos'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(children: [
            Icon(Icons.star_outline, size: 18, color: Paleta.destaque),
            SizedBox(width: 8),
            Text('Mais vendidos do mês', style: TextStyle(fontWeight: FontWeight.w800)),
          ]),
          const SizedBox(height: 10),
          if (lista.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Text('Nenhuma venda neste mês ainda.', style: TextStyle(color: cores.textoSuave)),
            ),
          for (final p in lista)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(children: [
                    Expanded(
                      child: Text(p.nome, maxLines: 1, overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w600)),
                    ),
                    Text(dinheiro(p.faturamento), style: const TextStyle(fontWeight: FontWeight.w700)),
                  ]),
                  const SizedBox(height: 4),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: LinearProgressIndicator(
                      value: maior == 0 ? 0 : p.faturamento / maior,
                      minHeight: 5,
                      color: Paleta.destaque,
                      backgroundColor: cores.textoSuave.withValues(alpha: .15),
                    ),
                  ),
                  Text('${quantidade(p.quantidade)} ${p.unidade.api} vendidos',
                      style: TextStyle(color: cores.textoSuave, fontSize: 11.5)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Quanto vence até a semana que vem (com o que já venceu). Vermelho se tem conta vencida.
class _IndicadorDeContas extends StatelessWidget {
  const _IndicadorDeContas({required this.resumo, this.aoTocar});

  final ResumoDeContas resumo;
  final VoidCallback? aoTocar;

  @override
  Widget build(BuildContext context) {
    final r = resumo;
    final total = r.vencidas.valor + r.vencemHoje.valor + r.proximosSeteDias.valor;
    final erro = Theme.of(context).colorScheme.error;
    final rodape = r.vencidas.quantidade > 0
        ? '${r.vencidas.quantidade} vencida${r.vencidas.quantidade == 1 ? '' : 's'} (${dinheiro(r.vencidas.valor)})'
        : r.vencemHoje.quantidade > 0
            ? '${r.vencemHoje.quantidade} vence${r.vencemHoje.quantidade == 1 ? '' : 'm'} hoje'
            : 'Nada vencido';
    return Semantics(
      button: aoTocar != null,
      child: Indicador(
        chave: 'contasSemana',
        icone: Icons.payments_outlined,
        titulo: 'Contas a pagar em 7 dias',
        valor: dinheiro(total),
        rodape: rodape,
        cor: r.vencidas.quantidade > 0 ? erro : null,
        aoTocar: aoTocar,
        chaveDoToque: const Key('indicadorContas'),
      ),
    );
  }
}
