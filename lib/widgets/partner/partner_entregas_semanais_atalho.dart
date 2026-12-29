/// ENTREGAS DA SEMANA (missão loja-semanal-terca-2026-12-13) — atalho no painel do
/// parceiro das lojas com entrega à terça (ex.: Guarda FC). Só aparece quando a loja
/// tem a entrega semanal ligada e o aviso ao parceiro ligado; senão não ocupa espaço.
/// Abre a lista da semana por dia e janela, com o que preparar.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../l10n/tr.dart';
import '../../models/product_option.dart';
import '../../models/restaurant_model.dart';
import '../../services/opcoes_legiveis.dart';

List<Map<String, dynamic>> _mapas(dynamic v) =>
    v is List ? [for (final e in v) if (e is Map) Map<String, dynamic>.from(e)] : const [];

Future<List<Map<String, dynamic>>?> _lerEntregasSemanais(String rid) async {
  final res = await Supabase.instance.client
      .rpc('parceiro_entregas_semanais', params: {'p_restaurant_id': rid});
  if (res is! Map || res['ligado'] != true) return null;
  return [for (final p in _mapas(res['pedidos'])) if (p['teste'] != true) p];
}

class PartnerEntregasSemanaisAtalho extends StatefulWidget {
  const PartnerEntregasSemanaisAtalho({super.key, required this.restaurant});

  final RestaurantModel restaurant;

  @override
  State<PartnerEntregasSemanaisAtalho> createState() => _PartnerEntregasSemanaisAtalhoState();
}

class _PartnerEntregasSemanaisAtalhoState extends State<PartnerEntregasSemanaisAtalho> {
  List<Map<String, dynamic>>? _pedidos;

  @override
  void initState() {
    super.initState();
    unawaited(_ler());
  }

  Future<void> _ler() async {
    try {
      final l = await _lerEntregasSemanais(widget.restaurant.id);
      if (mounted) setState(() => _pedidos = l);
    } catch (_) {
      // sem a função ou sem rede: o atalho fica escondido
    }
  }

  @override
  Widget build(BuildContext context) {
    final pedidos = _pedidos;
    if (pedidos == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Card(
        child: ListTile(
          key: const Key('atalho-entregas-semanais'),
          leading: Icon(Icons.event_repeat, color: theme.colorScheme.primary),
          title: Text('Entregas da semana'.tr, style: const TextStyle(fontWeight: FontWeight.w600)),
          subtitle: Text(pedidos.isEmpty
              ? 'Ainda não há encomendas para a próxima entrega.'.tr
              : '{0} encomendas para preparar'.trArgs([pedidos.length])),
          trailing: const Icon(Icons.chevron_right),
          onTap: () async {
            await Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => PartnerEntregasSemanaisScreen(restaurant: widget.restaurant),
            ));
            if (mounted) unawaited(_ler());
          },
        ),
      ),
    );
  }
}

class PartnerEntregasSemanaisScreen extends StatefulWidget {
  const PartnerEntregasSemanaisScreen({super.key, required this.restaurant});

  final RestaurantModel restaurant;

  @override
  State<PartnerEntregasSemanaisScreen> createState() => _PartnerEntregasSemanaisScreenState();
}

class _PartnerEntregasSemanaisScreenState extends State<PartnerEntregasSemanaisScreen> {
  List<Map<String, dynamic>> _pedidos = const [];
  bool _carregando = true;

  @override
  void initState() {
    super.initState();
    unawaited(_ler());
  }

  Future<void> _ler() async {
    try {
      final l = await _lerEntregasSemanais(widget.restaurant.id);
      if (mounted) setState(() => _pedidos = l ?? const []);
    } catch (_) {
      // fica a lista vazia
    } finally {
      if (mounted) setState(() => _carregando = false);
    }
  }

  String _opcoes(Map<String, dynamic> item) {
    return linhasDasOpcoes([
      for (final o in _mapas(item['selected_options']))
        SelectedOption(
          group: '${o['group'] ?? ''}',
          items: [
            if (o['items'] is List)
              for (final e in o['items'] as List) '$e',
          ],
          texto: o['texto']?.toString(),
        ),
    ]).map((l) => l.frase((r) => r.tr)).join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final grupos = <String, List<Map<String, dynamic>>>{};
    for (final p in _pedidos) {
      final k = p['modo'] == 'rapida' ? 'Entrega rápida'.tr : '${p['rotulo'] ?? ''} · ${p['janela'] ?? ''}';
      grupos.putIfAbsent(k, () => []).add(p);
    }
    return Scaffold(
      appBar: AppBar(title: Text('Entregas da semana'.tr)),
      body: _carregando
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _ler,
              child: ListView(padding: const EdgeInsets.all(12), children: [
                if (grupos.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text('Ainda não há encomendas para a próxima entrega.'.tr),
                  ),
                for (final g in grupos.entries)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(g.key, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                        Text('{0} encomendas para preparar'.trArgs([g.value.length])),
                        const Divider(),
                        for (final p in g.value)
                          for (final it in _mapas(p['items']))
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 4),
                              child: Text(
                                '${it['quantity'] ?? 1}× ${it['name'] ?? ''}'
                                '${_opcoes(it).isEmpty ? '' : '\n${_opcoes(it)}'}'
                                '${'${p['cliente'] ?? ''}'.isEmpty ? '' : ' — ${p['cliente']}'}',
                              ),
                            ),
                      ]),
                    ),
                  ),
              ]),
            ),
    );
  }
}
