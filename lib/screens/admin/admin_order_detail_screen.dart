import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/app_colors.dart';
import 'admin_order_edits_screen.dart';
import '../../config/app_spacing.dart';
import '../../widgets/admin/escolher_estafeta_sheet.dart';
import '../../widgets/private_bucket_image.dart';
import '../../widgets/saco_ou_embalagem.dart';
import '../../widgets/admin/admin_fatura_nif_section.dart';
import '../../widgets/admin/admin_substituicao_section.dart';
import '../../widgets/admin/admin_acerto_compra_section.dart';
import '../../widgets/admin/admin_rascunho_compra_section.dart';
import '../../widgets/admin/admin_saco_viagem_section.dart';
import '../../widgets/admin/admin_favor_passos_section.dart';
import '../../widgets/admin/admin_entregue_sem_codigo_button.dart';
import '../../widgets/admin/admin_codigo_entrega_section.dart';
import '../../widgets/admin/admin_recibo_cliente_section.dart';
import '../../widgets/admin/admin_talao_pedido_section.dart';
import '../../widgets/admin/admin_lista_compras_estafeta_section.dart';
import '../../widgets/admin/admin_pago_loja_section.dart';
import '../../widgets/admin/admin_ofertas_do_pedido_section.dart';
import '../../widgets/admin/entrega_propria_acoes.dart';
import '../../services/entrega_propria.dart';
import '../../utils/conta_do_dinheiro_admin.dart';
import '../../utils/deposito_volta_admin.dart'
    show DepositoVoltaPedido, eurosDeCentimos;
import '../../utils/hora_lisboa.dart';
import '../../widgets/admin/reserva_cartao_admin.dart';
import '../../widgets/horas_pedido_agendado.dart';
import '_admin_cancel_order_dialog.dart';
import 'admin_ajustes_peso_screen.dart';
import 'admin_chat_viewer_screen.dart';

/// Full-screen admin detail for an order. Pushed from `admin_orders_screen`
/// (FASE 4 BUG 3 F1.D). 4 tabs:
///   1. Resumo  — info + status badge + acção Cancelar (se estado activo)
///   2. Items   — lista de produtos (read-only)
///   3. Pagamento — método, status, refund info
///   4. Timeline — mudanças de estado + ações administrativas
class AdminOrderDetailScreen extends StatefulWidget {
  const AdminOrderDetailScreen({super.key, required this.orderId});

  final String orderId;

  @override
  State<AdminOrderDetailScreen> createState() => _AdminOrderDetailScreenState();
}

class _AdminOrderDetailScreenState extends State<AdminOrderDetailScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tab;

  Map<String, dynamic>? _order;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _tab = TabController(length: 5, vsync: this);
    _refresh();
  }

  @override
  void dispose() {
    _tab.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await Supabase.instance.client
          .from('orders')
          .select(
              'id, status, payment_method, payment_status, payment_intent_id, '
              'price, total, final_total, cash_total_due, vendor_name, restaurant_id, user_id, '
              'assigned_driver_id, preassigned_driver_id, preassigned_by, '
              'driver_assigned_at, service_type, items, items_added, '
              'dropoff_address, pickup_address, '
              'cancel_reason, cancelled_at, '
              'cancelled_by, cancellation_initiator, cancellation_reason_code, '
              'refund_id, refund_status, refund_amount, refund_method, '
              'refunded_at, created_at, '
              // T1.1: payment breakdown columns
              'wallet_applied_cents, tokens_applied_count, '
              'tokens_applied_value_cents, stripe_charge_cents, '
              // 30/11/2026: "Fecha com código" precisa do crédito de menu.
              'menu_credit_applied_cents, '
              // FASE 3 admin cash display
              'driver_earnings, customer_total, '
              // FAVORES (errand) — campos do favor + foto + valor real
              'service_type, errand_description, errand_location, '
              'errand_speed, errand_home_stop, errand_estimated_purchase_cents, '
              'errand_home_stop_address, errand_home_stop_reason, '
              'errand_home_stop_cash_cents, errand_return_leg, errand_leg, '
              'final_purchase_value, errand_request_photo_url, '
              // Favor 08/10 — passo do entregador + coordenadas dos passos
              'errand_passo, errand_home_stop_lat, errand_home_stop_lng, '
              'errand_location_lat, errand_location_lng, dropoff_lat, '
              'dropoff_lng, dropoff_street, errand_has_purchase, '
              'is_purchase_finalized, subtotal, customer_name, '
              // FESTAS (2026-08-25) — agendamento + tempo de preparo
              'scheduled_for, prep_time_minutes, customer_notes, '
              // 04/12/2026: lista de compras do entregador (Bloco D).
              'is_partner_store, '
              // 03/12/2026: hora de PRONTO dos agendados
              'distance_km, ready_at_promised, '
              // ronda 04/10 — aceite pela loja + prova de entrega
              'accepted_at, deixar_a_porta, foto_entrega_url, foto_entrega_em, '
              // Missão maiores-18 (07/10/2026)
              'has_age_restricted, '
              // 13/10: dívida anterior do cliente cobrada neste pedido
              'debt_collected_cents, '
              // 28/10 (C4): crédito de menu, para a conta do dinheiro
              'menu_credit_applied_cents, '
              // 10/11 pagar-na-loja: o que o entregador faz na loja
              'loja_pagamento_estado, loja_pagar_valor')
          .eq('id', widget.orderId)
          .maybeSingle();

      if (data == null) {
        if (mounted) {
          setState(() {
            _loading = false;
            _error = 'Pedido não encontrado.';
          });
        }
        return;
      }
      // Missão maiores-18: a verificação do estafeta (confirmado/recusado).
      Map<String, dynamic>? ageCheck;
      if (data['has_age_restricted'] == true) {
        try {
          final c = await Supabase.instance.client
              .from('order_age_checks')
              .select('status, checked_at, driver_uid, cancellation_request_id')
              .eq('order_id', widget.orderId)
              .maybeSingle();
          if (c != null) ageCheck = Map<String, dynamic>.from(c);
        } catch (e) {
          debugPrint('[AdminOrderDetail] order_age_checks: $e');
        }
      }
      // 26/10 (melhorias-paridade, item 5): o cliente trocou a morada no
      // último ecrã antes de pagar? (tabela pedido_morada_trocada)
      Map<String, dynamic>? troca;
      try {
        // Pelo pedido ou pelo rascunho do cartão que o criou (adendo C).
        final t = await Supabase.instance.client
            .rpc('admin_morada_trocada', params: {'p_order_id': widget.orderId});
        if (t is List && t.isNotEmpty) {
          troca = Map<String, dynamic>.from(t.first as Map);
        }
      } catch (e) {
        debugPrint('[AdminOrderDetail] pedido_morada_trocada: $e');
      }
      // 23/12/2026: a loja entrega ela própria (Ovos Fulfaro)? Sem entregador.
      final propria = await EntregaPropriaService.ehEntregaPropria(
          data['restaurant_id']?.toString());
      // 09/11/2026 — Depósito Volta: consulta À PARTE e tolerante. Se as
      // colunas ainda não existirem no servidor, só o cartão fica escondido
      // (pô-las no select de cima partia o ecrã inteiro).
      Map<String, dynamic>? deposito;
      try {
        final d = await Supabase.instance.client
            .from('orders')
            .select('deposit_units, deposit_cents, deposit_ajuste_cents, '
                'deposit_from_receipt_cents')
            .eq('id', widget.orderId)
            .maybeSingle();
        if (d != null) deposito = Map<String, dynamic>.from(d);
      } catch (e) {
        debugPrint('[AdminOrderDetail] deposito volta: $e');
      }
      if (!mounted) return;
      setState(() {
        _order = Map<String, dynamic>.from(data);
        _order!['_entrega_propria'] = propria;
        if (ageCheck != null) _order!['_age_check'] = ageCheck;
        if (troca != null) _order!['_morada_trocada'] = troca;
        if (deposito != null) _order!['_deposito_volta'] = deposito;
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = 'Erro a carregar: $e';
        });
      }
    }
  }

  Future<void> _openCancelDialog() async {
    if (_order == null) return;
    final result = await showDialog(
      context: context,
      builder: (_) => AdminCancelOrderDialog(order: _order!),
    );
    if (result != null && mounted) {
      _refresh();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.primary,
        elevation: 0,
        foregroundColor: Colors.white,
        iconTheme: const IconThemeData(color: Colors.white),
        flexibleSpace: const DecoratedBox(
          decoration: BoxDecoration(gradient: AppColors.headerGradient),
        ),
        title: Text(_order != null
            ? 'Pedido #${(_order!['id'] as String).substring(0, 8)}'
            : 'Pedido'),
        actions: [
          // M11: viewer read-only da conversa do pedido (audit no acesso).
          IconButton(
            icon: const Icon(Icons.forum_outlined),
            tooltip: 'Ver conversa',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => AdminChatViewerScreen(orderId: widget.orderId),
              ),
            ),
          ),
          IconButton(icon: const Icon(Icons.refresh), onPressed: _refresh),
        ],
        bottom: TabBar(
          controller: _tab,
          isScrollable: true,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white60,
          indicatorColor: Colors.white,
          tabs: const [
            Tab(text: 'Resumo'),
            Tab(text: 'Items'),
            Tab(text: 'Pagamento'),
            Tab(text: 'Timeline'),
            Tab(text: 'Edições'),
          ],
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Text(_error!,
                      style: const TextStyle(color: AppColors.error)))
              : TabBarView(
                  controller: _tab,
                  children: [
                    _SummaryTab(
                      order: _order!,
                      onCancel: _openCancelDialog,
                      onReassigned: _refresh,
                    ),
                    _ItemsTab(order: _order!),
                    _PaymentTab(order: _order!, onRefresh: _refresh),
                    _TimelineTab(orderId: widget.orderId),
                    // 2026-09-22: acrescentar/em falta feitos pela loja parceira.
                    AdminOrderEditsPanel(orderId: widget.orderId),
                  ],
                ),
    );
  }
}

