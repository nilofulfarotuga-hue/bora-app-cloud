import 'package:flutter/material.dart';

import '../../../config/bora_tema.dart';
import '../../../config/app_spacing.dart';
import '../../../utils/hora_lisboa.dart';
import '../../../widgets/bora/bora_screen_app_bar.dart';
import '../../../widgets/ver_nas_minhas_reservas.dart';

import '../../../l10n/tr.dart';

/// Vertical Serviços — ecrã de sucesso pós-pagamento da marcação.
class BookingSuccessScreen extends StatelessWidget {
  const BookingSuccessScreen({
    super.key,
    required this.providerName,
    required this.serviceName,
    required this.scheduledAt,
    required this.paidCents,
  });

  final String providerName;
  final String serviceName;
  final DateTime scheduledAt;

  /// FIM DO SINAL (2026-08-03) — valor TOTAL do serviço já cobrado.
  final int paidCents;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.tema.fundo,
      appBar: BoraScreenAppBar(title: 'Marcação confirmada'.tr),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(Spacing.xl),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Spacer(),
              Container(
                width: 96,
                height: 96,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: context.tema.marcaSuave,
                  shape: BoxShape.circle,
                ),
                child: Icon(Icons.check_rounded,
                    size: 56, color: context.tema.marcaTexto),
              ),
              const SizedBox(height: Spacing.xl),
              Text(
                'Marcação confirmada!'.tr,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: context.tema.texto,
                ),
              ),
              const SizedBox(height: Spacing.sm),
              Text(
                '{0} em {1}\n{2}'.trArgs([serviceName, providerName, _formatDateTimePt(scheduledAt)]),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 15,
                  height: 1.5,
                  color: context.tema.textoSecundario,
                ),
              ),
              const SizedBox(height: Spacing.lg),
              Text(
                'Pago: {0} € — valor total do serviço. Não há mais nada a pagar na loja.'.trArgs([(paidCents / 100).toStringAsFixed(2).replaceAll('.', ',')]),
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: 13, color: context.tema.textoSuave),
              ),
              const Spacer(),
              // 10/10/2026: leva ao separador Reservas, onde a marcação fica
              // junto das corridas, limpezas e mesas — era aí que o cliente a
              // procurava e não a via.
              const VerNasMinhasReservas(),
              const SizedBox(height: Spacing.sm),
              TextButton(
                onPressed: () =>
                    Navigator.of(context).popUntil((route) => route.isFirst),
                child: Text('Voltar ao início'.tr),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static String _formatDateTimePt(DateTime dt) {
    const weekdays = [
      'Segunda', 'Terça', 'Quarta', 'Quinta', 'Sexta', 'Sábado', 'Domingo',
    ];
    const months = [
      'Janeiro', 'Fevereiro', 'Março', 'Abril', 'Maio', 'Junho',
      'Julho', 'Agosto', 'Setembro', 'Outubro', 'Novembro', 'Dezembro',
    ];
    final d = horaLisboa(dt); // app-15-11: hora de Lisboa, não a do aparelho
    final wd = weekdays[(d.weekday - 1).clamp(0, 6)];
    final mo = months[(d.month - 1).clamp(0, 11)];
    final hh = d.hour.toString().padLeft(2, '0');
    final mm = d.minute.toString().padLeft(2, '0');
    return '$wd, ${d.day} de $mo • $hh:$mm';
  }
}
