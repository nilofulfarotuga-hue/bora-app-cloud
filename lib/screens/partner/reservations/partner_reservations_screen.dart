import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../config/app_colors.dart';
import '../../../config/bora_tema.dart';
import '../../../l10n/tr.dart';
import '../../../models/client_restaurant_profile.dart';
import '../../../models/reservation_model.dart';
import '../../../models/restaurant_table.dart';
import '../../../stores/partner_reservas_store.dart';
import '../../../utils/hora_lisboa.dart';
// M10 2.14 iii (09/11/2026): preços no formato de Portugal ("2,50 €"),
// só a forma de mostrar — os valores são os mesmos.
import '../../../utils/euros.dart';
import 'sugerir_horario_sheet.dart';

/// Reservas PRO F4 — lista partner com 3 tabs.
///
/// Layout inspirado em OpenTable Restaurant Center "Pending requests"
/// e SevenRooms reservation tray.
/// 3 tabs: Pendentes / Hoje / Histórico.
/// Pré-fetch ClientProfiles ONCE (anti N+1 VIP badges).
class PartnerReservationsScreen extends StatefulWidget {
  const PartnerReservationsScreen({
    super.key,
    required this.restaurantId,
    required this.restaurantName,
  });

  final String restaurantId;
  final String restaurantName;

  @override
  State<PartnerReservationsScreen> createState() =>
      _PartnerReservationsScreenState();
}

