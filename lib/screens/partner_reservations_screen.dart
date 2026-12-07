import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/bora_tema.dart';
import '../models/reservation_model.dart';
import '../stores/partner_reservas_store.dart';
import '../utils/hora_lisboa.dart';
import '../widgets/bora/bora_screen_app_bar.dart';
import '../widgets/bora_support_fab.dart';

/// Partner dashboard — reservations section (BR §14.7).
class PartnerReservationsScreen extends StatefulWidget {
  const PartnerReservationsScreen({super.key, required this.restaurantId});

  final String restaurantId;

  @override
  State<PartnerReservationsScreen> createState() =>
      _PartnerReservationsScreenState();
}

class _PartnerReservationsScreenState
    extends State<PartnerReservationsScreen> {
  late Future<List<ReservationModel>> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<List<ReservationModel>> _load() async {
    final client = Supabase.instance.client;
    final rows = await client
        .from('reservations')
        .select()
        .eq('restaurant_id', widget.restaurantId)
        .order('reserved_for', ascending: true);
    return (rows as List)
        .cast<Map<String, dynamic>>()
        .map(ReservationModel.fromSupabase)
        .toList();
  }

  /// T2.F (BR §18): use server RPCs that enforce ownership + payment status
  /// + create menu credit + auto-refund on rejection.
  /// 2026-10-03: reservas com uma acção a decorrer. Rejeitar dispara
  /// reembolso e "chegou" cria crédito — um duplo toque não pode mandar duas
  /// chamadas.
  final Set<String> _aDecorrer = {};

  Future<void> _decide(ReservationModel r, bool accept,
      {String? reason}) async {
    if (!_aDecorrer.add(r.id)) return;
    final client = Supabase.instance.client;
    final messenger = ScaffoldMessenger.of(context);
    try {
      if (accept) {
        await client.rpc('partner_decide_reservation', params: {
          'p_reservation_id': r.id,
          'p_accept': accept,
          'p_reason': reason,
        }).timeout(const Duration(seconds: 20));
        messenger.showSnackBar(
            const SnackBar(content: Text('Reserva aprovada.')));
      } else {
        // fechar-tudo-15-11: rejeitar vai pela mesma porta do ecrã novo, que
        // devolve o pré-pagamento (a RPC sozinha não devolvia nada, apesar
        // de este ecrã prometer a devolução ao parceiro).
        final recusa = await PartnerReservasStore(supabase: client)
            .rejectReservation(reservation: r, reason: reason)
            .timeout(const Duration(seconds: 30));
        messenger.showSnackBar(SnackBar(content: Text(recusa.texto)));
      }
      if (mounted) setState(() => _future = _load());
    } catch (e) {
      debugPrint('[PartnerReservations] decide: $e');
      messenger.showSnackBar(SnackBar(
          content: Text(e is RecusaReservaFalhou
              ? e.texto
              : 'Não foi possível concluir. Atualiza a lista e tenta de novo.')));
      if (mounted) setState(() => _future = _load());
    } finally {
      _aDecorrer.remove(r.id);
    }
  }

  Future<void> _markArrived(ReservationModel r) async {
    if (!_aDecorrer.add(r.id)) return;
    final client = Supabase.instance.client;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await client.rpc('partner_mark_arrival',
          params: {'p_reservation_id': r.id}).timeout(const Duration(seconds: 20));
      messenger.showSnackBar(const SnackBar(
        content: Text('Cliente marcado como chegou. Crédito €3 atribuído.'),
      ));
      if (mounted) setState(() => _future = _load());
    } catch (e) {
      debugPrint('[PartnerReservations] markArrived: $e');
      messenger.showSnackBar(const SnackBar(
          content: Text(
              'Não foi possível concluir. Atualiza a lista e tenta de novo.')));
      if (mounted) setState(() => _future = _load());
    } finally {
      _aDecorrer.remove(r.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.tema.fundo,
      floatingActionButton: const BoraSupportFab(),
      appBar: const BoraScreenAppBar(title: 'Reservas'),
      body: FutureBuilder<List<ReservationModel>>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError) {
            // app-15-11: frase simples no ecrã; o erro técnico fica no registo.
            debugPrint('[partner_reservations] falha a carregar: ${snap.error}');
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('Não foi possível carregar as reservas.'),
                  TextButton(
                    // corpo em bloco: o setState não pode devolver o Future.
                    onPressed: () => setState(() {
                      _future = _load();
                    }),
                    child: const Text('Tentar de novo'),
                  ),
                ],
              ),
            );
          }
          final list = snap.data ?? const <ReservationModel>[];
          if (list.isEmpty) {
            return const Center(child: Text('Sem reservas pendentes.'));
          }
          return RefreshIndicator(
            onRefresh: () async => setState(() => _future = _load()),
            child: ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: list.length,
              separatorBuilder: (_, __) => const SizedBox(height: 10),
              itemBuilder: (context, i) => _ReservationCard(
                reservation: list[i],
                onAccept: () => _decide(list[i], true),
                onReject: () => _decide(list[i], false),
                onArrived: () => _markArrived(list[i]),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _ReservationCard extends StatelessWidget {
  const _ReservationCard({
    required this.reservation,
    required this.onAccept,
    required this.onReject,
    required this.onArrived,
  });

  final ReservationModel reservation;
  final VoidCallback onAccept;
  final VoidCallback onReject;
  final VoidCallback onArrived;

  String get _statusLabel {
    switch (reservation.status) {
      case ReservationStatus.pending:
        return 'Pendente';
      case ReservationStatus.accepted:
      case ReservationStatus.approved:
        return 'Aceite';
      case ReservationStatus.suggestedOtherTime:
        return 'Sugerida outra hora';
      case ReservationStatus.rejected:
      case ReservationStatus.rejectedRefunded:
        return 'Recusada';
      case ReservationStatus.customerArrived:
      case ReservationStatus.arrived:
        return 'Cliente chegou';
      case ReservationStatus.cancelled:
      case ReservationStatus.cancelledRefunded:
      case ReservationStatus.cancelledNoRefund:
        return 'Cancelada';
      case ReservationStatus.noShow:
        return 'Não compareceu';
      default:
        return reservation.status;
    }
  }

  Color _statusColor(BoraTema t) {
    switch (reservation.status) {
      case ReservationStatus.pending:
      case ReservationStatus.pendingPayment:
        return Colors.orange;
      case ReservationStatus.accepted:
      case ReservationStatus.approved:
      case ReservationStatus.confirmed:
      case ReservationStatus.customerArrived:
      case ReservationStatus.arrived:
        return t.sucessoVivo;
      case ReservationStatus.suggestedOtherTime:
        return Colors.blue;
      case ReservationStatus.rejected:
      case ReservationStatus.rejectedRefunded:
      case ReservationStatus.cancelled:
      case ReservationStatus.cancelledRefunded:
      case ReservationStatus.cancelledNoRefund:
      case ReservationStatus.noShow:
        return t.erroVivo;
      default:
        return t.pedra500;
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = horaLisboa(reservation.reservedFor); // app-15-11: hora de Lisboa
    final dateStr =
        '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year} '
        '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${reservation.clientName} · ${reservation.people} pessoas',
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, fontSize: 15),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: _statusColor(context.tema).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    _statusLabel,
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: _statusColor(context.tema)),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text('Quando: $dateStr'),
            Text('Telefone: ${reservation.clientPhone}'),
            if (reservation.notes != null && reservation.notes!.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text('Notas: ${reservation.notes}'),
              ),
            const SizedBox(height: 10),
            if (reservation.status == ReservationStatus.pending)
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: onReject,
                      child: const Text('Recusar'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: onAccept,
                      child: const Text('Aceitar'),
                    ),
                  ),
                ],
              )
            else if (reservation.status == ReservationStatus.accepted) ...[
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: context.tema.ouroFundo,
                  border: Border.all(color: context.tema.ouroTraco),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Text(
                  'Quando o cliente chegar:\n'
                  '· Desconta €2 da conta dele\n'
                  '· Bora paga-te €2 no próximo settlement semanal',
                  style: TextStyle(fontSize: 12),
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: onArrived,
                  icon: const Icon(Icons.chair_alt_outlined),
                  label: const Text('Marcar sentado (€2 crédito)'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
