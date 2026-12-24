// Adenda 1 do Danilo (14/11/2026): a entrega do cliente ficou na fila do
// estafeta (ele está a acabar outro pedido). O cliente vê-o aqui e recebe o
// mesmo aviso por notificação (gatilho trg_fila_avisar_cliente, um por pedido).
// Só pedidos de ENTREGA — o Favor nunca avisa (o cliente escolheu a janela de
// até 3 h).
//
// Viagem 03/12/2026: primeiro pergunta à viagem do estafeta
// (cliente_viagem_do_pedido) — "O estafeta tem mais 1 entrega antes da sua"
// e a hora prevista vinda da viagem. Sem viagem, fica o aviso de 14/11
// (cliente_fila_do_meu_pedido). Sem resposta não desenha nada.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/order_model.dart';
import '../l10n/tr.dart';

/// Texto do aviso a partir da resposta de cliente_viagem_do_pedido. null = não mostrar.
@visibleForTesting
String? textoViagemCliente(Map<dynamic, dynamic>? r) {
  if (r == null || r['ok'] != true || r['ativo'] != true) return null;
  final antes = (r['entregas_antes'] as num?)?.toInt() ?? 0;
  if (antes <= 0) return null;
  final eta = DateTime.tryParse('${r['eta'] ?? ''}')?.toLocal();
  final estimada = r['tempo_estimado'] != false;
  final hora = eta == null
      ? ''
      : ' Chega por volta das {0}{1}:{2}.'.trArgs([estimada ? '~' : '', eta.hour.toString().padLeft(2, '0'), eta.minute.toString().padLeft(2, '0')]);
  final quantas = antes == 1 ? 'mais 1 entrega'.tr : 'mais {0} entregas'.trArgs([antes]);
  return 'O estafeta tem {0} antes da sua.{1}'.trArgs([quantas, hora]);
}

class AvisoEstafetaNoutroPedido extends StatefulWidget {
  const AvisoEstafetaNoutroPedido({super.key, required this.order});

  final OrderModel order;

  @override
  State<AvisoEstafetaNoutroPedido> createState() =>
      _AvisoEstafetaNoutroPedidoState();
}

class _AvisoEstafetaNoutroPedidoState extends State<AvisoEstafetaNoutroPedido> {
  String? _texto;
  String? _chaveLida;

  /// Enquanto o aviso está à vista, volta a perguntar a cada minuto (a viagem
  /// do estafeta anda e a hora prevista muda).
  Timer? _reler;

  @override
  void dispose() {
    _reler?.cancel();
    super.dispose();
  }

  void _acertarReleitura() {
    if (_texto != null && _aplicavel) {
      _reler ??= Timer.periodic(const Duration(seconds: 60), (_) {
        _chaveLida = null;
        _ler();
      });
    } else {
      _reler?.cancel();
      _reler = null;
    }
  }

  // 24/12/2026 (Danilo): loja não parceira só depois da compra finalizada —
  // antes disso o cliente nem sabe que há estafeta ([clientCanSeeDriver]).
  bool get _aplicavel =>
      widget.order.clientCanSeeDriver &&
      widget.order.serviceType != OrderServiceType.errand &&
      (widget.order.status == OrderStatus.driverAccepted ||
          widget.order.status == OrderStatus.pickedUp ||
          widget.order.status == OrderStatus.onTheWay);

  @override
  void initState() {
    super.initState();
    _ler();
  }

  @override
  void didUpdateWidget(covariant AvisoEstafetaNoutroPedido oldWidget) {
    super.didUpdateWidget(oldWidget);
    _ler();
  }

  Future<void> _ler() async {
    // Uma leitura por estado do pedido (o realtime reconstrói muitas vezes).
    final chave = '${widget.order.id}|${widget.order.status.name}';
    if (_chaveLida == chave) return;
    _chaveLida = chave;
    if (!_aplicavel) {
      if (_texto != null && mounted) setState(() => _texto = null);
      _acertarReleitura();
      return;
    }
    String? novo;
    try {
      final r = await Supabase.instance.client.rpc('cliente_viagem_do_pedido',
          params: {'p_order_id': widget.order.id});
      novo = textoViagemCliente(r is Map ? r : null);
    } catch (_) {
      // Sem a função da viagem: o aviso de 14/11.
    }
    if (novo == null && widget.order.status == OrderStatus.driverAccepted) {
      try {
        final res = await Supabase.instance.client.rpc(
            'cliente_fila_do_meu_pedido',
            params: {'p_order_id': widget.order.id});
        if (res is Map && res['em_espera'] == true) {
          novo = 'O estafeta está noutro pedido perto de si. Assim que o terminar, segue para o seu.'.tr;
        }
      } catch (_) {
        // Sem rede: não mostra nada.
      }
    }
    if (mounted && novo != _texto) setState(() => _texto = novo);
    if (mounted) _acertarReleitura();
  }

  @override
  Widget build(BuildContext context) {
    final texto = _texto;
    if (texto == null || !_aplicavel) return const SizedBox.shrink();
    return Container(
      key: const Key('aviso_estafeta_noutro_pedido'),
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.blue.shade50,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.blue.shade200),
      ),
      child: Row(
        children: [
          Icon(Icons.delivery_dining, color: Colors.blue.shade700),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              texto,
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}
