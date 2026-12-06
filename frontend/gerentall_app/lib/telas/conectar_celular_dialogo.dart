import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../api/api_cliente.dart';
import '../modelos/conexao_celular.dart';
import '../tema.dart';
import '../widgets/fundo.dart';

/// Computador: mostra o QR code que o celular lê na tela de login para
/// achar a API na rede da loja e saber qual certificado aceitar.
class ConectarCelularDialogo extends StatefulWidget {
  const ConectarCelularDialogo({super.key, required this.api});

  final ApiCliente api;

  @override
  State<ConectarCelularDialogo> createState() => _ConectarCelularDialogoState();
}

class _ConectarCelularDialogoState extends State<ConectarCelularDialogo> {
  late final Future<ConexaoDoCelular> _conexao = widget.api.conexaoDoCelular();

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);

    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      child: SizedBox(
        width: 460,
        child: Painel(
          padding: const EdgeInsets.fromLTRB(28, 18, 18, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text('Conectar celular',
                        style: tema.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
                  ),
                  IconButton(
                    tooltip: 'Fechar',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(right: 10),
                child: FutureBuilder<ConexaoDoCelular>(
                  future: _conexao,
                  builder: (context, estado) {
                    if (estado.connectionState != ConnectionState.done) {
                      return const Padding(
                        padding: EdgeInsets.all(32),
                        child: Center(child: CircularProgressIndicator(semanticsLabel: 'Consultando a API…')),
                      );
                    }
                    if (estado.hasError) {
                      final erro = estado.error;
                      return _Recado(erro is ApiException ? erro.mensagem : 'Não foi possível consultar a API.',
                          erro: true);
                    }
                    final conexao = estado.data!;
                    final convite = conexao.convite;
                    if (convite == null) {
                      return _Recado(
                        conexao.ativa
                            ? 'A API não achou nenhuma rede local neste computador. '
                                'Ligue o Wi-Fi ou o cabo de rede e abra de novo.'
                            : 'A API não está atendendo na rede da loja. Reinstale com '
                                'scripts/instalar-linux.sh (ele liga), ou ponha '
                                "RedeDaLoja__Ativa='true' em ~/.config/gerentall/api.env e reinicie a API.",
                        erro: true,
                      );
                    }
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'No celular, abra o GerentAll e toque em “Conectar à loja (ler QR code)”. '
                          'O celular precisa estar no mesmo Wi-Fi deste computador.',
                          style: TextStyle(color: cores.textoSuave, height: 1.4),
                        ),
                        const SizedBox(height: 16),
                        Center(
                          child: Container(
                            // Fundo branco sempre: no modo escuro a câmera não lê QR claro no escuro.
                            color: Colors.white,
                            padding: const EdgeInsets.all(12),
                            child: QrImageView(
                              key: const Key('qrCelular'),
                              data: convite.paraQr(),
                              size: 240,
                              semanticsLabel: 'QR code para conectar o celular',
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        Text('Endereços: ${convite.enderecos.join('  ·  ')}',
                            style: TextStyle(color: cores.textoSuave, fontSize: 12)),
                        const SizedBox(height: 4),
                        SelectableText(
                          'Certificado: ${_agrupado(convite.certificado)}',
                          style: TextStyle(color: cores.textoSuave, fontSize: 11, fontFamily: 'monospace'),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// "ab12cd34…" em grupos de 4, para conferir com os olhos se precisar.
  static String _agrupado(String hex) =>
      [for (var i = 0; i < hex.length; i += 4) hex.substring(i, i + 4)].join(' ');
}

class _Recado extends StatelessWidget {
  const _Recado(this.texto, {this.erro = false});

  final String texto;
  final bool erro;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Text(texto,
            style: TextStyle(
              color: erro ? Theme.of(context).colorScheme.error : null,
              height: 1.4,
            )),
      );
}
