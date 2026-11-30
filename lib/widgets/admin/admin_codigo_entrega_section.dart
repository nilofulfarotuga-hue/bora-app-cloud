// Painel admin (PT-BR) — "Fecha com código" no detalhe do pedido
// (30/11/2026, missão pin-pagamento-misto). Caso real: pedido 531f02be pago
// 27,19 € com saldo Bora e 0,33 € em dinheiro fechou sem o código do cliente.
// Regra (a mesma do servidor, order_precisa_codigo): se qualquer parte foi paga
// online — saldo, tokens, crédito de menu, cartão/MB Way — a entrega só fecha
// com o código. Mostra também as tentativas de código (delivery_pin_attempts,
// leitura só admin pela RLS dpa_admin_read). O botão de emergência "entregue
// sem código" continua no topo do pedido.
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/app_spacing.dart';
import '../../models/order_model.dart';
import '../../utils/hora_lisboa.dart';

class AdminCodigoEntregaSection extends StatelessWidget {
  const AdminCodigoEntregaSection({
    super.key,
    required this.order,
    this.carregarTentativas,
  });

  /// Linha do pedido como o detalhe a lê (colunas de `orders`).
  final Map<String, dynamic> order;

  /// Só para testes.
  final Future<List<Map<String, dynamic>>> Function(String orderId)?
      carregarTentativas;

  static int _cents(Object? v) => (v as num?)?.toInt() ?? 0;

  /// true = só fecha com o código do cliente.
  static bool fechaComCodigo(Map<String, dynamic> o) {
    final metodo = o['payment_method'] as String? ?? 'cash';
    return precisaCodigoEntregaRegra(
      paymentMethod: metodo == 'cash'
          ? PaymentMethod.cash
          : (metodo == 'mbway' ? PaymentMethod.mbway : PaymentMethod.card),
      saldoCents: _cents(o['wallet_applied_cents']),
      tokensCents: _cents(o['tokens_applied_value_cents']),
      menuCents: _cents(o['menu_credit_applied_cents']),
      cartaoCents: _cents(o['stripe_charge_cents']),
    );
  }

  /// Porquê, em palavras do painel.
  static String motivo(Map<String, dynamic> o) {
    final metodo = o['payment_method'] as String? ?? 'cash';
    if (metodo != 'cash') return 'pago online ($metodo)';
    final partes = <String>[
      if (_cents(o['wallet_applied_cents']) > 0) 'saldo Bora',
      if (_cents(o['tokens_applied_value_cents']) > 0) 'tokens',
      if (_cents(o['menu_credit_applied_cents']) > 0) 'crédito de menu',
      if (_cents(o['stripe_charge_cents']) > 0) 'cartão',
    ];
    if (partes.isEmpty) return '100% em dinheiro';
    return 'dinheiro + ${partes.join(', ')} (pago em parte online)';
  }

  static Future<List<Map<String, dynamic>>> _doServidor(String orderId) async {
    final r = await Supabase.instance.client
        .from('delivery_pin_attempts')
        .select('pin_ok, created_at')
        .eq('order_id', orderId)
        .order('created_at');
    return List<Map<String, dynamic>>.from(r as List);
  }

  @override
  Widget build(BuildContext context) {
    final orderId = order['id'] as String?;
    final comCodigo = fechaComCodigo(order);
    return Card(
      key: const Key('admin_codigo_entrega'),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Radii.lg),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Código de entrega',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            Text(
              'Fecha com código: ${comCodigo ? 'sim' : 'não'}',
              key: const Key('admin_fecha_com_codigo'),
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            Text(motivo(order),
                style: TextStyle(fontSize: 12, color: Colors.grey.shade700)),
            const SizedBox(height: 8),
            if (orderId != null)
              FutureBuilder<List<Map<String, dynamic>>>(
                future: (carregarTentativas ?? _doServidor)(orderId),
                builder: (context, snap) {
                  if (snap.connectionState != ConnectionState.done) {
                    return const Text('Tentativas de código: a carregar…');
                  }
                  if (snap.hasError) {
                    return Text('Tentativas de código: erro ao ler (${snap.error})',
                        style: const TextStyle(fontSize: 12));
                  }
                  final t = snap.data ?? const [];
                  if (t.isEmpty) {
                    return const Text('Tentativas de código: nenhuma');
                  }
                  final erradas = t.where((e) => e['pin_ok'] != true).length;
                  final certas = t.length - erradas;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Tentativas de código: ${t.length} '
                        '($certas certa${certas == 1 ? '' : 's'}, '
                        '$erradas errada${erradas == 1 ? '' : 's'})',
                        key: const Key('admin_tentativas_codigo'),
                      ),
                      for (final e in t)
                        Text(
                          '${dataHoraLisboa(e['created_at'])} · '
                          '${e['pin_ok'] == true ? 'certo' : 'errado'}',
                          style: TextStyle(
                              fontSize: 12, color: Colors.grey.shade700),
                        ),
                    ],
                  );
                },
              ),
          ],
        ),
      ),
    );
  }
}
