import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/api_cliente.dart';
import '../impressora.dart';
import '../modelos/pdv.dart';
import '../modelos/produto.dart';
import '../modelos/sessao.dart';
import '../pdv/chaves.dart';
import '../pdv/controlador_de_api.dart';
import '../tema.dart';
import '../widgets/fundo.dart';
import '../widgets/relogio.dart';
import 'pdv_dialogos.dart';
import 'pdv_teclas.dart';
import 'relatorios_tela.dart' show exportarCsv;

const _numerosTabulares = [FontFeature.tabularFigures()];

/// Tipo da mensagem embaixo do campo de código.
enum _Aviso { info, sucesso, erro }

/// Frente de caixa (PDV). Tudo pelo teclado: o campo de código fica sempre
/// com o foco, e as teclas F1 a F12 fazem o resto (veja pdv_teclas.dart).
/// Enter sempre confirma (sim); Esc sempre volta (não).
class PdvTela extends StatefulWidget {
  const PdvTela({
    super.key,
    required this.api,
    required this.sessao,
    this.relogioAoVivo = true,
    this.imprimir = imprimirNaPadrao,
    this.controlador,
    this.aoConfigurar,
  });

  final ApiCliente api;

  /// Quem decide a API (principal ou reserva). Só o PDV de verdade tem; sem ele, a faixa não aparece.
  final ControladorDeApi? controlador;

  /// Ctrl+G: abre o menu de configuração do PDV (senha do Gerente ou do Admin). Só o programa PDV liga.
  final Future<void> Function()? aoConfigurar;
  final Sessao sessao;
  final bool relogioAoVivo;

  /// Para onde vai o cupom (Ctrl+R). Os testes trocam por uma impressora de mentira.
  final Impressora imprimir;

  @override
  State<PdvTela> createState() => _PdvTelaState();
}

class _PdvTelaState extends State<PdvTela> {
  static const _alturaDaLinha = 54.0;

  final _carrinho = CarrinhoDoCaixa();
  final _entrada = TextEditingController();
  final _foco = FocusNode();
  final _rolagem = ScrollController();

  SessaoDeCaixa? _caixa;
  VendaFinalizada? _ultimaVenda;

  // As chaves de idempotência (RN-6.6) vivem aqui, e não nos diálogos: reabrir o diálogo depois de
  // uma resposta perdida reenvia a mesma operação com a mesma chave, e a API não grava duas.
  final _chaveDaVenda = ChaveDeEnvio();
  final _chaveDaSangria = ChaveDeEnvio();
  final _chaveDoSuprimento = ChaveDeEnvio();

  /// Ctrl+L: a lista grande, para o cliente conferir o que já passou. O campo
  /// do código continua funcionando e os produtos novos aparecem na hora.
  bool _conferencia = false;
  final _rolagemDaConferencia = ScrollController();

  /// Vendas postas em espera (Ctrl+O) para atender outro cliente. Ficam só nesta tela.
  final List<CarrinhoDoCaixa> _emEspera = [];
  static const _maximoEmEspera = 9;
  int? _escolhido;
  String? _aviso;
  var _tipoDoAviso = _Aviso.info;
  bool _dialogoAberto = false;

  // O leitor de código de barras digita muito rápido: o que chega enquanto o
  // produto anterior é buscado espera aqui, na ordem.
  final List<String> _fila = [];
  bool _processando = false;

