import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/order_model.dart';
import '../models/restaurant_model.dart';
import '../services/loja_colunas.dart';
import '../stores/restaurant_store.dart';
import '../l10n/tr.dart';

/// Telefone da loja para o estafeta, até recolher o pedido.
///
/// Pedido do Danilo (06/12/2026): "cheguei lá e não tinha o número do
/// restaurante para me ligar, só tinha o número da cliente. Até eu recolher
/// o pedido tem que ter o número do restaurante" — padrão Uber/Glovo: antes
/// da recolha liga-se à loja; depois só ao cliente.
///
/// O número vem de `restaurants.phone` (senão `whatsapp`) pelo
/// `restaurant_id` do pedido, pela função guardada `loja_telefone_do_pedido`
/// (fecho-tudo-2026-12-07). Loja sem número: não há botão.
///
/// Correção do Danilo (06/12/2026, 18:13): SÓ lojas PARCEIRAS
/// (`restaurants.is_partner = true`). Não-parceira (McDonald's, Continente…)
/// não mostra telefone nem botão, nem ao estafeta nem ao cliente. O pedido
/// traz `is_partner_store`, mas há pedidos antigos de parceiras gravados a
/// false — por isso a loja é sempre confirmada pelo `restaurant_id`.
class LojaContactoEstafeta extends StatefulWidget {
  const LojaContactoEstafeta({
    super.key,
    required this.order,
    this.telefoneParaTeste,
    this.parceiraParaTeste,
    this.espacoAbaixo = 8,
  });

  final OrderModel order;

  /// Só para testes (evita rede). Em produção fica a null.
  final String? telefoneParaTeste;

  /// Só para testes: se a loja é parceira (evita rede).
  final bool? parceiraParaTeste;

  /// Espaço por baixo do cartão (some junto quando não há cartão).
  final double espacoAbaixo;

  /// Antes da recolha e com loja identificada. Se é parceira confirma-se
  /// no widget (o `is_partner_store` do pedido nem sempre está certo); o
  /// cartão só aparece depois de confirmada.
  static bool mostrarPara(OrderModel o) =>
      o.status.index <= OrderStatus.driverAccepted.index &&
      o.status != OrderStatus.rejected &&
      o.status != OrderStatus.cancelled &&
      ((o.restaurantId ?? '').isNotEmpty || (o.vendorName ?? '').isNotEmpty);

  static String? limpar(String? tel) {
    final t = (tel ?? '').replaceAll(RegExp(r'[\s\-()]'), '').trim();
    return t.isEmpty ? null : t;
  }

  /// Telefone da loja só se for parceira (estafeta e chat usam isto).
  static String? telefoneSeParceira(RestaurantModel? loja) =>
      loja?.isPartner == true ? limpar(loja!.phone) : null;

  /// Linha de `restaurants` (phone, whatsapp, is_partner): número só se
  /// for parceira.
  static String? telefoneDaLinha(Map<String, dynamic>? r) {
    if (r == null || r['is_partner'] != true) return null;
    return limpar(r['phone'] as String?) ?? limpar(r['whatsapp'] as String?);
  }

  @override
  State<LojaContactoEstafeta> createState() => _LojaContactoEstafetaState();
}

class _LojaContactoEstafetaState extends State<LojaContactoEstafeta> {
  static final Map<String, Map<String, dynamic>?> _cache = {};
  String? _tel;
  String? _nome;

  /// null = ainda não se sabe; o cartão só aparece com true.
  bool? _parceira;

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
    if (widget.parceiraParaTeste != null) {
      _parceira = widget.parceiraParaTeste;
      _tel = _parceira == true
          ? LojaContactoEstafeta.limpar(widget.telefoneParaTeste)
          : null;
      return;
    }
    final id = o.restaurantId ?? '';
    RestaurantStore? store;
    try {
      store = context.read<RestaurantStore>();
    } catch (_) {
      store = null;
    }
    // restaurantByName só devolve parceiras (serve de recurso sem id).
    final loja =
        store?.restaurantById(id) ?? store?.restaurantByName(o.vendorName);
    _nome ??= loja?.name;
    _parceira = loja?.isPartner;
    _tel = LojaContactoEstafeta.telefoneSeParceira(loja);
    if (_parceira == false || _tel != null || id.isEmpty) return;
    if (_cache.containsKey(id)) {
      _aplicar(_cache[id]);
      return;
    }
    _buscar(id, o.id);
  }

  void _aplicar(Map<String, dynamic>? r) {
    if (r != null) _parceira = r['is_partner'] == true;
    _tel = LojaContactoEstafeta.telefoneDaLinha(r);
  }

  Future<void> _buscar(String id, String orderId) async {
    Map<String, dynamic>? r;
    try {
      // fecho-tudo-2026-12-07 C1: o telefone da loja já não se lê direto da
      // tabela; vem da função guardada, só para quem participa no pedido.
      final sb = Supabase.instance.client;
      final linha = await sb
          .from('restaurants')
          .select('is_partner')
          .eq('id', id)
          .maybeSingle()
          .timeout(const Duration(seconds: 10));
      if (linha != null) {
        final tel = linha['is_partner'] == true
            ? await LojaColunas.telefoneDoPedido(sb, orderId)
            : null;
        r = {'is_partner': linha['is_partner'], 'phone': tel};
      }
      _cache[id] = r;
    } catch (e) {
      debugPrint('[loja_contacto] $e');
    }
    if (!mounted || r == null) return;
    setState(() => _aplicar(r));
  }

  Future<void> _ligar() async {
    final t = _tel;
    if (t == null) return;
    try {
      await launchUrl(Uri.parse('tel:$t'));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Não foi possível ligar. Tenta de novo.'.tr)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_parceira != true) return const SizedBox.shrink();
    const laranja = Color(0xFFF97316);
    return Padding(
      padding: EdgeInsets.only(bottom: widget.espacoAbaixo),
      child: Container(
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
                  Text('Loja'.tr,
                      style: const TextStyle(fontSize: 11, color: Colors.black54)),
                  Text(
                    _nome ?? 'Loja'.tr,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.w700),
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
                  label: Text('Ligar à loja'.tr),
                ),
              )
          ],
        ),
      ),
    );
  }
}