// ── TAB 1 — Resumo ──────────────────────────────────────────────────────────

class _SummaryTab extends StatelessWidget {
  const _SummaryTab({
    required this.order,
    required this.onCancel,
    required this.onReassigned,
  });
  final Map<String, dynamic> order;
  final VoidCallback onCancel;
  final VoidCallback onReassigned;

  bool get _canCancel {
    final status = order['status'] as String? ?? '';
    return !['delivered', 'cancelled', 'rejected'].contains(status);
  }

  @override
  Widget build(BuildContext context) {
    final status = order['status'] as String? ?? '';
    final created = DateTime.tryParse(order['created_at'] as String? ?? '');
    final cancelled = DateTime.tryParse(order['cancelled_at'] as String? ?? '');
    final initiator = order['cancellation_initiator'] as String?;
    final reasonCode = order['cancellation_reason_code'] as String?;
    final cancelReason = order['cancel_reason'] as String?;

    return RefreshIndicator(
      onRefresh: () async {},
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(Radii.lg),
            ),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      Expanded(
                        child: Text(order['vendor_name'] as String? ?? '—',
                            style: const TextStyle(
                                fontSize: 18, fontWeight: FontWeight.w700)),
                      ),
                      _StatusBadge(status: status),
                    ]),
                    const SizedBox(height: 8),
                    Text(
                      'ID: ${order['id']}',
                      style: const TextStyle(
                          fontSize: 11, color: AppColors.textSecondary),
                    ),
                    if (created != null)
                      Text('Criado: ${_fmtDate(created)}',
                          style: const TextStyle(
                              fontSize: 12, color: AppColors.textSecondary)),
                    if (cancelled != null) ...[
                      const SizedBox(height: 6),
                      Text(
                        'Cancelado em ${_fmtDate(cancelled)}'
                        '${initiator != null ? " (por $initiator)" : ""}',
                        style: const TextStyle(
                            fontSize: 12, color: AppColors.error),
                      ),
                      if (reasonCode != null)
                        Text('Categoria: $reasonCode',
                            style: const TextStyle(fontSize: 12)),
                      if (cancelReason != null && cancelReason.isNotEmpty)
                        Text('Motivo: $cancelReason',
                            style: const TextStyle(
                                fontSize: 12, fontStyle: FontStyle.italic)),
                    ],
                  ]),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(Radii.lg),
            ),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(children: [
                _row(Icons.person_outline, 'Cliente', order['user_id']),
                _row(
                    Icons.two_wheeler,
                    'Entregador',
                    _entregaPropria
                        ? 'Nenhum — a própria loja entrega'
                        : order['assigned_driver_id'] ?? '—'),
                // [Escolher estafeta 16/09] Reserva antes de o pedido estar
                // pronto: vira oferta ao entregador quando a loja marcar pronto.
                if (order['preassigned_driver_id'] != null)
                  _row(Icons.bookmark_added_outlined, 'Reservado para',
                      '${order['preassigned_driver_id']} (${order['preassigned_by'] ?? 'painel'})'),
                _row(Icons.store, 'Restaurante (FK)',
                    order['restaurant_id'] ?? '—'),
                _row(Icons.location_on, 'Entrega',
                    order['dropoff_address'] ?? '—'),
                // 26/10 (item 5): trocou a morada no ecrã de pagamento.
                if (order['_morada_trocada'] is Map)
                  _row(Icons.swap_horiz, 'Endereço trocado no final do pedido',
                      'antes: ${(order['_morada_trocada'] as Map)['morada_antes'] ?? '—'}'),
                _row(Icons.store_mall_directory, 'Recolha',
                    order['pickup_address'] ?? '—'),
                _row(Icons.euro, 'Total', '€${_amount(order)}'),
                if (_debtCents(order) > 0)
                  _row(Icons.history, 'Dívida anterior cobrada neste pedido',
                      '€${(_debtCents(order) / 100).toStringAsFixed(2)}'),
                // Missão maiores-18 (07/10/2026): selo +18 e a verificação
                // de idade feita pelo estafeta na entrega.
                if (order['has_age_restricted'] == true)
                  _row(Icons.no_adult_content, 'Maiores de 18',
                      _ageCheckLabel(order['_age_check'])),
                // ronda 04/10 — hora em que a loja aceitou (o despacho de
                // parceiros conta o tempo de preparo a partir daqui).
                if (order['accepted_at'] != null)
                  _row(Icons.check_circle_outline, 'Aceite pela loja',
                      _fmtScheduled(order['accepted_at'])),
                // ronda 04/10 — prova de entrega (foto do estafeta).
                if (order['deixar_a_porta'] == true)
                  _row(Icons.door_front_door_outlined, 'Deixar à porta',
                      'Sim (cliente pediu)'),
                if ((order['foto_entrega_url'] as String?)?.isNotEmpty ==
                    true) ...[
                  _row(Icons.photo_camera_outlined, 'Foto da entrega',
                      order['foto_entrega_em'] != null
                          ? 'Tirada ${_fmtScheduled(order['foto_entrega_em'])}'
                          : 'Anexada'),
                  Padding(
                    padding: const EdgeInsets.only(top: 8, bottom: 8),
                    child: PrivateBucketImage(
                      urlOrPath: order['foto_entrega_url'] as String,
                      height: 200,
                      fit: BoxFit.contain,
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                ] else if (order['deixar_a_porta'] == true &&
                    order['status'] == 'delivered')
                  _row(Icons.no_photography_outlined, 'Foto da entrega',
                      'Em falta'),
                // FAVORES (errand) — bloco específico do favor (PT-BR admin).
                // FESTAS (2026-08-25) — agendamento visível e editável.
                if (order['scheduled_for'] != null ||
                    order['prep_time_minutes'] != null) ...[
                  const Divider(),
                  _row(Icons.event, 'Agendado para',
                      _fmtScheduled(order['scheduled_for'])),
                  // 03/12/2026 (pedido-agendado-pronto): a hora marcada é a
                  // entrega ao cliente; a loja tem de ter pronto antes.
                  if (!_entregaPropria &&
                      DateTime.tryParse('${order['scheduled_for'] ?? ''}') !=
                          null)
                    Padding(
                      padding: const EdgeInsets.only(left: 30, bottom: 6),
                      child: HorasPedidoAgendado(
                        orderId: '${order['id']}',
                        entrega: DateTime.parse('${order['scheduled_for']}'),
                        distanciaKm:
                            (order['distance_km'] as num?)?.toDouble(),
                        readyAtPromised: DateTime.tryParse(
                            '${order['ready_at_promised'] ?? ''}'),
                        painelAdmin: true,
                        style: const TextStyle(
                            color: AppColors.primary,
                            fontSize: 13,
                            fontWeight: FontWeight.w700),
                      ),
                    ),
                  if (!_entregaPropria &&
                      DateTime.tryParse('${order['scheduled_for'] ?? ''}') !=
                          null)
                    Padding(
                      padding: const EdgeInsets.only(left: 30, bottom: 6),
                      child: LembreteLojaAdmin(orderId: '${order['id']}'),
                    ),
                  _row(
                      Icons.timer_outlined,
                      'Tempo de preparo',
                      order['prep_time_minutes'] != null
                          ? '${order['prep_time_minutes']} min'
                          : '—'),
                  if (order['customer_notes'] != null &&
                      order['customer_notes'].toString().isNotEmpty)
                    _row(Icons.notes, 'Observações',
                        order['customer_notes'].toString()),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () => _editarAgendamento(context),
                      icon: const Icon(Icons.edit_outlined, size: 16),
                      label: const Text('Editar agendamento'),
                    ),
                  ),
                ],
                if (order['service_type'] == 'errand') ...[
                  const Divider(),
                  _row(Icons.assignment_outlined, 'Favor',
                      order['errand_description'] ?? '—'),
                  _row(Icons.place_outlined, 'Local',
                      order['errand_location'] ?? '—'),
                  _row(Icons.flash_on, 'Velocidade',
                      order['errand_speed'] ?? '—'),
                  // Parte 9 (rodada 2) — paragem em casa completa (PT-BR).
                  if (order['errand_home_stop'] == true) ...[
                    _row(
                        Icons.house_outlined,
                        'Passa em casa',
                        order['errand_home_stop_address'] ??
                            'Sim (sem morada)'),
                    if (order['errand_home_stop_reason'] != null)
                      _row(Icons.info_outline, 'Motivo da parada',
                          order['errand_home_stop_reason'].toString()),
                    if (order['errand_home_stop_cash_cents'] != null &&
                        (order['errand_home_stop_cash_cents'] as num) > 0)
                      _row(Icons.payments_outlined, 'Dinheiro a pegar em casa',
                          '€${((order['errand_home_stop_cash_cents'] as num) / 100).toStringAsFixed(2)}'),
                    _row(Icons.replay, 'Perna de volta',
                        order['errand_return_leg'] == true ? 'Sim' : 'Não'),
                  ],
                  // Favor 08/10: passos do entregador (e mudar à mão),
                  // editar a parada, valores estimado × talão × total e as
                  // fotos do pedido e do talão. Substitui o "Estado da
                  // perna" (errand_leg, que nunca foi escrito).
                  AdminFavorPassosSection(
                    order: order,
                    onAlterado: onReassigned,
                  ),
                ],
              ]),
            ),
          ),
          // Fatura com NIF (28/10/2026): ver e editar o NIF e o nome deste pedido.
          const SizedBox(height: 12),
          AdminFaturaNifSection.pedido(orderId: order['id'] as String),
          // C7 (29/10/2026): a escolha "se faltar produto" e as devoluções por
          // produto em falta. Sem nada para mostrar não desenha nada.
          AdminSubstituicaoSection(order: order),
          // 14/11/2026 (compra guardada): o que o entregador já marcou na
          // lista de compras. Sem rascunho não desenha nada.
          AdminRascunhoCompraSection(orderId: order['id'] as String),
          // 07/12/2026: conta líquida da compra (talão) e devolver saldo ao cartão.
          AdminAcertoCompraSection(orderId: order['id'] as String),
          // 20/11/2026: sacola para viagem do restaurante não-parceiro —
          // marcada por quem e quando, e alerta se fechou sem ela.
          AdminSacoViagemSection(orderId: order['id'] as String),
          // 31/10/2026: peso variável dos mercados não-parceiros — o valor da
          // balança que o estafeta escreveu. Sem ajustes não desenha nada.
          AdminAjustesPesoSection(orderId: order['id'] as String),
          // 08/11/2026 (m1-dinheiro-favores): recibo por e-mail ao cliente —
          // estado, reenviar e ver o PDF. Só em pedidos entregues.
          if (status == 'delivered') ...[
            const SizedBox(height: 12),
            AdminReciboClienteSection(orderId: order['id'] as String),
          ],
          // 08/11/2026 (m1, adendo 1): talões guardados 10 anos — todas as
          // fotos do talão, o valor escrito pelo entregador e o NIF usado.
          // Loja parceira sem foto não desenha nada.
          AdminTalaoPedidoSection(
            orderId: order['id'] as String,
            status: status,
            serviceType: order['service_type'] as String?,
            errandHasPurchase: order['errand_has_purchase'] == true,
          ),
          const SizedBox(height: 24),
          Text('Acções', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          if (_entregaPropria) ...[
            Text(textoEntregaPropriaPainel(entregaPropriaDoPedido(order)),
                style: const TextStyle(
                    fontWeight: FontWeight.w700, color: AppColors.primaryDark)),
            const SizedBox(height: 8),
            BotoesEntregaPropria(
              key: ValueKey('ep-detalhe-${order['id']}'),
              pedido: entregaPropriaDoPedido(order),
              onMudou: onReassigned,
            ),
            const SizedBox(height: 8),
          ],
          _ActionButton(
            icon: Icons.cancel,
            label: 'Cancelar pedido',
            color: AppColors.error,
            enabled: _canCancel,
            onTap: onCancel,
          ),
          // 04/11/2026: o entregador esqueceu o código (PIN) — fecha com motivo
          // e fica no log de auditoria. Só aparece em pedidos recolhidos
          // (pickedUp) ou a caminho (onTheWay) — o próprio botão decide.
          if (!_entregaPropria)
          AdminEntregueSemCodigoButton(
            orderId: order['id'] as String,
            status: order['status'] as String? ?? '',
            onDone: onReassigned,
          ),
          // P8 (2026-08-17) — Reatribuir estafeta. Só em pedido ativo (não
          // terminal). Chama a RPC admin_reassign_order (user_id, offer limpo,
          // notifica o novo estafeta, auditoria). A lista de elegíveis vem de
          // admin_live_drivers (online, aprovado).
          if (_canReassign) ...[
            const SizedBox(height: 8),
            _ReassignButton(
              orderId: order['id'] as String,
              status: order['status'] as String? ?? '',
              onDone: onReassigned,
            ),
          ],
          // [Escolher estafeta 16/09] "Mandar para todos": tira o entregador
          // (ou a reserva) e devolve o pedido ao dispatch normal, com registro.
          if (_canRelease) ...[
            const SizedBox(height: 8),
            _ReleaseButton(
              orderId: order['id'] as String,
              onDone: onReassigned,
            ),
          ],
          // [10/10] Quem foi chamado: cada oferta deste pedido — fase, se
          // estava online, toque entregue ao FCM e desfecho.
          if (!_entregaPropria) ...[
            const SizedBox(height: 24),
            // [09/11 M10] + botão "Forçar chamada" enquanto procura entregador.
            AdminOfertasDoPedidoSection(
              pedidoRef: order['id'] as String,
              mostrarForcarChamada: order['status'] == 'callingDriver',
            ),
          ],
        ],
      ),
    );
  }

  /// [Escolher estafeta 16/09] Também ANTES de o pedido estar pronto
  /// (pré-atribuição: vira oferta quando a loja marcar pronto). Só não em
  /// pedidos terminais nem em takeaway (não leva entregador).
  bool get _entregaPropria => order['_entrega_propria'] == true;

  bool get _canReassign {
    if (_entregaPropria) return false;
    final status = order['status'] as String? ?? '';
    if ((order['service_type'] as String? ?? '') == 'takeaway') return false;
    return const [
      'created',
      'preparing',
      'callingDriver',
      'driverAccepted',
      'pickedUp',
      'onTheWay',
    ].contains(status);
  }

  bool get _canRelease {
    if (_entregaPropria) return false;
    final status = order['status'] as String? ?? '';
    final temAlguem = order['assigned_driver_id'] != null ||
        order['preassigned_driver_id'] != null;
    return temAlguem &&
        const ['created', 'preparing', 'callingDriver', 'driverAccepted']
            .contains(status);
  }

  // FESTAS — formatação e edição do agendamento (RPC admin, com auditoria).
  String _fmtScheduled(dynamic raw) {
    if (raw == null) return '—';
    final d0 = DateTime.tryParse(raw.toString());
    if (d0 == null) return raw.toString();
    final dt = horaLisboa(d0);
    return '${dt.day.toString().padLeft(2, '0')}/'
        '${dt.month.toString().padLeft(2, '0')}/${dt.year} às '
        '${dt.hour.toString().padLeft(2, '0')}:'
        '${dt.minute.toString().padLeft(2, '0')}';
  }

  Future<void> _editarAgendamento(BuildContext context) async {
    final atual =
        DateTime.tryParse('${order['scheduled_for'] ?? ''}')?.toLocal() ??
            DateTime.now().add(const Duration(days: 1));
    final dia = await showDatePicker(
      context: context,
      initialDate: atual,
      firstDate: DateTime.now().subtract(const Duration(days: 1)),
      lastDate: DateTime.now().add(const Duration(days: 90)),
    );
    if (dia == null || !context.mounted) return;
    final hora = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: atual.hour, minute: atual.minute),
    );
    if (hora == null || !context.mounted) return;
    final minutosCtrl =
        TextEditingController(text: '${order['prep_time_minutes'] ?? ''}');
    final confirmar = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Editar agendamento'),
        content: TextField(
          controller: minutosCtrl,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
              labelText: 'Tempo de preparo (min, vazio = manter)'),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancelar')),
          ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Salvar')),
        ],
      ),
    );
    if (confirmar != true || !context.mounted) return;
    final novo = DateTime(dia.year, dia.month, dia.day, hora.hour, hora.minute);
    final prep = int.tryParse(minutosCtrl.text.trim());
    minutosCtrl.dispose();
    try {
      await Supabase.instance.client
          .rpc('admin_festas_update_schedule', params: {
        'p_order_id': order['id'],
        'p_scheduled_for': novo.toUtc().toIso8601String(),
        if (prep != null) 'p_prep_minutes': prep,
      });
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Agendamento atualizado.')));
      onReassigned();
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Erro ao salvar: $e')));
    }
  }

  /// Missão maiores-18: "+18 · verificação pendente / confirmada / recusada".
  String _ageCheckLabel(dynamic check) {
    if (check is! Map) return '+18 · verificação pendente';
    final status = check['status']?.toString();
    final quando = _fmtScheduled(check['checked_at']);
    if (status == 'confirmado') return '+18 · documento confirmado ($quando)';
    if (status == 'recusado') {
      return '+18 · RECUSADO — cliente sem documento/menor ($quando); cancelamento aberto';
    }
    return '+18 · $status';
  }

  Widget _row(IconData icon, String label, dynamic value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(children: [
        Icon(icon, size: 18, color: AppColors.primary),
        const SizedBox(width: 12),
        SizedBox(
            width: 110,
            child: Text(label,
                style: const TextStyle(color: AppColors.textSecondary))),
        Expanded(
            child: Text(value?.toString() ?? '—',
                style: const TextStyle(fontSize: 13))),
      ]),
    );
  }
}

