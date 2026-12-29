// Painel admin (PT-BR) — a lista de compras como o entregador a vê
// (04/12/2026, missão compra-estafeta-legivel, Bloco D; pedido real 2266f65e,
// Burger King).
//
// Mesmos nomes inteiros, extras do nome ("+ Cebola") e opções escolhidas que a
// lista do entregador (DriverLinhaCompraTexto, fonte única), a linha do prêmio
// do check-in com o custo no balcão (que a Bora devolve ao entregador) e o
// valor que a Bora deve ao entregador pelo talão (order_receipts_v2). Só
// leitura: nenhuma conta de dinheiro passa por aqui.
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../models/cart_item.dart';
import '../../services/estafeta_premios_service.dart';
import '../../services/preco_balcao.dart';
import '../../services/tamanho_produto.dart';
import '../../utils/euros.dart';
import '../../utils/premio_checkin_linha.dart';
import '../driver_linha_compra.dart';

/// Texto PT-BR do estado do reembolso do talão.
String estadoReembolsoAdmin(String? estado) => switch (estado) {
      'pending_admin' => 'a pagar ao entregador (aguardando o admin)',
      'admin_paid' => 'já pago ao entregador',
      'cash_settled' =>
        'acertado com o dinheiro do cliente (nada a pagar ao entregador)',
      'rejected' => 'reembolso recusado',
      null || '' => 'sem talão ainda',
      final String outro => outro,
    };

class AdminListaComprasEstafetaSection extends StatefulWidget {
  const AdminListaComprasEstafetaSection({
    super.key,
    required this.orderId,
    required this.items,
    this.notas,
    this.parceiro = false,
    this.carregar = true,
  });

  final String orderId;

  /// `orders.items` cru.
  final List<dynamic> items;
  final String? notas;
  final bool parceiro;

  /// false nos testes (não vai ao servidor).
  final bool carregar;

  @override
  State<AdminListaComprasEstafetaSection> createState() =>
      _AdminListaComprasEstafetaSectionState();
}

class _AdminListaComprasEstafetaSectionState
    extends State<AdminListaComprasEstafetaSection> {
  Map<String, int> _premios = const {};

  /// Tamanho de cada item, como o entregador o vê (`estafeta_info_itens`).
  Map<String, InfoItemEstafeta>? _info;
  int? _reembolsoCents;
  String? _reembolsoEstado;
  bool _temTalao = false;

  @override
  void initState() {
    super.initState();
    if (widget.carregar) _carregar();
  }

  Future<void> _carregar() async {
    final premios = await EstafetaPremiosService.custosDoPedido(widget.orderId);
    final info = await EstafetaInfoItensService.buscar(widget.orderId);
    Map<String, dynamic>? talao;
    try {
      talao = await Supabase.instance.client
          .from('order_receipts_v2')
          .select(
              'reimbursement_amount_cents, driver_typed_total_cents, reimbursement_status')
          .eq('order_id', widget.orderId)
          .maybeSingle();
    } catch (_) {
      talao = null;
    }
    if (!mounted) return;
    setState(() {
      _premios = premios;
      _info = info;
      _temTalao = talao != null;
      final v = talao?['reimbursement_amount_cents'] ??
          talao?['driver_typed_total_cents'];
      _reembolsoCents = v is num ? v.toInt() : null;
      _reembolsoEstado = talao?['reimbursement_status'] as String?;
    });
  }

  @override
  Widget build(BuildContext context) {
    final itens = [
      for (final raw in widget.items)
        if (raw is Map) CartItem.fromJson(Map<String, dynamic>.from(raw)),
    ];
    if (itens.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 4),
          child: Text(
            'Lista de compras (igual ao que o entregador vê)',
            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
          ),
        ),
        DriverNotasClienteCartao(notas: widget.notas),
        const SizedBox(height: 4),
        for (final item in itens) _linha(item),
        const SizedBox(height: 8),
        _cartaoReembolso(),
      ],
    );
  }

  Widget _linha(CartItem item) {
    final premio = ehLinhaPremioCheckin(item.name, productId: item.productId);
    final naoHa = item.purchaseStatus == 'unavailable';
    final comprado = item.purchaseStatus == 'bought';
    final custoPremio = _premios[item.productId];
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 4),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: comprado
            ? Colors.green.shade50
            : (naoHa ? Colors.red.shade50 : Colors.white),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.grey.shade300, width: 0.5),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DriverLinhaCompraTexto(
                  item: item,
                  riscado: naoHa,
                  info: _info?[item.productId],
                ),
                if (comprado || naoHa)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      comprado
                          ? 'Comprado pelo entregador'
                          : 'Não tinha na loja ("Não há")',
                      style: TextStyle(
                        fontSize: 12,
                        color: comprado
                            ? Colors.green.shade800
                            : Colors.red.shade700,
                      ),
                    ),
                  ),
                if (premio)
                  const Padding(
                    padding: EdgeInsets.only(top: 4),
                    child: Text(
                      'Prêmio do check-in: o cliente não paga; o entregador '
                      'paga no balcão e a Bora devolve no acerto da semana.',
                      style: TextStyle(fontSize: 12, color: Color(0xFF9A3412)),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: premio
                ? [
                    Text(
                      custoPremio == null ? '—' : eur(custoPremio / 100.0),
                      key: Key('admin_premio_custo_${item.productId}'),
                      style: const TextStyle(
                          fontWeight: FontWeight.w700, fontSize: 14),
                    ),
                    const Text('custo no balcão',
                        style: TextStyle(fontSize: 11, color: Colors.grey)),
                    const Text('cliente: 0,00 €',
                        style: TextStyle(fontSize: 11, color: Colors.grey)),
                  ]
                : [
                    Text(
                      eur(precoBalcaoLinha(item, parceiro: widget.parceiro)),
                      style: const TextStyle(
                          fontWeight: FontWeight.w700, fontSize: 14),
                    ),
                    const Text('no balcão (preço da loja)',
                        style: TextStyle(fontSize: 11, color: Colors.grey)),
                    Text('cliente: ${eur(item.price * item.quantity)}',
                        style:
                            const TextStyle(fontSize: 11, color: Colors.grey)),
                  ],
          ),
        ],
      ),
    );
  }

  Widget _cartaoReembolso() {
    if (widget.parceiro) return const SizedBox.shrink();
    final estado = estadoReembolsoAdmin(_temTalao ? _reembolsoEstado : null);
    final aPagar = _reembolsoEstado == 'pending_admin';
    return Container(
      key: const Key('admin_reembolso_talao'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: aPagar ? const Color(0xFFFFF7ED) : Colors.grey.shade50,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
            color: aPagar ? const Color(0xFFF97316) : Colors.grey.shade300),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Reembolso do talão ao entregador',
            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
          ),
          const SizedBox(height: 4),
          Text(
            _temTalao && _reembolsoCents != null
                ? eur(_reembolsoCents! / 100.0)
                : '—',
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
          ),
          Text(
            'Situação: $estado',
            style: const TextStyle(fontSize: 12),
          ),
          const SizedBox(height: 2),
          Text(
            'Valor gravado pelo servidor ao fechar o talão '
            '(reimbursement_amount_cents): no cartão/MB Way é o talão inteiro, '
            'prêmio incluído; no dinheiro é só o custo do prêmio.',
            style: TextStyle(fontSize: 11, color: Colors.grey.shade700),
          ),
        ],
      ),
    );
  }
}