  /// Já está esperando os códigos lidos pelo celular (a "pistola" de teste).
  bool _ouvindoCelular = false;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_teclaForaDoCampo);
    // RN-6.7: a volta à API principal só acontece entre vendas (carrinho vazio, nenhum diálogo aberto).
    widget.controlador?.entreVendas = () => _carrinho.vazio && !_dialogoAberto && _emEspera.isEmpty;
    WidgetsBinding.instance.addPostFrameCallback((_) => _iniciar());
  }

  @override
  void dispose() {
    widget.controlador?.entreVendas = null;
    HardwareKeyboard.instance.removeHandler(_teclaForaDoCampo);
    _entrada.dispose();
    _foco.dispose();
    _rolagem.dispose();
    _rolagemDaConferencia.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------ início e fim

  Future<void> _iniciar() async {
    try {
      _caixa = await widget.api.caixaAtual();
    } on ApiException catch (e) {
      _avisar(e.mensagem, _Aviso.erro);
      return;
    }
    if (!mounted) return;
    if (_caixa == null) {
      final aberto = await _dialogo<SessaoDeCaixa>(AbrirCaixaDialogo(api: widget.api));
      if (!mounted) return;
      if (aberto == null) {
        Navigator.of(context).maybePop();
        return;
      }
      setState(() => _caixa = aberto);
    } else {
      setState(() {});
    }
    _ouvirCelular();
    await _perguntarCliente();
  }

  /// A compra mudou e o desconto na venda toda (Ctrl+D) deixou de valer: avisa uma vez.
  String _descontoNaVendaQueSaiu() {
    if (!_carrinho.descontoNaVendaSaiu) return '';
    _carrinho.darDescontoNaVenda(0);
    return ' · o desconto na venda saiu (Ctrl+D de novo)';
  }

  /// Vendas em espera se perdem ao sair da tela: o caixa não deixa sair com elas.
  bool _temVendaEmEspera(String acao) {
    if (_emEspera.isEmpty) return false;
    final n = _emEspera.length;
    _avisar('Há $n ${n == 1 ? 'venda' : 'vendas'} em espera: retome (Ctrl+O) e finalize ou cancele antes de $acao.',
        _Aviso.erro);
    return true;
  }

  /// O celular como pistola: a API segura o pedido até o celular ler algo (ou
  /// 10 s) e o código entra na mesma fila da pistola USB. Para quando a tela
  /// fecha ou a API diz que não dá (versão antiga, sessão expirada).
  Future<void> _ouvirCelular() async {
    if (_ouvindoCelular) return;
    _ouvindoCelular = true;
    try {
      var depois = -1;
      while (mounted) {
        try {
          final novas = await widget.api.leiturasDoCelular(depois: depois);
          if (!mounted) return;
          depois = novas.ultima;
          if (novas.codigos.isNotEmpty) {
            _fila.addAll(novas.codigos);
            _processarFila();
          }
        } on ApiException catch (e) {
          // Recusa da API: não adianta insistir. Sem rede: tenta de novo daqui a pouco.
          if (e.status != null) return;
          await Future<void>.delayed(const Duration(seconds: 3));
        }
      }
    } finally {
      _ouvindoCelular = false;
    }
  }

  /// A pistola USB é um teclado: se o foco saiu do campo (um clique na lista,
  /// por exemplo), os números e o Enter dela voltam para o campo do caixa em
  /// vez de se perderem ou apertarem outro botão.
  bool _teclaForaDoCampo(KeyEvent evento) {
    if (!mounted || _dialogoAberto || _foco.hasFocus || evento is! KeyDownEvent) return false;
    if (!(ModalRoute.of(context)?.isCurrent ?? false)) return false;
    final caractere = evento.character;
    if (caractere != null && RegExp(r'^[0-9*,]$').hasMatch(caractere)) {
      _entrada.text += caractere;
      _entrada.selection = TextSelection.collapsed(offset: _entrada.text.length);
      _foco.requestFocus();
      return true;
    }
    final fim = evento.logicalKey;
    if ((fim == LogicalKeyboardKey.enter || fim == LogicalKeyboardKey.numpadEnter) && _entrada.text.isNotEmpty) {
      _foco.requestFocus();
      _aoConfirmarEntrada();
      return true;
    }
    return false;
  }

  /// A seta (ou Ctrl+Q): mostra o relatório de vendas do turno, salva a
  /// planilha e volta ao programa. O caixa continua aberto (F12 fecha).
  Future<void> _sair() async {
    if (!_carrinho.vazio) {
      _avisar('Finalize (F10) ou cancele a venda (F8) antes de sair do caixa.', _Aviso.erro);
      return;
    }
    if (_temVendaEmEspera('sair do caixa')) return;
    if (_caixa == null) {
      Navigator.of(context).maybePop();
      return;
    }
    final RelatorioDoTurno relatorio;
    try {
      relatorio = await widget.api.relatorioDoTurno();
    } on ApiException catch (e) {
      _avisar(e.mensagem, _Aviso.erro);
      return;
    }
    if (!mounted) return;
    final agora = DateTime.now();
    String dois(int n) => n.toString().padLeft(2, '0');
    final nome = 'vendas-caixa-${agora.year}-${dois(agora.month)}-${dois(agora.day)}-${dois(agora.hour)}${dois(agora.minute)}.csv';
    final sair = await _dialogo<bool>(RelatorioDoTurnoDialogo(
      relatorio: relatorio,
      salvar: (contexto) => exportarCsv(contexto, nome, relatorio.paraPlanilha()),
    ));
    if (sair == true && mounted) Navigator.of(context).maybePop();
  }

  // ------------------------------------------------------------ diálogos

  Future<T?> _dialogo<T>(Widget dialogo) async {
    setState(() => _dialogoAberto = true);   // some o "carregando" do campo atrás da janela
    try {
      return await showDialog<T>(context: context, barrierDismissible: false, builder: (_) => dialogo);
    } finally {
      _dialogoAberto = false;
      if (mounted) {
        _foco.requestFocus();
        // O que o celular leu com a janela aberta entra agora.
        if (_fila.isNotEmpty) _processarFila();
      }
    }
  }

  Future<void> _perguntarCliente() async {
    final escolha = await _dialogo<EscolhaDeCliente>(
        ClienteDoCaixaDialogo(api: widget.api, atual: _carrinho.cliente));
    if (!mounted) return;
    switch (escolha) {
      case ComCliente(:final cliente):
        setState(() => _carrinho.cliente = cliente);
        _avisar(
            (cliente.bloqueado
                    ? '${cliente.nome} está bloqueado(a) no cadastro: confira com o gerente.'
                    : cliente.descontoPercentual > 0
                        ? '${cliente.nome}: ${percentualCurto(cliente.descontoPercentual)} de desconto na compra.'
                        : 'Cliente: ${cliente.nome}.') +
                _descontoNaVendaQueSaiu(),
            cliente.bloqueado ? _Aviso.erro : _Aviso.sucesso);
      case SemCliente():
        if (_carrinho.cliente != null) _avisar('Venda sem cliente identificado.', _Aviso.info);
        setState(() => _carrinho.cliente = null);
      case null:
        break;
    }
  }

  // ------------------------------------------------------------ lançar

  void _aoConfirmarEntrada() {
    final texto = _entrada.text.trim();
    if (texto.isEmpty) return;
    _entrada.clear();
    _fila.add(texto);
    _processarFila();
  }

  Future<void> _processarFila() async {
    if (_processando) return;
    _processando = true;
    try {
      // Com uma janela aberta (cliente, pagamento...) as leituras esperam.
      while (_fila.isNotEmpty && mounted && !_dialogoAberto) {
        await _lancar(_fila.removeAt(0));
      }
    } finally {
      _processando = false;
    }
  }

  Future<void> _lancar(String texto) async {
    final lido = lerEntradaDoCaixa(texto);
    if (lido == null) {
      _avisar('Não entendi "$texto". Digite o código ou quantidade*código (ex.: 3*7891000100103).', _Aviso.erro);
      return;
    }
    final ProdutoDoPdv produto;
    try {
      produto = await widget.api.produtoDoCaixa(lido.codigo);
    } on ApiException catch (e) {
      _avisar(e.mensagem, _Aviso.erro);
      return;
    }
    if (!mounted) return;
    final disponivel = emMilesimos(produto.saldo) - _carrinho.milesimosDe(produto.id);

    int? milesimos;
    if (texto.contains('*')) {
      milesimos = emMilesimos(lido.quantidade);
    } else if (aceitaFracaoDoPdv(produto)) {
      // Produto pesado sem a quantidade: pergunta o peso. O que foi lido
      // depois espera na fila e entra quando a janela fechar.
      milesimos = await _dialogo<int>(QuantidadeDialogo(produto: produto, disponivelEmMilesimos: disponivel));
      if (milesimos == null) return;
    } else {
      milesimos = 1000;
    }
    _adicionar(produto, milesimos, disponivel);
  }

  void _adicionar(ProdutoDoPdv produto, int milesimos, int disponivel) {
    if (!aceitaFracaoDoPdv(produto) && milesimos % 1000 != 0) {
      _avisar('${produto.nome} é vendido em ${produto.unidade.api}: use número inteiro.', _Aviso.erro);
      return;
    }
    if (milesimos > CarrinhoDoCaixa.quantidadeMaximaEmMilesimos) {
      _avisar('${produto.nome}: a quantidade passa do máximo (9999).', _Aviso.erro);
      return;
    }
    if (milesimos > disponivel) {
      _avisar('${produto.nome}: só tem ${quantidade3(disponivel.clamp(0, 1 << 40) / 1000)} '
          '${produto.unidade.api} no estoque. Confira a prateleira.', _Aviso.erro);
      return;
    }
    final tinhaDesconto = _carrinho.itens.any((i) => i.produto.id == produto.id && i.descontoEmCentavos > 0);
    setState(() {
      final linha = _carrinho.adicionar(produto, milesimos);
      _escolhido = _carrinho.itens.indexOf(linha);
    });
    _mostrarEscolhido();
    _avisar('${produto.nome} · ${quantidade3(milesimos / 1000)} ${produto.unidade.api}'
        '${tinhaDesconto ? ' · o desconto do item saiu (F7 de novo)' : ''}${_descontoNaVendaQueSaiu()}', _Aviso.sucesso);
  }

  // ------------------------------------------------------------ itens

  ItemDoCaixa? get _itemEscolhido =>
      _escolhido != null && _escolhido! < _carrinho.itens.length ? _carrinho.itens[_escolhido!] : null;

  void _mover(int passo) {
    if (_carrinho.vazio) return;
    setState(() => _escolhido = ((_escolhido ?? _carrinho.itens.length - 1) + passo).clamp(0, _carrinho.itens.length - 1));
    _mostrarEscolhido();
  }

  void _irPara(int indice) {
    if (_carrinho.vazio) return;
    setState(() => _escolhido = indice.clamp(0, _carrinho.itens.length - 1));
    _mostrarEscolhido();
  }

  void _mostrarEscolhido() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_rolagem.hasClients || _escolhido == null) return;
      final alvo = _escolhido! * _alturaDaLinha;
      final visivel = _rolagem.position.viewportDimension;
      final atual = _rolagem.offset;
      if (alvo < atual) {
        _rolagem.jumpTo(alvo);
      } else if (alvo + _alturaDaLinha > atual + visivel) {
        _rolagem.jumpTo((alvo + _alturaDaLinha - visivel).clamp(0, _rolagem.position.maxScrollExtent));
      }
    });
  }

  Future<void> _mudarQuantidade() async {
    final item = _itemEscolhido;
    if (item == null) return _avisar('Passe um produto primeiro.', _Aviso.info);
    final disponivel = emMilesimos(item.produto.saldo) - _carrinho.milesimosDe(item.produto.id) + item.milesimos;
    final nova = await _dialogo<int>(
        QuantidadeDialogo(produto: item.produto, atual: item.milesimos, disponivelEmMilesimos: disponivel));
    if (nova == null || !mounted) return;
    final tinhaDesconto = item.descontoEmCentavos > 0 && nova != item.milesimos;
    setState(() => item.milesimos = nova);
    _avisar('${item.produto.nome}: agora ${item.quantidadeComUnidade}.'
        '${tinhaDesconto ? ' O desconto do item saiu (F7 de novo).' : ''}${_descontoNaVendaQueSaiu()}', _Aviso.sucesso);
  }

  /// Mais ou menos 1 no item escolhido (F5, + e -). Pesado: abre a quantidade.
  void _somar(int unidades) {
    final item = _itemEscolhido;
    if (item == null) return;
    if (item.fracionado) {
      _mudarQuantidade();
      return;
    }
    final nova = item.milesimos + unidades * 1000;
    if (nova <= 0) {
      _cancelarItem();
      return;
    }
    if (nova > emMilesimos(item.produto.saldo)) {
      _avisar('${item.produto.nome}: só tem ${quantidade3(item.produto.saldo)} ${item.produto.unidade.api} no estoque.',
          _Aviso.erro);
      return;
    }
    final tinhaDesconto = item.descontoEmCentavos > 0;
    setState(() => item.milesimos = nova);
    _avisar('${item.produto.nome}: agora ${item.quantidadeComUnidade}.'
        '${tinhaDesconto ? ' O desconto do item saiu (F7 de novo).' : ''}${_descontoNaVendaQueSaiu()}', _Aviso.sucesso);
  }

  /// Desconto no item escolhido (F7), com a senha do gerente.
  Future<void> _descontoNoItem() async {
    final item = _itemEscolhido;
    if (item == null) return _avisar('Passe um produto e escolha o item (↑ ↓) para dar desconto.', _Aviso.info);
    final decidido = await _dialogo<DescontoDecidido>(DescontoDialogo(
      api: widget.api,
      titulo: 'Desconto no item',
      subtitulo: '${item.produto.nome} · ${item.quantidadeComUnidade} = ${dinheiro(deCentavos(item.brutoEmCentavos))}',
      baseEmCentavos: item.brutoEmCentavos,
      atualEmCentavos: item.descontoEmCentavos,
      autorizacao: _carrinho.autorizacao,
    ));
    if (decidido == null || !mounted) return;
    setState(() {
      item.descontoEmCentavos = decidido.centavos;
      if (decidido.autorizacao != null) _carrinho.autorizacao = decidido.autorizacao;
    });
    _avisar(
        (decidido.centavos == 0
                ? '${item.produto.nome}: sem desconto.'
                : '${item.produto.nome}: desconto de ${dinheiro(deCentavos(decidido.centavos))}'
                    ' (autorizado por ${_carrinho.autorizacao?.gerente ?? 'gerente'}).') +
            _descontoNaVendaQueSaiu(),
        _Aviso.sucesso);
  }

  /// Desconto na venda toda (Ctrl+D), sobre o total já com o desconto do cliente.
  /// Dê no fim da compra: se a compra mudar depois, ele sai.
  Future<void> _descontoNaVenda() async {
    if (_carrinho.vazio) return _avisar('Passe os produtos antes de dar desconto na venda.', _Aviso.info);
    final base = _carrinho.totalAntesDoDescontoNaVenda;
    final decidido = await _dialogo<DescontoDecidido>(DescontoDialogo(
      api: widget.api,
      titulo: 'Desconto na venda toda',
      subtitulo: '${_carrinho.itens.length} ${_carrinho.itens.length == 1 ? 'produto' : 'produtos'}'
          ' · total ${dinheiro(deCentavos(base))}',
      baseEmCentavos: base,
      atualEmCentavos: _carrinho.descontoNaVendaEmCentavos,
      autorizacao: _carrinho.autorizacao,
      chaveDoCampo: const Key('descontoNaVenda'),
    ));
    if (decidido == null || !mounted) return;
    setState(() {
      _carrinho.darDescontoNaVenda(decidido.centavos);
      if (decidido.autorizacao != null) _carrinho.autorizacao = decidido.autorizacao;
    });
    _avisar(
        decidido.centavos == 0
            ? 'Venda sem desconto.'
            : 'Desconto de ${dinheiro(deCentavos(decidido.centavos))} na venda toda'
                ' (autorizado por ${_carrinho.autorizacao?.gerente ?? 'gerente'}).',
        _Aviso.sucesso);
  }

  /// Ctrl+L: liga e desliga a lista grande para o cliente conferir a compra.
  void _alternarConferencia() {
    setState(() => _conferencia = !_conferencia);
    _foco.requestFocus();
  }

  // ------------------------------------------------------------ espera, gaveta e cupom

  /// Ctrl+O: com produtos, põe a venda em espera e libera o caixa; com o caixa
  /// livre, retoma uma venda em espera.
  Future<void> _vendaEmEspera() async {
    if (!_carrinho.vazio) {
      if (_emEspera.length >= _maximoEmEspera) {
        return _avisar('Já há $_maximoEmEspera vendas em espera: finalize uma antes de pôr outra.', _Aviso.erro);
      }
      setState(() {
        _emEspera.add(_carrinho.separar());
        _escolhido = null;
      });
      _avisar('Venda posta em espera (${_emEspera.length}). Com o caixa livre, Ctrl+O retoma.', _Aviso.info);
      await _perguntarCliente();
      return;
    }
    if (_emEspera.isEmpty) {
      return _avisar('Não há venda em espera. Com produtos na venda, Ctrl+O põe a venda em espera.', _Aviso.info);
    }
    final indice = _emEspera.length == 1 ? 0 : await _dialogo<int>(VendasEmEsperaDialogo(vendas: _emEspera));
    if (indice == null || !mounted || !_carrinho.vazio) return;
    setState(() {
      _carrinho.retomar(_emEspera.removeAt(indice));
      _escolhido = _carrinho.itens.length - 1;
    });
    _mostrarEscolhido();
    _avisar('Venda retomada${_carrinho.cliente == null ? '' : ' (${_carrinho.cliente!.nome})'}.', _Aviso.sucesso);
  }

  /// Ctrl+S (sangria) ou Ctrl+U (suprimento).
  Future<void> _movimentoDaGaveta({required bool sangria}) async {
    await _atualizarCaixa();   // o dinheiro na gaveta de agora
    if (!mounted) return;
    final feito = await _dialogo<MovimentoDaGaveta>(
        MovimentoDaGavetaDialogo(
            api: widget.api,
            sangria: sangria,
            dinheiroNaGaveta: _caixa?.dinheiroDisponivel,
            chave: sangria ? _chaveDaSangria : _chaveDoSuprimento));
    if (feito == null || !mounted) return;
    _avisar(
        sangria
            ? 'Sangria de ${dinheiro(feito.valor)} registrada: ${feito.motivo}.'
            : 'Suprimento de ${dinheiro(feito.valor)} registrado: ${feito.motivo}.',
        _Aviso.sucesso);
    _atualizarCaixa();
  }

  /// Ctrl+R: reimprime o cupom de qualquer venda pelo número (já vem o da última).
  Future<void> _cupom() async {
    var numero = _ultimaVenda?.numero;
    if (numero == null) {
      // Tela aberta de novo: a última venda do turno vem do relatório.
      try {
        final relatorio = await widget.api.relatorioDoTurno();
        if (relatorio.lista.isNotEmpty) numero = relatorio.lista.first.numero;
      } on ApiException {
        // Sem o número: a pessoa digita.
      }
    }
    if (!mounted) return;
    await _dialogo<void>(CupomDialogo(api: widget.api, numeroInicial: numero, imprimir: widget.imprimir));
  }

  Future<void> _cancelarItem() async {
    final item = _itemEscolhido;
    if (item == null) return _avisar('Não há item para cancelar.', _Aviso.info);
    final sim = await _confirmar(
        'Cancelar o item?', '${item.produto.nome} (${item.quantidadeComUnidade}) sai da venda.', Icons.remove_shopping_cart_outlined);
    if (!sim || !mounted) return;
    setState(() {
      _carrinho.itens.remove(item);
      _escolhido = _carrinho.vazio ? null : (_escolhido! - 1).clamp(0, _carrinho.itens.length - 1);
    });
    _avisar('${item.produto.nome} cancelado.', _Aviso.info);
  }

  Future<void> _cancelarVenda() async {
    if (_carrinho.vazio && _carrinho.cliente == null) return _avisar('Não há venda em andamento.', _Aviso.info);
    final sim = await _confirmar('Cancelar a venda inteira?',
        '${_carrinho.itens.length == 1 ? 'O item sai' : 'Os ${_carrinho.itens.length} itens saem'} e o caixa fica livre. Nada sai do estoque.',
        Icons.delete_sweep_outlined);
    if (!sim || !mounted) return;
    setState(() {
      _carrinho.limpar();
      _escolhido = null;
    });
    _avisar('Venda cancelada.', _Aviso.info);
    await _perguntarCliente();
  }

  Future<bool> _confirmar(String titulo, String texto, IconData icone) async {
    setState(() => _dialogoAberto = true);   // some o "carregando" do campo atrás da janela
    try {
      return await confirmarNoCaixa(context, titulo: titulo, texto: texto, icone: icone, cor: Theme.of(context).colorScheme.error);
    } finally {
      _dialogoAberto = false;
      if (mounted) {
        _foco.requestFocus();
        // O que o celular leu com a janela aberta entra agora.
        if (_fila.isNotEmpty) _processarFila();
      }
    }
  }

  // ------------------------------------------------------------ busca, preço, pagamento

  Future<void> _buscar() async {
    final produto = await _dialogo<ProdutoDoPdv>(BuscaDeProdutoDialogo(api: widget.api));
    if (produto != null) await _lancarAchado(produto);
  }

  Future<void> _consultarPreco() async {
    final produto = await _dialogo<ProdutoDoPdv>(ConsultaDePrecoDialogo(api: widget.api));
    if (produto != null) await _lancarAchado(produto);
  }

  Future<void> _lancarAchado(ProdutoDoPdv produto) async {
    final disponivel = emMilesimos(produto.saldo) - _carrinho.milesimosDe(produto.id);
    final milesimos = aceitaFracaoDoPdv(produto)
        ? await _dialogo<int>(QuantidadeDialogo(produto: produto, disponivelEmMilesimos: disponivel))
        : 1000;
    if (milesimos != null && mounted) _adicionar(produto, milesimos, disponivel);
  }

  Future<void> _pagar() async {
    if (_carrinho.vazio) return _avisar('Passe pelo menos um produto antes do pagamento.', _Aviso.info);
    final venda = await _dialogo<VendaFinalizada>(PagamentoDialogo(api: widget.api, carrinho: _carrinho, chave: _chaveDaVenda));
    if (venda == null || !mounted) return;
    setState(() {
      _ultimaVenda = venda;
      _carrinho.limpar();
      _escolhido = null;
    });
    // Sem troco (cartão, Pix, fiado) a frase não fala de troco.
    _avisar(
        'Venda nº ${venda.numero} concluída${venda.troco > 0 ? ' · troco ${dinheiro(venda.troco)}' : ''} · Ctrl+R imprime o cupom',
        _Aviso.sucesso);
    _atualizarCaixa();
    await _perguntarCliente();
  }

  Future<void> _atualizarCaixa() async {
    try {
      final caixa = await widget.api.caixaAtual();
      if (mounted && caixa != null) setState(() => _caixa = caixa);
    } on ApiException {
      // Só os números do topo: fica com os que já tinha.
    }
  }

  Future<void> _verUltimaVenda() async {
    final venda = _ultimaVenda;
    if (venda == null) return _avisar('Ainda não teve venda nesta abertura da tela.', _Aviso.info);
    await _dialogo<void>(UltimaVendaDialogo(venda: venda));
  }

  /// Ctrl+G: o menu de configuração do PDV. Com a venda em andamento não abre.
  Future<void> _configurar() async {
    if (!_carrinho.vazio) return _avisar('Finalize ou cancele a venda antes de abrir a configuração.', _Aviso.erro);
    setState(() => _dialogoAberto = true);
    try {
      await widget.aoConfigurar!();
    } finally {
      if (mounted) setState(() => _dialogoAberto = false);
    }
    if (mounted) _foco.requestFocus();
  }

  Future<void> _fecharCaixa() async {
    if (!_carrinho.vazio) return _avisar('Finalize ou cancele a venda antes de fechar o caixa.', _Aviso.erro);
    if (_temVendaEmEspera('fechar o caixa')) return;
    final resumo = await _dialogo<FechamentoDeCaixa>(FecharCaixaDialogo(api: widget.api, imprimir: widget.imprimir));
    if (resumo != null && mounted) Navigator.of(context).maybePop();
  }

  void _avisar(String texto, _Aviso tipo) {
    if (!mounted) return;
    setState(() {
      _aviso = texto;
      _tipoDoAviso = tipo;
    });
  }

  // ------------------------------------------------------------ teclado

  KeyEventResult _tecla(FocusNode _, KeyEvent evento) {
    if (_dialogoAberto || evento is KeyUpEvent) return KeyEventResult.ignored;
    final tecla = evento.logicalKey;
    final campoVazio = _entrada.text.isEmpty;
    final ctrl = HardwareKeyboard.instance.isControlPressed;
    final repetida = evento is KeyRepeatEvent;

    // Repetir (segurar a tecla) só vale para andar na lista.
    final setas = {
      LogicalKeyboardKey.arrowUp: () => _mover(-1),
      LogicalKeyboardKey.arrowDown: () => _mover(1),
      LogicalKeyboardKey.pageUp: () => _mover(-10),
      LogicalKeyboardKey.pageDown: () => _mover(10),
    };
    if (setas[tecla] case final acao?) {
      acao();
      return KeyEventResult.handled;
    }
    if (repetida) return KeyEventResult.ignored;

    // Produto ainda entrando (pistola rápida, celular): pagar, cancelar ou sair
    // agora pegaria o carrinho pela metade. Espera a fila terminar.
    final mexeNaVenda = tecla == LogicalKeyboardKey.f10 || tecla == LogicalKeyboardKey.f8 ||
        tecla == LogicalKeyboardKey.f12 || tecla == LogicalKeyboardKey.f7 ||
        (ctrl && (tecla == LogicalKeyboardKey.keyQ || tecla == LogicalKeyboardKey.keyO ||
            tecla == LogicalKeyboardKey.keyD));
    if (mexeNaVenda && (_processando || _fila.isNotEmpty)) {
      _avisar('Aguarde o produto entrar na venda.', _Aviso.info);
      return KeyEventResult.handled;
    }

    final VoidCallback? acao = switch (tecla) {
      LogicalKeyboardKey.f1 => () => _dialogo<void>(const AjudaDoCaixaDialogo()),
      LogicalKeyboardKey.f2 => _buscar,
      LogicalKeyboardKey.f3 => _perguntarCliente,
      LogicalKeyboardKey.f4 => _mudarQuantidade,
      LogicalKeyboardKey.f5 => () => _somar(1),
      LogicalKeyboardKey.f6 => _cancelarItem,
      LogicalKeyboardKey.f7 => _descontoNoItem,
      LogicalKeyboardKey.f8 => _cancelarVenda,
      LogicalKeyboardKey.f9 => _consultarPreco,
      LogicalKeyboardKey.f10 => _pagar,
      LogicalKeyboardKey.f11 => _verUltimaVenda,
      LogicalKeyboardKey.f12 => _fecharCaixa,
      LogicalKeyboardKey.keyQ when ctrl => _sair,
      LogicalKeyboardKey.keyS when ctrl => () => _movimentoDaGaveta(sangria: true),
      LogicalKeyboardKey.keyU when ctrl => () => _movimentoDaGaveta(sangria: false),
      LogicalKeyboardKey.keyO when ctrl => _vendaEmEspera,
      LogicalKeyboardKey.keyR when ctrl => _cupom,
      LogicalKeyboardKey.keyD when ctrl => _descontoNaVenda,
      LogicalKeyboardKey.keyL when ctrl => _alternarConferencia,
      LogicalKeyboardKey.keyG when ctrl && widget.aoConfigurar != null => _configurar,
      LogicalKeyboardKey.escape when campoVazio && _conferencia => _alternarConferencia,
      LogicalKeyboardKey.keyE when ctrl => () => _avisar('A NFC-e ainda não é emitida pelo caixa (Ctrl+E chega numa próxima versão).', _Aviso.info),
      LogicalKeyboardKey.keyK when ctrl => () => _avisar(
          'Para vender no fiado: identifique o cliente (F3), abra o pagamento (F10) e aperte F.', _Aviso.info),
      LogicalKeyboardKey.keyP when ctrl => () => _avisar('Leitura da balança (Ctrl+P) chega numa próxima versão.', _Aviso.info),
      // Esc volta: apaga o que foi digitado (nunca sai do caixa sem querer).
      LogicalKeyboardKey.escape when !campoVazio => _entrada.clear,
      // Pistola configurada para mandar Tab no fim, em vez de Enter.
      LogicalKeyboardKey.tab when !campoVazio => _aoConfirmarEntrada,
      LogicalKeyboardKey.delete when campoVazio => _cancelarItem,
      LogicalKeyboardKey.home when campoVazio => () => _irPara(0),
      LogicalKeyboardKey.end when campoVazio => () => _irPara(_carrinho.itens.length - 1),
      _ when campoVazio && evento.character == '+' => () => _somar(1),
      _ when campoVazio && evento.character == '-' => () => _somar(-1),
      _ => null,
    };
    if (acao == null) return KeyEventResult.ignored;
    acao();
    return KeyEventResult.handled;
  }

  // ------------------------------------------------------------ tela

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _carrinho.vazio && _emEspera.isEmpty,
      onPopInvokedWithResult: (saiu, _) {
        if (saiu) return;
        if (!_carrinho.vazio) {
          _avisar('Finalize (F10) ou cancele a venda (F8) antes de sair do caixa.', _Aviso.erro);
        } else {
          _temVendaEmEspera('sair do caixa');
        }
      },
      child: Scaffold(
        // Escopo: se o campo perder o foco, as teclas F continuam chegando aqui.
        body: FocusScope(
          onKeyEvent: _tecla,
          child: Stack(
            children: [
              const Positioned.fill(child: Fundo()),
              Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (widget.controlador case final c?)
                      ListenableBuilder(
                        listenable: c,
                        builder: (_, _) => c.naReserva ? const _FaixaDaReserva() : const SizedBox.shrink(),
                      ),
                    _Topo(
                      caixa: _caixa,
                      operador: widget.sessao.nome,
                      emVenda: !_carrinho.vazio,
                      emEspera: _emEspera.length,
                      relogioAoVivo: widget.relogioAoVivo,
                      aoAjuda: () => _dialogo<void>(const AjudaDoCaixaDialogo()),
                      aoSair: _sair,
                    ),
                    const SizedBox(height: 14),
                    Expanded(
                      child: _conferencia
                          ? _ConferenciaDoCliente(carrinho: _carrinho, rolagem: _rolagemDaConferencia)
                          : Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Expanded(child: _listaDeItens(context)),
                                const SizedBox(width: 14),
                                SizedBox(width: 390, child: _ladoDireito(context)),
                              ],
                            ),
                    ),
                    const SizedBox(height: 14),
                    _rodape(context),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _listaDeItens(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);
    final cabecalho = tema.textTheme.labelSmall?.copyWith(
        color: cores.textoSuave, fontWeight: FontWeight.w800, letterSpacing: 0.6);

    return Painel(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text('Itens da venda', style: tema.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
              const Spacer(),
              Text('${_carrinho.itens.length} ${_carrinho.itens.length == 1 ? 'produto' : 'produtos'}',
                  style: tema.textTheme.bodySmall?.copyWith(color: cores.textoSuave)),
            ],
          ),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(
              children: [
                SizedBox(width: 34, child: Text('#', style: cabecalho)),
                SizedBox(width: 150, child: Text('CÓDIGO', style: cabecalho)),
                Expanded(child: Text('PRODUTO', style: cabecalho)),
                SizedBox(width: 100, child: Text('QTD', style: cabecalho, textAlign: TextAlign.right)),
                SizedBox(width: 110, child: Text('PREÇO UN.', style: cabecalho, textAlign: TextAlign.right)),
                SizedBox(width: 120, child: Text('TOTAL', style: cabecalho, textAlign: TextAlign.right)),
              ],
            ),
          ),
          Divider(height: 14, color: cores.bordaSolida),
          Expanded(
            child: _carrinho.vazio
                ? _CaixaLivre(cliente: _carrinho.cliente)
                : ListView.builder(
                    key: const Key('itensDaVenda'),
                    controller: _rolagem,
                    itemExtent: _alturaDaLinha,
                    itemCount: _carrinho.itens.length,
                    itemBuilder: (_, i) => _LinhaDoItem(
                      numero: i + 1,
                      item: _carrinho.itens[i],
                      escolhido: i == _escolhido,
                      aoTocar: () => setState(() => _escolhido = i),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _ladoDireito(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);
    final item = _itemEscolhido;
    final cliente = _carrinho.cliente;
    final desconto = _carrinho.descontoEmCentavosDoCliente;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // O item escolhido (o último passado, normalmente), grande.
        Painel(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(item == null ? 'PASSE O PRODUTO' : 'ITEM ${_escolhido! + 1}',
                  style: tema.textTheme.labelSmall?.copyWith(
                      color: cores.textoSuave, fontWeight: FontWeight.w800, letterSpacing: 0.8)),
              const SizedBox(height: 6),
              Text(item?.produto.nome ?? 'Leitor pronto',
                  key: const Key('itemEmDestaque'),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: tema.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
              const SizedBox(height: 4),
              Text(
                item == null
                    ? 'Código de barras, código do produto ou F2 para buscar pelo nome.'
                    : '${item.quantidadeComUnidade} × ${dinheiro(item.produto.preco)}'
                        '${item.descontoEmCentavos > 0 ? ' − ${dinheiro(deCentavos(item.descontoEmCentavos))} de desconto' : ''}',
                style: tema.textTheme.bodyMedium?.copyWith(color: cores.textoSuave, fontFeatures: _numerosTabulares),
              ),
              if (item != null) ...[
                const SizedBox(height: 8),
                Text(dinheiro(deCentavos(item.totalEmCentavos)),
                    style: tema.textTheme.headlineMedium?.copyWith(
                        fontWeight: FontWeight.w900, color: Paleta.destaque, fontFeatures: _numerosTabulares)),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),
        _CartaoDoCliente(cliente: cliente),
        const SizedBox(height: 14),
        Expanded(
          child: Painel(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Linha('Volumes', '${_carrinho.volumes}', chave: const Key('volumes')),
                _Linha('Produtos', '${_carrinho.itens.length}'),
                _Linha('Subtotal', dinheiro(deCentavos(_carrinho.subtotalEmCentavos + _carrinho.descontoEmCentavosDosItens)),
                    chave: const Key('subtotal')),
                if (_carrinho.descontoEmCentavosDosItens > 0)
                  _Linha('Desconto nos itens', '- ${dinheiro(deCentavos(_carrinho.descontoEmCentavosDosItens))}',
                      cor: Colors.green.shade700, chave: const Key('descontoNosItens')),
                if (cliente != null && cliente.descontoPercentual > 0)
                  _Linha('Desconto ${percentualCurto(cliente.descontoPercentual)}', '- ${dinheiro(deCentavos(desconto))}',
                      cor: Colors.green.shade700, chave: const Key('desconto')),
                if (_carrinho.descontoNaVendaEmCentavos > 0)
                  _Linha('Desconto na venda', '- ${dinheiro(deCentavos(_carrinho.descontoNaVendaEmCentavos))}',
                      cor: Colors.green.shade700, chave: const Key('descontoDaVenda')),
                const Spacer(),
                _Total(centavos: _carrinho.totalEmCentavos),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _rodape(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);
    final corDoAviso = switch (_tipoDoAviso) {
      _Aviso.erro => tema.colorScheme.error,
      _Aviso.sucesso => Colors.green.shade700,
      _Aviso.info => cores.textoSuave,
    };
    return Painel(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const Key('entradaDoCaixa'),
            controller: _entrada,
            focusNode: _foco,
            autofocus: true,
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9*,.]'))],
            style: tema.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700, fontFeatures: _numerosTabulares),
            decoration: InputDecoration(
              hintText: 'Código de barras ou código do produto  ·  3* antes multiplica',
              prefixIcon: const Icon(Icons.qr_code_scanner, size: 28),
              suffixIcon: _processando && !_dialogoAberto
                  ? const Padding(
                      padding: EdgeInsets.all(16),
                      child: SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2.5)))
                  : null,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
              contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
            ),
            // O campo fica sempre com o foco: o leitor manda o próximo código logo em seguida.
            onEditingComplete: () {},
            onTapOutside: (_) {},
            onSubmitted: (_) => _aoConfirmarEntrada(),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 22,
            child: Row(
              children: [
                if (_aviso != null) ...[
                  Icon(
                    switch (_tipoDoAviso) {
                      _Aviso.erro => Icons.error_outline,
                      _Aviso.sucesso => Icons.check_circle_outline,
                      _Aviso.info => Icons.info_outline,
                    },
                    size: 18,
                    color: corDoAviso,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(_aviso!,
                        key: const Key('avisoDoCaixa'),
                        overflow: TextOverflow.ellipsis,
                        style: tema.textTheme.bodyMedium?.copyWith(color: corDoAviso, fontWeight: FontWeight.w600)),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 18,
            runSpacing: 6,
            children: [for (final (t, texto) in teclasDaBarra) TeclaVisual(t, texto)],
          ),
        ],
      ),
    );
  }
}

/// 10 vira "10%"; 12.5 vira "12,5%".
String percentualCurto(double v) => '${numeroBr(v, casas: 2)}%';

bool aceitaFracaoDoPdv(ProdutoDoPdv p) => p.unidade == Unidade.kg || p.unidade == Unidade.l;

/// RN-6.5: a faixa amarela enquanto o PDV usa a API reserva.
class _FaixaDaReserva extends StatelessWidget {
  const _FaixaDaReserva();

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('faixaDaReserva'),
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(color: Colors.amber.shade600, borderRadius: BorderRadius.circular(12)),
      child: const Row(
        children: [
          Icon(Icons.warning_amber_rounded, color: Colors.black87),
          SizedBox(width: 10),
          Expanded(
            child: Text(
              'Usando API reserva: a principal não responde. As vendas continuam e serão conferidas na volta.',
              style: TextStyle(color: Colors.black87, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}

class _Topo extends StatelessWidget {
  const _Topo({
    required this.caixa,
    required this.operador,
    required this.emVenda,
    required this.emEspera,
    required this.relogioAoVivo,
    required this.aoAjuda,
    required this.aoSair,
  });

  final SessaoDeCaixa? caixa;
  final String operador;
  final bool emVenda;
  final int emEspera;
  final bool relogioAoVivo;
  final VoidCallback aoAjuda;
  final VoidCallback aoSair;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);
    final c = caixa;
    final corDoEstado = emVenda ? Paleta.destaque : Colors.green.shade600;
    return Painel(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        children: [
          IconButton.filledTonal(
            key: const Key('sairDoCaixa'),
            tooltip: 'Salvar o relatório de vendas e sair (Ctrl+Q)',
            onPressed: aoSair,
            icon: const Icon(Icons.arrow_back),
          ),
          const SizedBox(width: 12),
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(11),
              gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: cores.faixa),
            ),
            child: const Icon(Icons.point_of_sale, color: Colors.white, size: 22),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(c == null ? 'Caixa' : c.caixa,
                    overflow: TextOverflow.ellipsis,
                    style: tema.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                Text(
                  c == null
                      ? operador
                      : '$operador · aberto às ${horaCurta(c.abertaEm)}'
                          ' · ${c.vendas} ${c.vendas == 1 ? 'venda' : 'vendas'}',
                  overflow: TextOverflow.ellipsis,
                  style: tema.textTheme.bodySmall?.copyWith(color: cores.textoSuave),
                ),
              ],
            ),
          ),
          const SizedBox(width: 18),
          Container(
            key: const Key('estadoDoCaixa'),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: corDoEstado.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.circle, size: 9, color: corDoEstado),
                const SizedBox(width: 7),
                Text(emVenda ? 'Venda em andamento' : 'Caixa livre',
                    style: tema.textTheme.labelLarge?.copyWith(color: corDoEstado, fontWeight: FontWeight.w700)),
              ],
            ),
          ),
          if (emEspera > 0) ...[
            const SizedBox(width: 10),
            Container(
              key: const Key('vendasEmEspera'),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.orange.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.pause_circle_outline, size: 16, color: Colors.orange.shade800),
                  const SizedBox(width: 6),
                  Text('$emEspera em espera · Ctrl+O',
                      style: tema.textTheme.labelLarge?.copyWith(color: Colors.orange.shade800, fontWeight: FontWeight.w700)),
                ],
              ),
            ),
          ],
          const Spacer(),
          Relogio(aoVivo: relogioAoVivo),
          const SizedBox(width: 14),
          OutlinedButton.icon(onPressed: aoAjuda, icon: const Icon(Icons.keyboard_outlined, size: 18), label: const Text('Teclas (F1)')),
        ],
      ),
    );
  }
}

