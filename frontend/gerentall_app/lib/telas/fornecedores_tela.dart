import 'dart:async';

import 'package:flutter/material.dart';

import '../api/api_cliente.dart';
import '../modelos/fornecedor.dart';

/// Lista de fornecedores com busca por nome ou CNPJ.
class FornecedoresTela extends StatefulWidget {
  const FornecedoresTela({super.key, required this.api});

  final ApiCliente api;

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

    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 24, 28, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Fornecedores', style: tema.textTheme.headlineMedium),
          const SizedBox(height: 4),
          Text(
            'Quem vende para o mercadinho',
            style: tema.textTheme.bodyMedium
                ?.copyWith(color: tema.colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _busca,
                  onChanged: _aoDigitar,
                  decoration: const InputDecoration(
                    hintText: 'Buscar por nome ou CNPJ',
                    prefixIcon: Icon(Icons.search),
                  ),
                ),
              ),
              const SizedBox(width: 16),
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
          const SizedBox(height: 16),
          Expanded(child: _conteudo(tema)),
        ],
      ),
    );
  }

  Widget _conteudo(ThemeData tema) {
    if (_carregando) {
      return const Center(child: CircularProgressIndicator());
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
    return ListView.separated(
      padding: const EdgeInsets.only(bottom: 24),
      itemCount: _fornecedores.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (_, i) => _CartaoFornecedor(fornecedor: _fornecedores[i]),
    );
  }
}

class _CartaoFornecedor extends StatelessWidget {
  const _CartaoFornecedor({required this.fornecedor});

  final Fornecedor fornecedor;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = tema.colorScheme;
    final f = fornecedor;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            CircleAvatar(
              radius: 24,
              backgroundColor: cores.primaryContainer,
              child: Text(
                f.nomeExibicao.characters.first.toUpperCase(),
                style: TextStyle(
                  color: cores.onPrimaryContainer,
                  fontWeight: FontWeight.w700,
                  fontSize: 18,
                ),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(f.nomeExibicao, style: tema.textTheme.titleMedium),
                  if (f.nomeFantasia != null)
                    Text(f.razaoSocial, style: tema.textTheme.bodySmall),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 16,
                    runSpacing: 4,
                    children: [
                      _Info(icone: Icons.badge_outlined, texto: f.cnpjFormatado),
                      if (f.telefone != null)
                        _Info(icone: Icons.phone_outlined, texto: f.telefone!),
                      if (f.email != null)
                        _Info(icone: Icons.mail_outline, texto: f.email!),
                    ],
                  ),
                ],
              ),
            ),
            Chip(
              label: Text(f.ativo ? 'Ativo' : 'Inativo'),
              backgroundColor:
                  f.ativo ? cores.secondaryContainer : cores.errorContainer,
              side: BorderSide.none,
            ),
          ],
        ),
      ),
    );
  }
}

class _Info extends StatelessWidget {
  const _Info({required this.icone, required this.texto});

  final IconData icone;
  final String texto;

  @override
  Widget build(BuildContext context) {
    final cor = Theme.of(context).colorScheme.onSurfaceVariant;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icone, size: 16, color: cor),
        const SizedBox(width: 4),
        Text(texto, style: TextStyle(color: cor)),
      ],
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
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icone, size: 56, color: tema.colorScheme.outline),
          const SizedBox(height: 12),
          Text(titulo, style: tema.textTheme.titleLarge),
          const SizedBox(height: 4),
          Text(texto, textAlign: TextAlign.center),
          if (acao != null) ...[const SizedBox(height: 16), acao!],
        ],
      ),
    );
  }
}
