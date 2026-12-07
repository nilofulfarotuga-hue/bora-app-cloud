import 'package:flutter/material.dart';

import '../config/app_colors.dart';
import '../l10n/tr.dart';
import '../services/entrega_vizinhos_service.dart';
import '../services/interruptores_app.dart';

/// nota-90 B35 (06/12/2026) — aviso "Entrega de vizinhos" (app cliente, PT-PT).
///
/// Dois usos, os dois somem por completo com `feature_entrega_vizinhos`
/// desligado (nasce desligado) ou sem resposta do servidor:
///  * [EntregaVizinhosAviso.checkout]: no carrinho, quando há um vizinho da
///    mesma loja: "pagas metade da taxa de entrega". O valor mostrado é o que o
///    servidor aplica (metade de [taxaCents], arredondada como no servidor).
///  * [EntregaVizinhosAviso.pedido]: no acompanhamento, depois de os dois
///    pedidos saírem juntos: "devolvemos X € à tua carteira".
/// Nunca mostra nada do vizinho (o servidor nem o devolve).
///
/// Encaixe por fazer (ficheiros de outra sessão/ramo): pôr o `.checkout` no
/// `cart_screen.dart` por baixo da taxa de entrega e o `.pedido` no
/// `order_tracking_screen.dart`. Ver docs/propostas/nota-90-2026-12-05/b35/COMO-APLICAR.md.
class EntregaVizinhosAviso extends StatefulWidget {
  const EntregaVizinhosAviso.checkout({
    super.key,
    required String this.restaurantId,
    required String this.addressId,
    required int this.taxaCents,
    this.serviceType = 'restaurant',
    this.servico,
    this.ligadoParaTeste,
  }) : orderId = null;

  const EntregaVizinhosAviso.pedido({
    super.key,
    required String this.orderId,
    this.servico,
    this.ligadoParaTeste,
  })  : restaurantId = null,
        addressId = null,
        taxaCents = null,
        serviceType = 'restaurant';

  final String? restaurantId;
  /// Morada guardada do cliente (`client_addresses.id`) para onde vai o pedido.
  final String? addressId;
  final int? taxaCents;
  final String serviceType;
  final String? orderId;

  /// Para testes: serviço com RPC falsa.
  final EntregaVizinhosService? servico;

  /// Para testes: salta a leitura do interruptor.
  final bool? ligadoParaTeste;

  @override
  State<EntregaVizinhosAviso> createState() => _EntregaVizinhosAvisoState();
}

class _EntregaVizinhosAvisoState extends State<EntregaVizinhosAviso> {
  late final EntregaVizinhosService _servico = widget.servico ?? EntregaVizinhosService();
  String? _texto;

  @override
  void initState() {
    super.initState();
    _ler();
  }

  Future<void> _ler() async {
    final ligado = widget.ligadoParaTeste ?? await InterruptoresApp.instance.ligado(InterruptoresApp.entregaVizinhos);
    if (!ligado || !mounted) return;
    String? texto;
    if (widget.orderId != null) {
      final c = await _servico.devolvidoNoPedido(widget.orderId!);
      if (c != null) {
        texto = 'Entrega de vizinhos: o teu pedido seguiu com outro da mesma loja. Devolvemos {0} à tua carteira.'
            .trArgs([eurosVizinhos(c)]);
      }
    } else {
      final ok = await _servico.elegivelNoCheckout(
        restaurantId: widget.restaurantId!,
        addressId: widget.addressId!,
        serviceType: widget.serviceType,
      );
      if (ok) {
        final taxa = widget.taxaCents ?? 0;
        texto = taxa > 0
            ? 'Entrega de vizinhos: alguém perto de ti pediu nesta loja. Pagas só metade da taxa de entrega ({0}).'
                .trArgs([eurosVizinhos(metadeTaxaVizinhosCents(taxa))])
            : 'Entrega de vizinhos: alguém perto de ti pediu nesta loja. Pagas só metade da taxa de entrega.'.tr;
      }
    }
    if (mounted && texto != null) setState(() => _texto = texto);
  }

  @override
  Widget build(BuildContext context) {
    final t = _texto;
    if (t == null) return const SizedBox.shrink();
    return Semantics(
      container: true,
      label: t,
      child: Container(
        key: const Key('entrega_vizinhos_aviso'),
        margin: const EdgeInsets.symmetric(vertical: 8),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppColors.primary.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.primary.withValues(alpha: 0.3)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.people_alt_outlined, color: AppColors.primary),
            const SizedBox(width: 10),
            Expanded(child: ExcludeSemantics(child: Text(t))),
          ],
        ),
      ),
    );
  }
}
