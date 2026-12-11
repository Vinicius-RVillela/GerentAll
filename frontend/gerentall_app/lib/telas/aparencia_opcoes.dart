import 'package:flutter/material.dart';

import '../aparencia.dart';
import '../tema.dart';

/// A janela "Aparência" (botão da barra de cima): muda sem sair da tela.
class AparenciaDialogo extends StatelessWidget {
  const AparenciaDialogo({super.key});

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 18, 14, 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(Icons.palette_outlined, color: Paleta.destaque),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Aparência',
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
              const Padding(
                padding: EdgeInsets.only(right: 8),
                child: OpcoesDeAparencia(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Tema, cor principal, fonte, tamanho da letra e modo vidro. Qualquer
/// perfil muda; vale para quem está logado, neste computador.
/// Aparece na janela "Aparência" e no fim das Configurações.
class OpcoesDeAparencia extends StatelessWidget {
  const OpcoesDeAparencia({super.key});

  @override
  Widget build(BuildContext context) {
    final a = Aparencia.of(context);
    final cores = CoresGerentAll.of(context);
    final tema = Theme.of(context);

    Widget rotulo(String texto) => Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 6),
      child: Text(
        texto,
        style: tema.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700),
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Vale só para você, neste computador.',
          style: TextStyle(color: cores.textoSuave),
        ),
        rotulo('Tema'),
        SegmentedButton<ModoDoTema>(
          key: const Key('aparenciaTema'),
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(
              value: ModoDoTema.claro,
              icon: Icon(Icons.light_mode_outlined, size: 18),
              label: Text('Claro'),
            ),
            ButtonSegment(
              value: ModoDoTema.escuro,
              icon: Icon(Icons.dark_mode_outlined, size: 18),
              label: Text('Escuro'),
            ),
            ButtonSegment(
              value: ModoDoTema.branco,
              icon: Icon(Icons.crop_square, size: 18),
              label: Text('Branco'),
            ),
          ],
          selected: {a.modo},
          onSelectionChanged: (s) => a.modo = s.first,
        ),
        rotulo('Cor principal'),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final c in CorPrincipal.values)
              _AmostraDeCor(
                cor: c,
                escolhida: c == a.cor,
                aoEscolher: () => a.cor = c,
              ),
          ],
        ),
        rotulo('Fonte'),
        DropdownButtonFormField<FonteDoApp>(
          // A chave muda com a fonte: "Voltar ao padrão" redesenha o campo.
          key: ValueKey('aparenciaFonte-${a.fonte.name}'),
          initialValue: a.fonte,
          isExpanded: true,
          items: [
            for (final f in FonteDoApp.values)
              DropdownMenuItem(
                value: f,
                // Cada opção aparece na própria fonte.
                child: Text(
                  f.nome,
                  style: TextStyle(fontFamily: f.familia),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
          onChanged: (f) {
            if (f != null) a.fonte = f;
          },
        ),
        rotulo('Tamanho da letra'),
        SegmentedButton<double>(
          key: const Key('aparenciaTamanho'),
          showSelectedIcon: false,
          segments: [
            for (final t in tamanhosDaLetra)
              ButtonSegment(value: t, label: Text('${(t * 100).round()}%')),
          ],
          selected: {a.tamanhoDaLetra},
          onSelectionChanged: (s) => a.tamanhoDaLetra = s.first,
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Modo vidro',
                    style: tema.textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    'Janelas translúcidas sobre um fundo colorido. Usa mais a placa de vídeo: '
                    'se o computador ficar lento, deixe desligado.',
                    style: TextStyle(color: cores.textoSuave, fontSize: 12),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Switch(
              key: const Key('aparenciaVidro'),
              value: a.vidro,
              onChanged: (v) => a.vidro = v,
            ),
          ],
        ),
        const SizedBox(height: 6),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            key: const Key('aparenciaPadrao'),
            onPressed: a.restaurarPadrao,
            icon: const Icon(Icons.restart_alt, size: 18),
            label: const Text('Voltar ao padrão'),
          ),
        ),
      ],
    );
  }
}

/// Uma bolinha de cor para escolher a cor principal.
class _AmostraDeCor extends StatelessWidget {
  const _AmostraDeCor({
    required this.cor,
    required this.escolhida,
    required this.aoEscolher,
  });

  final CorPrincipal cor;
  final bool escolhida;
  final VoidCallback aoEscolher;

  @override
  Widget build(BuildContext context) {
    final borda = Theme.of(context).colorScheme.onSurface;
    return Semantics(
      button: true,
      selected: escolhida,
      label: 'Cor ${cor.nome}',
      child: Tooltip(
        message: cor.nome,
        child: InkWell(
          key: Key('cor-${cor.name}'),
          onTap: aoEscolher,
          customBorder: const CircleBorder(),
          child: Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: cor.cor,
              shape: BoxShape.circle,
              border: Border.all(
                color: escolhida ? borda : Colors.transparent,
                width: 2.5,
              ),
            ),
            child: escolhida
                ? const Icon(Icons.check, color: Colors.white, size: 18)
                : null,
          ),
        ),
      ),
    );
  }
}
