import 'dart:async';

import 'package:flutter/material.dart';

import '../api/api_cliente.dart';
import '../modelos/fornecedor.dart';
import '../tema.dart';
import '../widgets/fundo.dart';

/// Lista de fornecedores em cartões, no estilo do quadro do Jira,
/// com busca por nome ou CNPJ e filtro de inativos.
class FornecedoresTela extends StatefulWidget {
  const FornecedoresTela({super.key, required this.api, this.aoSessaoExpirar});

  final ApiCliente api;

  /// Chamado quando a API recusa o token (401): o app volta para o login.
  final VoidCallback? aoSessaoExpirar;

  @override
  State<FornecedoresTela> createState() => _FornecedoresTelaState();
}

class _FornecedoresTelaState extends State<FornecedoresTela> {
  final _busca = TextEditingController();
  Timer? _espera;
  bool _incluirInativos = false;

  bool _carregando = true;
  String? _erro;
  List<Fornecedor> _fornecedores = [];

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  @override
  void dispose() {
    _espera?.cancel();
    _busca.dispose();
    super.dispose();
  }

  Future<void> _carregar() async {
    setState(() {
      _carregando = true;
      _erro = null;
    });
    try {
      final lista = await widget.api.listarFornecedores(
        busca: _busca.text,
        incluirInativos: _incluirInativos,
      );
      if (!mounted) return;
      setState(() => _fornecedores = lista);
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.sessaoExpirada && widget.aoSessaoExpirar != null) {
        widget.aoSessaoExpirar!();
        return;
      }
      setState(() => _erro = e.mensagem);
    } finally {
      if (mounted) setState(() => _carregando = false);
    }
  }

  /// Espera a pessoa parar de digitar por 400 ms antes de buscar,
  /// para não mandar uma requisição a cada letra.
  void _aoDigitar(String _) {
    _espera?.cancel();
    _espera = Timer(const Duration(milliseconds: 400), _carregar);
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 22, 24, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text('Fornecedores',
                  style: tema.textTheme.headlineSmall
                      ?.copyWith(fontWeight: FontWeight.w800)),
              const SizedBox(width: 10),
              if (!_carregando && _erro == null)
                _Contador(quantidade: _fornecedores.length),
            ],
          ),
          const SizedBox(height: 2),
          Text('Quem vende para o mercadinho',
              style: tema.textTheme.bodyMedium?.copyWith(color: cores.textoSuave)),
          const SizedBox(height: 18),
          Row(
            children: [
              SizedBox(
                width: 320,
                child: TextField(
                  controller: _busca,
                  onChanged: _aoDigitar,
                  decoration: const InputDecoration(
                    hintText: 'Buscar por nome ou CNPJ…',
                    prefixIcon: Icon(Icons.search, size: 20),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              FilterChip(
                label: const Text('Mostrar inativos'),
                selected: _incluirInativos,
                onSelected: (valor) {
                  setState(() => _incluirInativos = valor);
                  _carregar();
                },
              ),
            ],
          ),
          const SizedBox(height: 18),
          Expanded(child: _conteudo()),
        ],
      ),
    );
  }

  Widget _conteudo() {
    if (_carregando) {
      return const Center(
        child: CircularProgressIndicator(color: Paleta.laranja),
      );
    }
    if (_erro != null) {
      return _Aviso(
        icone: Icons.cloud_off,
        titulo: 'Não deu para carregar',
        texto: _erro!,
        acao: FilledButton.icon(
          onPressed: _carregar,
          icon: const Icon(Icons.refresh),
          label: const Text('Tentar de novo'),
        ),
      );
    }
    if (_fornecedores.isEmpty) {
      return const _Aviso(
        icone: Icons.search_off,
        titulo: 'Nenhum fornecedor encontrado',
        texto: 'Tente outra busca ou cadastre um fornecedor.',
      );
    }
    // Cartões em grade: quantas colunas couberem, cada uma com até 380 px.
    return GridView.builder(
      padding: const EdgeInsets.only(bottom: 24),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 380,
        mainAxisExtent: 142,
        crossAxisSpacing: 12,
        mainAxisSpacing: 12,
      ),
      itemCount: _fornecedores.length,
      itemBuilder: (_, i) => _CartaoFornecedor(fornecedor: _fornecedores[i]),
    );
  }
}

class _Contador extends StatelessWidget {
  const _Contador({required this.quantidade});

  final int quantidade;

  @override
  Widget build(BuildContext context) {
    final cores = CoresGerentAll.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
      decoration: BoxDecoration(
        color: cores.controleFundo,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: cores.controleBorda),
      ),
      child: Text('$quantidade',
          style: TextStyle(color: cores.textoSuave, fontWeight: FontWeight.w700)),
    );
  }
}

class _CartaoFornecedor extends StatelessWidget {
  const _CartaoFornecedor({required this.fornecedor});

  final Fornecedor fornecedor;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);
    final f = fornecedor;

    return Cartao(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            f.nomeExibicao,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: tema.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
          ),
          if (f.nomeFantasia != null)
            Text(
              f.razaoSocial,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: tema.textTheme.bodySmall?.copyWith(color: cores.textoSuave),
            ),
          const SizedBox(height: 8),
          Row(
            children: [
              _Etiqueta(ativo: f.ativo),
              if (f.telefone != null) ...[
                const SizedBox(width: 12),
                Icon(Icons.phone_outlined, size: 15, color: cores.textoSuave),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    f.telefone!,
                    overflow: TextOverflow.ellipsis,
                    style: tema.textTheme.bodySmall?.copyWith(color: cores.textoSuave),
                  ),
                ),
              ],
            ],
          ),
          const Spacer(),
          Row(
            children: [
              Icon(Icons.badge_outlined, size: 16, color: Paleta.laranja),
              const SizedBox(width: 5),
              Text(
                f.cnpjFormatado,
                style: tema.textTheme.bodySmall?.copyWith(
                  fontWeight: FontWeight.w600,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const Spacer(),
              // A "foto" do fornecedor: a inicial do nome, como os avatares do Jira.
              CircleAvatar(
                radius: 14,
                backgroundColor: Paleta.ardosia,
                child: Text(
                  f.nomeExibicao.characters.first.toUpperCase(),
                  style: const TextStyle(
                    color: Paleta.pessego,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// A etiqueta colorida do cartão, como as "ACCOUNTS"/"BILLING" do Jira.
class _Etiqueta extends StatelessWidget {
  const _Etiqueta({required this.ativo});

  final bool ativo;

  @override
  Widget build(BuildContext context) {
    final cores = CoresGerentAll.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: ativo ? cores.etiquetaAtivo : cores.etiquetaInativo,
        borderRadius: BorderRadius.circular(5),
      ),
      child: Text(
        ativo ? 'Ativo' : 'Inativo',
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w800,
          color: ativo ? cores.etiquetaAtivoTexto : cores.etiquetaInativoTexto,
        ),
      ),
    );
  }
}

class _Aviso extends StatelessWidget {
  const _Aviso({
    required this.icone,
    required this.titulo,
    required this.texto,
    this.acao,
  });

  final IconData icone;
  final String titulo;
  final String texto;
  final Widget? acao;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icone, size: 52, color: cores.textoSuave),
          const SizedBox(height: 12),
          Text(titulo, style: tema.textTheme.titleLarge),
          const SizedBox(height: 4),
          Text(texto,
              textAlign: TextAlign.center,
              style: TextStyle(color: cores.textoSuave)),
          if (acao != null) ...[const SizedBox(height: 16), acao!],
        ],
      ),
    );
  }
}
