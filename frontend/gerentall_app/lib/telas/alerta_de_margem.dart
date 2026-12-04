import 'package:flutter/material.dart';

import '../api/api_cliente.dart';
import '../modelos/produto.dart';
import '../modelos/relatorios.dart';
import '../tema.dart';
import '../widgets/fundo.dart';

/// Um alerta de margem: "Custo subiu 20% (R$ 20,00 → R$ 24,00): a margem caiu
/// de 18,3% para 5%", com o botão para reajustar pelo preço sugerido.
class CartaoDeAlertaDeMargem extends StatefulWidget {
  const CartaoDeAlertaDeMargem({super.key, required this.api, required this.alerta, this.aoReajustar});

  final ApiCliente api;
  final AlertaDeMargem alerta;

  /// Depois que o preço novo foi gravado.
  final VoidCallback? aoReajustar;

  @override
  State<CartaoDeAlertaDeMargem> createState() => _CartaoDeAlertaDeMargemState();
}

class _CartaoDeAlertaDeMargemState extends State<CartaoDeAlertaDeMargem> {
  bool _gravando = false;
  double? _aplicado;
  String? _erro;

  Future<void> _reajustar(double preco) async {
    setState(() {
      _gravando = true;
      _erro = null;
    });
    try {
      await widget.api.alterarPrecoDeVenda(widget.alerta.produtoId, preco);
      if (!mounted) return;
      setState(() => _aplicado = preco);
      widget.aoReajustar?.call();
    } on ApiException catch (e) {
      if (mounted) setState(() => _erro = e.mensagem);
    } finally {
      if (mounted) setState(() => _gravando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.alerta;
    final cores = CoresGerentAll.of(context);
    final erro = Theme.of(context).colorScheme.error;
    final sugerido = a.precoSugerido;
    return Cartao(
      key: Key('alertaMargem${a.codigo}'),
      child: Row(children: [
        Icon(Icons.trending_up, color: a.margemAgoraPercentual < 0 ? erro : Paleta.laranja),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${codigoInterno(a.codigo)} · ${a.nome}', style: const TextStyle(fontWeight: FontWeight.w700)),
            Text(a.frase, style: TextStyle(color: cores.textoSuave, fontSize: 12.5)),
            if (_erro != null) Text(_erro!, style: TextStyle(color: erro, fontSize: 12)),
          ]),
        ),
        const SizedBox(width: 12),
        if (_aplicado != null)
          Row(children: [
            const Icon(Icons.check_circle, size: 18, color: Color(0xFF3FB27F)),
            const SizedBox(width: 6),
            Text('Agora ${dinheiro(_aplicado!)}', style: const TextStyle(fontWeight: FontWeight.w700)),
          ])
        else if (sugerido != null)
          Tooltip(
            message: 'Hoje vende por ${dinheiro(a.precoVenda)}. Esse preço devolve a margem de '
                '${percentual(a.margemAntesPercentual)} com o custo novo.',
            child: FilledButton(
              key: Key('reajustar${a.codigo}'),
              onPressed: _gravando ? null : () => _reajustar(sugerido),
              child: Text('Reajustar para ${dinheiro(sugerido)}'),
            ),
          ),
      ]),
    );
  }
}

/// Depois de importar uma nota: os produtos cujo custo subiu e o preço não.
class AlertasDeMargemDialogo extends StatelessWidget {
  const AlertasDeMargemDialogo({super.key, required this.api, required this.alertas});

  final ApiCliente api;
  final List<AlertaDeMargem> alertas;

  static Future<void> mostrar(BuildContext context, ApiCliente api, List<AlertaDeMargem> alertas) =>
      showDialog<void>(context: context, builder: (_) => AlertasDeMargemDialogo(api: api, alertas: alertas));

  @override
  Widget build(BuildContext context) {
    final cores = CoresGerentAll.of(context);
    return AlertDialog(
      title: Row(children: [
        const Icon(Icons.warning_amber_rounded, color: Paleta.laranja),
        const SizedBox(width: 8),
        Text(alertas.length == 1 ? 'O custo de 1 produto subiu' : 'O custo de ${alertas.length} produtos subiu'),
      ]),
      content: SizedBox(
        width: 720,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('A nota trouxe custo maior e o preço de venda continua o mesmo. Reajuste agora ou depois, '
              'em Relatórios › Margens.', style: TextStyle(color: cores.textoSuave)),
          const SizedBox(height: 12),
          Flexible(
            child: ListView.separated(
              shrinkWrap: true,
              itemCount: alertas.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (_, i) => CartaoDeAlertaDeMargem(api: api, alerta: alertas[i]),
            ),
          ),
        ]),
      ),
      actions: [
        TextButton(
          key: const Key('fecharAlertasMargem'),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Fechar'),
        ),
      ],
    );
  }
}
