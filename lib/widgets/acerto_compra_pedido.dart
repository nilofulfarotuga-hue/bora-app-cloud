import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/app_colors.dart';
import '../l10n/tr.dart';
import '../models/order_model.dart';
import '../utils/euros.dart';

/// Conta final da compra de mercado não-parceiro (07/12/2026, missão
/// acerto-compra-mercado). Lê `order_purchase_acerto`, que o fecho do talão
/// (`finalizar_talao_nao_parceiro`) grava numa só conta:
///
///   Não havia — devolvido   −3,90 €
///   Substituído             −0,89 €
///   Acrescentado            +4,60 €
///   Ajuste de peso          +0,08 €
///   Sacos                   +0,20 €
///   Total final             48,24 €
///   Devolvido ao saldo       3,90 €
///
/// Sem conta gravada (pedido antigo, ou compra ainda por fechar) não desenha
/// nada. Só texto: a app não calcula nem cobra nada.
class AcertoCompraPedido extends StatefulWidget {
  const AcertoCompraPedido({
    super.key,
    required this.orderId,
    required this.status,
    this.margem = const EdgeInsets.only(top: 16),
  });

  final String orderId;

  /// Muda o estado, volta-se a ler (o talão fecha a meio do pedido).
  final OrderStatus status;
  final EdgeInsetsGeometry margem;

  @override
  State<AcertoCompraPedido> createState() => _AcertoCompraPedidoState();
}

class _AcertoCompraPedidoState extends State<AcertoCompraPedido> {
  Map<String, dynamic>? _acerto;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  @override
  void didUpdateWidget(covariant AcertoCompraPedido old) {
    super.didUpdateWidget(old);
    if (old.orderId != widget.orderId || old.status != widget.status) {
      _carregar();
    }
  }

  Future<void> _carregar() async {
    try {
      final row = await Supabase.instance.client
          .from('order_purchase_acerto')
          .select()
          .eq('order_id', widget.orderId)
          .maybeSingle();
      if (!mounted) return;
      setState(() => _acerto = row);
    } catch (e) {
      debugPrint('[AcertoCompraPedido] ${widget.orderId}: $e');
    }
  }

  @override
  Widget build(BuildContext context) =>
      AcertoCompraLista(acerto: _acerto, margem: widget.margem);
}

/// A parte que se vê, sem rede (testável). Letra de 16 px.
class AcertoCompraLista extends StatelessWidget {
  const AcertoCompraLista({
    super.key,
    required this.acerto,
    this.margem = EdgeInsets.zero,
  });

  final Map<String, dynamic>? acerto;
  final EdgeInsetsGeometry margem;

  static int _int(Object? v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;

  /// "+1,92 €" / "−0,50 €" (sinal menos tipográfico).
  static String comSinal(int cents) {
    if (cents > 0) return '+${eurCents(cents)}';
    if (cents < 0) return '−${eurCents(-cents)}';
    return eurCents(0);
  }

  /// Nome da linha da conta, já no idioma ativo.
  static String rotulo(String tipo, {String? via}) {
    switch (tipo) {
      case 'falta':
        // cartão cobrado só depois do talão: não houve devolução, não se cobrou
        if (via == 'cartao_a_menos') return 'Não havia — não pagas'.tr;
        return 'Não havia — devolvido'.tr;
      case 'substituido':
        return 'Substituído'.tr;
      case 'acrescentado':
        return 'Acrescentado'.tr;
      case 'peso':
        return 'Ajuste de peso'.tr;
      case 'sacos':
        return 'Sacos'.tr;
    }
    return tipo;
  }

  /// A última linha: o que aconteceu ao líquido. Null quando não há diferença.
  static String? fecho(String? via, int liquido, int? dinheiro) {
    switch (via) {
      case 'carteira':
        return 'Devolvido ao saldo: {0}'.trArgs([eurCents(liquido.abs())]);
      case 'cartao_a_menos':
        return 'Cobrado a menos no cartão: {0}'
            .trArgs([eurCents(liquido.abs())]);
      case 'cartao_cobrado':
        return 'Cobrado a mais no cartão: {0}'.trArgs([eurCents(liquido)]);
      case 'cartao_pendente':
        return 'A cobrar no cartão: {0}'.trArgs([eurCents(liquido)]);
      case 'bora_assume':
        return 'Fica por conta do Bora: {0}'.trArgs([eurCents(liquido)]);
      case 'dinheiro':
        return 'A pagar ao estafeta: {0}'.trArgs([eurCents(dinheiro ?? 0)]);
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final a = acerto;
    if (a == null || a['acerto_via'] == null) return const SizedBox.shrink();
    final linhas = (a['linhas'] is List ? a['linhas'] as List : const [])
        .whereType<Map>()
        .where((l) => _int(l['cents']) != 0)
        .toList();
    final liquido = _int(a['liquido_cents']);
    if (linhas.isEmpty && liquido == 0) return const SizedBox.shrink();

    const estilo = TextStyle(fontSize: 16);
    const negrito = TextStyle(fontSize: 16, fontWeight: FontWeight.w700);
    final total = a['total_final_cents'];
    final fim = fecho(a['acerto_via'] as String?, liquido,
        a['dinheiro_a_pagar_cents'] == null ? null : _int(a['dinheiro_a_pagar_cents']));

    Widget linha(String esq, String dir, {TextStyle st = estilo}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: Text(esq, style: st)),
              const SizedBox(width: 12),
              Text(dir, style: st),
            ],
          ),
        );

    return Padding(
      padding: margem,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Conta final da compra'.tr, style: negrito),
          const SizedBox(height: 6),
          for (final l in linhas)
            linha('${rotulo('${l['tipo']}', via: '${a['acerto_via']}')} · ${l['nome'] ?? ''}',
                comSinal(_int(l['cents']))),
          const Divider(height: 16),
          if (total != null) linha('Total final'.tr, eurCents(_int(total)), st: negrito),
          if (fim != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(fim,
                  style: const TextStyle(fontSize: 16, color: AppColors.primary, fontWeight: FontWeight.w600)),
            ),
        ],
      ),
    );
  }
}
