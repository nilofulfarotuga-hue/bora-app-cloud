import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/app_colors.dart';
import '../../l10n/tr.dart';

/// "Precisa de mais tempo?" num pedido de entrega já aceite (05/12/2026, pedido
/// do Danilo). A loja aceitou com X minutos e vê que não chega: toca +2, +5,
/// +10 ou +15 min. O servidor (`partner_mais_tempo`) aumenta o tempo de
/// preparação — o estafeta é chamado mais tarde — e avisa o cliente.
/// Como no DoorDash / Uber Eats ("extend prep time").
typedef PedirMaisTempo = Future<Map<String, dynamic>> Function(
    String orderId, int minutos);

class MaisTempoChips extends StatefulWidget {
  const MaisTempoChips({
    super.key,
    required this.orderId,
    this.prontoAs,
    this.pedir,
  });

  final String orderId;

  /// Hora prevista de pronto já conhecida (opcional).
  final String? prontoAs;

  /// Só para testes.
  final PedirMaisTempo? pedir;

  static const opcoes = [2, 5, 10, 15];

  @override
  State<MaisTempoChips> createState() => _MaisTempoChipsState();
}

class _MaisTempoChipsState extends State<MaisTempoChips> {
  bool _aEnviar = false;
  late String? _prontoAs = widget.prontoAs;

  Future<Map<String, dynamic>> _pedirNoServidor(String id, int min) async {
    final r = await Supabase.instance.client.rpc('partner_mais_tempo',
        params: {'p_order_id': id, 'p_minutos': min});
    return Map<String, dynamic>.from(r as Map);
  }

  Future<void> _mais(int minutos) async {
    if (_aEnviar) return;
    setState(() => _aEnviar = true);
    final messenger = ScaffoldMessenger.maybeOf(context);
    Map<String, dynamic> r;
    try {
      r = await (widget.pedir ?? _pedirNoServidor)(widget.orderId, minutos);
    } catch (e) {
      r = {'ok': false, 'error': '$e'};
    }
    if (!mounted) return;
    setState(() {
      _aEnviar = false;
      if (r['ok'] == true) _prontoAs = r['pronto_as'] as String?;
    });
    final erro = r['error']?.toString();
    messenger?.showSnackBar(SnackBar(
      content: Text(r['ok'] == true
          ? 'Mais {0} min. Fica pronto às {1} — o estafeta vem mais tarde e o cliente foi avisado.'
              .trArgs([minutos, _prontoAs ?? ''])
          : erro == 'estafeta_ja_chamado'
              ? 'O estafeta já foi chamado. Fale com ele pelo pedido.'.tr
              : 'Não foi possível dar mais tempo. Tente de novo.'.tr),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        key: const Key('mais_tempo_chips'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _prontoAs == null
                ? 'Precisa de mais tempo?'.tr
                : 'Pronto às {0} · precisa de mais tempo?'.trArgs([_prontoAs!]),
            style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final m in MaisTempoChips.opcoes)
                ActionChip(
                  key: Key('mais_tempo_$m'),
                  label: Text('+{0} min'.trArgs([m])),
                  onPressed: _aEnviar ? null : () => _mais(m),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
