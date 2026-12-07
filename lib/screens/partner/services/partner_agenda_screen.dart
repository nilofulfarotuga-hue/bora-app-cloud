import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../config/bora_tema.dart';
import '../../../config/app_spacing.dart';
import '../../../models/appointment_model.dart';
import '../../../stores/partner_appointments_store.dart';
import '../../../widgets/bora/bora_screen_app_bar.dart';
import '../../../utils/hora_lisboa.dart';
// M10 2.14 iii (09/11/2026): preços no formato de Portugal ("2,50 €"),
// só a forma de mostrar — os valores são os mesmos.
import '../../../utils/euros.dart';

/// Agenda do parceiro (vertical Serviços). Vista Hoje (default) + Semana.
///
/// Cores de estado: Confirmada=verde, Concluída=cinza, Cancelada=riscado,
/// Bloqueado=laranja. Ações por card via RPCs do store.
class PartnerAgendaScreen extends StatefulWidget {
  const PartnerAgendaScreen({super.key});

  @override
  State<PartnerAgendaScreen> createState() => _PartnerAgendaScreenState();
}

/// Janela temporal da agenda. B2 (2026-06-11): +Mês (30 dias) — a vista
/// Semana (hoje+6) escondia marcações feitas com mais de uma semana de
/// antecedência e o parceiro não tinha forma de as ver.
enum _AgendaRange { today, week, month }

class _PartnerAgendaScreenState extends State<PartnerAgendaScreen> {
  _AgendaRange _range = _AgendaRange.today;
  late Future<List<AppointmentModel>> _future;
  final Set<String> _busy = <String>{};

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<List<AppointmentModel>> _load() {
    final store = context.read<PartnerAppointmentsStore>();
    final now = DateTime.now();
    switch (_range) {
      case _AgendaRange.today:
        return store.fetchAgenda(day: now);
      case _AgendaRange.week:
        return store.fetchAgenda(
          from: now,
          to: now.add(const Duration(days: 6)),
        );
      case _AgendaRange.month:
        return store.fetchAgenda(
          from: now,
          to: now.add(const Duration(days: 29)),
        );
    }
  }

  void _refresh() => setState(() => _future = _load());

  void _setView(_AgendaRange range) {
    if (_range == range) return;
    setState(() {
      _range = range;
      _future = _load();
    });
  }