// ── TAB 2 — Items ───────────────────────────────────────────────────────────

class _ItemsTab extends StatelessWidget {
  const _ItemsTab({required this.order});
  final Map<String, dynamic> order;

  @override
  Widget build(BuildContext context) {
    final items = order['items'];
    final itemsAdded = order['items_added'];
    final canonical = items is List ? items : <dynamic>[];
    final added = itemsAdded is List ? itemsAdded : <dynamic>[];

    if (canonical.isEmpty && added.isEmpty) {
      return const Center(child: Text('Sem items registados.'));
    }

    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        // 04/12/2026 (compra-estafeta-legivel, Bloco D): a mesma lista que o
        // entregador vê — nomes inteiros, extras, opções, prêmio com o custo
        // no balcão e o reembolso do talão.
        if (canonical.isNotEmpty)
          AdminListaComprasEstafetaSection(
            orderId: order['id'] as String,
            items: canonical,
            notas: order['customer_notes'] as String?,
            parceiro: order['is_partner_store'] == true,
          ),
        if (added.isNotEmpty) ...[
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                const Icon(Icons.add_box_outlined,
                    size: 18, color: Colors.blue),
                const SizedBox(width: 6),
                Text('Adicionados pelo entregador (${added.length})',
                    style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                        color: Colors.blue)),
              ],
            ),
          ),
          for (final raw in added)
            if (raw is Map) _buildAddedRow(Map<String, dynamic>.from(raw)),
        ],
      ],
    );
  }

  Widget _buildAddedRow(Map<String, dynamic> m) {
    final name = m['name'] ?? '—';
    final qty = (m['qty'] as num?)?.toInt() ?? 1;
    final baseCents = (m['price_base_cents'] as num?)?.toInt() ?? 0;
    final finalCents = (m['price_final_cents'] as num?)?.toInt() ?? baseCents;
    final reason = m['reason'] as String? ?? 'driver_substitution';
    final addedAt = m['added_at'] as String?;
    return Container(
      color: Colors.blue.shade50,
      child: ListTile(
        dense: true,
        leading: const Icon(Icons.add_box, color: Colors.blue, size: 20),
        title: Text(name.toString()),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
                'Base €${(baseCents / 100).toStringAsFixed(2)}'
                ' · Cliente €${(finalCents / 100).toStringAsFixed(2)} (×$qty)',
                style: const TextStyle(fontSize: 11)),
            Text('$reason${addedAt != null ? " · $addedAt" : ""}',
                style: TextStyle(fontSize: 10, color: Colors.grey.shade700)),
          ],
        ),
        trailing: Text('€${(finalCents * qty / 100).toStringAsFixed(2)}',
            style: const TextStyle(fontWeight: FontWeight.w700)),
      ),
    );
  }
}

