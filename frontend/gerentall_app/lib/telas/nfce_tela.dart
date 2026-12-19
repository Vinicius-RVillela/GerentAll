import 'package:flutter/material.dart';

import '../api/api_cliente.dart';
import '../modelos/fiscal.dart';
import '../modelos/nfce.dart';
import '../modelos/pdv.dart' show quantidade3;
import '../modelos/produto.dart' show dinheiro;
import '../tema.dart';
import 'cabecalho_de_tela.dart';
import 'relatorios_tela.dart' show Carregavel, TabelaDeRelatorio, cabecalhoDeRelatorio, celulaDeRelatorio, etiquetaDeRelatorio;

/// A NFC-e (nota do consumidor) da gestão: o que a empresa já tem pronto, o que falta e a fila de vendas
/// esperando nota. Só aparece com o módulo "NFC-e" ligado.
///
/// A transmissão para a SEFAZ ainda não existe nesta versão: a tela diz isso com todas as letras, a fila
/// guarda as vendas como "pendentes" e o botão Emitir mostra a explicação em vez de fingir que emitiu.
class NfceTela extends StatefulWidget {
  const NfceTela({super.key, required this.api, this.aoSessaoExpirar});

  final ApiCliente api;
  final VoidCallback? aoSessaoExpirar;

  @override
  State<NfceTela> createState() => _NfceTelaState();
}

typedef _Dados = (SituacaoDaNfce, PaginaDeNfce);

class _NfceTelaState extends State<NfceTela> with Carregavel<NfceTela, _Dados> {
  SituacaoDaNota? _filtro;
  int _pagina = 1;
  String? _emitindo;

  @override
  VoidCallback? get aoSessaoExpirar => widget.aoSessaoExpirar;

  @override
  String get falhaGenerica => 'Não deu para carregar a NFC-e.';

  @override
  void initState() {
    super.initState();
    carregar();
  }

  @override
  Future<_Dados> buscar() async {
    final situacao = await widget.api.situacaoDaNfce();
    final pagina = await widget.api.listarNfce(situacao: _filtro, pagina: _pagina);
    return (situacao, pagina);
  }

  void _filtrar(SituacaoDaNota? s) {
    setState(() {
      _filtro = s;
      _pagina = 1;
    });
    carregar();
  }

  void _irPara(int pagina) {
    setState(() => _pagina = pagina);
    carregar();
  }

  Future<void> _previa(DocumentoFiscal d) async {
    try {
      final previa = await widget.api.previaDaNfce(d.numeroDaVenda);
      if (!mounted) return;
      await showDialog<void>(context: context, builder: (_) => _PreviaDialogo(previa: previa));
    } on Object catch (e) {
      if (mounted) avisarErro(context, e, 'Não deu para montar a prévia.');
    }
  }

