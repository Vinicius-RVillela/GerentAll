// Copyright 2026 Vinícius Ribeiro Villela
// SPDX-License-Identifier: Apache-2.0

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/api_cliente.dart';
import '../modelos/fiscal.dart';
import '../modelos/sessao.dart';
import '../servidores.dart';
import '../tema.dart';
import '../textos/privacidade.dart';
import '../versao.dart';
import '../widgets/fundo.dart';
import 'aparencia_opcoes.dart';
import 'atualizacao_dialogo.dart';
import 'banco_de_dados_dialogo.dart';
import 'conectar_celular_dialogo.dart';
import 'loja_dialogo.dart';

const _linkDoCodigo = 'https://github.com/Vinicius-RVillela/GerentAll';
const _linkDaLicenca = 'https://www.apache.org/licenses/LICENSE-2.0';
const _copyright = '© 2026 Vinícius Ribeiro Villela';

/// Dados da loja, servidor, versões, banco de dados (Admin), privacidade e LGPD, e troca de servidor.
class ConfiguracoesTela extends StatefulWidget {
  const ConfiguracoesTela({
    super.key,
    required this.api,
    required this.sessao,
    required this.servidor,
    required this.aoTrocarServidor,
  });

  final ApiCliente api;
  final Sessao sessao;
  final PreferenciasDeServidor servidor;

  /// Chamado depois de escolher outro servidor: o app volta para o login.
  final VoidCallback aoTrocarServidor;

  @override
  State<ConfiguracoesTela> createState() => _ConfiguracoesTelaState();
}

class _ConfiguracoesTelaState extends State<ConfiguracoesTela> {
  bool? _online;
  String? _versaoApi;
  String? _ambiente;
  Loja? _loja;
  bool _lojaCarregada = false;

  @override
  void initState() {
    super.initState();
    _consultar();
    _carregarLoja();
  }

  Future<void> _carregarLoja() async {
    Loja? loja;
    try {
      loja = await widget.api.buscarLoja();
    } on ApiException {
      loja = null;
    }
    if (!mounted) return;
    setState(() {
      _loja = loja;
      _lojaCarregada = true;
    });
  }

  Future<void> _editarLoja() async {
    final salva = await showDialog<Loja>(
      context: context,
      builder: (_) => LojaDialogo(api: widget.api, loja: _loja),
    );
    if (salva != null && mounted) setState(() => _loja = salva);
  }

  Future<void> _consultar() async {
    final online = await widget.api.testarConexao();
    String? versao, ambiente;
    try {
      final v = await widget.api.versaoDaApi();
      versao = v.versao;
      ambiente = v.ambiente;
    } on ApiException {
      versao = null;
    }
    if (!mounted) return;
    setState(() {
      _online = online;
      _versaoApi = versao;
      _ambiente = ambiente;
    });
  }

  Future<void> _trocarServidor() async {
    final trocou = await showDialog<bool>(
      context: context,
      builder: (_) =>
          TrocarServidorDialogo(api: widget.api, servidor: widget.servidor),
    );
    if (trocou == true) widget.aoTrocarServidor();
  }

  void _abrirDocumento(String titulo, List<Secao> secoes) {
    showDialog<void>(
      context: context,
      builder: (_) => DocumentoDialogo(titulo: titulo, secoes: secoes),
    );
  }

