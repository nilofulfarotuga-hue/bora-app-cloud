import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/app_colors.dart';
import '../../l10n/tr.dart';
import '../../models/reservation_model.dart';
import '../../stores/reservation_store.dart';
import '../../utils/hora_lisboa.dart';
import '../../utils/minhas_reservas.dart' show diasDeDiferencaEmLisboa;

/// Reserva grátis: a loja sugeriu outra hora (02/12/2026).
///
/// "O Jyosmi Sushi não tem mesa às 20:00 e propõe as 21:00 (mesa B3).
/// Aceitas?" com Aceitar e Recusar. Uma sugestão de cada vez; tem prazo
/// ([ReservationModel.proposalExpiresAt]) e, se passar, o servidor cancela.
class PropostaHoraCartao extends StatelessWidget {
  const PropostaHoraCartao({
    super.key,
    required this.reservation,
    required this.onAceitar,
    required this.onRecusar,
    this.mesa,
    this.ocupado = false,
  });

  final ReservationModel reservation;
  final VoidCallback onAceitar;
  final VoidCallback onRecusar;

  /// Número da mesa sugerida (ex.: "B3"), quando se sabe.
  final String? mesa;

  /// A resposta está a seguir para o servidor: botões desligados.
  final bool ocupado;

  static String _hhmm(DateTime? d) {
    if (d == null) return '—';
    final l = horaLisboa(d);
    return '${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final r = reservation;
    final loja = (r.restaurantName ?? '').trim().isEmpty
        ? 'O restaurante'.tr
        : r.restaurantName!.trim();
    final pedida = _hhmm(r.proposalOriginalFor ?? r.reservedFor);
    final nova = _hhmm(r.proposedFor);
    final outroDia = r.proposedFor != null &&
        diasDeDiferencaEmLisboa(r.proposedFor!, r.proposalOriginalFor ?? r.reservedFor) != 0;
    final dia = r.proposedFor == null
        ? ''
        : '${horaLisboa(r.proposedFor!).day.toString().padLeft(2, '0')}/'
            '${horaLisboa(r.proposedFor!).month.toString().padLeft(2, '0')}';
    final texto = mesa == null
        ? (outroDia
                ? '{0} não tem mesa às {1} e propõe dia {3} às {2}. Aceitas?'
                : '{0} não tem mesa às {1} e propõe as {2}. Aceitas?')
            .trArgs([loja, pedida, nova, dia])
        : (outroDia
                ? '{0} não tem mesa às {1} e propõe dia {4} às {2} (mesa {3}). Aceitas?'
                : '{0} não tem mesa às {1} e propõe as {2} (mesa {3}). Aceitas?')
            .trArgs([loja, pedida, nova, mesa, dia]);

    return Container(
      key: const ValueKey('proposta-hora'),
      width: double.infinity,
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.warning.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.warning.withValues(alpha: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.schedule, color: AppColors.warning, size: 20),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Hora sugerida pelo restaurante'.tr,
                  style: const TextStyle(
                      fontWeight: FontWeight.w800, color: AppColors.textPrimary),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(texto, style: const TextStyle(fontSize: 14, color: AppColors.textPrimary)),
          if ((r.proposalNote ?? '').trim().isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              '«{0}»'.trArgs([r.proposalNote!.trim()]),
              style: const TextStyle(
                  fontSize: 13, fontStyle: FontStyle.italic, color: AppColors.textSecondary),
            ),
          ],
          if (r.proposalExpiresAt != null) ...[
            const SizedBox(height: 4),
            Text(
              'Responde até às {0}. Sem resposta, a reserva é cancelada.'
                  .trArgs([_hhmm(r.proposalExpiresAt)]),
              style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
            ),
          ],
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  key: const ValueKey('aceitar-sugestao'),
                  onPressed: ocupado ? null : onAceitar,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                  ),
                  icon: const Icon(Icons.check, size: 18),
                  label: Text('Aceitar'.tr),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  key: const ValueKey('recusar-sugestao'),
                  onPressed: ocupado ? null : onRecusar,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.error,
                    side: const BorderSide(color: AppColors.error),
                  ),
                  icon: const Icon(Icons.close, size: 18),
                  label: Text('Recusar'.tr),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Resposta do cliente à hora sugerida, com a confirmação de recusa e o
/// aviso do resultado. Usado na lista e no detalhe da reserva.
Future<void> responderSugestaoDeHora(
  BuildContext context,
  ReservationModel r, {
  required bool aceitar,
}) async {
  if (!aceitar) {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Recusar a hora sugerida?'.tr),
        content: Text('A reserva fica cancelada e a mesa livre.'.tr),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false), child: Text('Voltar'.tr)),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.error),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('Recusar'.tr),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
  }
  final messenger = ScaffoldMessenger.of(context);
  final store = context.read<ReservationStore>();
  try {
    final res = await store.respondTimeProposal(r.id, aceitar: aceitar);
    final texto = switch (res) {
      RespostaSugestao.aceite => 'Reserva confirmada às {0}. Até já!'
          .trArgs([PropostaHoraCartao._hhmm(r.proposedFor)]),
      RespostaSugestao.recusada => 'Reserva cancelada. Podes escolher outra hora.'.tr,
      RespostaSugestao.caducou =>
        'A sugestão já tinha caducado. A reserva foi cancelada.'.tr,
    };
    messenger.showSnackBar(SnackBar(
      content: Text(texto),
      backgroundColor: res == RespostaSugestao.aceite ? AppColors.primary : null,
    ));
  } catch (e) {
    messenger.showSnackBar(SnackBar(
      content: Text(e.toString().replaceFirst('Exception: ', '')),
      backgroundColor: AppColors.error,
    ));
  }
}
