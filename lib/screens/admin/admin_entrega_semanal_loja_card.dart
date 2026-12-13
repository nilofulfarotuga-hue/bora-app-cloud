/// Cartão "Entrega semanal" na ficha da loja do painel (PT-BR) — missão
/// loja-semanal-terca-2026-12-13. Interruptores da loja (ligada, entrega rápida,
/// avisar o parceiro) e atalho para o ecrã "Entregas semanais" com o resto.
library;

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '_admin_rpc_errors.dart';
import 'admin_entregas_semanais_screen.dart';

class AdminEntregaSemanalLojaCard extends StatefulWidget {
  const AdminEntregaSemanalLojaCard({super.key, required this.restaurantId});

  final String restaurantId;

  @override
  State<AdminEntregaSemanalLojaCard> createState() => _AdminEntregaSemanalLojaCardState();
}

class _AdminEntregaSemanalLojaCardState extends State<AdminEntregaSemanalLojaCard> {
  Map<String, dynamic>? _cfg;
  bool _carregou = false;
  bool _ocupado = false;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar() async {
    try {
      final res = await Supabase.instance.client.rpc('admin_entrega_semanal_configs');
      Map<String, dynamic>? c;
      if (res is List) {
        for (final e in res) {
          if (e is Map && e['restaurant_id'] == widget.restaurantId) c = Map<String, dynamic>.from(e);
        }
      }
      if (mounted) {
        setState(() {
          _cfg = c;
          _carregou = true;
        });
      }
    } catch (_) {
      // Função ainda não instalada ou sem permissão: o cartão fica só com o atalho.
      if (mounted) setState(() => _carregou = true);
    }
  }

  Future<void> _guardar(String campo, bool v) async {
    setState(() => _ocupado = true);
    try {
      final res = await Supabase.instance.client.rpc('admin_entrega_semanal_config_guardar',
          params: {'p_restaurant_id': widget.restaurantId, 'p_cfg': {campo: v}});
      if (res is Map && res['ok'] == false) throw Exception('${res['error']}');
      await _carregar();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(humanizeAdminRpcError(e))));
      }
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  Widget _sw(String campo, String titulo, String sub) => SwitchListTile(
        key: Key('admin_es_card_$campo'),
        dense: true,
        contentPadding: EdgeInsets.zero,
        title: Text(titulo),
        subtitle: Text(sub),
        value: _cfg?[campo] == true,
        onChanged: _ocupado ? null : (v) => _guardar(campo, v),
      );

  @override
  Widget build(BuildContext context) {
    return Card(
      key: const Key('admin_entrega_semanal_loja_card'),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Entrega semanal (terça)', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          const Text('Entrega num dia fixo por janela, com taxa de entrega e de serviço fixas',
              style: TextStyle(color: Colors.black54)),
          if (!_carregou)
            const Padding(padding: EdgeInsets.all(8), child: LinearProgressIndicator())
          else ...[
            _sw('ligado', 'Entrega semanal ligada', 'O cliente escolhe a terça e a janela no carrinho'),
            if (_cfg != null) ...[
              _sw('entrega_rapida_ligada', 'Entrega rápida (até 1 hora)', 'Pedido imediato para qualquer entregador aprovado'),
              _sw('avisar_parceiro', 'Avisar o parceiro', 'A lista da semana aparece no painel do parceiro'),
            ],
          ],
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              icon: const Icon(Icons.open_in_new, size: 18),
              label: const Text('Janelas, taxas, rotas e pedidos'),
              onPressed: () => Navigator.of(context)
                  .push(MaterialPageRoute(builder: (_) => const AdminEntregasSemanaisScreen()))
                  .then((_) => _carregar()),
            ),
          ),
        ]),
      ),
    );
  }
}