  Future<void> _emitir(DocumentoFiscal d) async {
    setState(() => _emitindo = d.id);
    try {
      final nota = await widget.api.emitirNfce(d.id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('Venda nº ${nota.numeroDaVenda}: ${nota.situacao.rotulo}${nota.mensagem == null ? '' : ' · ${nota.mensagem}'}'),
      ));
    } on ApiException catch (e) {
      if (!mounted) return;
      // O motivo é longo (ainda não existe transmissão, falta cadastro...): lê melhor num quadro.
      await showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          key: const Key('erroDaEmissao'),
          title: const Text('Ainda não dá para emitir'),
          content: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 460), child: SelectableText(e.mensagem)),
          actions: [FilledButton(onPressed: () => Navigator.pop(c), child: const Text('Entendi'))],
        ),
      );
    } on Object catch (e) {
      if (mounted) avisarErro(context, e, 'Não deu para emitir agora.');
    } finally {
      if (mounted) setState(() => _emitindo = null);
    }
    if (mounted) carregar();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 22, 24, 0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        CabecalhoDeTela(
          titulo: 'NFC-e',
          subtitulo: 'A nota do consumidor: o que a empresa já tem pronto e as vendas na fila',
          acoes: [
            OutlinedButton.icon(
              key: const Key('atualizarNfce'),
              onPressed: carregando ? null : carregar,
              icon: const Icon(Icons.refresh, size: 18),
              label: const Text('Atualizar'),
            ),
          ],
        ),
        Expanded(child: estado(_conteudo)),
      ]),
    );
  }

  Widget _conteudo(_Dados dados) {
    final (situacao, pagina) = dados;
    return ListView(padding: const EdgeInsets.only(bottom: 20), children: [
      _FaixaDaTransmissao(situacao: situacao),
      const SizedBox(height: 14),
      _PainelDaNfce(situacao: situacao),
      const SizedBox(height: 18),
      _fila(situacao, pagina),
    ]);
  }

  Widget _fila(SituacaoDaNfce situacao, PaginaDeNfce pagina) {
    final cores = CoresGerentAll.of(context);
    final cab = cabecalhoDeRelatorio(context);
    Color corDa(SituacaoDaNota s) => switch (s) {
          SituacaoDaNota.autorizada => Paleta.destaque,
          SituacaoDaNota.rejeitada => Theme.of(context).colorScheme.error,
          SituacaoDaNota.cancelada => cores.textoSuave,
          SituacaoDaNota.contingencia => Colors.orange.shade700,
          SituacaoDaNota.pendente => cores.textoSuave,
        };
    final c = situacao.documentos;
    int contagemDe(SituacaoDaNota s) => switch (s) {
          SituacaoDaNota.pendente => c.pendentes,
          SituacaoDaNota.autorizada => c.autorizadas,
          SituacaoDaNota.rejeitada => c.rejeitadas,
          SituacaoDaNota.cancelada => c.canceladas,
          SituacaoDaNota.contingencia => c.emContingencia,
        };

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Text('Fila de notas', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
        const SizedBox(width: 16),
        DropdownButton<SituacaoDaNota?>(
          key: const Key('filtroDaNfce'),
          value: _filtro,
          items: [
            const DropdownMenuItem<SituacaoDaNota?>(value: null, child: Text('Todas')),
            for (final s in SituacaoDaNota.values)
              DropdownMenuItem<SituacaoDaNota?>(value: s, child: Text('${s.rotulo} (${contagemDe(s)})')),
          ],
          onChanged: _filtrar,
        ),
      ]),
      const SizedBox(height: 8),
      TabelaDeRelatorio(
        vazio: _filtro == null
            ? 'Nenhuma venda na fila. Com o módulo ligado, cada venda nova do caixa entra aqui.'
            : 'Nenhuma nota ${_filtro!.rotulo.toLowerCase()}.',
        cabecalho: [
          celulaDeRelatorio('VENDA', 90, estilo: cab),
          celulaDeRelatorio('SITUAÇÃO', 140, estilo: cab),
          celulaDeRelatorio('SÉRIE/NÚMERO', 110, estilo: cab),
          celulaDeRelatorio('CPF NA NOTA', 130, estilo: cab),
          celulaDeRelatorio('QUANDO', 140, estilo: cab),
          celulaDeRelatorio('OBSERVAÇÃO', null, estilo: cab),
          const SizedBox(width: 240),
        ],
        linhas: [
          for (final d in pagina.itens)
            Row(key: Key('nfce-${d.id}'), children: [
              celulaDeRelatorio('nº ${d.numeroDaVenda}', 90, estilo: const TextStyle(fontWeight: FontWeight.w700)),
              SizedBox(
                width: 140,
                child: Align(alignment: Alignment.centerLeft, child: etiquetaDeRelatorio(d.situacao.rotulo, corDa(d.situacao))),
              ),
              celulaDeRelatorio(d.numeracao ?? '—', 110),
              celulaDeRelatorio(d.cpf ?? '—', 130),
              celulaDeRelatorio(dataHoraBr(d.criadoEm), 140, estilo: TextStyle(color: cores.textoSuave)),
              celulaDeRelatorio(d.mensagem ?? '', null, estilo: TextStyle(color: cores.textoSuave)),
              SizedBox(
                width: 240,
                child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                  TextButton(key: Key('previaNfce-${d.id}'), onPressed: () => _previa(d), child: const Text('Prévia')),
                  if (d.situacao == SituacaoDaNota.pendente ||
                      d.situacao == SituacaoDaNota.rejeitada ||
                      d.situacao == SituacaoDaNota.contingencia)
                    TextButton(
                      key: Key('emitirNfce-${d.id}'),
                      onPressed: _emitindo == null ? () => _emitir(d) : null,
                      child: const Text('Emitir'),
                    ),
                ]),
              ),
            ]),
        ],
      ),
      const SizedBox(height: 10),
      Row(children: [
        Text('${pagina.total} nota(s) · página ${pagina.pagina} de ${pagina.paginas}', style: TextStyle(color: cores.textoSuave)),
        const Spacer(),
        IconButton(
          key: const Key('paginaAnteriorNfce'),
          tooltip: 'Página anterior',
          onPressed: pagina.pagina > 1 && !carregando ? () => _irPara(pagina.pagina - 1) : null,
          icon: const Icon(Icons.chevron_left),
        ),
        IconButton(
          key: const Key('proximaPaginaNfce'),
          tooltip: 'Próxima página',
          onPressed: pagina.pagina < pagina.paginas && !carregando ? () => _irPara(pagina.pagina + 1) : null,
          icon: const Icon(Icons.chevron_right),
        ),
      ]),
    ]);
  }
}