  Future<void> _runAction(
    AppointmentModel a,
    Future<void> Function() action,
    String okMessage,
  ) async {
    if (_busy.contains(a.id)) return;
    setState(() => _busy.add(a.id));
    final messenger = ScaffoldMessenger.of(context);
    try {
      await action();
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(
        content: Text(okMessage),
        backgroundColor: context.tema.sucesso,
      ));
      _refresh();
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(
        content: Text(e.toString().replaceFirst('Exception: ', '')),
        backgroundColor: context.tema.erro,
      ));
    } finally {
      if (mounted) setState(() => _busy.remove(a.id));
    }
  }

  void _complete(AppointmentModel a, String method) {
    final store = context.read<PartnerAppointmentsStore>();
    _runAction(
      a,
      () => store.completeAppointment(a.id, method),
      'Marcação concluída.',
    );
  }

  void _noShow(AppointmentModel a) {
    final store = context.read<PartnerAppointmentsStore>();
    _runAction(a, () => store.markNoShow(a.id), 'Falta registada.');
  }

  /// M8: cancelamento pelo parceiro (imprevisto). Sinal pago → o cliente é
  /// avisado do reembolso e o admin recebe alerta para o processar.
  Future<void> _cancel(AppointmentModel a) async {
    final reasonCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Cancelar marcação?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'O cliente será notificado. Se o sinal já foi pago, '
              'será reembolsado.',
              style: TextStyle(fontSize: 13),
            ),
            const SizedBox(height: Spacing.md),
            TextField(
              controller: reasonCtrl,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Motivo (opcional)',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Voltar'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: context.tema.erro),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Cancelar marcação'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final store = context.read<PartnerAppointmentsStore>();
    _runAction(
      a,
      () => store.partnerCancelAppointment(a.id,
          reason: reasonCtrl.text.trim().isEmpty ? null : reasonCtrl.text.trim()),
      'Marcação cancelada.',
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.tema.fundo,
      appBar: BoraScreenAppBar(
        title: 'Agenda',
        actions: [
          IconButton(
            tooltip: 'Atualizar',
            icon: const Icon(Icons.refresh),
            onPressed: _refresh,
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(Spacing.lg),
            child: SegmentedButton<_AgendaRange>(
              segments: const [
                ButtonSegment(
                    value: _AgendaRange.today, label: Text('Hoje')),
                ButtonSegment(
                    value: _AgendaRange.week, label: Text('Semana')),
                ButtonSegment(
                    value: _AgendaRange.month, label: Text('Mês')),
              ],
              selected: {_range},
              onSelectionChanged: (s) => _setView(s.first),
            ),
          ),
          Expanded(
            child: FutureBuilder<List<AppointmentModel>>(
              future: _future,
              builder: (context, snap) {
                if (snap.connectionState != ConnectionState.done) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snap.hasError) {
                  return _error(snap.error.toString());
                }
                final items = snap.data ?? const <AppointmentModel>[];
                return RefreshIndicator(
                  onRefresh: () async => _refresh(),
                  child: items.isEmpty
                      ? ListView(
                          children: const [
                            SizedBox(height: 80),
                            _EmptyAgenda(),
                          ],
                        )
                      : ListView.builder(
                          padding: const EdgeInsets.fromLTRB(
                              Spacing.lg, 0, Spacing.lg, Spacing.lg),
                          itemCount: items.length,
                          itemBuilder: (_, i) => _AppointmentCard(
                            appointment: items[i],
                            // Semana/Mês: mostrar também o dia (dd/MM).
                            showDate: _range != _AgendaRange.today,
                            busy: _busy.contains(items[i].id),
                            onCompleteOnSite: () =>
                                _complete(items[i], 'on_site'),
                            onCompleteApp: () => _complete(items[i], 'app'),
                            onNoShow: () => _noShow(items[i]),
                            onCancel: () => _cancel(items[i]),
                          ),
                        ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _error(String e) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.error_outline,
                  size: 48, color: context.tema.erro),
              const SizedBox(height: 12),
              Text(e.replaceFirst('Exception: ', ''),
                  textAlign: TextAlign.center),
              const SizedBox(height: 12),
              ElevatedButton(
                onPressed: _refresh,
                child: const Text('Tentar de novo'),
              ),
            ],
          ),
        ),
      );
}

class _AppointmentCard extends StatelessWidget {
  const _AppointmentCard({
    required this.appointment,
    required this.busy,
    required this.onCompleteOnSite,
    required this.onCompleteApp,
    required this.onNoShow,
    required this.onCancel,
    this.showDate = false,
  });

  final AppointmentModel appointment;
  final bool busy;
  final VoidCallback onCompleteOnSite;
  final VoidCallback onCompleteApp;
  final VoidCallback onNoShow;
  final VoidCallback onCancel;

  /// true nas vistas Semana/Mês — prefixa o dia (dd/MM) à hora.
  final bool showDate;

  String _two(int v) => v.toString().padLeft(2, '0');

  String get _timeLabel {
    final dt = horaLisboa(appointment.scheduledAt);
    final time = '${_two(dt.hour)}:${_two(dt.minute)}';
    if (!showDate) return time;
    return '${_two(dt.day)}/${_two(dt.month)} · $time';
  }

  String _dateTimeLabel(DateTime utc) {
    final dt = horaLisboa(utc);
    return '${_two(dt.day)}/${_two(dt.month)} ${_two(dt.hour)}:${_two(dt.minute)}';
  }

  /// FIM DO SINAL (2026-08-03) — o cliente paga SEMPRE o valor cheio na app.
  /// Nada é cobrado à chegada; o acerto com a Bora é semanal.
  String _paymentLabel(AppointmentModel a) {
    // Marcação sem pagamento na app (ao balcão ou pelo assistente do WhatsApp): paga-se no local.
    if (a.isWalkIn && a.depositStatus == 'waived') {
      final viaWhatsApp = (a.clientNotes ?? '').contains('WhatsApp');
      return '${a.servicePriceLabel} · Paga no local'
          '${viaWhatsApp ? ' · marcado pelo WhatsApp' : ''}';
    }
    final paid = eurCents(a.depositCents);
    return '${a.servicePriceLabel} · Pago pela app: $paid (valor total)';
  }

  @override
  Widget build(BuildContext context) {
    final a = appointment;
    final isBlocked = a.status == AppointmentStatus.blocked;
    final isCancelled = a.status == AppointmentStatus.cancelled;
    final isCompleted = a.status == AppointmentStatus.completed;
    final isNoShow = a.status == AppointmentStatus.noShow;
    // 2026-09-14 — a falta deixou de ser automática. Passado o fim do
    // serviço sem resposta, a marcação fica "por confirmar" e o parceiro vê
    // aqui os mesmos botões (feito / faltou) até responder.
    final isAwaiting = a.status == AppointmentStatus.awaitingConfirmation;
    final isConfirmed =
        a.status == AppointmentStatus.confirmed || isAwaiting;

    // Cor do estado.
    final Color statusColor;
    final String statusLabel;
    if (isBlocked) {
      statusColor = context.tema.nota;
      statusLabel = 'Bloqueado';
    } else if (isCancelled) {
      statusColor = context.tema.erro;
      statusLabel = 'Cancelada';
    } else if (isCompleted) {
      statusColor = context.tema.textoSuave;
      statusLabel = 'Concluída';
    } else if (isNoShow) {
      statusColor = context.tema.erro;
      statusLabel = 'Faltou';
    } else if (isAwaiting) {
      statusColor = context.tema.aviso;
      statusLabel = 'Foi feita? Diz-nos';
    } else if (isConfirmed) {
      statusColor = context.tema.sucesso;
      statusLabel = 'Confirmada';
    } else {
      statusColor = context.tema.aviso;
      statusLabel = 'Por pagar';
    }

    final clientName = isBlocked
        ? (a.cancelReason ?? 'Bloqueio')
        : (a.clientName?.trim().isNotEmpty == true
            ? a.clientName!.trim()
            : 'Cliente');
    final titleStyle = TextStyle(
      fontWeight: FontWeight.w700,
      fontSize: 15,
      color: isCancelled ? context.tema.textoSecundario : context.tema.texto,
      decoration: isCancelled ? TextDecoration.lineThrough : null,
    );

    // Só marcações activas/confirmadas mostram ações.
    final showActions = isConfirmed && !busy;

    return Container(
      margin: const EdgeInsets.only(bottom: Spacing.md),
      decoration: BoxDecoration(
        color: context.tema.superficie,
        borderRadius: BorderRadius.circular(context.tema.raioLg),
        boxShadow: context.tema.sombraCartao,
        border: Border(left: BorderSide(color: statusColor, width: 4)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(Spacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  _timeLabel,
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
                    color: context.tema.texto,
                  ),
                ),
                const SizedBox(width: Spacing.md),
                Expanded(
                  child: Text(clientName, style: titleStyle),
                ),
                if (a.wasRescheduled) ...[
                  _StatusChip(
                      label: 'Reagendada', color: context.tema.marcaTexto),
                  const SizedBox(width: Spacing.xs),
                ],
                _StatusChip(label: statusLabel, color: statusColor),
              ],
            ),
            if (!isBlocked) ...[
              const SizedBox(height: Spacing.sm),
              _MetaRow(
                icon: Icons.content_cut,
                text: a.serviceName ?? 'Serviço',
              ),
              if (a.staffName != null)
                _MetaRow(icon: Icons.person_outline, text: a.staffName!),
              _MetaRow(
                icon: Icons.euro,
                text: _paymentLabel(a),
              ),
              // BLOCO E (2026-07-28) — o cliente reagendou: o barbeiro tem de
              // ver que este horário mudou e qual era o original.
              if (a.wasRescheduled && a.originalScheduledAt != null)
                _MetaRow(
                  icon: Icons.event_repeat,
                  text: 'Reagendada · era ${_dateTimeLabel(a.originalScheduledAt!)}',
                ),
            ],
            if (showActions) ...[
              Divider(height: Spacing.xl, color: context.tema.divisor),
              Wrap(
                spacing: Spacing.sm,
                runSpacing: Spacing.sm,
                children: [
                  ElevatedButton.icon(
                    onPressed: onCompleteOnSite,
                    icon: const Icon(Icons.store_mall_directory, size: 18),
                    label: const Text('Concluído (loja)'),
                  ),
                  OutlinedButton.icon(
                    onPressed: onCompleteApp,
                    icon: const Icon(Icons.smartphone, size: 18),
                    label: const Text('Concluído (app)'),
                  ),
                  OutlinedButton.icon(
                    onPressed: onNoShow,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: context.tema.erro,
                    ),
                    icon: const Icon(Icons.person_off, size: 18),
                    label: const Text('Faltou'),
                  ),
                  OutlinedButton.icon(
                    onPressed: onCancel,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: context.tema.erro,
                    ),
                    icon: const Icon(Icons.event_busy, size: 18),
                    label: const Text('Cancelar'),
                  ),
                ],
              ),
            ],
            if (busy)
              const Padding(
                padding: EdgeInsets.only(top: Spacing.md),
                child: LinearProgressIndicator(),
              ),
          ],
        ),
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.label, required this.color});
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(context.tema.raioSm),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}

class _MetaRow extends StatelessWidget {
  const _MetaRow({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Row(
        children: [
          Icon(icon, size: 14, color: context.tema.textoSecundario),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 13,
                color: context.tema.textoSecundario,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyAgenda extends StatelessWidget {
  const _EmptyAgenda();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.event_available, size: 64, color: context.tema.pedra500),
            const SizedBox(height: 16),
            const Text(
              'Sem marcações',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            Text(
              'Não há marcações para este período.',
              style: TextStyle(color: context.tema.textoSecundario),
            ),
          ],
        ),
      ),
    );
  }
}
