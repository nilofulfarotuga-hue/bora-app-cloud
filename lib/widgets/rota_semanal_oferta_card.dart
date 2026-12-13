/// Cartão da ROTA SEMANAL no ecrã do estafeta (missão loja-semanal-terca-2026-12-13).
///
/// As lojas com entrega à terça juntam os pedidos de cada janela numa rota. Com 3 ou
/// mais pedidos, a rota é oferecida aos estafetas aprovados com o ganho da tabela
/// (1 = 3 €, 2 = 4 €, 3 = 6 €, 4 = 8 €, +2 € por cada a mais). O primeiro que
/// aceitar fica com a rota toda; os pedidos entram depois na lista normal dele.
/// Sem ofertas, o cartão não ocupa espaço.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/app_colors.dart';
import '../l10n/tr.dart';

class RotaSemanalOfertaCard extends StatefulWidget {
  const RotaSemanalOfertaCard({super.key, this.ativo = true});

  /// Falso quando o estafeta está offline: mostra o cartão mas sem o botão.
  final bool ativo;

  @override
  State<RotaSemanalOfertaCard> createState() => _RotaSemanalOfertaCardState();
}

class _RotaSemanalOfertaCardState extends State<RotaSemanalOfertaCard> {
  List<Map<String, dynamic>> _rotas = const [];
  Timer? _timer;
  bool _ocupado = false;

  @override
  void initState() {
    super.initState();
    _carregar();
    _timer = Timer.periodic(const Duration(seconds: 60), (_) => _carregar());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _carregar() async {
    try {
      final res = await Supabase.instance.client.rpc('estafeta_rotas_semanais');
      if (!mounted) return;
      setState(() => _rotas = [
            if (res is List)
              for (final e in res)
                if (e is Map && e['estado'] == 'oferecida') Map<String, dynamic>.from(e),
          ]);
    } catch (_) {
      // Sem a função no servidor ou sem rede: o cartão fica escondido.
    }
  }

  Future<void> _aceitar(Map<String, dynamic> r) async {
    setState(() => _ocupado = true);
    try {
      final res = await Supabase.instance.client
          .rpc('estafeta_rota_semanal_aceitar', params: {'p_rota': r['id']});
      if (!mounted) return;
      final ok = res is Map && res['ok'] == true;
      final erro = res is Map ? '${res['error'] ?? ''}' : '';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(ok
            ? 'Rota tua. Os pedidos aparecem na tua lista.'.tr
            : erro == 'rota_ja_atribuida'
                ? 'Outro estafeta já ficou com esta rota.'.tr
                : 'Não foi possível aceitar a rota.'.tr),
      ));
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Não foi possível aceitar a rota.'.tr)));
      }
    } finally {
      if (mounted) setState(() => _ocupado = false);
      await _carregar();
    }
  }

  String _eur(dynamic v) {
    final n = v is num ? v.toDouble() : double.tryParse('${v ?? ''}') ?? 0;
    return '${n.toStringAsFixed(2).replaceAll('.', ',')} €';
  }

  @override
  Widget build(BuildContext context) {
    if (_rotas.isEmpty) return const SizedBox.shrink();
    return Column(children: [
      for (final r in _rotas)
        Card(
          key: Key('rota_semanal_${r['id']}'),
          margin: const EdgeInsets.only(bottom: 12),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Rota da semana'.tr, style: const TextStyle(fontWeight: FontWeight.w700, color: Colors.black54)),
              const SizedBox(height: 4),
              Text(_eur(r['ganho']),
                  style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w800, color: AppColors.primary)),
              const SizedBox(height: 4),
              Text('{0} pedidos · {1}'.trArgs(['${r['n_pedidos']}', '${r['loja'] ?? ''}']),
                  style: const TextStyle(fontWeight: FontWeight.w600)),
              Text('{0} · {1} ({2}–{3})'.trArgs([
                '${r['rotulo'] ?? r['data'] ?? ''}',
                '${r['janela'] ?? ''}',
                '${r['inicio'] ?? ''}',
                '${r['fim'] ?? ''}',
              ])),
              if ('${r['morada_loja'] ?? ''}'.isNotEmpty)
                Text('Recolha: {0}'.trArgs(['${r['morada_loja']}']), style: const TextStyle(color: Colors.black54)),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  key: Key('rota_semanal_aceitar_${r['id']}'),
                  onPressed: widget.ativo && !_ocupado ? () => _aceitar(r) : null,
                  child: Text('Aceitar rota'.tr),
                ),
              ),
            ]),
          ),
        ),
    ]);
  }
}