class _LinhaDoItem extends StatelessWidget {
  const _LinhaDoItem({required this.numero, required this.item, required this.escolhido, required this.aoTocar});

  final int numero;
  final ItemDoCaixa item;
  final bool escolhido;
  final VoidCallback aoTocar;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);
    final numeros = tema.textTheme.bodyLarge?.copyWith(fontFeatures: _numerosTabulares);
    return Material(
      color: escolhido ? Paleta.destaque.withValues(alpha: 0.12) : Colors.transparent,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: aoTocar,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Row(
            children: [
              SizedBox(
                width: 34,
                child: Text('$numero', style: numeros?.copyWith(color: cores.textoSuave)),
              ),
              SizedBox(
                width: 150,
                child: Text(item.produto.codigoParaMostrar,
                    style: tema.textTheme.bodyMedium?.copyWith(color: cores.textoSuave, fontFeatures: _numerosTabulares)),
              ),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(item.produto.nome,
                        overflow: TextOverflow.ellipsis,
                        style: tema.textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w600)),
                    if (item.descontoEmCentavos > 0)
                      Text('desconto de ${dinheiro(deCentavos(item.descontoEmCentavos))}',
                          style: tema.textTheme.bodySmall?.copyWith(color: Colors.green.shade700, fontWeight: FontWeight.w600)),
                  ],
                ),
              ),
              SizedBox(width: 100, child: Text(item.quantidadeComUnidade, style: numeros, textAlign: TextAlign.right)),
              SizedBox(width: 110, child: Text(dinheiro(item.produto.preco), style: numeros, textAlign: TextAlign.right)),
              SizedBox(
                width: 120,
                child: Text(dinheiro(deCentavos(item.totalEmCentavos)),
                    style: numeros?.copyWith(fontWeight: FontWeight.w800), textAlign: TextAlign.right),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CaixaLivre extends StatelessWidget {
  const _CaixaLivre({required this.cliente});

  final ClienteDoPdv? cliente;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.qr_code_scanner, size: 72, color: Paleta.destaque.withValues(alpha: 0.5)),
          const SizedBox(height: 14),
          Text('Caixa livre', style: tema.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          Text(
            cliente == null ? 'Passe o primeiro produto para começar a venda.' : 'Passe os produtos de ${cliente!.nome}.',
            style: tema.textTheme.bodyLarge?.copyWith(color: cores.textoSuave),
          ),
        ],
      ),
    );
  }
}

