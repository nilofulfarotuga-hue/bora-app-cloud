import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/app_colors.dart';

/// Painel ADMIN (PT-BR), 30/12/2026: pedido em dinheiro numa loja parceira —
/// o entregador paga a loja na retirada (padrão) ou só retira, e a Bora paga a
/// loja no fechamento semanal.
///
/// A lista vive em `platform_settings.partner_dinheiro_no_fecho_lojas` e grava-se
/// pela RPC `admin_update_setting`, que audita sozinha. Vale só
/// para pedidos novos: os já criados ficam como estavam.
class AdminDinheiroNoFechoCard extends StatefulWidget {
  const AdminDinheiroNoFechoCard({super.key, required this.restaurantId});

  final String restaurantId;

  static const chave = 'partner_dinheiro_no_fecho_lojas';

  /// Lista nova com a loja ligada ou desligada (pura, para os testes).
  static List<String> comLoja(Object? atual, String id, bool ligada) {
    final ids = <String>{
      if (atual is List) ...atual.map((e) => e.toString()),
    };
    ligada ? ids.add(id) : ids.remove(id);
    return ids.toList()..sort();
  }

  @override
  State<AdminDinheiroNoFechoCard> createState() =>
      _AdminDinheiroNoFechoCardState();
}

class _AdminDinheiroNoFechoCardState extends State<AdminDinheiroNoFechoCard> {
  bool? _ligada;
  bool _salvando = false;
  String? _erro;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<Object?> _ler() async {
    final r = await Supabase.instance.client
        .from('platform_settings')
        .select('value')
        .eq('key', AdminDinheiroNoFechoCard.chave)
        .maybeSingle();
    if (r == null) throw StateError('configuração não encontrada');
    return r['value'];
  }

  Future<void> _carregar() async {
    try {
      final v = await _ler();
      if (!mounted) return;
      setState(() {
        _ligada = v is List && v.contains(widget.restaurantId);
        _erro = null;
      });
    } catch (e) {
      if (mounted) setState(() => _erro = 'Não foi possível carregar: $e');
    }
  }

  Future<void> _gravar(bool ligada) async {
    setState(() {
      _salvando = true;
      _erro = null;
    });
    try {
      // Lê de novo antes de gravar, para não apagar outra loja da lista.
      final lista = AdminDinheiroNoFechoCard.comLoja(
          await _ler(), widget.restaurantId, ligada);
      await Supabase.instance.client.rpc('admin_update_setting',
          params: {'p_key': AdminDinheiroNoFechoCard.chave, 'p_value': lista});
      if (mounted) setState(() => _ligada = ligada);
    } catch (e) {
      if (mounted) setState(() => _erro = 'Não foi possível salvar: $e');
    } finally {
      if (mounted) setState(() => _salvando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      key: const Key('admin_dinheiro_no_fecho_card'),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _ligada ?? false,
              onChanged: _ligada == null || _salvando ? null : _gravar,
              title: const Text('Receber da Bora no fechamento semanal',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
              subtitle: const Text(
                  'Pedido em dinheiro. Ligado: o entregador só retira, cobra do '
                  'cliente e acerta com a Bora na semana; a Bora paga a loja. '
                  'Desligado (padrão): o entregador paga a loja na retirada. '
                  'Vale para os pedidos novos.',
                  style: TextStyle(fontSize: 12)),
            ),
            if (_salvando) const LinearProgressIndicator(minHeight: 2),
            if (_erro != null)
              Text(_erro!,
                  style: const TextStyle(fontSize: 12, color: AppColors.error)),
          ],
        ),
      ),
    );
  }
}
