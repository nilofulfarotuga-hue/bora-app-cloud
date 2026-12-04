// Viagem 03/12/2026 (Bloco 4): no painel da loja, quando o MESMO estafeta
// leva 2 ou 3 pedidos desta loja, diz quais e com que letra — as mesmas da app
// do estafeta — para a loja entregar o saco certo ("A — Bruna, B — Luís").
// Lê parceiro_viagem_do_pedido; sem resposta ou com um só pedido não desenha nada.

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../l10n/tr.dart';
import '../models/viagem_model.dart';
import 'viagem_widgets.dart';

/// "O estafeta leva 2 pedidos: A — Bruna, B — Luís". null = não mostrar.
@visibleForTesting
String? textoViagemParceiro(List<ViagemPedido> pedidos) {
  if (pedidos.length < 2) return null;
  final lista = pedidos.map((p) => p.rotulo).join(', ');
  return 'O estafeta leva {0} pedidos: {1}'.trArgs(['${pedidos.length}', lista]);
}

class ViagemParceiroLetras extends StatefulWidget {
  const ViagemParceiroLetras({super.key, required this.orderId, this.estado});

  final String orderId;

  /// Muda quando o pedido muda (relê).
  final String? estado;

  @override
  State<ViagemParceiroLetras> createState() => _ViagemParceiroLetrasState();
}

class _ViagemParceiroLetrasState extends State<ViagemParceiroLetras> {
  List<ViagemPedido> _pedidos = const [];
  String? _chave;

  @override
  void initState() {
    super.initState();
    _ler();
  }

  @override
  void didUpdateWidget(covariant ViagemParceiroLetras oldWidget) {
    super.didUpdateWidget(oldWidget);
    _ler();
  }

  Future<void> _ler() async {
    final chave = '${widget.orderId}|${widget.estado}';
    if (chave == _chave) return;
    _chave = chave;
    try {
      final r = await Supabase.instance.client
          .rpc('parceiro_viagem_do_pedido', params: {'p_order_id': widget.orderId});
      if (r is! Map || r['ok'] != true) return;
      final lista = ((r['pedidos'] as List?) ?? const [])
          .whereType<Map>()
          .map((m) => ViagemPedido.fromJson(Map<String, dynamic>.from(m)))
          .toList();
      if (mounted) setState(() => _pedidos = lista);
    } catch (_) {
      // Sem a função ou sem rede: não mostra nada.
    }
  }

  @override
  Widget build(BuildContext context) {
    final texto = textoViagemParceiro(_pedidos);
    if (texto == null) return const SizedBox.shrink();
    final este = _pedidos.where((p) => p.orderId == widget.orderId).firstOrNull;
    return Container(
      key: const Key('viagem_parceiro_letras'),
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF7ED),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFF97316)),
      ),
      child: Row(
        children: [
          if (este != null) ...[
            LetraPedido(letra: este.letra, cor: este.cor, tamanho: 34),
            const SizedBox(width: 10),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(texto, style: const TextStyle(fontWeight: FontWeight.w700)),
                if (este != null)
                  Text('Este é o saco {0}. Escreva a letra no saco.'.trArgs([este.letra]),
                      style: const TextStyle(fontSize: 13)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