// ── TAB 3 — Pagamento ───────────────────────────────────────────────────────

class _PaymentTab extends StatelessWidget {
  const _PaymentTab({required this.order, this.onRefresh});
  final Map<String, dynamic> order;
  final VoidCallback? onRefresh;

  @override
  Widget build(BuildContext context) {
    final method = order['payment_method'] as String?;
    final paymentStatus = order['payment_status'] as String?;
    final pi = order['payment_intent_id'] as String?;
    final refundStatus = order['refund_status'] as String?;
    final refundId = order['refund_id'] as String?;
    // 29/10/2026 (adendo 3): a escolha que o cliente fez ao cancelar
    // (carteira Bora na hora, ou devolução à conta de origem).
    final refundMethod = order['refund_method'] as String?;
    final refundAmount = (order['refund_amount'] as num?)?.toDouble();
    final refundedAt = DateTime.tryParse(order['refunded_at'] as String? ?? '');

    // T1.1: payment breakdown
    final wallet = (order['wallet_applied_cents'] as num?)?.toInt() ?? 0;
    final tokensCount = (order['tokens_applied_count'] as num?)?.toInt() ?? 0;
    final tokensValue =
        (order['tokens_applied_value_cents'] as num?)?.toInt() ?? 0;
    final stripeCents = (order['stripe_charge_cents'] as num?)?.toInt() ?? 0;
    final priceCents = (((order['price'] as num?) ?? 0) * 100).round();
    final hasMixedPayment = wallet > 0 || tokensCount > 0;

    // FASE 3 — cash collected display
    final orderStatus = order['status'] as String? ?? '';
    final isCash = method == 'cash';
    final isDelivered = orderStatus == 'delivered';
    // Sessão 3: cash_total_due tem prioridade quando NOT NULL (inclui sacos
    // mercado pós-finalização). Fallback histórico para final_total/price.
    final cashCollected = (order['cash_total_due'] as num?)?.toDouble() ??
        (order['customer_total'] as num?)?.toDouble() ??
        (order['final_total'] as num?)?.toDouble() ??
        (order['price'] as num?)?.toDouble() ??
        0;
    final driverEarnings = (order['driver_earnings'] as num?)?.toDouble() ?? 0;
    // Cash adjustment = montante que driver deve à Bora no settlement
    // (driver recebeu cash do cliente; Bora paga driver_earnings).
    final cashAdjustment = cashCollected - driverEarnings;

    // 09/11/2026 — Depósito Volta (null = colunas ainda não no servidor).
    final volta = DepositoVoltaPedido.daLinha(
        (order['_deposito_volta'] as Map?)?.cast<String, dynamic>());

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(Radii.lg),
          ),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Pagamento',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              _row('Método', method ?? '—'),
              // 30/11/2026: 'authorized' aparece como "Reservado no cartão".
              _row('Estado', rotuloEstadoPagamentoAdmin(paymentStatus)),
              _row('Total', '€${_amount(order)}'),
              if (_debtCents(order) > 0)
                _row('Dívida anterior cobrada neste pedido',
                    '€${(_debtCents(order) / 100).toStringAsFixed(2)}'),
              if (pi != null) _row('Stripe PI', pi),
            ]),
          ),
        ),
        // 30/11/2026: cartão só reservado (por cobrar) — o que está reservado e
        // os botões de cobrar agora / liberar a reserva.
        if (paymentStatus == 'authorized' && order['id'] is String) ...[
          const SizedBox(height: 12),
          ReservaCartaoAdmin(
            orderId: order['id'] as String,
            statusDoPedido: order['status'] as String? ?? '',
            onFeito: onRefresh,
          ),
        ],
        // 08/12/2026: pedido de cartão que já saiu da reserva — cobrado ou
        // liberado, e quando (só aparece se o pedido teve reserva).
        if (paymentStatus != 'authorized' &&
            method == 'card' &&
            order['id'] is String)
          HistoricoReservaCartaoAdmin(orderId: order['id'] as String),
        // 10/11/2026 pagar-na-loja: situação da loja + correção do valor pago.
        const SizedBox(height: 12),
        AdminPagoLojaSection(order: order, onSalvo: onRefresh),
        // 30/11/2026: fecha com código sim/não + tentativas de código.
        const SizedBox(height: 12),
        AdminCodigoEntregaSection(order: order),
        if (volta != null && !volta.vazio) ...[
          const SizedBox(height: 12),
          Card(
            key: const Key('admin_pedido_deposito_volta'),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(Radii.lg),
            ),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Depósito Volta',
                      style:
                          TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 8),
                  _row('Embalagens', '${volta.unidades}'),
                  _row('Cobrado na criação',
                      eurosDeCentimos(volta.cobradoCents)),
                  _row(
                      'Lido no talão',
                      volta.talaoCents == null
                          ? '— (talão sem leitura)'
                          : eurosDeCentimos(volta.talaoCents)),
                  _row('Acertos', volta.acertoTexto),
                  const Divider(),
                  _row('Total final', eurosDeCentimos(volta.totalFinalCents)),
                  const SizedBox(height: 4),
                  Text(
                    'Linha à parte (fora do subtotal, sem margem, taxas nem '
                    'tokens). Parceiro: vai 100% para a loja no acerto semanal. '
                    'Não-parceiro: fica com a Bora (o entregador pagou no balcão).',
                    style: TextStyle(fontSize: 11, color: Colors.grey.shade700),
                  ),
                ],
              ),
            ),
          ),
        ],
        // FASE 3: Cash entregue — só aparece se cash + delivered
        if (isCash && isDelivered) ...[
          const SizedBox(height: 12),
          Card(
            color: Colors.green.shade50,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(Radii.lg),
            ),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Text('💵', style: TextStyle(fontSize: 22)),
                      const SizedBox(width: 8),
                      Text('Cash entregue',
                          style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: Colors.green.shade800)),
                    ],
                  ),
                  const SizedBox(height: 8),
                  _row('Valor recebido pelo entregador',
                      '€${cashCollected.toStringAsFixed(2)}'),
                  _row('Driver earnings',
                      '€${driverEarnings.toStringAsFixed(2)}'),
                  const Divider(),
                  _row(
                    'Cash adjustment (driver → Bora)',
                    '€${cashAdjustment.toStringAsFixed(2)}',
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Settlement diário processa automaticamente.',
                    style: TextStyle(fontSize: 11, color: Colors.grey.shade700),
                  ),
                ],
              ),
            ),
          ),
        ],
        // T1.1: Detalhe pagamento (decomposed components)
        if (hasMixedPayment) ...[
          const SizedBox(height: 12),
          Card(
            color: Colors.purple.withValues(alpha: 0.04),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(Radii.lg),
            ),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Detalhe pagamento',
                      style:
                          TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 8),
                  _row('Total bruto',
                      '€${(priceCents / 100).toStringAsFixed(2)}'),
                  if (wallet > 0)
                    _row('Saldo Bora aplicado',
                        '€${(wallet / 100).toStringAsFixed(2)}'),
                  if (tokensCount > 0)
                    _row('Tokens aplicados',
                        '$tokensCount tokens (€${(tokensValue / 100).toStringAsFixed(2)})'),
                  if (stripeCents > 0)
                    _row('Cartão / MBWay',
                        '€${(stripeCents / 100).toStringAsFixed(2)}'),
                  const Divider(),
                  _row(
                    'Soma componentes',
                    '€${((wallet + tokensValue + stripeCents) / 100).toStringAsFixed(2)}',
                  ),
                ],
              ),
            ),
          ),
        ],
        const SizedBox(height: 12),
        Card(
          color: refundStatus == 'failed'
              ? AppColors.error.withValues(alpha: 0.05)
              : refundStatus == 'succeeded'
                  ? AppColors.success.withValues(alpha: 0.05)
                  : null,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(Radii.lg),
          ),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Reembolso',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              _row('Estado', refundStatus ?? '—'),
              if (refundMethod != null)
                _row(
                  'Escolha do cliente',
                  refundMethod == 'wallet'
                      ? 'Carteira Bora (saldo, na hora)'
                      : refundMethod == 'stripe'
                          ? 'Conta de origem (MB Way ou cartão)'
                          : refundMethod,
                ),
              if (refundAmount != null)
                _row('Valor', '€${refundAmount.toStringAsFixed(2)}'),
              if (refundId != null) _row('Stripe Refund', refundId),
              if (refundedAt != null) _row('Data', _fmtDate(refundedAt)),
              if (refundStatus == 'failed') ...[
                const SizedBox(height: 8),
                const Text(
                  '⚠️ Refund falhou — verifica Stripe Dashboard manualmente.',
                  style: TextStyle(color: AppColors.error, fontSize: 12),
                ),
              ],
            ]),
          ),
        ),
        _CashBreakdownCard(
          orderId: order['id'] as String,
          paymentMethod: method,
          order: order,
        ),
      ],
    );
  }

  Widget _row(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(children: [
        SizedBox(
            width: 110,
            child: Text(label,
                style: const TextStyle(color: AppColors.textSecondary))),
        Expanded(child: Text(value, style: const TextStyle(fontSize: 13))),
      ]),
    );
  }
}

