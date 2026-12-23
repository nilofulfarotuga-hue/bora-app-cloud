import 'package:flutter/material.dart';

import '../../config/app_spacing.dart';
import '../../config/bora_tema.dart';
import '../../l10n/tr.dart';
import '../../models/casa_models.dart';

/// CASA — a conta da visita: cada trabalho com o seu valor e, em baixo, o total
/// que o profissional recebe do cliente (23/12/2026).
class CasaVisitaConta extends StatelessWidget {
  const CasaVisitaConta({super.key, required this.visita});

  final CasaVisita visita;

  @override
  Widget build(BuildContext context) {
    Widget linha(String nome, int cents, {bool forte = false}) {
      final estilo = TextStyle(
        color: context.tema.texto,
        fontSize: forte ? 17 : 14,
        fontWeight: forte ? FontWeight.w800 : FontWeight.w500,
      );
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: Spacing.xs),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: Text(nome, style: estilo)),
            const SizedBox(width: Spacing.sm),
            Text(casaEuro(cents), style: estilo),
          ],
        ),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final i in visita.itens)
          linha(i.nome.isEmpty ? 'Trabalho'.tr : i.nome, i.totalCents),
        const Divider(height: Spacing.lg),
        if (visita.pagoNaAppCents > 0)
          linha('Já pago na app'.tr, visita.pagoNaAppCents),
        if (visita.aReceberCents > 0)
          linha('Total a receber em dinheiro'.tr, visita.aReceberCents,
              forte: true)
        else
          linha('Total'.tr, visita.totalCents, forte: true),
      ],
    );
  }
}

/// Antes de concluir: fecha todos os trabalhos da casa de uma vez.
Future<bool> casaConfirmarVisita(BuildContext context, CasaVisita v) async =>
    await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text('Acabaste os {0} trabalhos?'.trArgs(['${v.itens.length}'])),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Ficam todos concluídos de uma vez.'.tr),
            const SizedBox(height: Spacing.md),
            CasaVisitaConta(visita: v),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text('Ainda não'.tr)),
          FilledButton(
              key: const Key('casa_visita_concluir'),
              onPressed: () => Navigator.pop(ctx, true),
              child: Text('Concluir'.tr)),
        ],
      ),
    ) ==
    true;

/// Depois de concluir: quanto recebe agora, trabalho a trabalho.
Future<void> casaMostrarTotalVisita(BuildContext context, CasaVisita v) =>
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text(v.aReceberCents > 0
            ? 'Recebe {0} em dinheiro'.trArgs([casaEuro(v.aReceberCents)])
            : 'Já está tudo pago na app'.tr),
        content: CasaVisitaConta(visita: v),
        actions: [
          FilledButton(
              key: const Key('casa_visita_fechar'),
              onPressed: () => Navigator.pop(ctx),
              child: Text('Entendi'.tr)),
        ],
      ),
    );
