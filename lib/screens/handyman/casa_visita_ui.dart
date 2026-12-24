import 'package:flutter/material.dart';

import '../../config/app_spacing.dart';
import '../../config/bora_tema.dart';
import '../../l10n/tr.dart';
import '../../models/casa_models.dart';
import '../../utils/hora_lisboa.dart';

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

/// O que o profissional acabou e, se sobrar, quando volta para o resto.
typedef CasaVisitaFecho = ({Set<String> feitos, DateTime? restoEm});

/// Antes de concluir: marca os trabalhos que acabou. Só esses fecham e entram
/// na conta; o resto fica para o dia que combinou com o cliente (23/12/2026: o
/// profissional fez um de três e os três fecharam juntos).
Future<CasaVisitaFecho?> casaConfirmarVisita(
        BuildContext context, CasaVisita v) =>
    showDialog<CasaVisitaFecho>(
      context: context,
      builder: (_) => _FecharVisita(visita: v),
    );

class _FecharVisita extends StatefulWidget {
  const _FecharVisita({required this.visita});
  final CasaVisita visita;

  @override
  State<_FecharVisita> createState() => _FecharVisitaState();
}

class _FecharVisitaState extends State<_FecharVisita> {
  // Nada marcado de início: fechar um trabalho é sempre uma escolha.
  final Set<String> _feitos = {};

  /// Relógio de Lisboa (a hora que se combina com o cliente).
  DateTime? _resto;

  bool get _sobra => _feitos.length < widget.visita.itens.length;

  Future<void> _escolherQuando() async {
    final hoje = horaLisboa(DateTime.now());
    final dia = await showDatePicker(
      context: context,
      initialDate: _resto ?? hoje.add(const Duration(days: 1)),
      firstDate: hoje,
      lastDate: hoje.add(const Duration(days: 59)),
    );
    if (dia == null || !mounted) return;
    final hora = await showTimePicker(
      context: context,
      initialTime: _resto == null
          ? const TimeOfDay(hour: 10, minute: 0)
          : TimeOfDay.fromDateTime(_resto!),
    );
    if (hora == null || !mounted) return;
    setState(() => _resto =
        DateTime(dia.year, dia.month, dia.day, hora.hour, hora.minute));
  }

  @override
  Widget build(BuildContext context) {
    final r = _resto;
    final passou =
        r != null && !instanteDeLisboa(r).isAfter(DateTime.now());
    final pronto = _feitos.isNotEmpty && (!_sobra || (r != null && !passou));
    String dois(int n) => n.toString().padLeft(2, '0');
    return AlertDialog(
      scrollable: true,
      title: Text('Que trabalhos acabaste?'.tr),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Marca só os que ficaram prontos.'.tr),
          const SizedBox(height: Spacing.sm),
          for (final i in widget.visita.itens)
            CheckboxListTile(
              key: Key('casa_visita_item_${i.id}'),
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _feitos.contains(i.id),
              title: Text(i.nome.isEmpty ? 'Trabalho'.tr : i.nome),
              subtitle: Text(casaEuro(i.totalCents)),
              onChanged: (sim) => setState(() =>
                  sim == true ? _feitos.add(i.id) : _feitos.remove(i.id)),
            ),
          if (_feitos.isNotEmpty) ...[
            CasaVisitaConta(visita: widget.visita.so(_feitos)),
            if (_sobra) ...[
              const SizedBox(height: Spacing.sm),
              Text('Quando voltas para o resto?'.tr),
              OutlinedButton.icon(
                key: const Key('casa_visita_quando'),
                onPressed: _escolherQuando,
                icon: const Icon(Icons.event),
                label: Text(r == null
                    ? 'Escolher dia e hora'.tr
                    : '${dois(r.day)}/${dois(r.month)} · ${dois(r.hour)}:${dois(r.minute)}'),
              ),
              if (passou)
                Text('Essa hora já passou.'.tr,
                    style: TextStyle(color: context.tema.erro)),
            ],
          ],
        ],
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('Ainda não'.tr)),
        FilledButton(
            key: const Key('casa_visita_concluir'),
            onPressed: !pronto
                ? null
                : () => Navigator.pop(context, (
                      feitos: {..._feitos},
                      restoEm: _sobra ? instanteDeLisboa(r!) : null,
                    )),
            child: Text('Concluir'.tr)),
      ],
    );
  }
}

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