// Bloco "Acerto de Caixa" — chama admin_order_cash_breakdown(p_order_id) e só
// aparece para pagamento em dinheiro ou quando há talão de loja (>0).
// 28/10/2026 (C4): por cima, sempre, a "Conta do dinheiro (linha a linha)"
// com as colunas do próprio pedido + o talão que este RPC devolve.
class _CashBreakdownCard extends StatefulWidget {
  const _CashBreakdownCard({
    required this.orderId,
    required this.paymentMethod,
    required this.order,
  });
  final String orderId;
  final String? paymentMethod;
  final Map<String, dynamic> order;

  @override
  State<_CashBreakdownCard> createState() => _CashBreakdownCardState();
}

class _CashBreakdownCardState extends State<_CashBreakdownCard> {
  Map<String, dynamic>? _data;
  bool _loading = true;
  bool _permissionError = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final res = await Supabase.instance.client.rpc(
        'admin_order_cash_breakdown',
        params: {'p_order_id': widget.orderId},
      );
      Map<String, dynamic>? map;
      if (res is Map) {
        map = Map<String, dynamic>.from(res);
      } else if (res is List && res.isNotEmpty && res.first is Map) {
        map = Map<String, dynamic>.from(res.first as Map);
      }
      if (!mounted) return;
      setState(() {
        _data = map;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _permissionError = true;
      });
    }
  }

  double _num(String key) {
    final v = _data?[key];
    if (v is num) return v.toDouble();
    if (v is String) return double.tryParse(v) ?? 0;
    return 0;
  }

  bool _bool(String key) => _data?[key] == true;

  @override
  Widget build(BuildContext context) {
    if (_loading) return const SizedBox.shrink();
    final conta = contaDoDinheiroAdmin(
      widget.order,
      talaoLoja: _data == null ? null : _num('talao_loja'),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ContaDoDinheiroCard(conta: conta),
        _acertoDeCaixa(context),
      ],
    );
  }

  Widget _acertoDeCaixa(BuildContext context) {
    final isCash = widget.paymentMethod == 'cash';

    if (_permissionError) {
      if (!isCash) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Card(
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(Radii.lg)),
          child: const Padding(
            padding: EdgeInsets.all(12),
            child: Text(
              'Acerto de caixa indisponível (sem permissão).',
              style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
            ),
          ),
        ),
      );
    }

    final talao = _num('talao_loja');
    if (_data == null || (!isCash && talao <= 0)) {
      return const SizedBox.shrink();
    }

    final lucroBora = _num('lucro_bora');
    final gap = _num('gap_preco_catalogo');
    final direcao = _data!['direcao'] as String? ??
        (_bool('bora_deve_ao_estafeta')
            ? 'Bora deve ao entregador'
            : _bool('estafeta_deve_a_bora')
                ? 'Entregador deve à Bora'
                : 'Quitado');

    String eur(double v) => '€${v.toStringAsFixed(2)}';

    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Card(
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(Radii.lg)),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(children: [
                Icon(Icons.point_of_sale, size: 18, color: AppColors.primary),
                SizedBox(width: 8),
                Text('Acerto de Caixa',
                    style:
                        TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              ]),
              const SizedBox(height: 8),
              _kv('Cliente pagou', eur(_num('cliente_pagou'))),
              _kv('Produtos', eur(_num('produtos'))),
              _kv('Entrega', eur(_num('entrega'))),
              _kv('Taxa de serviço', eur(_num('taxa_servico'))),
              // Embalagem da loja (23/11/2026): o servidor diz se o bag_fee
              // é a embalagem (100 % da loja, fora da receita da Bora).
              SacoOuEmbalagem(
                restaurantId: widget.order['restaurant_id']?.toString(),
                bagFee: _num('sacos'),
                builder: (context, embalagem) => _kv(
                    embalagem ? 'Embalagem (da loja)' : 'Sacos',
                    eur(_num('sacos'))),
              ),
              _kv('Ganho do entregador', eur(_num('ganho_estafeta'))),
              _kv('Valor do talão da loja', eur(talao)),
              const Divider(),
              _kv('Saldo do entregador', eur(_num('saldo_estafeta'))),
              _kv('Direção', direcao),
              _kv('Lucro da Bora', eur(lucroBora),
                  valueColor: lucroBora < 0 ? AppColors.error : null),
              if (gap != 0)
                _kv('Diferença de preço do catálogo', eur(gap),
                    valueColor: gap > 0 ? AppColors.error : null),
            ],
          ),
        ),
      ),
    );
  }

  Widget _kv(String label, String value, {Color? valueColor}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(children: [
        SizedBox(
          width: 170,
          child: Text(label,
              style: const TextStyle(
                  color: AppColors.textSecondary, fontSize: 13)),
        ),
        Expanded(
          child: Text(value,
              style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: valueColor)),
        ),
      ]),
    );
  }
}