class _PartnerReservationsScreenState extends State<PartnerReservationsScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  late Future<List<ReservationModel>> _pendingFuture;
  late Future<List<ReservationModel>> _todayFuture;
  late Future<List<ReservationModel>> _futureFuture;
  late Future<List<ReservationModel>> _historyFuture;
  Map<String, ClientRestaurantProfile> _profilesByClientId = {};

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
    _refreshAll();
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  void _refreshAll() {
    final store = context.read<PartnerReservasStore>();
    setState(() {
      _pendingFuture = store.fetchRestaurantReservations(
        restaurantId: widget.restaurantId,
        filter: 'pending',
      );
      _todayFuture = store.fetchRestaurantReservations(
        restaurantId: widget.restaurantId,
        filter: 'today',
      );
      _futureFuture = store.fetchRestaurantReservations(
        restaurantId: widget.restaurantId,
        filter: 'future',
      );
      _historyFuture = store.fetchRestaurantReservations(
        restaurantId: widget.restaurantId,
        filter: 'history',
      );
    });
    _loadProfiles();
  }

  Future<void> _loadProfiles() async {
    try {
      final profiles = await context
          .read<PartnerReservasStore>()
          .fetchClientProfiles(widget.restaurantId);
      if (!mounted) return;
      setState(() {
        _profilesByClientId = {for (final p in profiles) p.clientUserId: p};
      });
    } catch (_) {
      // VIP badges são opcionais — não bloquear UI.
    }
  }

  Future<void> _onAccept(ReservationModel r) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await context
          .read<PartnerReservasStore>()
          .decideReservation(reservationId: r.id, accept: true);
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text('Reserva aceite. Cliente foi avisado.'.tr),
          backgroundColor: context.tema.marca,
        ),
      );
      _refreshAll();
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(
        content: Text(e.toString().replaceFirst('Exception: ', '')),
        backgroundColor: context.tema.erroVivo,
      ));
    }
  }

  Future<void> _onReject(ReservationModel r) async {
    final reasonCtrl = TextEditingController();
    // fechar-tudo-15-11: só se promete a devolução que o código faz. Com
    // pré-pagamento, a rejeição passa pela Edge que devolve o dinheiro; se
    // ela ainda não estiver instalada, a reserva não é rejeitada.
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Rejeitar reserva'.tr),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              r.prepaymentCents > 0
                  ? 'Ao rejeitar, o cliente é avisado e a Bora devolve-lhe os {0} do pré-pagamento.'
                      .trArgs([eurCents(r.prepaymentCents)])
                  : 'Ao rejeitar, o cliente é avisado.'.tr,
              style: TextStyle(
                  color: context.tema.textoSecundario, fontSize: 13),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: reasonCtrl,
              maxLength: 200,
              decoration: InputDecoration(
                labelText: 'Motivo (opcional)'.tr,
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('Voltar'.tr),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: context.tema.erroVivo),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('Rejeitar'.tr),
          ),
        ],
      ),
    );
    if (result != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final recusa = await context.read<PartnerReservasStore>().rejectReservation(
            reservation: r,
            reason: reasonCtrl.text.trim().isEmpty ? null : reasonCtrl.text.trim(),
          );
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(content: Text(recusa.texto)));
      _refreshAll();
    } catch (e) {
      if (!mounted) return;
      // A parte do servidor ainda por instalar não é erro do parceiro: aviso
      // calmo, sem vermelho, e a reserva fica como estava.
      final calmo = e is RecusaReservaFalhou &&
          e.motivo == MotivoFalhaRecusa.naoInstalada;
      messenger.showSnackBar(SnackBar(
        content: Text(e.toString().replaceFirst('Exception: ', '')),
        backgroundColor: calmo ? null : context.tema.erroVivo,
      ));
    }
  }

  /// Reserva grátis: sugerir outra hora (e mesa). O cliente responde na app;
  /// sem resposta dentro do prazo, o servidor cancela e avisa os dois.
  Future<void> _onSuggest(ReservationModel r) async {
    final messenger = ScaffoldMessenger.of(context);
    final store = context.read<PartnerReservasStore>();
    try {
      final opcoes = await store.fetchSuggestionOptions(r.id);
      if (!mounted) return;
      final escolha = await showModalBottomSheet<SugestaoEscolhida>(
        context: context,
        isScrollControlled: true,
        builder: (_) => SugerirHorarioSheet(opcoes: opcoes),
      );
      if (escolha == null || !mounted) return;
      final res = await store.suggestOtherTime(
        reservationId: r.id,
        hora: escolha.hora,
        tableId: escolha.mesaId,
        note: escolha.nota,
      );
      if (!mounted) return;
      final prazo = DateTime.tryParse('${res['expires_at'] ?? ''}');
      messenger.showSnackBar(SnackBar(
        backgroundColor: context.tema.marca,
        content: Text(prazo == null
            ? 'Sugestão enviada ao cliente.'.tr
            : 'Sugestão enviada. O cliente tem até às {0} para responder.'
                .trArgs([_hhmm(horaLisboa(prazo))])),
      ));
      _refreshAll();
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(
        content: Text(e.toString().replaceFirst('Exception: ', '')),
        backgroundColor: context.tema.erroVivo,
      ));
    }
  }

  Future<void> _onMarkArrival(ReservationModel r) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final res =
          await context.read<PartnerReservasStore>().markArrival(r.id);
      final creditCents = (res['credit_cents'] as int?) ?? 0;
      final payoutCents = (res['payout_cents'] as int?) ?? 0;
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Row(
            children: [
              Icon(Icons.check_circle, color: context.tema.marcaTexto),
              SizedBox(width: 8),
              Text('Chegada marcada'.tr),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '{0} creditados ao cliente.'.trArgs([eurCents(creditCents)]),
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              Text(
                'A Bora deve-te {0} (settlement semanal).'.trArgs([eurCents(payoutCents)]),
                style: TextStyle(color: context.tema.textoSecundario),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('OK'),
            ),
          ],
        ),
      );
      _refreshAll();
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(
        content: Text(e.toString().replaceFirst('Exception: ', '')),
        backgroundColor: context.tema.erroVivo,
      ));
    }
  }

  Future<void> _onSeat(ReservationModel r) async {
    // Modal escolher mesa.
    try {
      final tables = await context
          .read<PartnerReservasStore>()
          .fetchTables(restaurantId: widget.restaurantId);
      if (!mounted) return;
      final eligible =
          tables.where((t) => t.capacity >= r.people).toList();
      final selected = await showModalBottomSheet<RestaurantTable?>(
        context: context,
        isScrollControlled: true,
        builder: (ctx) => _TablePickerSheet(tables: eligible, party: r.people),
      );
      if (selected == null || !mounted) return;
      await context.read<PartnerReservasStore>().markSeated(
            reservationId: r.id,
            tableId: selected.id,
          );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Sentado na mesa {0}.'.trArgs([selected.numero])),
          backgroundColor: context.tema.marca,
        ),
      );
      _refreshAll();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(e.toString().replaceFirst('Exception: ', '')),
        backgroundColor: context.tema.erroVivo,
      ));
    }
  }

  Future<void> _onFinish(ReservationModel r) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final res =
          await context.read<PartnerReservasStore>().markFinished(r.id);
      final turnTime = (res['turn_time_minutes'] as int?) ?? 0;
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            turnTime > 0
                ? 'Mesa libertada (ocupada {0} min).'.trArgs([turnTime])
                : 'Mesa libertada.'.tr,
          ),
          backgroundColor: context.tema.marca,
        ),
      );
      _refreshAll();
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(
        content: Text(e.toString().replaceFirst('Exception: ', '')),
        backgroundColor: context.tema.erroVivo,
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.tema.fundo,
      appBar: AppBar(
        backgroundColor: context.tema.barraTopo,
        elevation: 0,
        iconTheme: IconThemeData(color: context.tema.sobreBarraTopo),
        actionsIconTheme: IconThemeData(color: context.tema.sobreBarraTopo),
        flexibleSpace: const DecoratedBox(
          decoration: BoxDecoration(gradient: AppColors.headerGradient),
        ),
        title: Text(
          'Reservas'.tr,
          style: TextStyle(color: context.tema.sobreBarraTopo, fontWeight: FontWeight.w600),
        ),
        bottom: TabBar(
          controller: _tabController,
          labelColor: context.tema.sobreBarraTopo,
          unselectedLabelColor: Colors.white70,
          indicatorColor: context.tema.sobreBarraTopo,
          tabs: [
            Tab(text: 'Pendentes'.tr),
            Tab(text: 'Hoje'.tr),
            Tab(text: 'Futuras'.tr),
            Tab(text: 'Histórico'.tr),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          _buildList(_pendingFuture, 'Sem reservas pendentes.'.tr),
          _buildList(_todayFuture, 'Sem reservas hoje.'.tr),
          _buildFutureList(_futureFuture),
          _buildList(_historyFuture, 'Sem reservas passadas.'.tr),
        ],
      ),
    );
  }

  Widget _buildList(Future<List<ReservationModel>> future, String empty) {
    return FutureBuilder<List<ReservationModel>>(
      future: future,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snap.hasError) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.error_outline,
                      size: 48, color: context.tema.erroVivo),
                  const SizedBox(height: 12),
                  Text(
                    snap.error.toString().replaceFirst('Exception: ', ''),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 12),
                  ElevatedButton(
                    onPressed: () async => _refreshAll(),
                    child: Text('Tentar de novo'.tr),
                  ),
                ],
              ),
            ),
          );
        }
        final list = snap.data ?? const [];
        if (list.isEmpty) {
          return RefreshIndicator(
            onRefresh: () async => _refreshAll(),
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              children: [
                const SizedBox(height: 80),
                Center(
                  child: Text(
                    empty,
                    style: TextStyle(color: context.tema.textoSecundario),
                  ),
                ),
              ],
            ),
          );
        }
        return RefreshIndicator(
          onRefresh: () async => _refreshAll(),
          child: ListView.builder(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.symmetric(vertical: 8),
            itemCount: list.length,
            itemBuilder: (_, i) => _ReservationCard(
              reservation: list[i],
              profile: _profilesByClientId[list[i].clientUserId],
              onAccept: () => _onAccept(list[i]),
              onReject: () => _onReject(list[i]),
              onSuggest: () => _onSuggest(list[i]),
              onMarkArrival: () => _onMarkArrival(list[i]),
              onSeat: () => _onSeat(list[i]),
              onFinish: () => _onFinish(list[i]),
            ),
          ),
        );
      },
    );
  }

  // BUG 3 — separador "Futuras" agrupado por data (header sticky).
  Widget _buildFutureList(Future<List<ReservationModel>> future) {
    return FutureBuilder<List<ReservationModel>>(
      future: future,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snap.hasError) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.error_outline,
                      size: 48, color: context.tema.erroVivo),
                  const SizedBox(height: 12),
                  Text(
                    snap.error.toString().replaceFirst('Exception: ', ''),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 12),
                  ElevatedButton(
                    onPressed: () async => _refreshAll(),
                    child: Text('Tentar de novo'.tr),
                  ),
                ],
              ),
            ),
          );
        }
        final list = snap.data ?? const <ReservationModel>[];
        if (list.isEmpty) {
          return RefreshIndicator(
            onRefresh: () async => _refreshAll(),
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              children: [
                SizedBox(height: 80),
                Center(
                  child: Text(
                    'Sem reservas futuras agendadas.'.tr,
                    style: TextStyle(color: context.tema.textoSecundario),
                  ),
                ),
              ],
            ),
          );
        }
        // Agrupa por dia local preservando ordem ASC do servidor.
        final items = <Widget>[];
        String? currentKey;
        for (final r in list) {
          final local = horaLisboa(r.reservedFor);
          final key = '${local.year}-${local.month}-${local.day}';
          if (key != currentKey) {
            currentKey = key;
            items.add(_FutureDateHeader(date: local));
          }
          items.add(_ReservationCard(
            reservation: r,
            profile: _profilesByClientId[r.clientUserId],
            readOnly: true,
            onAccept: () async {},
            onReject: () async {},
            onSuggest: () async {},
            onMarkArrival: () async {},
            onSeat: () async {},
            onFinish: () async {},
          ));
        }
        return RefreshIndicator(
          onRefresh: () async => _refreshAll(),
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.symmetric(vertical: 8),
            children: items,
          ),
        );
      },
    );
  }
}