class _CartaoDoCliente extends StatelessWidget {
  const _CartaoDoCliente({required this.cliente});

  final ClienteDoPdv? cliente;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);
    final c = cliente;
    final erro = tema.colorScheme.error;
    return Painel(
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          Container(
            constraints: const BoxConstraints(minWidth: 44),
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: (c?.bloqueado ?? false ? erro : Paleta.destaque).withValues(alpha: 0.13),
              borderRadius: BorderRadius.circular(12),
            ),
            child: c == null
                ? Icon(Icons.person_outline, color: Paleta.destaque)
                : Text(c.codigo,
                    style: tema.textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.w900, color: c.bloqueado ? erro : Paleta.destaque, letterSpacing: 0.5)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(c?.nome ?? 'Consumidor',
                    key: const Key('clienteDaVenda'),
                    overflow: TextOverflow.ellipsis,
                    style: tema.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                Text(
                  c == null
                      ? 'Sem cliente · F3 para identificar'
                      : [
                          ?c.cpf,
                          c.descontoPercentual > 0 ? '${percentualCurto(c.descontoPercentual)} de desconto' : 'sem desconto',
                        ].join(' · '),
                  style: tema.textTheme.bodySmall?.copyWith(color: cores.textoSuave),
                ),
                if (c?.bloqueado ?? false)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text('Bloqueado no cadastro: confira com o gerente',
                        style: tema.textTheme.bodySmall?.copyWith(color: erro, fontWeight: FontWeight.w700)),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Linha extends StatelessWidget {
  const _Linha(this.rotulo, this.valor, {this.cor, this.chave});

  final String rotulo;
  final String valor;
  final Color? cor;
  final Key? chave;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Expanded(
            child: Text(rotulo,
                overflow: TextOverflow.ellipsis,
                style: tema.textTheme.bodyLarge?.copyWith(color: cor ?? cores.textoSuave)),
          ),
          const SizedBox(width: 8),
          Text(valor,
              key: chave,
              style: tema.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700, color: cor, fontFeatures: _numerosTabulares)),
        ],
      ),
    );
  }
}