/// 28/10/2026 (missao-geral, C4): "Conta do dinheiro (linha a linha)" — total,
/// saldo, tokens, crédito de menu, dívida, dinheiro a cobrar na porta e talão,
/// com aviso vermelho quando o dinheiro a cobrar passa do que o cliente deve.
/// As linhas vêm de [contaDoDinheiroAdmin]. Público só para o teste.
@visibleForTesting
class ContaDoDinheiroCard extends StatelessWidget {
  const ContaDoDinheiroCard({super.key, required this.conta});

  final ContaDoDinheiroAdmin conta;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Card(
        key: const Key('admin_conta_do_dinheiro'),
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(Radii.lg)),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(children: [
                Icon(Icons.calculate_outlined,
                    size: 18, color: AppColors.primary),
                SizedBox(width: 8),
                Expanded(
                  child: Text('Conta do dinheiro (linha a linha)',
                      style: TextStyle(
                          fontSize: 16, fontWeight: FontWeight.w700)),
                ),
              ]),
              const SizedBox(height: 8),
              for (final l in conta.linhas)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(children: [
                    Expanded(
                      child: Text(l.rotulo,
                          style: const TextStyle(
                              color: AppColors.textSecondary, fontSize: 13)),
                    ),
                    const SizedBox(width: 8),
                    Text(l.valor,
                        style: TextStyle(
                            fontSize: 13,
                            fontWeight:
                                l.destaque ? FontWeight.w700 : FontWeight.w500)),
                  ]),
                ),
              if (conta.aviso != null) ...[
                const SizedBox(height: 8),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.error.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: AppColors.error),
                  ),
                  child: Text(
                    conta.aviso!,
                    key: const Key('admin_conta_do_dinheiro_aviso'),
                    style: const TextStyle(
                        color: AppColors.error,
                        fontWeight: FontWeight.w700,
                        fontSize: 13),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

// ── TAB 4 — Timeline ────────────────────────────────────────────────────────

class _TimelineTab extends StatefulWidget {
  const _TimelineTab({required this.orderId});
  final String orderId;
  @override
  State<_TimelineTab> createState() => _TimelineTabState();
}

class _TimelineTabState extends State<_TimelineTab> {
  late Future<List<Map<String, dynamic>>> _f;

  @override
  void initState() {
    super.initState();
    _f = _load();
  }

  Future<List<Map<String, dynamic>>> _load() async {
    final client = Supabase.instance.client;
    final results = await Future.wait([
      client
          .from('admin_audit_log')
          .select('id, action, admin_email, details, created_at')
          .eq('entity_type', 'order')
          .eq('entity_id', widget.orderId)
          .order('created_at', ascending: false)
          .limit(100),
      client
          .from('order_status_events')
          .select('id, from_status, to_status, actor_uid, source, occurred_at')
          .eq('order_id', widget.orderId)
          .order('occurred_at', ascending: false)
          .limit(100),
      client
          .from('order_lifecycle_errors')
          .select('id, component, error_message, context, occurred_at')
          .eq('order_id', widget.orderId)
          .order('occurred_at', ascending: false)
          .limit(100),
    ]);
    final entries = List<Map<String, dynamic>>.from(results[0]);
    for (final raw in List<Map<String, dynamic>>.from(results[1])) {
      entries.add({
        'id': raw['id'],
        'action': '${raw['from_status'] ?? '—'} → ${raw['to_status']}',
        'admin_email': raw['source'] ?? 'database_update',
        'details': {
          if (raw['actor_uid'] != null) 'actor_uid': raw['actor_uid'],
        },
        'created_at': raw['occurred_at'],
      });
    }
    for (final raw in List<Map<String, dynamic>>.from(results[2])) {
      final context = raw['context'];
      entries.add({
        'id': raw['id'],
        'action': 'Falha de lifecycle',
        'admin_email': raw['component'] ?? 'database',
        'details': {
          if (context is Map) ...Map<String, dynamic>.from(context),
          'error_message': raw['error_message'],
        },
        'created_at': raw['occurred_at'],
      });
    }
    entries.sort((a, b) => (b['created_at'] ?? '')
        .toString()
        .compareTo((a['created_at'] ?? '').toString()));
    return entries.take(150).toList();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: _f,
      builder: (ctx, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snap.hasError) return Center(child: Text('Erro: ${snap.error}'));
        final entries = snap.data ?? const [];
        if (entries.isEmpty) {
          return const Center(child: Text('Sem eventos registados.'));
        }
        return RefreshIndicator(
          onRefresh: () async => setState(() => _f = _load()),
          child: ListView.separated(
            padding: const EdgeInsets.all(12),
            itemCount: entries.length,
            separatorBuilder: (_, __) =>
                const Divider(height: 1, color: AppColors.divider),
            itemBuilder: (_, i) {
              final e = entries[i];
              final at = DateTime.tryParse(e['created_at'] as String? ?? '');
              final details = e['details'] as Map<String, dynamic>?;
              final summary = details == null ? '' : _summariseDetails(details);
              return ListTile(
                leading: Icon(_iconFor(e['action'] as String?),
                    color: AppColors.primary, size: 20),
                title: Text(e['action'] as String? ?? '—',
                    style: const TextStyle(fontWeight: FontWeight.w600)),
                subtitle: Text(
                  '${e['admin_email'] ?? '—'}${summary.isEmpty ? '' : '\n$summary'}',
                  style: const TextStyle(fontSize: 12),
                ),
                trailing: Text(at == null ? '—' : _fmtDate(at),
                    style: const TextStyle(fontSize: 11)),
                isThreeLine: summary.isNotEmpty,
              );
            },
          ),
        );
      },
    );
  }

  IconData _iconFor(String? action) {
    if (action == null) return Icons.history;
    if (action.contains(' → ')) return Icons.swap_horiz;
    if (action == 'Falha de lifecycle') return Icons.error_outline;
    if (action == 'order_cancel' || action == 'order_cancel_complete') return Icons.cancel;
    if (action == 'order_cancel_idempotent') return Icons.repeat;
    if (action.startsWith('order_refund')) return Icons.attach_money;
    return Icons.history;
  }

  String _summariseDetails(Map<String, dynamic> d) {
    final parts = <String>[];
    if (d['previous_status'] != null) parts.add('prev=${d['previous_status']}');
    if (d['reason_code'] != null) parts.add('cat=${d['reason_code']}');
    if (d['reason'] != null) parts.add('"${d['reason']}"');
    if (d['refund_result'] != null) {
      final amt = d['refund_amount'];
      parts.add('refund=${d['refund_result']}${amt != null ? " €$amt" : ""}');
    }
    if (d['notifications'] != null) {
      final n = d['notifications'] as Map?;
      if (n != null) {
        final ok =
            n.entries.where((e) => (e.value as Map?)?['ok'] == true).length;
        parts.add('notify=$ok/${n.length}');
      }
    }
    if (d['attempted_reason_code'] != null) parts.add('attempted=${d['attempted_reason_code']}');
    if (d['actor_uid'] != null) parts.add('ator=${d['actor_uid']}');
    if (d['error_message'] != null) parts.add('erro=${d['error_message']}');
    return parts.join(' · ');
  }
}