  void _abrirLicencaECreditos() {
    showDialog<void>(
      context: context,
      builder: (_) => const _LicencaDialogo(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);
    final teste = widget.api.servidorDeTeste;

    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 22, 24, 24),
      children: [
        Text(
          'Configurações',
          style: tema.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          'Aparência, loja, servidor, versão do programa e privacidade',
          style: TextStyle(color: cores.textoSuave),
        ),
        const SizedBox(height: 18),
        Wrap(
          spacing: 14,
          runSpacing: 14,
          children: [
            _Bloco(
              icone: Icons.storefront_outlined,
              titulo: 'Dados da loja',
              children: [
                if (!_lojaCarregada)
                  const _Linha('Loja', 'Carregando…')
                else if (_loja == null)
                  Text(
                    'Ainda não cadastrados. O resumo fiscal dos fornecedores precisa da UF e do município.',
                    style: TextStyle(color: cores.textoSuave, height: 1.4),
                  )
                else ...[
                  _Linha('Nome', _loja!.nome),
                  _Linha(
                    'Local',
                    [
                      ?_loja!.municipio,
                      ?_loja!.uf,
                    ].join(' / ').ifEmpty('Não informado'),
                  ),
                  _Linha('Regime', _loja!.regime?.rotulo ?? 'Não informado'),
                  _Linha(
                    'Inscrição estadual',
                    _loja!.inscricaoEstadual ?? 'Não informada',
                  ),
                  _Linha(
                    'NFC-e',
                    _loja!.pendenciasNfce.isEmpty
                        ? 'Pronta (${_loja!.ambienteNfce.rotulo.toLowerCase()})'
                        : 'Faltam ${_loja!.pendenciasNfce.length} dados',
                    cor: _loja!.pendenciasNfce.isEmpty
                        ? null
                        : tema.colorScheme.error,
                  ),
                  if (_loja!.pendenciasNfce.isNotEmpty)
                    Padding(
                      key: const Key('pendenciasNfce'),
                      padding: const EdgeInsets.only(top: 2, bottom: 4),
                      child: Text(
                        _loja!.pendenciasNfce.join('\n'),
                        style: TextStyle(
                          color: cores.textoSuave,
                          fontSize: 12,
                          height: 1.4,
                        ),
                      ),
                    ),
                  _Linha(
                    'Imposto · cartão · fixas',
                    '${_pct(_loja!.impostoVendaPercentual)} · ${_pct(_loja!.taxaCartaoPercentual)} · ${_pct(_loja!.despesasFixasPercentual)}',
                  ),
                ],
                const SizedBox(height: 10),
                Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton.icon(
                    key: const Key('editarLoja'),
                    onPressed: _editarLoja,
                    icon: const Icon(Icons.edit_outlined, size: 18),
                    label: const Text('Editar dados da loja'),
                  ),
                ),
              ],
            ),
            _Bloco(
              icone: Icons.dns_outlined,
              titulo: 'Servidor',
              children: [
                _Linha(
                  'Conectado a',
                  teste ? 'Servidor de teste' : 'Servidor principal',
                ),
                _Linha('Endereço', widget.api.baseUrl),
                _Linha(
                  'Situação',
                  switch (_online) {
                    null => 'Verificando…',
                    true => 'Online',
                    false => 'Sem resposta',
                  },
                  cor: switch (_online) {
                    // Verde que se lê no cartão claro e no escuro (o pêssego sumia no claro).
                    true => tema.brightness == Brightness.dark ? Colors.green.shade300 : Colors.green.shade800,
                    false => tema.colorScheme.error,
                    null => null,
                  },
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: _trocarServidor,
                      icon: const Icon(Icons.swap_horiz, size: 18),
                      label: const Text('Trocar servidor'),
                    ),
                    // O coletor (conferir e inventário) é da gestão.
                    if (widget.sessao.ehGestao)
                      OutlinedButton.icon(
                        key: const Key('conectarCelular'),
                        onPressed: () => showDialog<void>(
                          context: context,
                          builder: (_) =>
                              ConectarCelularDialogo(api: widget.api),
                        ),
                        icon: const Icon(Icons.qr_code_2, size: 18),
                        label: const Text('Conectar celular'),
                      ),
                  ],
                ),
              ],
            ),
            _Bloco(
              icone: Icons.info_outline,
              titulo: 'Sobre o GerentAll',
              children: [
                _Linha('Versão do programa', versaoDoApp),
                _Linha(
                  'Versão da API',
                  _online == null
                      ? 'Verificando…'
                      : (_versaoApi ?? 'Indisponível'),
                ),
                if (_ambiente != null) _Linha('Ambiente da API', _ambiente!),
                _Linha(
                  'Usuário',
                  '${widget.sessao.nome} (${widget.sessao.perfil})',
                ),
                const _Linha('Desenvolvido por', 'Vinícius Ribeiro Villela'),
                const _Linha('Copyright', _copyright),
                const _Linha('Código-fonte', _linkDoCodigo),
                const _Linha('Licença', 'Apache 2.0 ($_linkDaLicenca)'),
                const _Linha(
                  'Contato',
                  'https://www.linkedin.com/in/vinicius-ribeiro-villela-b2364341a/',
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      key: const Key('copiarLink'),
                      onPressed: () async {
                        await Clipboard.setData(
                          const ClipboardData(text: _linkDoCodigo),
                        );
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Link copiado.')),
                          );
                        }
                      },
                      icon: const Icon(Icons.copy, size: 18),
                      label: const Text('Copiar link do código'),
                    ),
                    OutlinedButton.icon(
                      key: const Key('verLicencaECreditos'),
                      onPressed: _abrirLicencaECreditos,
                      icon: const Icon(Icons.gavel_outlined, size: 18),
                      label: const Text('Licença e créditos'),
                    ),
                  ],
                ),
                if (widget.sessao.ehAdministrador) ...[
                  const SizedBox(height: 10),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Tooltip(
                      message: _online == true
                          ? ''
                          : 'A API precisa estar no ar',
                      child: OutlinedButton.icon(
                        key: const Key('procurarAtualizacoes'),
                        onPressed: _online == true
                            ? () => showDialog<void>(
                                context: context,
                                barrierDismissible: false,
                                builder: (_) =>
                                    AtualizacaoDialogo(api: widget.api),
                              )
                            : null,
                        icon: const Icon(Icons.system_update_alt, size: 18),
                        label: const Text('Procurar atualizações'),
                      ),
                    ),
                  ),
                ],
              ],
            ),
            if (widget.sessao.ehAdministrador)
              _Bloco(
                icone: Icons.storage_outlined,
                titulo: 'Banco de dados',
                children: [
                  Text(
                    'Backup automático todo dia, cópia para guardar fora do computador, '
                    'verificação do banco e restauração de um backup.',
                    style: TextStyle(color: cores.textoSuave, height: 1.4),
                  ),
                  const SizedBox(height: 10),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Tooltip(
                      message: _online == true
                          ? ''
                          : 'A API precisa estar no ar',
                      child: OutlinedButton.icon(
                        key: const Key('abrirBancoDeDados'),
                        onPressed: _online == true
                            ? () => showDialog<void>(
                                context: context,
                                barrierDismissible: false,
                                builder: (_) =>
                                    BancoDeDadosDialogo(api: widget.api),
                              )
                            : null,
                        icon: const Icon(Icons.backup_outlined, size: 18),
                        label: const Text('Backup e restauração'),
                      ),
                    ),
                  ),
                ],
              ),
            _Bloco(
              icone: Icons.privacy_tip_outlined,
              titulo: 'Privacidade e LGPD',
              children: [
                Text(
                  'Como o GerentAll trata os dados pessoais, seus direitos pela '
                  'Lei Geral de Proteção de Dados e as regras de uso do sistema.',
                  style: TextStyle(color: cores.textoSuave, height: 1.4),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: () => _abrirDocumento(
                        'Política de privacidade',
                        politicaDePrivacidade,
                      ),
                      icon: const Icon(Icons.shield_outlined, size: 18),
                      label: const Text('Política de privacidade'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () =>
                          _abrirDocumento('Termos de uso', termosDeUso),
                      icon: const Icon(Icons.description_outlined, size: 18),
                      label: const Text('Termos de uso'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  'Atualizados em $dataDosTextos',
                  style: TextStyle(color: cores.textoSuave, fontSize: 12),
                ),
              ],
            ),
            // No fim: o botão "Aparência" da barra de cima abre o mesmo numa janela.
            const _Bloco(
              icone: Icons.palette_outlined,
              titulo: 'Aparência',
              children: [OpcoesDeAparencia()],
            ),
          ],
        ),
      ],
    );
  }
}

