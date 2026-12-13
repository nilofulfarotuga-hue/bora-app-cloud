import 'package:flutter/material.dart';

import '../../config/app_colors.dart';
import '../../models/restaurant_model.dart';
import '../../services/horarios_especiais.dart';
import '../../services/interruptores_app.dart';
import '../../config/bora_tema.dart';

/// HORÁRIOS ESPECIAIS (nota-90 B21, 06/12/2026): uma caixa pequena na loja e
/// no agendamento a dizer o próximo dia especial dos 7 seguintes — "Fechada
/// qui 25/12 (Natal)" ou "Horário especial qua 31/12: 10h00–16h00".
///
/// Só com o interruptor `feature_horarios_especiais` ligado; sem dia especial
/// à vista não desenha nada. Não muda se a loja está aberta ou fechada: isso
/// já vem do horário (`special_dates`), como sempre.
class AvisoDiaEspecial extends StatefulWidget {
  const AvisoDiaEspecial({
    super.key,
    required this.loja,
    this.agora,
    this.margem = EdgeInsets.zero,
  });

  final RestaurantModel loja;

  /// Só para testes; por defeito o relógio.
  final DateTime? agora;
  final EdgeInsetsGeometry margem;

  @override
  State<AvisoDiaEspecial> createState() => _AvisoDiaEspecialState();
}

class _AvisoDiaEspecialState extends State<AvisoDiaEspecial> {
  bool _ligado =
      InterruptoresApp.instance.ligadoAgora(InterruptoresApp.horariosEspeciais);

  @override
  void initState() {
    super.initState();
    InterruptoresApp.instance
        .ligado(InterruptoresApp.horariosEspeciais)
        .then((v) {
      if (mounted && v != _ligado) setState(() => _ligado = v);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_ligado || widget.loja.comingSoon) return const SizedBox.shrink();
    final agora = widget.agora ?? DateTime.now();
    final dia = proximoDiaEspecial(widget.loja.businessHours, agora);
    if (dia == null) return const SizedBox.shrink();
    return Padding(
      padding: widget.margem,
      child: Container(
        key: const Key('aviso-dia-especial'),
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: AppColors.primary.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: AppColors.primary.withValues(alpha: 0.25)),
        ),
        child: Row(
          children: [
            Icon(dia.fechado ? Icons.event_busy : Icons.event_note,
                size: 18, color: AppColors.primary),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                textoDiaEspecialCliente(dia, agora),
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: context.tema.texto,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
