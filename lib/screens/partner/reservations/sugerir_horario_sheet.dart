import 'package:flutter/material.dart';

import '../../../config/bora_tema.dart';
import '../../../l10n/tr.dart';
import '../../../stores/partner_reservas_store.dart';

/// O que o parceiro escolheu ao sugerir outra hora.
@immutable
class SugestaoEscolhida {
  const SugestaoEscolhida({required this.hora, this.mesaId, this.nota});

  /// 'HH:MM' (hora de Lisboa).
  final String hora;

  /// Mesa sugerida; null = fica a mesa que o cliente escolheu (ou pedido de grupo).
  final String? mesaId;
  final String? nota;
}

/// Reserva grátis — "Sugerir outro horário" (02/12/2026, padrão TheFork /
/// OpenTable: uma contraproposta de cada vez, com prazo).
///
/// Mostra as horas de cada turno do dia (de 15 em 15 min) e as mesas livres
/// do turno da hora escolhida. Devolve um [SugestaoEscolhida] ou null.
class SugerirHorarioSheet extends StatefulWidget {
  const SugerirHorarioSheet({super.key, required this.opcoes});

  final OpcoesSugestao opcoes;

  @override
  State<SugerirHorarioSheet> createState() => _SugerirHorarioSheetState();
}

class _SugerirHorarioSheetState extends State<SugerirHorarioSheet> {
  String? _hora;
  TurnoSugestao? _turno;
  String? _mesaId;
  final _nota = TextEditingController();

  @override
  void dispose() {
    _nota.dispose();
    super.dispose();
  }

  void _escolherHora(TurnoSugestao t, String h) {
    setState(() {
      _hora = h;
      if (_turno?.meal != t.meal) {
        _turno = t;
        // Fica a mesa do cliente se estiver livre nesse turno; senão a primeira.
        final atual = t.mesas.where((m) => m.atual).toList();
        _mesaId = atual.isNotEmpty
            ? atual.first.id
            : (t.mesas.isNotEmpty ? t.mesas.first.id : null);
      }
    });
  }

  bool get _podeEnviar =>
      _hora != null && (widget.opcoes.grupo || _mesaId != null);

  @override
  Widget build(BuildContext context) {
    final o = widget.opcoes;
    final turnos = [
      for (final t in o.turnos)
        if (o.horasDoTurno(t).isNotEmpty) t,
    ];
    return DraggableScrollableSheet(
      initialChildSize: 0.75,
      minChildSize: 0.4,
      maxChildSize: 0.95,
      expand: false,
      builder: (ctx, scroll) => ListView(
        controller: scroll,
        padding: EdgeInsets.fromLTRB(
            16, 16, 16, 16 + MediaQuery.of(context).viewInsets.bottom),
        children: [
          Text(
            'Sugerir outro horário'.tr,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 4),
          Text(
            (o.mesaAtual != null
                    ? 'O cliente pediu às {0}, mesa {1}, {2} pessoas.'
                    : 'O cliente pediu às {0}, {2} pessoas.')
                .trArgs([o.horaAtual, o.mesaAtual ?? '', o.pessoas]),
            style: TextStyle(color: context.tema.textoSecundario),
          ),
          const SizedBox(height: 16),
          if (turnos.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Text(
                'Não há horas livres para sugerir neste dia.'.tr,
                textAlign: TextAlign.center,
              ),
            ),
          for (final t in turnos) ...[
            Text(
              t.meal == 'lunch' ? 'Almoço'.tr : 'Jantar'.tr,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final h in o.horasDoTurno(t))
                  ChoiceChip(
                    key: ValueKey('hora-$h'),
                    label: Text(h),
                    selected: _hora == h && _turno?.meal == t.meal,
                    selectedColor: context.tema.marca.withValues(alpha: 0.18),
                    onSelected: (_) => _escolherHora(t, h),
                  ),
              ],
            ),
            const SizedBox(height: 14),
          ],
          if (_turno != null && !o.grupo) ...[
            Text('Mesa'.tr, style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            if (_turno!.mesas.isEmpty)
              Text(
                'Não há mesas livres para este grupo nesse turno.'.tr,
                style: TextStyle(color: context.tema.erro),
              )
            else
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final m in _turno!.mesas)
                    ChoiceChip(
                      key: ValueKey('mesa-${m.numero}'),
                      label: Text(m.atual
                          ? '{0} (a pedida)'.trArgs([m.numero])
                          : m.numero),
                      selected: _mesaId == m.id,
                      selectedColor:
                          context.tema.marca.withValues(alpha: 0.18),
                      onSelected: (_) => setState(() => _mesaId = m.id),
                    ),
                ],
              ),
            const SizedBox(height: 14),
          ],
          TextField(
            controller: _nota,
            maxLength: 200,
            decoration: InputDecoration(
              labelText: 'Mensagem para o cliente (opcional)'.tr,
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'O cliente recebe um aviso e tem até 30 minutos para aceitar. Sem resposta, a reserva é cancelada e a mesa fica livre.'
                .tr,
            style:
                TextStyle(fontSize: 12, color: context.tema.textoSecundario),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            key: const ValueKey('enviar-sugestao'),
            onPressed: _podeEnviar
                ? () => Navigator.pop(
                      context,
                      SugestaoEscolhida(
                        hora: _hora!,
                        mesaId: o.grupo ? null : _mesaId,
                        nota: _nota.text.trim().isEmpty
                            ? null
                            : _nota.text.trim(),
                      ),
                    )
                : null,
            style: FilledButton.styleFrom(
              backgroundColor: context.tema.acao,
              foregroundColor: context.tema.sobreAcao,
              minimumSize: const Size.fromHeight(48),
            ),
            icon: const Icon(Icons.schedule_send, size: 18),
            label: Text('Enviar sugestão'.tr),
          ),
        ],
      ),
    );
  }
}