/// "HH:MM" de um instante já em hora de Lisboa.
String _hhmm(DateTime d) =>
    '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

class _ReservationCard extends StatefulWidget {
  const _ReservationCard({
    required this.reservation,
    required this.profile,
    required this.onAccept,
    required this.onReject,
    required this.onSuggest,
    required this.onMarkArrival,
    required this.onSeat,
    required this.onFinish,
    this.readOnly = false,
  });

  final ReservationModel reservation;
  final ClientRestaurantProfile? profile;
  final Future<void> Function() onAccept;
  final Future<void> Function() onReject;
  final Future<void> Function() onSuggest;
  final Future<void> Function() onMarkArrival;
  final Future<void> Function() onSeat;
  final Future<void> Function() onFinish;
  final bool readOnly;

  @override
  State<_ReservationCard> createState() => _ReservationCardState();
}

class _ReservationCardState extends State<_ReservationCard> {
  bool _busy = false;

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // "Sugerir outro horário" abre uma folha e espera a escolha do parceiro:
  // sem rodinha a girar no cartão atrás da folha (nunca parava enquanto ele
  // escolhia); só se impede abrir duas folhas com dois toques.
  bool _aSugerir = false;

  Future<void> _sugerir() async {
    if (_busy || _aSugerir) return;
    _aSugerir = true;
    try {
      await widget.onSuggest();
    } finally {
      _aSugerir = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.reservation;
    final clientName = r.clientName.isNotEmpty
        ? r.clientName
        : (widget.profile?.clientName ?? 'Cliente'.tr);
    final clientPhone = r.clientPhone.isNotEmpty
        ? r.clientPhone
        : (widget.profile?.clientPhone ?? '');
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              clientName,
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                color: context.tema.texto,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (widget.profile?.isVip == true)
                            const _Badge(
                              label: 'VIP',
                              color: Color(0xFFD4AF37),
                            ),
                          if (widget.profile?.isBlocked == true)
                            _Badge(
                              label: 'Bloqueado'.tr,
                              color: context.tema.erroVivo,
                            ),
                        ],
                      ),
                      if (clientPhone.isNotEmpty)
                        Text(
                          clientPhone,
                          style: TextStyle(
                            fontSize: 12,
                            color: context.tema.textoSecundario,
                          ),
                        ),
                      const SizedBox(height: 4),
                      Text(
                        _formatDateTimePt(horaLisboa(r.reservedFor)),
                        style: TextStyle(
                          fontSize: 13,
                          color: context.tema.textoSecundario,
                        ),
                      ),
                      Text(
                        r.people == 1
                            ? '1 pessoa'.tr
                            : '{0} pessoas'.trArgs([r.people]),
                        style: TextStyle(
                          fontSize: 13,
                          color: context.tema.textoSecundario,
                        ),
                      ),
                      if (r.isGratis || r.meal != null || r.isGroupRequest)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Wrap(
                            spacing: 0,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              _MesaDaReserva(reservationId: r.id),
                              if (r.isGroupRequest)
                                _Badge(label: 'Pedido de grupo'.tr, color: context.tema.info),
                              if (r.meal == 'lunch')
                                _Badge(label: 'Almoço'.tr, color: context.tema.textoSecundario),
                              if (r.meal == 'dinner')
                                _Badge(label: 'Jantar'.tr, color: context.tema.textoSecundario),
                              if (r.isGratis)
                                _Badge(label: 'Grátis'.tr, color: context.tema.marcaTexto),
                              if (r.origem == 'whatsapp')
                                _Badge(label: 'WhatsApp'.tr, color: Color(0xFF25D366)),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
                _StatusBadge(reservation: r),
              ],
            ),
            if (r.notes != null && r.notes!.isNotEmpty) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                    horizontal: 8, vertical: 6),
                decoration: BoxDecoration(
                  color: context.tema.superficie,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  r.notes!,
                  style: TextStyle(
                    fontSize: 12,
                    color: context.tema.textoSecundario,
                  ),
                ),
              ),
            ],
            if (!widget.readOnly) ...[
              const SizedBox(height: 10),
              _buildActions(r),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildActions(ReservationModel r) {
    if (_busy) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(8),
          child: SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    }
    if (r.isSuggestedOtherTime) {
      // Já se sugeriu outra hora: agora é o cliente que decide (uma
      // contraproposta de cada vez). O servidor avisa a resposta ou o prazo.
      final p = r.proposedFor == null ? null : horaLisboa(r.proposedFor!);
      final ate = r.proposalExpiresAt == null
          ? null
          : horaLisboa(r.proposalExpiresAt!);
      return Container(
        key: const ValueKey('sugestao-em-aberto'),
        width: double.infinity,
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: context.tema.aviso.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          'Sugeriste as {0}. À espera da resposta do cliente até às {1}.'
              .trArgs([p == null ? '—' : _hhmm(p), ate == null ? '—' : _hhmm(ate)]),
          style: TextStyle(fontSize: 13, color: context.tema.texto),
        ),
      );
    }
    if (r.isPending) {
      final decidir = Row(
        children: [
          Expanded(
            child: FilledButton.icon(
              onPressed: () => _run(widget.onAccept),
              style: FilledButton.styleFrom(
                backgroundColor: context.tema.acao,
                foregroundColor: context.tema.sobreAcao,
              ),
              icon: const Icon(Icons.check, size: 18),
              label: Text('Aceitar'.tr),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: OutlinedButton.icon(
              onPressed: () => _run(widget.onReject),
              style: OutlinedButton.styleFrom(
                foregroundColor: context.tema.erroVivo,
                side: BorderSide(color: context.tema.erroVivo),
              ),
              icon: const Icon(Icons.close, size: 18),
              label: Text('Rejeitar'.tr),
            ),
          ),
        ],
      );
      // Só nas reservas grátis (sem sinal): a paga segue o caminho de sempre.
      if (!r.isGratis || r.status != ReservationStatus.pending) return decidir;
      return Column(
        children: [
          decidir,
          const SizedBox(height: 6),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              key: const ValueKey('sugerir-outro-horario'),
              onPressed: _sugerir,
              icon: const Icon(Icons.schedule, size: 18),
              label: Text('Sugerir outro horário'.tr),
            ),
          ),
        ],
      );
    }
    if (r.isApproved && r.arrivedAt == null && r.seatedAt == null && r.isGratis) {
      // Reserva grátis: "Marcar chegada" dá crédito de 2 € ao cliente e
      // 2 € ao parceiro (partner_mark_arrival), que só fazem sentido com o
      // sinal pago. Até a função do servidor distinguir as duas (proposta à
      // espera do "autorizo"), aqui só se senta o cliente na mesa.
      return SizedBox(
        width: double.infinity,
        child: FilledButton.icon(
          onPressed: () => _run(widget.onSeat),
          style: FilledButton.styleFrom(
            backgroundColor: context.tema.acao,
            foregroundColor: context.tema.sobreAcao,
          ),
          icon: const Icon(Icons.event_seat, size: 18),
          label: Text('Sentar na mesa'.tr),
        ),
      );
    }
    if (r.isApproved && r.arrivedAt == null && r.seatedAt == null) {
      return Row(
        children: [
          Expanded(
            child: FilledButton.icon(
              onPressed: () => _run(widget.onMarkArrival),
              style: FilledButton.styleFrom(
                backgroundColor: context.tema.acao,
                foregroundColor: context.tema.sobreAcao,
              ),
              icon: const Icon(Icons.location_on, size: 18),
              label: Text('Marcar chegada'.tr),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: OutlinedButton.icon(
              onPressed: () => _run(widget.onSeat),
              icon: const Icon(Icons.event_seat, size: 18),
              label: Text('Sentar'.tr),
            ),
          ),
        ],
      );
    }
    if (r.seatedAt != null && r.finishedAt == null) {
      return SizedBox(
        width: double.infinity,
        child: OutlinedButton.icon(
          onPressed: () => _run(widget.onFinish),
          icon: const Icon(Icons.flag_outlined, size: 18),
          label: Text('Terminar'.tr),
        ),
      );
    }
    return const SizedBox.shrink();
  }

  static String _formatDateTimePt(DateTime dt) {
    const wd = ['Seg', 'Ter', 'Qua', 'Qui', 'Sex', 'Sáb', 'Dom'];
    const mo = [
      'jan', 'fev', 'mar', 'abr', 'mai', 'jun',
      'jul', 'ago', 'set', 'out', 'nov', 'dez',
    ];
    final w = wd[(dt.weekday - 1).clamp(0, 6)].tr;
    final m = mo[(dt.month - 1).clamp(0, 11)].tr;
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return '$w, ${dt.day} $m • $hh:$mm';
  }
}