/// O aviso de que a transmissão não existe (ou, quando existir, de que está tudo pronto).
class _FaixaDaTransmissao extends StatelessWidget {
  const _FaixaDaTransmissao({required this.situacao});

  final SituacaoDaNfce situacao;

  @override
  Widget build(BuildContext context) {
    final cor = situacao.prontaParaEmitir ? Paleta.destaque : Colors.orange.shade700;
    final texto = situacao.prontaParaEmitir
        ? 'Tudo pronto para emitir: o transmissor "${situacao.transmissor.nome}" está configurado.'
        : (situacao.transmissor.configurado
            ? 'Ainda falta resolver os itens abaixo antes de emitir.'
            : (situacao.transmissor.motivo ?? 'A transmissão da NFC-e ainda não está disponível nesta versão.'));
    return Container(
      key: const Key('faixaDaNfce'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: cor.withValues(alpha: .12),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: cor.withValues(alpha: .6)),
      ),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(situacao.prontaParaEmitir ? Icons.verified_outlined : Icons.info_outline, color: cor),
        const SizedBox(width: 10),
        Expanded(child: Text(texto, style: TextStyle(color: cor, fontWeight: FontWeight.w700))),
      ]),
    );
  }
}

/// O que a empresa já tem pronto (certificado, CSC, cadastro) e o que falta.
class _PainelDaNfce extends StatelessWidget {
  const _PainelDaNfce({required this.situacao});

  final SituacaoDaNfce situacao;