// ── Helpers / shared widgets ───────────────────────────────────────────────

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({required this.status});
  final String status;

  @override
  Widget build(BuildContext context) {
    final (label, color) = switch (status) {
      'created' => ('Criado', Colors.grey),
      'preparing' => ('A preparar', Colors.amber),
      'callingDriver' => ('A chamar entregador', Colors.orange),
      'driverAccepted' => ('Aceite', Colors.blue),
      'pickedUp' => ('Recolhido', Colors.purple),
      'onTheWay' => ('A caminho', Colors.purple),
      'delivered' => ('Entregue', AppColors.success),
      'cancelled' => ('Cancelado', AppColors.error),
      'rejected' => ('Rejeitado', Colors.red.shade900),
      _ => (status, AppColors.textSecondary),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Text(label,
          style: TextStyle(
              color: color, fontWeight: FontWeight.w600, fontSize: 12)),
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.color,
    this.enabled = true,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color? color;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: ListTile(
        leading: Icon(icon,
            color: enabled ? (color ?? AppColors.primary) : Colors.black26),
        title: Text(label,
            style: TextStyle(
                color: enabled ? AppColors.textPrimary : Colors.black38,
                fontWeight: FontWeight.w600)),
        onTap: enabled ? onTap : null,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: BorderSide(color: AppColors.divider),
        ),
      ),
    );
  }
}