/// A mesa presa por uma reserva grátis (ex.: "Mesa A1"). Lê
/// `reserva_mesas_de`, que só responde ao dono da loja, ao cliente e ao admin.
class _MesaDaReserva extends StatelessWidget {
  const _MesaDaReserva({required this.reservationId});
  final String reservationId;

  static final Map<String, Future<String?>> _cache = {};

  static Future<String?> _ler(String id) async {
    try {
      final rows = await Supabase.instance.client
          .rpc('reserva_mesas_de', params: {'p_reservation_ids': [id]});
      final l = (rows as List?) ?? const [];
      return l.isEmpty ? null : (l.first as Map)['numero'] as String?;
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<String?>(
      future: _cache.putIfAbsent(reservationId, () => _ler(reservationId)),
      builder: (context, snap) {
        final n = snap.data;
        if (n == null) return const SizedBox.shrink();
        return _Badge(label: 'Mesa {0}'.trArgs([n]), color: context.tema.nota);
      },
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.label, required this.color});
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(left: 6),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w800,
          color: color,
        ),
      ),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({required this.reservation});
  final ReservationModel reservation;

  @override
  Widget build(BuildContext context) {
    final r = reservation;
    String label;
    Color color;
    if (r.isFinished) {
      label = 'Concluída'.tr;
      color = context.tema.marcaTexto;
    } else if (r.seatedAt != null) {
      label = 'Sentada'.tr;
      color = context.tema.marcaTexto;
    } else if (r.arrivedAt != null) {
      label = 'Chegou'.tr;
      color = context.tema.marcaTexto;
    } else if (r.isCancelled) {
      label = 'Cancelada'.tr;
      color = context.tema.pedra500;
    } else if (r.isNoShow) {
      label = 'Não apareceu'.tr;
      color = context.tema.erroVivo;
    } else if (r.isApproved) {
      label = 'Confirmada'.tr;
      color = context.tema.marcaTexto;
    } else if (r.isSuggestedOtherTime) {
      label = 'Hora sugerida'.tr;
      color = context.tema.aviso;
    } else if (r.isPending) {
      label = 'Pendente'.tr;
      color = context.tema.nota;
    } else {
      label = r.status;
      color = context.tema.pedra500;
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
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
}

class _TablePickerSheet extends StatelessWidget {
  const _TablePickerSheet({required this.tables, required this.party});
  final List<RestaurantTable> tables;
  final int party;

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      initialChildSize: 0.6,
      minChildSize: 0.4,
      maxChildSize: 0.9,
      expand: false,
      builder: (ctx, scroll) => Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              'Escolher mesa para {0} {1}'.trArgs([party, party == 1 ? "pessoa" : "pessoas"]),
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          Expanded(
            child: tables.isEmpty
                ? Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        'Sem mesas com capacidade suficiente.'.tr,
                        textAlign: TextAlign.center,
                      ),
                    ),
                  )
                : ListView.builder(
                    controller: scroll,
                    itemCount: tables.length,
                    itemBuilder: (_, i) {
                      final t = tables[i];
                      return ListTile(
                        leading: CircleAvatar(
                          backgroundColor:
                              context.tema.marca.withValues(alpha: 0.1),
                          child: Text(
                            t.numero,
                            style: TextStyle(
                              color: context.tema.marcaTexto,
                              fontWeight: FontWeight.bold,
                              fontSize: 12,
                            ),
                          ),
                        ),
                        title: Text('Mesa {0}'.trArgs([t.numero])),
                        subtitle: Text(
                          '{0} lugares • {1}'.trArgs([t.capacity, _zonaLabel(t.zona)]),
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => Navigator.pop(ctx, t),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  String _zonaLabel(String zona) {
    switch (zona) {
      case 'esplanada':
        return 'Esplanada'.tr;
      case 'balcao':
        return 'Balcão'.tr;
      case 'privado':
        return 'Privado'.tr;
      default:
        return 'Interior'.tr;
    }
  }
}

class _FutureDateHeader extends StatelessWidget {
  const _FutureDateHeader({required this.date});

  final DateTime date;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
      child: Text(
        _formatDateHeaderPt(date),
        style: TextStyle(
          fontWeight: FontWeight.w700,
          color: context.tema.texto,
          fontSize: 14,
        ),
      ),
    );
  }

  static String _formatDateHeaderPt(DateTime d) {
    const wd = ['Seg', 'Ter', 'Qua', 'Qui', 'Sex', 'Sáb', 'Dom'];
    const mo = [
      'Jan', 'Fev', 'Mar', 'Abr', 'Mai', 'Jun',
      'Jul', 'Ago', 'Set', 'Out', 'Nov', 'Dez',
    ];
    final w = wd[(d.weekday - 1).clamp(0, 6)].tr;
    final m = mo[(d.month - 1).clamp(0, 11)].tr;
    return '$w, ${d.day} $m';
  }
}