  @override
  Widget build(BuildContext context) {
    final cores = CoresGerentAll.of(context);
    final erro = Theme.of(context).colorScheme.error;
    final s = situacao;

    Widget linha(String nome, String valor, {required bool ok, String? chave}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(ok ? Icons.check_circle_outline : Icons.error_outline, size: 18, color: ok ? Paleta.destaque : erro),
            const SizedBox(width: 8),
            SizedBox(width: 190, child: Text(nome, style: const TextStyle(fontWeight: FontWeight.w700))),
            Expanded(child: Text(valor, key: chave == null ? null : Key(chave), style: TextStyle(color: cores.textoSuave))),
          ]),
        );

    final cert = s.certificado;
    final certTexto = !cert.configurado
        ? 'Não configurado no servidor.'
        : (cert.problema ?? (cert.validoAte == null ? 'Configurado.' : 'Vale até ${dataBr(cert.validoAte!)}.'));

    return Container(
      key: const Key('painelDaNfce'),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: cores.cartaoSolido,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: cores.bordaSolida),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('O que já está pronto', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
        const SizedBox(height: 6),
        linha('Ambiente e série', '${s.ambiente.rotulo} · série ${s.serie}', ok: true),
        linha('Dados da empresa', s.pendenciasDaLoja.isEmpty ? 'Completos.' : s.pendenciasDaLoja.join(' '),
            ok: s.pendenciasDaLoja.isEmpty, chave: 'pendenciasDaLoja'),
        linha('CSC da NFC-e', s.cscConfigurado ? 'Configurado.' : 'Falta cadastrar o código de segurança.', ok: s.cscConfigurado),
        linha('Certificado digital A1', certTexto, ok: cert.configurado && cert.problema == null, chave: 'certificadoDaNfce'),
        linha('Produtos sem NCM', s.produtosSemNcm == 0 ? 'Nenhum.' : '${s.produtosSemNcm} produto(s) ativo(s) sem NCM.',
            ok: s.produtosSemNcm == 0, chave: 'produtosSemNcm'),
        linha('Transmissão para a SEFAZ', s.transmissor.configurado ? s.transmissor.nome : 'Não disponível nesta versão.',
            ok: s.transmissor.configurado),
      ]),
    );
  }
}

/// O que iria na nota de uma venda e o que falta para ela poder sair.
class _PreviaDialogo extends StatelessWidget {
  const _PreviaDialogo({required this.previa});

  final PreviaDaNfce previa;

  @override
  Widget build(BuildContext context) {
    final cores = CoresGerentAll.of(context);
    final erro = Theme.of(context).colorScheme.error;
    final p = previa;
    return AlertDialog(
      key: const Key('previaDaNfce'),
      title: Text('Prévia da NFC-e · venda nº ${p.numeroDaVenda}'),
      content: SizedBox(
        width: 640,
        child: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text('${dataHoraBr(p.finalizadaEm)} · total ${dinheiro(p.total)}', style: TextStyle(color: cores.textoSuave)),
            if (p.documento case final d?)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('Nota: ${d.situacao.rotulo}${d.numeracao == null ? '' : ' · série/número ${d.numeracao}'}',
                    style: const TextStyle(fontWeight: FontWeight.w700)),
              ),
            const SizedBox(height: 12),
            for (final i in p.itens)
              Padding(
                key: Key('itemDaPrevia-${i.nome}'),
                padding: const EdgeInsets.only(bottom: 8),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Expanded(child: Text(i.nome, style: const TextStyle(fontWeight: FontWeight.w700))),
                    Text('${quantidade3(i.quantidade)} ${i.unidade} · ${dinheiro(i.valor)}'),
                  ]),
                  Text(
                    'NCM ${i.ncm ?? '—'} · CFOP ${i.cfop ?? '—'} · ICMS ${i.situacaoIcms ?? '—'} · PIS/COFINS ${i.situacaoPisCofins ?? '—'}',
                    style: TextStyle(color: cores.textoSuave, fontSize: 12),
                  ),
                  for (final pendencia in i.pendencias) Text(pendencia, style: TextStyle(color: erro, fontSize: 12)),
                ]),
              ),
            const Divider(),
            if (p.pendencias.isEmpty)
              Row(children: [
                Icon(Icons.check_circle_outline, size: 18, color: Paleta.destaque),
                const SizedBox(width: 6),
                const Expanded(child: Text('Os dados da nota estão completos.', key: Key('previaCompleta'))),
              ])
            else ...[
              const Text('O que falta:', style: TextStyle(fontWeight: FontWeight.w700)),
              for (final pendencia in p.pendencias)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text('• $pendencia', style: TextStyle(color: erro)),
                ),
            ],
          ]),
        ),
      ),
      actions: [FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Fechar'))],
    );
  }
}
