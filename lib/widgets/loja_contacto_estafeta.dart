import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/order_model.dart';
import '../stores/restaurant_store.dart';

/// Telefone da loja para o estafeta, até recolher o pedido.
///
/// Pedido do Danilo (06/12/2026): "cheguei lá e não tinha o número do
/// restaurante para me ligar, só tinha o número da cliente. Até eu recolher
/// o pedido tem que ter o número do restaurante" — padrão Uber/Glovo: antes
/// da recolha liga-se à loja; depois só ao cliente.
///
/// O número vem de `restaurants.phone` (senão `whatsapp`) pelo
/// `restaurant_id` do pedido — nunca pelo nome, porque
/// `RestaurantStore.restaurantByName` só devolve parceiras e os mercados e
/// lojas não-parceiras ficavam de fora. Loja sem número: não há botão.
class LojaContactoEstafeta extends StatefulWidget {
  const LojaContactoEstafeta({
    super.key,
    required this.order,
    this.telefoneParaTeste,
  });

  final OrderModel order;

  /// Só para testes (evita rede). Em produção fica a null.
  final String? telefoneParaTeste;

  /// Antes da recolha: aceite pelo estafeta e ainda não levantado.
  static bool mostrarPara(OrderModel o) =>
      o.status.index <= OrderStatus.driverAccepted.index &&
      o.status != OrderStatus.rejected &&
      o.status != OrderStatus.cancelled &&
      ((o.restaurantId ?? '').isNotEmpty || (o.vendorName ?? '').isNotEmpty);

  static String? limpar(String? tel) {
    final t = (tel ?? '').replaceAll(RegExp(r'[\s\-()]'), '').trim();
    return t.isEmpty ? null : t;
  }

  @override
  State<LojaContactoEstafeta> createState() => _LojaContactoEstafetaState();
}

class _LojaContactoEstafetaState extends State<LojaContactoEstafeta> {
  static final Map<String, String?> _cache = {};
  String? _tel;
  String? _nome;
  bool _aProcurar = false;

  @override
  void initState() {
    super.initState();
    _resolver();
  }

  @override
  void didUpdateWidget(covariant LojaContactoEstafeta old) {
    super.didUpdateWidget(old);
    if (old.order.restaurantId != widget.order.restaurantId ||
        old.order.id != widget.order.id) {
      _resolver();
    }
  }

  void _resolver() {
    final o = widget.order;
    _nome = (o.vendorName ?? '').trim().isEmpty ? null : o.vendorName!.trim();
    if (widget.telefoneParaTeste != null) {
      _tel = LojaContactoEstafeta.limpar(widget.telefoneParaTeste);
      return;
    }
    final id = o.restaurantId ?? '';
    RestaurantStore? store;
    try {
      store = context.read<RestaurantStore>();
    } catch (_) {
      store = null;
    }
    final loja = store?.restaurantById(id) ?? store?.restaurantByName(o.vendorName);
    _nome ??= loja?.name;
    _tel = LojaContactoEstafeta.limpar(loja?.phone);
    if (_tel != null || id.isEmpty) return;
    if (_cache.containsKey(id)) {
      _tel = _cache[id];
      return;
    }
    _buscar(id);
  }

  Future<void> _buscar(String id) async {
    setState(() => _aProcurar = true);
    String? tel;
    try {
      final r = await Supabase.instance.client
          .from('restaurants')
          .select('phone, whatsapp')
          .eq('id', id)
          .maybeSingle()
          .timeout(const Duration(seconds: 10));
      tel = LojaContactoEstafeta.limpar(r?['phone'] as String?) ??
          LojaContactoEstafeta.limpar(r?['whatsapp'] as String?);
      _cache[id] = tel;
    } catch (e) {
      debugPrint('[loja_contacto] $e');
    }
    if (!mounted) return;
    setState(() {
      _tel = tel;
      _aProcurar = false;
    });
  }

  Future<void> _ligar() async {
    final t = _tel;
    if (t == null) return;
    try {
      await launchUrl(Uri.parse('tel:$t'));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Não foi possível ligar. Tenta de novo.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    const laranja = Color(0xFFF97316);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: laranja.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          const Icon(Icons.storefront, color: laranja, size: 22),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Loja',
                    style: TextStyle(fontSize: 11, color: Colors.black54)),
                Text(
                  _nome ?? 'Loja',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
              ],
            ),
          ),
          if (_tel != null)
            Semantics(
              identifier: 'btn_ligar_loja',
              child: OutlinedButton.icon(
                key: const Key('btn_ligar_loja'),
                onPressed: _ligar,
                style: OutlinedButton.styleFrom(
                  foregroundColor: laranja,
                  side: const BorderSide(color: laranja),
                ),
                icon: const Icon(Icons.call, size: 18),
                label: const Text('Ligar à loja'),
              ),
            )
          else if (_aProcurar)
            const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
        ],
      ),
    );
  }
}
