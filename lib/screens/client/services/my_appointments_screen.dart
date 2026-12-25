import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../config/app_colors.dart';
import '../../../config/bora_tema.dart';
import '../../../config/app_spacing.dart';
import '../../../models/appointment_model.dart';
import '../../../stores/services_store.dart';
import '../../../stores/servicos_acabados_store.dart';
import '../../../widgets/bora/bora_screen_app_bar.dart';
import '../../../widgets/servicos_acabados.dart';
import 'booking_flow_screen.dart';

import '../../../l10n/tr.dart';
import '../../../utils/euros.dart';
import '../../../utils/hora_lisboa.dart';

/// Vertical Serviços — "As Minhas Marcações".
/// 3 tabs: Próximas / Passadas / Canceladas. Cancelar com aviso se <24h.
/// Espelha o padrão de ClientReservationsScreen (cancel via RPC; reembolso
/// é tratado server-side, sem refund Stripe client-side).
class MyAppointmentsScreen extends StatefulWidget {
  const MyAppointmentsScreen({super.key});

  @override
  State<MyAppointmentsScreen> createState() => _MyAppointmentsScreenState();
}

class _MyAppointmentsScreenState extends State<MyAppointmentsScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;

  /// `appointment_reschedule_max_count` — para dizer ao cliente quantos
  /// reagendamentos lhe restam. Fallback 2 até a leitura chegar.
  int _rescheduleMaxCount = 2;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final store = context.read<ServicesStore>();
      store.fetchMyAppointments();
      store.subscribeMyAppointments();
      context.read<ServicosAcabadosStore?>()?.carregar();
      final max = await store.fetchRescheduleMaxCount();
      if (mounted) setState(() => _rescheduleMaxCount = max);
    });
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _refresh() =>
      context.read<ServicesStore>().fetchMyAppointments();

  /// Detalhe da marcação em bottom sheet (padrão Fresha/Booksy — tap no card).
  void _showDetail(AppointmentModel a) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: context.tema.superficie,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(context.tema.raioLg)),
      ),
      builder: (_) => _AppointmentDetailSheet(
        appointment: a,
        rescheduleMaxCount: _rescheduleMaxCount,
        onCancel: (a.isUpcoming && !a.isRescheduleOnly)
            ? () {
                Navigator.pop(context);
                _cancel(a);
              }
            : null,
        onReschedule: (a.isUpcoming && a.isRescheduleOnly)
            ? () {
                Navigator.pop(context);
                _reschedule(a);
              }
            : null,
      ),
    );
  }

  /// "Marcar de novo" (04/10, padrão Fresha/Booksy): abre o fluxo normal de
  /// marcação já com o mesmo serviço e o mesmo profissional escolhidos — o
  /// cliente só escolhe o dia e a hora. É uma marcação NOVA (paga como
  /// qualquer outra), não mexe na antiga.
  Future<void> _bookAgain(AppointmentModel a) async {
    final store = context.read<ServicesStore>();
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    try {
      final provider = await store.fetchProviderDetail(a.providerId);
      if (!mounted) return;
      if (provider == null) {
        messenger.showSnackBar(SnackBar(
          content: Text('Este serviço já não está disponível na Bora.'.tr),
        ));
        return;
      }
      await navigator.push<bool>(MaterialPageRoute(
        builder: (_) => BookingFlowScreen(provider: provider, repeatOf: a),
      ));
      if (mounted) await _refresh();
    } catch (e) {
      debugPrint('[MyAppointments] bookAgain error: $e');
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(
        content: Text('Não foi possível abrir a marcação. Tenta outra vez.'.tr),
      ));
    }
  }

  /// BLOCO E (2026-07-28) — abre o MESMO fluxo de marcação em modo
  /// reagendamento (serviço e profissional já fixos). Não cria marcação nova
  /// nem toca no Stripe: no fim é só `client_reschedule_appointment`.
  Future<void> _reschedule(AppointmentModel a) async {
    final store = context.read<ServicesStore>();
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    try {
      final provider = await store.fetchProviderDetail(a.providerId);
      if (!mounted || provider == null) {
        messenger.showSnackBar(SnackBar(
          content: Text('Não foi possível abrir o reagendamento.'.tr),
          backgroundColor: AppColors.error,
        ));
        return;
      }
      await navigator.push<bool>(MaterialPageRoute(
        builder: (_) => BookingFlowScreen(provider: provider, rescheduleOf: a),
      ));
      if (mounted) await _refresh();
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(
        content: Text(e.toString().replaceFirst('Exception: ', '')),
        backgroundColor: context.tema.erro,
      ));
    }
  }

  /// Cancela marcação via RPC. Aviso especial se faltarem <24h.
  Future<void> _cancel(AppointmentModel a) async {
    final hoursUntil =
        a.scheduledAt.difference(DateTime.now()).inMinutes / 60.0;
    final lessThan24h = hoursUntil < 24.0;
    final depositEur = (a.depositCents / 100).toStringAsFixed(2);
    // FIM DO SINAL (2026-08-03): o cobrado é sempre o valor total do serviço.
    const noun = 'o valor pago';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Cancelar marcação?'.tr),
        // Sessão 2026-06-11 — regra exata visível ANTES de confirmar
        // (business_rules: >24h refund total; <24h valor retido).
        content: Text(
          lessThan24h
              ? 'Faltam {0}h para a marcação (menos de 24 horas).\n\nRegra: {1} de €{2} NÃO é reembolsado.'.trArgs([hoursUntil.toStringAsFixed(1), noun, depositEur])
              : 'Faltam {0}h para a marcação (mais de 24 horas).\n\nRegra: reembolso TOTAL de {1} de €{2} (5–10 dias úteis no cartão).'.trArgs([hoursUntil.toStringAsFixed(1), noun, depositEur]),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('Voltar'.tr),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: lessThan24h ? context.tema.erro : null,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(lessThan24h
                ? 'Cancelar (posso perder €{0})'.trArgs([depositEur])
                : 'Cancelar com reembolso'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    final messenger = ScaffoldMessenger.of(context);
    final tema = context.tema;
    try {
      final willRefund =
          await context.read<ServicesStore>().cancelAppointment(a.id);
      messenger.showSnackBar(
        SnackBar(
          content: Text(willRefund
              ? 'Marcação cancelada. Reembolso a caminho.'.tr
              : 'Marcação cancelada.'),
        ),
      );
    } on RescheduleOnlyException catch (e) {
      // BLOCO E: caminho antigo (ou política mudada entretanto). Em vez de um
      // erro seco, encaminha para o reagendamento.
      messenger.showSnackBar(
        SnackBar(
          content: Text(e.toString()),
          backgroundColor: tema.nota,
          duration: const Duration(seconds: 8),
          action: SnackBarAction(
            label: 'Reagendar'.tr,
            textColor: Colors.white,
            onPressed: () => _reschedule(a),
          ),
        ),
      );
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(e.toString().replaceFirst('Exception: ', '')),
          backgroundColor: tema.erro,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.tema.fundo,
      appBar: BoraScreenAppBar(title: 'As minhas marcações'.tr),
      body: Column(
        children: [
          Material(
            color: AppColors.primaryDeep,
            child: TabBar(
              controller: _tabController,
              labelColor: Colors.white,
              unselectedLabelColor: Colors.white70,
              indicatorColor: Colors.white,
              tabs: [
                Tab(text: 'Próximas'.tr),
                Tab(text: 'Passadas'.tr),
                Tab(text: 'Canceladas'.tr),
              ],
            ),
          ),
          Expanded(
            child: Consumer<ServicesStore>(
              builder: (context, store, _) {
                if (store.loadingAppointments &&
                    store.myAppointments.isEmpty) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (store.appointmentsError != null &&
                    store.myAppointments.isEmpty) {
                  return _ErrorState(
                    message: store.appointmentsError!,
                    onRetry: _refresh,
                  );
                }
                return TabBarView(
                  controller: _tabController,
                  children: [
                    _AppointmentList(
                      appointments: store.upcomingAppointments,
                      onRefresh: _refresh,
                      emptyIcon: Icons.event_available,
                      emptyText:
                          'Ainda não tens marcações\nExplora serviços e marca a tua!'.tr,
                      buildCard: (a) => _AppointmentCard(
                        appointment: a,
                        rescheduleMaxCount: _rescheduleMaxCount,
                        onTap: () => _showDetail(a),
                        // BLOCO E: em `reschedule_only` o cliente não cancela
                        // uma marcação paga — reagenda.
                        onCancel:
                            a.isRescheduleOnly ? null : () => _cancel(a),
                        onReschedule:
                            a.isRescheduleOnly ? () => _reschedule(a) : null,
                      ),
                    ),
                    _AppointmentList(
                      appointments: store.pastAppointments,
                      onRefresh: _refresh,
                      emptyIcon: Icons.history,
                      emptyText: 'Sem marcações anteriores'.tr,
                      buildCard: (a) => _AppointmentCard(
                        appointment: a,
                        onTap: () => _showDetail(a),
                        onBookAgain: () => _bookAgain(a),
                      ),
                    ),
                    _AppointmentList(
                      appointments: store.cancelledAppointments,
                      onRefresh: _refresh,
                      emptyIcon: Icons.cancel_outlined,
                      emptyText: 'Nenhuma marcação cancelada'.tr,
                      buildCard: (a) => _AppointmentCard(
                        appointment: a,
                        onTap: () => _showDetail(a),
                        onBookAgain: () => _bookAgain(a),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _AppointmentList extends StatelessWidget {
  const _AppointmentList({
    required this.appointments,
    required this.onRefresh,
    required this.emptyText,
    required this.emptyIcon,
    required this.buildCard,
  });

  final List<AppointmentModel> appointments;
  final Future<void> Function() onRefresh;
  final String emptyText;
  final IconData emptyIcon;
  final Widget Function(AppointmentModel) buildCard;

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: onRefresh,
      child: appointments.isEmpty
          ? ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              children: [
                const SizedBox(height: 80),
                Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: Spacing.xxxl),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(emptyIcon, size: 56, color: context.tema.textoSuave),
                        const SizedBox(height: Spacing.lg),
                        Text(
                          emptyText,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: context.tema.textoSecundario,
                            fontSize: 15,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            )
          : ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.symmetric(vertical: Spacing.sm),
              itemCount: appointments.length,
              itemBuilder: (_, i) => buildCard(appointments[i]),
            ),
    );
  }
}

class _AppointmentCard extends StatelessWidget {
  const _AppointmentCard({
    required this.appointment,
    this.onTap,
    this.onCancel,
    this.onReschedule,
    this.onBookAgain,
    this.rescheduleMaxCount = 2,
  });

  final AppointmentModel appointment;
  final VoidCallback? onTap;
  final VoidCallback? onCancel;
  final VoidCallback? onReschedule;

  /// "Marcar de novo" (04/10): mesmo serviço e mesmo profissional.
  final VoidCallback? onBookAgain;
  final int rescheduleMaxCount;

  @override
  Widget build(BuildContext context) {
    final a = appointment;
    final providerName =
        (a.providerName != null && a.providerName!.isNotEmpty)
            ? a.providerName!
            : 'Barbearia'.tr;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(context.tema.raioLg),
      child: Container(
      margin: const EdgeInsets.symmetric(
          horizontal: Spacing.md, vertical: Spacing.xs),
      padding: const EdgeInsets.all(Spacing.md),
      decoration: BoxDecoration(
        color: context.tema.superficie,
        borderRadius: BorderRadius.circular(context.tema.raioLg),
        boxShadow: context.tema.sombraCartao,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _ProviderThumb(photoUrl: a.providerPhotoUrl),
              const SizedBox(width: Spacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      providerName,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: context.tema.texto,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (a.serviceName != null) ...[
                      const SizedBox(height: Spacing.xxs),
                      Text(
                        a.serviceName!,
                        style: TextStyle(
                          fontSize: 13,
                          color: context.tema.textoSecundario,
                        ),
                      ),
                    ],
                    const SizedBox(height: Spacing.xxs),
                    Text(
                      // app-15-11: hora de Lisboa, não a do aparelho.
                      _formatDateTimePt(horaLisboa(a.scheduledAt)),
                      style: TextStyle(
                        fontSize: 13,
                        color: context.tema.textoSecundario,
                      ),
                    ),
                    if (a.staffName != null) ...[
                      const SizedBox(height: Spacing.xxs),
                      Text(
                        'com {0}'.trArgs([a.staffName]),
                        style: TextStyle(
                          fontSize: 12,
                          color: context.tema.textoSuave,
                        ),
                      ),
                    ],
                    const SizedBox(height: Spacing.xxs),
                    Text(
                      // FIM DO SINAL: preço e valor cobrado são o mesmo — mostrar
                      // os dois lado a lado era redundante ("€15 • Sinal €3").
                      _paymentLabel(a),
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: context.tema.texto,
                      ),
                    ),
                    if (a.wasRescheduled && a.originalScheduledAt != null) ...[
                      const SizedBox(height: Spacing.xxs),
                      Text(
                        'Reagendada · era {0}'.trArgs([_formatDateTimePt(horaLisboa(a.originalScheduledAt!))]),
                        style: TextStyle(
                          fontSize: 11.5,
                          color: context.tema.textoSuave,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              _StatusBadge(appointment: a),
            ],
          ),
          // BLOCO E — texto de apoio da política "só reagendamento".
          if (onReschedule != null) ...[
            const SizedBox(height: Spacing.xs),
            Text(
              _rescheduleHint(a, rescheduleMaxCount),
              style: TextStyle(
                fontSize: 12,
                height: 1.35,
                color: context.tema.textoSecundario,
              ),
            ),
          ],
          if (onCancel != null || onReschedule != null) ...[
            const SizedBox(height: Spacing.sm),
            Align(
              alignment: Alignment.centerRight,
              child: onReschedule != null
                  ? TextButton.icon(
                      onPressed: onReschedule,
                      icon: const Icon(Icons.event_repeat, size: 18),
                      label: Text('Reagendar'.tr),
                      style: TextButton.styleFrom(
                          foregroundColor: context.tema.marcaTexto),
                    )
                  : TextButton.icon(
                      onPressed: onCancel,
                      icon: const Icon(Icons.cancel_outlined, size: 18),
                      label: Text('Cancelar'.tr),
                      style:
                          TextButton.styleFrom(foregroundColor: context.tema.erro),
                    ),
            ),
          ],
          if (a.isCompleted) ...[
            const SizedBox(height: Spacing.sm),
            AvaliarServicoTopo(
                categoria: 'marcacao',
                id: a.id,
                porConfirmar: false,
                profissional: providerName),
          ],
          if (onBookAgain != null) ...[
            const SizedBox(height: Spacing.sm),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: onBookAgain,
                icon: const Icon(Icons.refresh, size: 18),
                label: Text('Marcar de novo'.tr),
                style:
                    TextButton.styleFrom(foregroundColor: context.tema.marcaTexto),
              ),
            ),
          ],
          ],
        ),
      ),
    );
  }

  static String _formatDateTimePt(DateTime dt) {
    const weekdays = ['Seg', 'Ter', 'Qua', 'Qui', 'Sex', 'Sáb', 'Dom'];
    const months = [
      'jan', 'fev', 'mar', 'abr', 'mai', 'jun',
      'jul', 'ago', 'set', 'out', 'nov', 'dez',
    ];
    final wd = weekdays[(dt.weekday - 1).clamp(0, 6)];
    final mo = months[(dt.month - 1).clamp(0, 11)];
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return '$wd, ${dt.day} $mo • $hh:$mm';
  }
}

class _ProviderThumb extends StatelessWidget {
  const _ProviderThumb({required this.photoUrl});
  final String? photoUrl;

  @override
  Widget build(BuildContext context) {
    final hasPhoto = photoUrl != null && photoUrl!.isNotEmpty;
    return ClipRRect(
      borderRadius: BorderRadius.circular(context.tema.raioMd),
      child: SizedBox(
        width: 56,
        height: 56,
        child: hasPhoto
            ? Image.network(
                photoUrl!,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => const _ThumbFallback(),
                loadingBuilder: (_, child, prog) =>
                    prog == null ? child : const _ThumbFallback(),
              )
            : const _ThumbFallback(),
      ),
    );
  }
}

class _ThumbFallback extends StatelessWidget {
  const _ThumbFallback();

  @override
  Widget build(BuildContext context) {
    return Container(
      color: context.tema.superficie,
      alignment: Alignment.center,
      child: Icon(Icons.content_cut, color: context.tema.marcaTexto, size: 26),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({required this.appointment});
  final AppointmentModel appointment;

  @override
  Widget build(BuildContext context) {
    final (label, color) = _resolve(appointment, context.tema);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: Spacing.sm, vertical: Spacing.xs),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(context.tema.raioXl),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }

  static (String, Color) _resolve(AppointmentModel a, BoraTema t) {
    if (a.isCompleted) return ('Concluída'.tr, t.marcaTexto);
    if (a.isNoShow) return ('Faltou'.tr, t.erro);
    if (a.isCancelled) return ('Cancelada'.tr, t.pedra500);
    if (a.isConfirmed) return ('Confirmada'.tr, t.sucesso);
    if (a.isPendingPayment) return ('Aguarda pagamento'.tr, t.nota);
    return (a.status, t.pedra500);
  }
}

/// BLOCO E (2026-07-28) — texto de apoio da política "só reagendamento".
/// Quando resta 1 (ou 0) reagendamento, avisa explicitamente.
String _rescheduleHint(AppointmentModel a, int maxCount) {
  final left = (maxCount - a.rescheduleCount).clamp(0, maxCount);
  const base = 'Não podes vir? Reagenda para outro dia — o valor que pagaste fica reservado para a tua marcação.';
  if (left == 0) return 'Já não podes reagendar esta marcação.'.tr;
  if (left == 1) return '{0}\nPodes reagendar mais 1 vez.'.trArgs([base]);
  return base;
}

/// Estado do pagamento em PT-PT (valores reais da coluna deposit_status).
/// FIM DO SINAL (2026-08-03): a coluna manteve o nome `deposit_*` mas o que lá
/// está é o valor TOTAL do serviço, cobrado no acto da marcação. Chamar-lhe
/// "sinal" mentia ao cliente ("restante na barbearia" quando já não há resto).
String _paymentLabel(AppointmentModel a) {
  final eur = (a.depositCents / 100).toStringAsFixed(2);
  final noun = 'Total €{0}'.trArgs([eur]);
  switch (a.depositStatus) {
    case 'paid':
      return '{0} pago'.trArgs([noun]);
    case 'pending':
      return '{0} pendente'.trArgs([noun]);
    case 'refunded':
      return '{0} reembolsado'.trArgs([noun]);
    case 'retained':
      return '{0} retido'.trArgs([noun]);
    case 'waived':
      return 'Sem pagamento'.tr;
    default:
      return noun;
  }
}

/// Sessão 2026-06-11 — detalhe da marcação ao tocar no card (padrão
/// Fresha/Booksy). Cancelar disponível só em marcações futuras.
class _AppointmentDetailSheet extends StatelessWidget {
  const _AppointmentDetailSheet({
    required this.appointment,
    this.onCancel,
    this.onReschedule,
    this.rescheduleMaxCount = 2,
  });

  final AppointmentModel appointment;
  final VoidCallback? onCancel;
  final VoidCallback? onReschedule;
  final int rescheduleMaxCount;

  @override
  Widget build(BuildContext context) {
    final a = appointment;
    final providerName =
        (a.providerName != null && a.providerName!.isNotEmpty)
            ? a.providerName!
            : 'Barbearia'.tr;
    return SingleChildScrollView(
      padding: EdgeInsets.only(
        left: Spacing.lg,
        right: Spacing.lg,
        top: Spacing.md,
        bottom: Spacing.lg + MediaQuery.of(context).padding.bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: context.tema.divisor,
                borderRadius: BorderRadius.circular(context.tema.raioXl),
              ),
            ),
          ),
          const SizedBox(height: Spacing.md),
          Row(
            children: [
              _ProviderThumb(photoUrl: a.providerPhotoUrl),
              const SizedBox(width: Spacing.md),
              Expanded(
                child: Text(
                  providerName,
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: context.tema.texto,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              _StatusBadge(appointment: a),
            ],
          ),
          const SizedBox(height: Spacing.sm),
          const Divider(),
          _DetailRow(
            icon: Icons.content_cut,
            label: 'Serviço'.tr,
            value: a.serviceName ?? '—',
          ),
          _DetailRow(
            icon: Icons.person_outline,
            label: 'Profissional'.tr,
            value: a.staffName ?? 'Qualquer profissional',
          ),
          _DetailRow(
            icon: Icons.schedule,
            label: 'Data e hora'.tr,
            value: _AppointmentCard._formatDateTimePt(
                horaLisboa(a.scheduledAt)), // app-15-11: hora de Lisboa
          ),
          _DetailRow(
            icon: Icons.timer_outlined,
            label: 'Duração'.tr,
            value: '${a.durationMinutes} min',
          ),
          _DetailRow(
            icon: Icons.payments_outlined,
            label: 'Preço total'.tr,
            value: eur((a.servicePriceCents / 100)),
          ),
          _DetailRow(
            icon: Icons.savings_outlined,
            label: 'Pago pela app'.tr,
            value: _paymentLabel(a),
          ),
          if (a.wasRescheduled && a.originalScheduledAt != null)
            _DetailRow(
              icon: Icons.event_repeat,
              label: 'Reagendada'.tr,
              value: 'Horário original: '
                  '${_AppointmentCard._formatDateTimePt(horaLisboa(a.originalScheduledAt!))}',
            ),
          if (a.clientNotes != null && a.clientNotes!.isNotEmpty)
            _DetailRow(
              icon: Icons.notes_outlined,
              label: 'Notas'.tr,
              value: a.clientNotes!,
            ),
          if (a.isCancelled &&
              a.cancelReason != null &&
              a.cancelReason!.isNotEmpty)
            _DetailRow(
              icon: Icons.cancel_outlined,
              label: 'Cancelamento'.tr,
              value: a.cancelReason!,
            ),
          if (onReschedule != null) ...[
            const SizedBox(height: Spacing.md),
            Text(
              _rescheduleHint(a, rescheduleMaxCount),
              style: TextStyle(
                fontSize: 13,
                height: 1.35,
                color: context.tema.textoSecundario,
              ),
            ),
            const SizedBox(height: Spacing.sm),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: onReschedule,
                icon: const Icon(Icons.event_repeat, size: 18),
                label: Text('Reagendar marcação'.tr),
                style: OutlinedButton.styleFrom(
                  foregroundColor: context.tema.marcaTexto,
                  side: BorderSide(color: context.tema.marcaTexto),
                ),
              ),
            ),
          ],
          if (onCancel != null) ...[
            const SizedBox(height: Spacing.md),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: onCancel,
                icon: const Icon(Icons.cancel_outlined, size: 18),
                label: Text('Cancelar marcação'.tr),
                style: OutlinedButton.styleFrom(
                  foregroundColor: context.tema.erro,
                  side: BorderSide(color: context.tema.erro),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Spacing.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: context.tema.textoSuave),
          const SizedBox(width: Spacing.sm),
          SizedBox(
            width: 104,
            child: Text(
              label,
              style: TextStyle(
                fontSize: 13,
                color: context.tema.textoSecundario,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: context.tema.texto,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.message, required this.onRetry});
  final String message;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(Spacing.xxxl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline, size: 48, color: context.tema.erro),
            const SizedBox(height: Spacing.md),
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: Spacing.lg),
            ElevatedButton(
              onPressed: onRetry,
              child: Text('Tentar de novo'.tr),
            ),
          ],
        ),
      ),
    );
  }
}