class _Total extends StatelessWidget {
  const _Total({required this.centavos});

  final int centavos;

  @override
  Widget build(BuildContext context) {
    final cores = CoresGerentAll.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: cores.faixa),
        boxShadow: [BoxShadow(color: cores.faixa[1].withValues(alpha: 0.35), blurRadius: 18, offset: const Offset(0, 8))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('TOTAL A PAGAR',
              style: TextStyle(color: Colors.white70, fontWeight: FontWeight.w800, letterSpacing: 1.2, fontSize: 13)),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(dinheiro(deCentavos(centavos)),
                key: const Key('totalDaVenda'),
                style: const TextStyle(
                    color: Colors.white, fontWeight: FontWeight.w900, fontSize: 52, fontFeatures: _numerosTabulares)),
          ),
        ],
      ),
    );
  }
}

/// A compra até agora, em letra grande, para o cliente conferir (Ctrl+L).
/// Sempre mostra o último produto passado: a lista desce sozinha.
class _ConferenciaDoCliente extends StatelessWidget {
  const _ConferenciaDoCliente({required this.carrinho, required this.rolagem});

  final CarrinhoDoCaixa carrinho;
  final ScrollController rolagem;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);
    final grande = tema.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700, fontFeatures: _numerosTabulares);
    final descontos = carrinho.descontoEmCentavosDosItens + carrinho.descontoEmCentavosDoCliente +
        carrinho.descontoNaVendaEmCentavos;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (rolagem.hasClients) rolagem.jumpTo(rolagem.position.maxScrollExtent);
    });

    return Painel(
      key: const Key('conferenciaDoCliente'),
      padding: const EdgeInsets.fromLTRB(26, 20, 26, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.fact_check_outlined, size: 32, color: Paleta.destaque),
              const SizedBox(width: 12),
              Expanded(
                child: Text('Sua compra até agora',
                    style: tema.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w900)),
              ),
              Text('${carrinho.volumes} ${carrinho.volumes == 1 ? 'volume' : 'volumes'}',
                  style: tema.textTheme.titleLarge?.copyWith(color: cores.textoSuave)),
              const SizedBox(width: 18),
              const TeclaVisual('Ctrl+L', 'Voltar'),
            ],
          ),
          Divider(height: 26, color: cores.bordaSolida),
          Expanded(
            child: carrinho.vazio
                ? Center(child: Text('Nenhum produto passado ainda.', style: grande?.copyWith(color: cores.textoSuave)))
                : ListView.separated(
                    controller: rolagem,
                    itemCount: carrinho.itens.length,
                    separatorBuilder: (_, _) => Divider(height: 1, color: cores.bordaSolida),
                    itemBuilder: (_, i) {
                      final item = carrinho.itens[i];
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        child: Row(
                          children: [
                            SizedBox(width: 56, child: Text('${i + 1}', style: grande?.copyWith(color: cores.textoSuave))),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(item.produto.nome, key: Key('conferencia-$i'), style: grande),
                                  if (item.descontoEmCentavos > 0)
                                    Text('desconto de ${dinheiro(deCentavos(item.descontoEmCentavos))}',
                                        style: tema.textTheme.titleMedium?.copyWith(color: Colors.green.shade700)),
                                ],
                              ),
                            ),
                            SizedBox(
                              width: 190,
                              child: Text(item.quantidadeComUnidade,
                                  key: Key('conferenciaQtd-$i'), style: grande, textAlign: TextAlign.right),
                            ),
                            SizedBox(
                              width: 200,
                              child: Text(dinheiro(deCentavos(item.totalEmCentavos)),
                                  style: grande?.copyWith(fontWeight: FontWeight.w900), textAlign: TextAlign.right),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
          Divider(height: 26, color: cores.bordaSolida),
          Row(
            children: [
              if (descontos > 0)
                Text('Descontos: - ${dinheiro(deCentavos(descontos))}',
                    style: tema.textTheme.titleLarge?.copyWith(color: Colors.green.shade700, fontWeight: FontWeight.w700)),
              const Spacer(),
              Text('TOTAL  ', style: tema.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
              Text(dinheiro(deCentavos(carrinho.totalEmCentavos)),
                  key: const Key('totalDaConferencia'),
                  style: tema.textTheme.displaySmall?.copyWith(
                      fontWeight: FontWeight.w900, color: Paleta.destaque, fontFeatures: _numerosTabulares)),
            ],
          ),
        ],
      ),
    );
  }
}