/// P8 (2026-08-17) — botão de "Reatribuir estafeta" no admin (PT-BR).
/// [Escolher estafeta 16/09] Passou a "Escolher estafeta": o fluxo completo
/// (todos os aprovados, disponíveis primeiro por distância, foto/telefone/
/// sinal/notificações/plataforma, aviso vermelho + "Atribuir mesmo assim",
/// pré-atribuição antes de pronto) vive em
/// widgets/admin/escolher_estafeta_sheet.dart e é partilhado com a lista de
/// pedidos parados. Continua a atribuir só pelo caminho oficial
/// admin_reassign_order.
class _ReassignButton extends StatefulWidget {
  const _ReassignButton({
    required this.orderId,
    required this.status,
    required this.onDone,
  });
  final String orderId;
  final String status;
  final VoidCallback onDone;

  @override
  State<_ReassignButton> createState() => _ReassignButtonState();
}

class _ReassignButtonState extends State<_ReassignButton> {
  bool _busy = false;

  Future<void> _abrir() async {
    setState(() => _busy = true);
    try {
      final feito = await escolherEstafetaParaPedido(
        context,
        orderId: widget.orderId,
        status: widget.status,
      );
      if (feito) widget.onDone();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return _ActionButton(
      icon: _busy ? Icons.hourglass_top : Icons.person_search,
      label: _busy ? 'A atribuir…' : 'Escolher estafeta',
      color: AppColors.primary,
      enabled: !_busy,
      onTap: _abrir,
    );
  }
}

/// [Escolher estafeta 16/09] "Mandar para todos" — admin_release_order_driver.
class _ReleaseButton extends StatefulWidget {
  const _ReleaseButton({required this.orderId, required this.onDone});
  final String orderId;
  final VoidCallback onDone;

  @override
  State<_ReleaseButton> createState() => _ReleaseButtonState();
}

class _ReleaseButtonState extends State<_ReleaseButton> {
  bool _busy = false;

  Future<void> _abrir() async {
    setState(() => _busy = true);
    try {
      final feito = await mandarPedidoParaTodos(context, orderId: widget.orderId);
      if (feito) widget.onDone();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return _ActionButton(
      icon: _busy ? Icons.hourglass_top : Icons.campaign_outlined,
      label: _busy ? 'A devolver…' : 'Mandar para todos',
      color: Colors.orange.shade800,
      enabled: !_busy,
      onTap: _abrir,
    );
  }
}

String _fmtDate(DateTime d) {
  final l = horaLisboa(d);
  return '${l.year}-${l.month.toString().padLeft(2, '0')}-${l.day.toString().padLeft(2, '0')} '
      '${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
}

String _amount(Map<String, dynamic> order) {
  final v = order['total'] ?? order['final_total'] ?? order['price'];
  if (v is num) return v.toStringAsFixed(2);
  return '0.00';
}

int _debtCents(Map<String, dynamic> order) =>
    (order['debt_collected_cents'] as num?)?.toInt() ?? 0;