class _Bloco extends StatelessWidget {
  const _Bloco({
    required this.icone,
    required this.titulo,
    required this.children,
  });

  final IconData icone;
  final String titulo;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    return SizedBox(
      width: 380,
      child: Cartao(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(icone, size: 20, color: Paleta.destaque),
                const SizedBox(width: 8),
                Text(
                  titulo,
                  style: tema.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            ...children,
          ],
        ),
      ),
    );
  }
}

class _Linha extends StatelessWidget {
  const _Linha(this.rotulo, this.valor, {this.cor});

  final String rotulo;
  final String valor;
  final Color? cor;

  @override
  Widget build(BuildContext context) {
    final cores = CoresGerentAll.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 160,
            child: Text(rotulo, style: TextStyle(color: cores.textoSuave)),
          ),
          Expanded(
            child: SelectableText(
              valor,
              style: TextStyle(fontWeight: FontWeight.w600, color: cor),
            ),
          ),
        ],
      ),
    );
  }
}

/// Mostra a política de privacidade ou os termos de uso.
class DocumentoDialogo extends StatelessWidget {
  const DocumentoDialogo({
    super.key,
    required this.titulo,
    required this.secoes,
  });

  final String titulo;
  final List<Secao> secoes;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);
    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640, maxHeight: 640),
        child: Painel(
          padding: const EdgeInsets.fromLTRB(28, 18, 18, 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      titulo,
                      style: tema.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Fechar',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              Text(
                'Atualizado em $dataDosTextos',
                style: TextStyle(color: cores.textoSuave, fontSize: 12),
              ),
              const SizedBox(height: 12),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.only(right: 10),
                  children: [
                    for (final secao in secoes) ...[
                      Text(
                        secao.titulo,
                        style: tema.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: Paleta.destaque,
                        ),
                      ),
                      const SizedBox(height: 4),
                      SelectableText(
                        secao.texto,
                        style: const TextStyle(height: 1.45),
                      ),
                      const SizedBox(height: 16),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Mostra autoria, copyright e obrigações de atribuição da Licença Apache 2.0.
class _LicencaDialogo extends StatelessWidget {
  const _LicencaDialogo();

  // Resumo informativo da licença, em português. O que vale é o texto
  // oficial, em inglês, no arquivo LICENSE do código-fonte.
  static const _secoes = <(String, String)>[
    (
      'Autoria original',
      'GerentAll, versão $versaoDoApp\n'
          '$_copyright.\n\n'
          'Criado e desenvolvido originalmente por Vinícius Ribeiro Villela.\n'
          'Código-fonte oficial: $_linkDoCodigo',
    ),
    (
      'O que a Licença Apache 2.0 permite',
      'O GerentAll é distribuído sob a Licença Apache, Versão 2.0 '
          '($_linkDaLicenca). Ela permite, sem custo:\n'
          '• usar o programa, inclusive para fins comerciais;\n'
          '• estudar e modificar o código-fonte;\n'
          '• redistribuir o programa, original ou modificado, e sublicenciá-lo;\n'
          '• usar as patentes do autor necessárias para o programa (seção 3).',
    ),
    (
      'O que é obrigatório ao redistribuir (seção 4)',
      'Quem redistribuir o GerentAll, modificado ou não, deve:\n'
          '• (a) entregar junto uma cópia da Licença Apache 2.0;\n'
          '• (b) marcar de forma visível os arquivos que alterou;\n'
          '• (c) manter os avisos de copyright, patente, marca e atribuição do '
          'código-fonte original;\n'
          '• (d) manter o arquivo NOTICE, com o nome do autor original, '
          'Vinícius Ribeiro Villela. É permitido acrescentar avisos próprios, '
          'sem alterar ou remover os originais.',
    ),
    (
      'Nome e marca (seção 6)',
      'A licença não concede direito de usar o nome "GerentAll" nem a sua '
          'identidade visual como marca de outro produto, exceto o uso razoável '
          'para indicar a origem do software e reproduzir o arquivo NOTICE.',
    ),
    (
      'Sem garantia (seções 7 e 8)',
      'O GerentAll é fornecido "no estado em que se encontra", sem garantias '
          'de qualquer tipo. O autor não responde por danos decorrentes do uso, '
          'salvo quando a lei aplicável exigir.',
    ),
    (
      'Texto que vale',
      'Este resumo é informativo e não substitui a licença. Em caso de '
          'dúvida, vale o texto oficial, em inglês, no arquivo LICENSE.',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);
    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640, maxHeight: 540),
        child: Painel(
          padding: const EdgeInsets.fromLTRB(28, 18, 18, 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Licença e créditos',
                      style: tema.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Fechar',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              Text(
                _copyright,
                style: TextStyle(color: cores.textoSuave, fontSize: 12),
              ),
              const SizedBox(height: 12),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.only(right: 10),
                  children: [
                    for (final (titulo, texto) in _secoes) ...[
                      Text(
                        titulo,
                        style: tema.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: Paleta.destaque,
                        ),
                      ),
                      const SizedBox(height: 4),
                      SelectableText(
                        texto,
                        style: const TextStyle(height: 1.45),
                      ),
                      const SizedBox(height: 16),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Escolhe outro servidor. Ao confirmar, salva a escolha e devolve true:
/// a tela de Configurações encerra a sessão e o app pede login de novo.
class TrocarServidorDialogo extends StatefulWidget {
  const TrocarServidorDialogo({
    super.key,
    required this.api,
    required this.servidor,
  });

  final ApiCliente api;
  final PreferenciasDeServidor servidor;

  @override
  State<TrocarServidorDialogo> createState() => _TrocarServidorDialogoState();
}

class _TrocarServidorDialogoState extends State<TrocarServidorDialogo> {
  late bool _teste = !widget.api.servidorDeTeste;
  late final _url = TextEditingController(text: widget.servidor.urlTeste);
  String? _erro;
  String? _resultado;
  bool _testando = false;

  @override
  void dispose() {
    _url.dispose();
    super.dispose();
  }

  String get _urlEscolhida => _teste ? _url.text.trim() : urlPrincipal;

  Future<void> _testar() async {
    if (_teste && validarUrl(_url.text) != null) {
      setState(() => _erro = validarUrl(_url.text));
      return;
    }
    setState(() {
      _testando = true;
      _erro = null;
      _resultado = null;
    });
    // Testa sem mexer no servidor em uso: um cliente separado só para isso.
    final ok = await ApiCliente(baseUrl: _urlEscolhida).testarConexao();
    if (!mounted) return;
    setState(() {
      _testando = false;
      _resultado = ok
          ? 'A API respondeu.'
          : 'A API não respondeu nesse endereço.';
    });
  }

  Future<void> _confirmar() async {
    if (_teste) {
      final erro = validarUrl(_url.text);
      if (erro != null) {
        setState(() => _erro = erro);
        return;
      }
    }
    widget.servidor
      ..usarTeste = _teste
      ..urlTeste = _url.text.trim();
    await widget.servidor.salvar();
    if (mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);

    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      child: SizedBox(
        width: 440,
        child: Painel(
          padding: const EdgeInsets.fromLTRB(28, 18, 18, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Trocar servidor',
                      style: tema.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Fechar',
                    onPressed: () => Navigator.of(context).pop(false),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(right: 10, bottom: 16),
                child: Text(
                  'Ao trocar, você sai desta conta e entra de novo no servidor escolhido.',
                  style: TextStyle(color: cores.textoSuave),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(right: 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SegmentedButton<bool>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(value: false, label: Text('Principal')),
                        ButtonSegment(
                          value: true,
                          label: Text('Servidor de teste'),
                        ),
                      ],
                      selected: {_teste},
                      onSelectionChanged: (s) => setState(() {
                        _teste = s.first;
                        _erro = null;
                        _resultado = null;
                      }),
                    ),
                    const SizedBox(height: 14),
                    if (_teste)
                      TextField(
                        key: const Key('urlTrocarServidor'),
                        controller: _url,
                        onChanged: (_) => setState(() => _resultado = null),
                        decoration: const InputDecoration(
                          labelText: 'Endereço do servidor de teste',
                          hintText: 'http://100.x.y.z:8090',
                          prefixIcon: Icon(Icons.link, size: 20),
                        ),
                      )
                    else
                      Text(
                        'Endereço: $urlPrincipal',
                        style: TextStyle(color: cores.textoSuave),
                      ),
                    if (_teste && semCriptografia(_url.text)) ...[
                      const SizedBox(height: 6),
                      Text(
                        mensagemSemCriptografia,
                        style: TextStyle(
                          color: tema.colorScheme.error,
                          fontSize: 12,
                        ),
                      ),
                    ],
                    if (_erro != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        _erro!,
                        style: TextStyle(color: tema.colorScheme.error),
                      ),
                    ],
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        TextButton.icon(
                          onPressed: _testando ? null : _testar,
                          icon: const Icon(Icons.wifi_tethering, size: 18),
                          label: const Text('Testar conexão'),
                        ),
                        if (_resultado != null)
                          Flexible(
                            child: Text(
                              _resultado!,
                              style: TextStyle(
                                color: cores.textoSuave,
                                fontSize: 12,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    FilledButton(
                      onPressed: _confirmar,
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(46),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      child: const Text('Trocar e entrar de novo'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

extension on String {
  String ifEmpty(String outro) => isEmpty ? outro : this;
}

String _pct(double v) =>
    '${v.toStringAsFixed(2).replaceAll('.', ',').replaceFirst(RegExp(r',?0+$'), '')}%';