import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../utils/euros.dart';

/// Painel (PT-BR) — conta líquida da compra de mercado (07/12/2026, missão
/// acerto-compra-mercado). Lê `admin_acerto_compra` (a conta que o fecho do
/// talão grava em `order_purchase_acerto`) e mostra cada parte, o resultado e a
/// conferência do talão contra o pedido.
///
/// Botão "Devolver saldo ao cartão": quando a compra deixou dinheiro no saldo
/// do cliente e ele prefere no cartão. 1) reembolso na Stripe pela Edge `refund`
/// (a mesma do resto do painel); 2) só com o `re_…` na mão,
/// `admin_acerto_devolvido_cartao` tira esse valor do saldo e regista.
/// Sem conta gravada não desenha nada.
class AdminAcertoCompraSection extends StatefulWidget {
  const AdminAcertoCompraSection({super.key, required this.orderId});

  final String orderId;

  @override
  State<AdminAcertoCompraSection> createState() => _AdminAcertoCompraSectionState();
}

class _AdminAcertoCompraSectionState extends State<AdminAcertoCompraSection> {
  Map<String, dynamic>? _a;
  bool _ocupado = false;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  static int _int(Object? v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;

  Future<void> _carregar() async {
    try {
      final r = await Supabase.instance.client
          .rpc('admin_acerto_compra', params: {'p_order_id': widget.orderId});
      if (!mounted) return;
      setState(() => _a = r is Map ? Map<String, dynamic>.from(r) : null);
    } catch (e) {
      debugPrint('[AdminAcertoCompra] ${widget.orderId}: $e');
    }
  }

  Future<void> _devolverAoCartao(int cents) async {
    final a = _a!;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Devolver saldo ao cartão?'),
        content: Text('Vai estornar ${eurCents(cents)} no cartão do cliente (Stripe) e tirar o mesmo valor do saldo Bora dele.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Devolver')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _ocupado = true);
    String msg;
    try {
      final res = await Supabase.instance.client.functions.invoke('refund', body: {
        'paymentIntentId': a['payment_intent_id'],
        'amount': cents / 100,
        'orderId': widget.orderId,
        'userId': a['user_id'],
      });
      final refundId = res.data is Map ? (res.data as Map)['refundId'] as String? : null;
      if (refundId == null || !refundId.startsWith('re_')) {
        msg = 'A Stripe não devolveu: ${res.data}';
      } else {
        await Supabase.instance.client.rpc('admin_acerto_devolvido_cartao', params: {
          'p_order_id': widget.orderId,
          'p_cents': cents,
          'p_refund_id': refundId,
        });
        msg = 'Devolvido ${eurCents(cents)} ao cartão ($refundId).';
      }
    } catch (e) {
      msg = 'Falhou: $e';
    }
    if (!mounted) return;
    setState(() => _ocupado = false);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    _carregar();
  }

  static String _sinal(int c) => c > 0 ? '+${eurCents(c)}' : (c < 0 ? '−${eurCents(-c)}' : eurCents(0));

  static const _vias = {
    'carteira': 'Devolvido ao saldo do cliente',
    'cartao_a_menos': 'Cobrado só o valor certo no cartão (nada foi para o saldo)',
    'cartao_pendente': 'A cobrar no cartão (aguarda a Stripe)',
    'cartao_cobrado': 'Cobrado no cartão',
    'bora_assume': 'A Bora assumiu a diferença',
    'dinheiro': 'Pago em dinheiro ao entregador',
    'sem_diferenca': 'Sem diferença',
  };

  @override
  Widget build(BuildContext context) {
    final a = _a;
    if (a == null) return const SizedBox.shrink();
    final pendenteCartao = _int(a['devolvido_saldo_cents']) - _int(a['devolvido_cartao_cents']);
    final pi = '${a['payment_intent_id'] ?? ''}';
    final conf = a['conferencia'] is Map ? a['conferencia'] as Map : null;
    Widget l(String k, String v) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(children: [Expanded(child: Text(k)), Text(v)]),
        );
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Conta líquida da compra (talão)', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
            const SizedBox(height: 6),
            if (a['acerto_via'] != null) ...[
              l('Em falta (devolvido)', _sinal(-_int(a['falta_cents']))),
              l('Substituições (talão + margem − preço da app)', _sinal(_int(a['substituido_cents']))),
              l('Acrescentados (com margem)', _sinal(_int(a['acrescentado_cents']))),
              l('Ajuste de peso', _sinal(_int(a['peso_cents']))),
              l('Sacos', _sinal(_int(a['sacos_cents']))),
              const Divider(),
              l('Líquido', _sinal(_int(a['liquido_cents']))),
              l('Total antes → final', '${eurCents(_int(a['total_antes_cents']))} → ${eurCents(_int(a['total_final_cents']))}'),
              l('Resultado', _vias['${a['acerto_via']}'] ?? '${a['acerto_via']}'),
              if (_int(a['devolvido_cartao_cents']) > 0)
                l('Já devolvido ao cartão', eurCents(_int(a['devolvido_cartao_cents']))),
              if (a['saldo_livre_cents'] != null) l('Saldo livre do cliente agora', eurCents(_int(a['saldo_livre_cents']))),
              if (a['resumo'] != null) Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('O que o cliente viu: ${a['resumo']}', style: const TextStyle(fontStyle: FontStyle.italic)),
              ),
            ],
            if (conf != null) ...[
              const SizedBox(height: 8),
              const Text('Conferência do talão x pedido', style: TextStyle(fontWeight: FontWeight.w600)),
              if ((conf['comprado_sem_talao'] as List? ?? const []).isNotEmpty)
                Text('Marcado comprado e fora do talão: ${(conf['comprado_sem_talao'] as List).join(', ')}'),
              if ((conf['linhas_fora_do_pedido'] as List? ?? const []).isNotEmpty)
                Text('No talão e fora do pedido: ${(conf['linhas_fora_do_pedido'] as List).join(', ')}'),
              if (conf['sacos_sugeridos'] != null)
                Text('Sacos: talão ${conf['sacos_talao']}, app ${conf['sacos_app']}'),
            ],
            if (pendenteCartao > 0 && pi.startsWith('pi_'))
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: FilledButton.icon(
                  onPressed: _ocupado ? null : () => _devolverAoCartao(pendenteCartao),
                  icon: const Icon(Icons.credit_card),
                  label: Text('Devolver saldo ao cartão (${eurCents(pendenteCartao)})'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
