import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/app_colors.dart';
import '../../config/app_spacing.dart';
import '../../widgets/bora/bora_screen_app_bar.dart';
import '../../widgets/horas_pedido_agendado.dart';
import '../../widgets/origem_whatsapp_chip.dart';
import '../../services/admin_export_service.dart';
import '../../services/pedido_origem_service.dart';
import '../../widgets/admin/entrega_propria_acoes.dart';
import '../../widgets/admin/test_order_badge.dart';
import '_admin_cancel_order_dialog.dart';
import 'admin_order_detail_screen.dart';
import '../../utils/hora_lisboa.dart'
    show dataHoraLisboa, horaLisboa, instanteDeLisboa;
import '../../utils/hora_lisboa_ext.dart';
import '../../utils/euros.dart';

/// 18/12/2026 (aviso-loja-so-apos-pagamento): pedido novo com MB WAY/cartão ainda por pagar. A loja só o vê depois de a
/// Stripe aprovar; o painel mostra-o com o selo "Aguardando pagamento". A dinheiro nunca espera.
bool pedidoAguardaPagamentoDaLoja(Map<String, dynamic> o) {
  final metodo = (o['payment_method'] as String? ?? 'cash').toLowerCase();
  if (metodo == 'cash' || metodo == 'dinheiro') return false;
  final estado = (o['payment_status'] as String? ?? '').toLowerCase();
  return (o['status'] as String? ?? '') == 'created' &&
      estado != 'paid' &&
      estado != 'authorized';
}

class AdminOrdersScreen extends StatefulWidget {
  const AdminOrdersScreen({super.key});

  @override
  State<AdminOrdersScreen> createState() => _AdminOrdersScreenState();
}

class _AdminOrdersScreenState extends State<AdminOrdersScreen> {
  List<Map<String, dynamic>> _orders = [];
  bool _loading = true;
  String? _error;
  String _statusFilter = 'all';
  // T1.1: filter by payment method including 'mixed' (wallet/tokens applied).
  String _paymentFilter = 'all';
  // 7-alpha-ADMIN-FILTER: filtro is_test_order. Default 'real' (so reais).
  String _filtroTeste = 'real';
  // PROMPT C (2026-05-14, PT-BR) — filtro por tipo de serviço.
  // 'all', 'delivery' (restaurant/storeShopping/carryGroceries/sendPackage),
  // 'takeaway'.
  String _serviceTypeFilter = 'all';
  // Ronda 04/10 — encomendas de festa (pedidos com data marcada) filtradas
  // pelo DIA da festa em hora de Lisboa. Null = todas as datas.
  DateTime? _festaDia;
  // Origem do pedido (tabela order_origem): 'all' | 'app' | 'whatsapp'.
  // _origens == null = a leitura falhou ou ainda não chegou: sem filtro e sem
  // linha "Origem" (a lista fica igual ao que era). Pedido sem linha = "App".
  String _origemFiltro = kFiltroOrigemTodas;
  Map<String, PedidoOrigem>? _origens;
  // 23/12/2026: lojas que entregam elas próprias (Ovos Fulfaro) — nos pedidos
  // delas não há entregador: mostra-se "Entregar para …".
  Set<String> _lojasEntregaPropria = const {};

  Future<Set<String>> _lerLojasEntregaPropria() async {
    try {
      final r = await Supabase.instance.client
          .from('restaurants')
          .select('id')
          .eq('entrega_propria', true);
      return {for (final l in r) '${l['id']}'};
    } catch (e) {
      debugPrint('[AdminOrders] entrega_propria: $e');
      return _lojasEntregaPropria;
    }
  }

  // Bulk cancel state
  final Set<String> _selectedIds = {};
  bool get _isMultiSelectMode => _selectedIds.isNotEmpty;
  static const _cancelableStatuses = {'created', 'preparing', 'callingDriver'};

  static const _paymentOptions = <(String, String)>[
    ('all', 'Todos'),
    ('card', 'Cartão'),
    ('mbway', 'MBWay'),
    ('cash', 'Dinheiro'),
    ('mixed', 'Misto (carteira/tokens)'),
  ];

  static const _statusOptions = [
    ('all', 'Todos'),
    ('created', 'Criado'),
    ('preparing', 'Preparando'),
    ('readyForPickup', 'Pronto para retirada'),
    ('callingDriver', 'Chamando'),
    ('driverAccepted', 'Aceito'),
    ('pickedUp', 'Coletado'),
    ('onTheWay', 'A caminho'),
    ('delivered', 'Entregue'),
    ('rejected', 'Rejeitado'),
  ];

  static const _serviceTypeOptions = <(String, String)>[
    ('all', 'Todos'),
    ('delivery', 'Entrega'),
    ('takeaway', 'Takeaway'),
    ('errand', 'Favores'),
    ('festa', 'Festas (com data)'),
    // 17/11/2026: a loja marcou quando fica pronto (até 14 dias) e o
    // entregador só é chamado perto dessa hora.
    ('loja_agendou', 'Agendados pela loja'),
  ];

  static const _origemOptions = <(String, String)>[
    (kFiltroOrigemTodas, 'Todas'),
    (kOrigemApp, 'App'),
    (kOrigemWhatsApp, 'WhatsApp'),
  ];

  static const _testOptions = <(String, String)>[
    ('real', 'Pedidos reais'),
    ('test', 'Apenas teste'),
    ('all', 'Todos'),
  ];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      // T1.1: extra cols for payment breakdown column.
      // 7-alpha-ADMIN-FILTER: include is_test_order para badge inline.
      // PROMPT C: include service_type + takeaway_pickup_code para filtro
      // e coluna "Código retirada".
      var base = Supabase.instance.client.from('orders').select(
          'id, status, payment_method, payment_status, price, created_at, '
          'vendor_name, assigned_driver_id, customer_name, service_type, '
          'takeaway_pickup_code, scheduled_for, prep_time_minutes, '
          'wallet_applied_cents, tokens_applied_count, tokens_applied_value_cents, '
          'stripe_charge_cents, is_test_order, '
          // 10/11 pagar-na-loja: o que o entregador faz na loja
          'loja_pagamento_estado, loja_pagar_valor, is_purchase_finalized, '
          'final_purchase_value, '
          // 17/11/2026: "Pronto em" (hora prometida pela loja)
          'ready_at_promised, '
          // 03/12/2026: distância para a hora de PRONTO dos agendados
          'distance_km, '
          // 23/12/2026: botões da entrega própria
          'restaurant_id, dropoff_address, dropoff_lat, dropoff_lng, '
          'cash_total_due, customer_total');
      var query = _statusFilter == 'all' ? base : base.eq('status', _statusFilter);
      if (_paymentFilter != 'all') {
        // 'mixed' covers any order with wallet OR tokens applied.
        if (_paymentFilter == 'mixed') {
          query = query.or('wallet_applied_cents.gt.0,tokens_applied_count.gt.0');
        } else {
          query = query.eq('payment_method', _paymentFilter);
        }
      }
      // 7-alpha-ADMIN-FILTER: filtra is_test_order conforme estado.
      if (_filtroTeste == 'real') {
        query = query.eq('is_test_order', false);
      } else if (_filtroTeste == 'test') {
        query = query.eq('is_test_order', true);
      }
      // PROMPT C — filtro por tipo de serviço (PT-BR).
      if (_serviceTypeFilter == 'takeaway') {
        query = query.eq('service_type', 'takeaway');
      } else if (_serviceTypeFilter == 'errand') {
        query = query.eq('service_type', 'errand');
      } else if (_serviceTypeFilter == 'delivery') {
        // Delivery = nem takeaway nem favor (entrega clássica).
        query = query.not('service_type', 'in', '(takeaway,errand)');
      } else if (_serviceTypeFilter == 'festa') {
        query = query.not('scheduled_for', 'is', null);
        final dia = _festaDia;
        if (dia != null) {
          final ini = inicioDoDiaLisboaUtc(
              DateTime.utc(dia.year, dia.month, dia.day, 12));
          query = query
              .gte('scheduled_for', ini.toIso8601String())
              .lt('scheduled_for',
                  ini.add(const Duration(days: 1)).toIso8601String());
        }
      }
      // 17/11/2026: agendados pela loja = com hora prometida e ainda em curso,
      // pela ordem em que ficam prontos.
      if (_serviceTypeFilter == 'loja_agendou') {
        query = query
            .not('ready_at_promised', 'is', null)
            .not('status', 'in', '(delivered,cancelled,rejected)');
      }
      // 'all' = sem filtro is_test_order.
      final data = _serviceTypeFilter == 'festa'
          ? await query.order('scheduled_for', ascending: true).limit(200)
          : _serviceTypeFilter == 'loja_agendou'
              ? await query
                  .order('ready_at_promised', ascending: true)
                  .limit(200)
              : await query.order('created_at', ascending: false).limit(100);
      final lista = List<Map<String, dynamic>>.from(data);
      // Origem (app/whatsapp) dos pedidos visíveis, em lote. Se falhar
      // (tabela sem existir, sem permissão) devolve null e a lista fica como
      // sempre foi: sem linha "Origem" e sem filtro.
      final origens = await carregarOrigensPedidos(
          lista.map((o) => o['id']?.toString() ?? ''));
      final proprias = await _lerLojasEntregaPropria();
      if (mounted) {
        setState(() {
          _lojasEntregaPropria = proprias;
          _orders = lista;
          _origens = origens;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _loading = false;
        });
      }
    }
  }

  /// Open cancel dialog (FASE 4 BUG 3 F1.B). Refresh list on success.
  Future<void> _cancel(Map<String, dynamic> order) async {
    final result = await showDialog(
      context: context,
      builder: (_) => AdminCancelOrderDialog(order: order),
    );
    if (result != null && mounted) {
      _load();
    }
  }

  /// Bulk cancel all selected orders with double-confirmation + reason code.
  Future<void> _bulkCancel() async {
    if (_selectedIds.isEmpty) return;

    // Dialog 1: confirm count
    final first = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Cancelar pedidos em lote'),
        content: Text(
            'Vai cancelar ${_selectedIds.length} pedido(s). Continuar?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Voltar'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.error),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Continuar',
                style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
    if (first != true || !mounted) return;

    // Dialog 2: reason code + optional text
    String reasonCode = 'client_request';
    final reasonCtrl = TextEditingController();
    const reasonCodes = <(String, String)>[
      ('client_request', 'Pedido do cliente'),
      ('partner_unable', 'Parceiro indisponível'),
      ('driver_unavailable', 'Entregador indisponível'),
      ('payment_failed', 'Pagamento falhou'),
      ('fraud_suspected', 'Suspeita de fraude'),
      ('system_error', 'Erro técnico'),
      ('address_invalid', 'Endereço inválido'),
      ('food_quality_issue', 'Problema de qualidade'),
      ('other', 'Outro'),
    ];

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSt) => AlertDialog(
          title: const Text('Motivo do cancelamento'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                value: reasonCode,
                decoration: const InputDecoration(labelText: 'Categoria'),
                items: reasonCodes
                    .map((c) =>
                        DropdownMenuItem(value: c.$1, child: Text(c.$2)))
                    .toList(),
                onChanged: (v) => setSt(() => reasonCode = v ?? 'other'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: reasonCtrl,
                decoration: const InputDecoration(
                  labelText: 'Motivo (opcional)',
                  border: OutlineInputBorder(),
                ),
                minLines: 2,
                maxLines: 4,
                onChanged: (_) => setSt(() {}),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancelar'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: AppColors.error),
              onPressed: () => Navigator.pop(ctx, true),
              child: Text('Cancelar ${_selectedIds.length} pedido(s)',
                  style: const TextStyle(color: Colors.white)),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted) return;

    final ids = _selectedIds.toList();
    final reasonText = reasonCtrl.text.trim().isNotEmpty
        ? reasonCtrl.text.trim()
        : reasonCodes
            .firstWhere((c) => c.$1 == reasonCode,
                orElse: () => (reasonCode, reasonCode))
            .$2;
    int success = 0;
    int errors = 0;
    for (final id in ids) {
      try {
        await Supabase.instance.client.functions.invoke(
          'admin-cancel-order',
          body: {
            'order_id': id,
            'reason_code': reasonCode,
            'reason': reasonText,
          },
        );
        success++;
      } catch (_) {
        errors++;
      }
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(errors == 0
          ? '$success cancelado(s) com sucesso'
          : '$success cancelado(s), $errors com erro'),
      backgroundColor: errors > 0 ? AppColors.warning : AppColors.success,
    ));
    setState(() => _selectedIds.clear());
    await _load();
  }

  /// 17/11/2026 (paridade): o admin muda a hora em que o pedido fica pronto
  /// (a que a loja marcou). Usa a mesma função do parceiro
  /// (`partner_set_ready_at`, que aceita admin), com os mesmos limites: até
  /// 14 dias nas lojas que não são de comida, 4 h nos restaurantes. O
  /// entregador é chamado 8 min antes da hora nova.
  Future<void> _mudarHoraPronto(Map<String, dynamic> o) async {
    final id = o['id'] as String?;
    if (id == null) return;
    final hoje = horaLisboa(DateTime.now());
    final primeiro = DateTime(hoje.year, hoje.month, hoje.day);
    final ultimo = DateTime(hoje.year, hoje.month, hoje.day + 14);
    final atual = DateTime.tryParse('${o['ready_at_promised'] ?? ''}');
    final atualLisboa = atual == null ? hoje : horaLisboa(atual);
    var inicial =
        DateTime(atualLisboa.year, atualLisboa.month, atualLisboa.day);
    if (inicial.isBefore(primeiro) || inicial.isAfter(ultimo)) {
      inicial = primeiro;
    }
    final dia = await showDatePicker(
      context: context,
      initialDate: inicial,
      firstDate: primeiro,
      lastDate: ultimo,
      helpText: 'Pronto em que dia? (hora de Lisboa)',
    );
    if (dia == null || !mounted) return;
    final hora = await showTimePicker(
      context: context,
      initialTime:
          TimeOfDay(hour: atualLisboa.hour, minute: atualLisboa.minute),
      helpText: 'Pronto a que horas? (hora de Lisboa)',
      builder: (ctx, child) => MediaQuery(
        data: MediaQuery.of(ctx).copyWith(alwaysUse24HourFormat: true),
        child: child ?? const SizedBox.shrink(),
      ),
    );
    if (hora == null || !mounted) return;
    final instante = instanteDeLisboa(
        DateTime(dia.year, dia.month, dia.day, hora.hour, hora.minute));
    final messenger = ScaffoldMessenger.of(context);
    try {
      final r = await Supabase.instance.client.rpc('partner_set_ready_at',
          params: {
            'p_order_id': id,
            'p_ready_at': instante.toUtc().toIso8601String(),
          });
      final ok = r is Map && r['ok'] == true;
      messenger.showSnackBar(SnackBar(
        content: Text(ok
            ? 'Hora alterada: pronto em ${dataHoraLisboa(instante.toIso8601String())} (hora de Lisboa).'
            : 'Não foi possível alterar a hora: ${r is Map ? r['error'] : 'resposta inválida'}.'),
      ));
      if (ok) _load();
    } catch (e) {
      messenger.showSnackBar(
          SnackBar(content: Text('Erro ao alterar a hora: $e')));
    }
  }

  /// Push the new full-screen detail (FASE 4 BUG 3 F1.D).
  void _openDetail(Map<String, dynamic> order) {
    final id = order['id'] as String?;
    if (id == null) return;
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => AdminOrderDetailScreen(orderId: id)),
    );
  }

  /// CSV export (B3). Shares via native sheet — admin can email/Drive/AirDrop.
  Future<void> _exportCsv() async {
    final headers = [
      'order_id',
      'created_at',
      'status',
      'service_type',
      'vendor_name',
      'customer_name',
      'price',
      'payment_method',
      'payment_status',
      'driver_id',
      // 10/11 pagar-na-loja
      'loja_situacao',
      'estafeta_paga_loja',
      'pago_de_fato_loja',
      // 17/11 hora prometida pela loja
      'pronto_em',
    ];
    final rows = _orders
        .map((o) => [
              o['id'] ?? '',
              o['created_at'] ?? '',
              o['status'] ?? '',
              o['service_type'] ?? '',
              o['vendor_name'] ?? '',
              o['customer_name'] ?? '',
              o['price'] ?? '',
              o['payment_method'] ?? '',
              o['payment_status'] ?? '',
              o['assigned_driver_id'] ?? '',
              o['loja_pagamento_estado'] ?? '',
              o['loja_pagar_valor'] ?? '',
              o['is_purchase_finalized'] == true &&
                      o['loja_pagamento_estado'] == 'pagar_loja'
                  ? (o['final_purchase_value'] ?? '')
                  : '',
              o['ready_at_promised'] ?? '',
            ])
        .toList();
    final stamp = DateTime.now().toIso8601String().substring(0, 10);
    try {
      await AdminExportService.instance.exportCsv(
        filename: 'bora_pedidos_$stamp.csv',
        headers: headers,
        rows: rows,
        subject: 'Bora — Pedidos $stamp',
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Erro ao exportar: $e')),
      );
    }
  }

  Color _statusColor(String status) {
    switch (status) {
      case 'delivered':
        return AppColors.primary;
      case 'readyForPickup':
        return Colors.green; // takeaway pronto
      case 'rejected':
        return Colors.red;
      case 'driverAccepted':
      case 'pickedUp':
      case 'onTheWay':
        return Colors.blue;
      case 'callingDriver':
        return Colors.purple;
      default:
        return Colors.orange;
    }
  }

  String _statusLabel(String status) {
    const labels = {
      'created': 'Criado',
      'preparing': 'Preparando',
      'readyForPickup': 'Pronto para retirada',
      'callingDriver': 'Chamando entregador',
      'driverAccepted': 'Entregador aceito',
      'pickedUp': 'Coletado',
      'onTheWay': 'A caminho',
      'delivered': 'Entregue',
      'rejected': 'Rejeitado',
    };
    return labels[status] ?? status;
  }

  @override
  Widget build(BuildContext context) {
    final visiveis = filtrarPedidosPorOrigem(_orders, _origens, _origemFiltro);
    final hasCancelableSelected = _selectedIds.any((id) {
      final o = _orders.firstWhere(
          (o) => o['id'] == id,
          orElse: () => <String, dynamic>{});
      return _cancelableStatuses.contains(o['status'] as String? ?? '');
    });
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: _isMultiSelectMode
          ? AppBar(
              backgroundColor: AppColors.error,
              foregroundColor: Colors.white,
              leading: IconButton(
                icon: const Icon(Icons.close),
                tooltip: 'Limpar selecção',
                onPressed: () => setState(() => _selectedIds.clear()),
              ),
              title: Text('${_selectedIds.length} seleccionado(s)'),
              actions: [
                IconButton(
                  icon: const Icon(Icons.cancel_outlined),
                  tooltip: 'Cancelar em lote',
                  onPressed: hasCancelableSelected ? _bulkCancel : null,
                ),
              ],
            )
          : BoraScreenAppBar(
              title: 'Gestão de Pedidos',
              actions: [
                IconButton(
                  icon: const Icon(Icons.download),
                  tooltip: 'Exportar CSV',
                  onPressed: _orders.isEmpty ? null : _exportCsv,
                ),
                IconButton(
                    icon: const Icon(Icons.refresh), onPressed: _load),
              ],
            ),
      floatingActionButton: (_isMultiSelectMode && hasCancelableSelected)
          ? FloatingActionButton.extended(
              backgroundColor: AppColors.error,
              foregroundColor: Colors.white,
              onPressed: _bulkCancel,
              icon: const Icon(Icons.cancel_outlined),
              label: Text('Cancelar (${_selectedIds.length})'),
            )
          : null,
      body: Column(
        children: [
          // Filter chips: status
          SizedBox(
            height: 52,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              children: _statusOptions.map((opt) {
                final isSelected = _statusFilter == opt.$1;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: FilterChip(
                    label: Text(opt.$2),
                    selected: isSelected,
                    selectedColor: AppColors.primary.withValues(alpha: 0.2),
                    checkmarkColor: AppColors.primary,
                    onSelected: (_) {
                      setState(() => _statusFilter = opt.$1);
                      _load();
                    },
                  ),
                );
              }).toList(),
            ),
          ),
          // T1.1 Filter chips: payment method
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: _paymentOptions.map((opt) {
                final isSelected = _paymentFilter == opt.$1;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: FilterChip(
                    label: Text(opt.$2,
                        style: const TextStyle(fontSize: 12)),
                    selected: isSelected,
                    selectedColor: Colors.purple.withValues(alpha: 0.15),
                    checkmarkColor: Colors.purple,
                    onSelected: (_) {
                      setState(() => _paymentFilter = opt.$1);
                      _load();
                    },
                  ),
                );
              }).toList(),
            ),
          ),
          // 7-alpha-ADMIN-FILTER: chips de filtro is_test_order (3 estados).
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: _testOptions.map((opt) {
                final isSelected = _filtroTeste == opt.$1;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: FilterChip(
                    label: Text(opt.$2,
                        style: const TextStyle(fontSize: 12)),
                    selected: isSelected,
                    selectedColor: Colors.orange.withValues(alpha: 0.18),
                    checkmarkColor: Colors.orange.shade800,
                    onSelected: (_) {
                      setState(() => _filtroTeste = opt.$1);
                      _load();
                    },
                  ),
                );
              }).toList(),
            ),
          ),
          // PROMPT C (PT-BR) — chips de tipo de serviço (Entrega/Takeaway/Todos)
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: _serviceTypeOptions.map((opt) {
                final isSelected = _serviceTypeFilter == opt.$1;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: FilterChip(
                    label: Text(opt.$2,
                        style: const TextStyle(fontSize: 12)),
                    selected: isSelected,
                    selectedColor: Colors.teal.withValues(alpha: 0.18),
                    checkmarkColor: Colors.teal.shade800,
                    onSelected: (_) {
                      setState(() => _serviceTypeFilter = opt.$1);
                      _load();
                    },
                  ),
                );
              }).toList(),
            ),
          ),
          // Origem do pedido: Todas | App | WhatsApp (só quando a leitura de
          // order_origem funcionou; senão a lista fica igual a antes).
          if (_origens != null)
            SizedBox(
              height: 44,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                children: [
                  const Center(
                    child: Padding(
                      padding: EdgeInsets.only(right: 8),
                      child: Text('Origem:',
                          style: TextStyle(
                              fontSize: 12, fontWeight: FontWeight.w600)),
                    ),
                  ),
                  ..._origemOptions.map((opt) {
                    final isSelected = _origemFiltro == opt.$1;
                    return Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: FilterChip(
                        label: Text(opt.$2,
                            style: const TextStyle(fontSize: 12)),
                        selected: isSelected,
                        selectedColor: AppColors.success.withValues(alpha: 0.18),
                        checkmarkColor: AppColors.success,
                        onSelected: (_) =>
                            setState(() => _origemFiltro = opt.$1),
                      ),
                    );
                  }),
                ],
              ),
            ),
          if (_serviceTypeFilter == 'festa')
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(children: [
                const Icon(Icons.cake_outlined, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(_festaDia == null
                      ? 'Todas as datas de festa'
                      : 'Festas do dia ${_festaDia!.day.toString().padLeft(2, '0')}/'
                          '${_festaDia!.month.toString().padLeft(2, '0')}/${_festaDia!.year}'),
                ),
                if (_festaDia != null)
                  IconButton(
                    tooltip: 'Todas as datas',
                    icon: const Icon(Icons.clear),
                    onPressed: () {
                      setState(() => _festaDia = null);
                      _load();
                    },
                  ),
                TextButton(
                  onPressed: () async {
                    final hoje = DateTime.now();
                    final d = await showDatePicker(
                      context: context,
                      initialDate: _festaDia ?? hoje,
                      firstDate: hoje.subtract(const Duration(days: 365)),
                      lastDate: hoje.add(const Duration(days: 365)),
                    );
                    if (d == null || !mounted) return;
                    setState(() => _festaDia = d);
                    _load();
                  },
                  child: const Text('Escolher dia'),
                ),
              ]),
            ),
          const Divider(height: 1, color: AppColors.divider),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                    ? Center(child: Text('Erro: $_error'))
                    : visiveis.isEmpty
                        ? const Center(child: Text('Nenhum pedido'))
                        : RefreshIndicator(
                            onRefresh: _load,
                            child: ListView.separated(
                              padding: const EdgeInsets.all(12),
                              itemCount: visiveis.length,
                              separatorBuilder: (_, __) =>
                                  const SizedBox(height: 8),
                              itemBuilder: (_, i) {
                                final o = visiveis[i];
                                final status = o['status'] as String? ?? '';
                                final canCancel =
                                    !['delivered', 'rejected'].contains(status);
                                final isCancelable =
                                    _cancelableStatuses.contains(status);
                                final id = o['id'] as String? ?? '';
                                final propria = _lojasEntregaPropria
                                    .contains('${o['restaurant_id']}');
                                final isSelected = _selectedIds.contains(id);
                                return Card(
                                  color: isSelected
                                      ? AppColors.error.withValues(alpha: 0.08)
                                      : null,
                                  shape: RoundedRectangleBorder(
                                    borderRadius:
                                        BorderRadius.circular(Radii.lg),
                                  ),
                                  child: InkWell(
                                    onTap: _isMultiSelectMode && isCancelable
                                        ? () => setState(() {
                                              if (isSelected) {
                                                _selectedIds.remove(id);
                                              } else {
                                                _selectedIds.add(id);
                                              }
                                            })
                                        : () => _openDetail(o),
                                    onLongPress: isCancelable
                                        ? () => setState(
                                            () => _selectedIds.add(id))
                                        : null,
                                    borderRadius:
                                        BorderRadius.circular(Radii.lg),
                                    child: Padding(
                                    padding: const EdgeInsets.all(14),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Expanded(
                                              child: Text(
                                                o['vendor_name'] as String? ??
                                                    'Pedido',
                                                style: const TextStyle(
                                                    fontWeight: FontWeight.w600,
                                                    fontSize: 15),
                                              ),
                                            ),
                                            // 7-alpha-ADMIN-FILTER: badge teste inline.
                                            if (o['is_test_order'] == true) ...[
                                              const SizedBox(width: 6),
                                              const TestOrderBadge(compact: true),
                                              const SizedBox(width: 6),
                                            ],
                                            // 18/12/2026: MB WAY/cartão por pagar — a loja ainda não vê este pedido.
                                            if (pedidoAguardaPagamentoDaLoja(o)) ...[
                                              Container(
                                                key: const Key(
                                                    'selo_aguarda_pagamento'),
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                        horizontal: 8,
                                                        vertical: 3),
                                                decoration: BoxDecoration(
                                                  color: Colors.amber
                                                      .withValues(alpha: 0.2),
                                                  borderRadius:
                                                      BorderRadius.circular(20),
                                                ),
                                                child: const Text(
                                                  'Aguardando pagamento',
                                                  style: TextStyle(
                                                      fontSize: 11,
                                                      fontWeight: FontWeight.w700,
                                                      color: Color(0xFF8A5A00)),
                                                ),
                                              ),
                                              const SizedBox(width: 6),
                                            ],
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 10,
                                                      vertical: 4),
                                              decoration: BoxDecoration(
                                                color: _statusColor(status)
                                                    .withValues(alpha: 0.12),
                                                borderRadius:
                                                    BorderRadius.circular(20),
                                              ),
                                              child: Text(
                                                _statusLabel(status),
                                                style: TextStyle(
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w600,
                                                  color: _statusColor(status),
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 6),
                                        Text(
                                          '€${(o['price'] as num? ?? 0).toStringAsFixed(2)} · ${o['payment_method'] ?? '—'}',
                                          style: const TextStyle(
                                              color: AppColors.textSecondary,
                                              fontSize: 13),
                                        ),
                                        // T1.1: payment breakdown badges
                                        _PaymentBreakdownBadges(order: o),
                                        // 10/11 pagar-na-loja: quanto o entregador
                                        // paga à loja na retirada.
                                        if (propria) ...[
                                          Padding(
                                            padding: const EdgeInsets.only(
                                                top: 4, bottom: 6),
                                            child: Text(
                                              '${o['customer_name'] ?? 'Cliente'} · ${textoEntregaPropriaPainel(entregaPropriaDoPedido(o))}',
                                              style: const TextStyle(
                                                  color: AppColors.primaryDark,
                                                  fontSize: 12.5,
                                                  fontWeight: FontWeight.w700),
                                            ),
                                          ),
                                          BotoesEntregaPropria(
                                            key: ValueKey('ep-lista-$id'),
                                            pedido: entregaPropriaDoPedido(o),
                                            onMudou: _load,
                                          ),
                                        ] else if (o['loja_pagamento_estado'] ==
                                            'pagar_loja')
                                          Padding(
                                            padding: const EdgeInsets.only(
                                                top: 2),
                                            child: Text(
                                              ((o['loja_pagar_valor'] as num?) ?? 0) <= 0
                                                  ? 'Estafeta não paga na loja (a Bora paga no fechamento)'
                                                  : 'Estafeta paga à loja: ${eur((o['loja_pagar_valor'] as num?) ?? 0)} (pagar na loja)',
                                              style: const TextStyle(
                                                  color: AppColors.accent,
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w700),
                                            ),
                                          )
                                        else if (o['loja_pagamento_estado'] !=
                                            null)
                                          Padding(
                                            padding: const EdgeInsets.only(
                                                top: 2),
                                            child: Text(
                                              _rotuloLojaCurto(
                                                  o['loja_pagamento_estado']
                                                      as String?),
                                              style: const TextStyle(
                                                  color: AppColors.textSecondary,
                                                  fontSize: 12),
                                            ),
                                          ),
                                        // PROMPT C — código de retirada (PT-BR)
                                        // Aparece apenas quando service_type='takeaway'
                                        // e takeaway_pickup_code está presente.
                                        if (o['service_type'] == 'takeaway' &&
                                            (o['takeaway_pickup_code']
                                                    as String? ??
                                                    '')
                                                .isNotEmpty)
                                          Padding(
                                            padding: const EdgeInsets.only(
                                                top: 2),
                                            child: Text(
                                              'Código retirada: ${o['takeaway_pickup_code']}',
                                              style: TextStyle(
                                                  color: Colors.green.shade800,
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w600),
                                            ),
                                          ),
                                        // 03/12/2026 (pedido-agendado-pronto):
                                        // a hora marcada é a entrega ao cliente;
                                        // mostra também a hora de ter PRONTO.
                                        if (!propria &&
                                            DateTime.tryParse(
                                                '${o['scheduled_for'] ?? ''}') !=
                                            null)
                                          Padding(
                                            padding: const EdgeInsets.only(
                                                top: 2),
                                            child: HorasPedidoAgendado(
                                              orderId: '${o['id']}',
                                              entrega: DateTime.parse(
                                                  '${o['scheduled_for']}'),
                                              distanciaKm:
                                                  (o['distance_km'] as num?)
                                                      ?.toDouble(),
                                              readyAtPromised: DateTime.tryParse(
                                                  '${o['ready_at_promised'] ?? ''}'),
                                              painelAdmin: true,
                                              style: const TextStyle(
                                                  color: AppColors.primary,
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w700),
                                            ),
                                          ),
                                        // 17/11/2026: "Pronto em" — hora que a
                                        // loja prometeu (o entregador é chamado
                                        // 8 min antes).
                                        if (!propria &&
                                            o['ready_at_promised'] != null)
                                          Padding(
                                            padding: const EdgeInsets.only(
                                                top: 2),
                                            child: Wrap(
                                              crossAxisAlignment:
                                                  WrapCrossAlignment.center,
                                              spacing: 8,
                                              children: [
                                                Text(
                                                  'Pronto em: ${dataHoraLisboa(o['ready_at_promised'])} (hora de Lisboa)',
                                                  key: const Key(
                                                      'admin_pronto_em'),
                                                  style: const TextStyle(
                                                      color: AppColors.primary,
                                                      fontSize: 12,
                                                      fontWeight:
                                                          FontWeight.w700),
                                                ),
                                                if (status == 'preparing')
                                                  TextButton.icon(
                                                    key: const Key(
                                                        'admin_mudar_pronto_em'),
                                                    onPressed: () =>
                                                        _mudarHoraPronto(o),
                                                    icon: const Icon(
                                                        Icons
                                                            .edit_calendar_outlined,
                                                        size: 16),
                                                    label: const Text(
                                                        'Mudar hora'),
                                                  ),
                                              ],
                                            ),
                                          ),
                                        Text(
                                          'ID: ${(o['id'] as String).substring(0, 8).toUpperCase()}',
                                          style: const TextStyle(
                                              color: AppColors.textSecondary,
                                              fontSize: 12),
                                        ),
                                        // Origem do pedido (App / WhatsApp).
                                        if (_origens != null)
                                          Padding(
                                            padding:
                                                const EdgeInsets.only(top: 2),
                                            child: OrigemPedidoLinha(
                                                origem: _origens![id]?.origem),
                                          ),
                                        if (canCancel) ...[
                                          const SizedBox(height: 10),
                                          Align(
                                            alignment: Alignment.centerRight,
                                            child: TextButton.icon(
                                              onPressed: () => _cancel(o),
                                              icon: const Icon(
                                                  Icons.cancel_outlined,
                                                  size: 16,
                                                  color: AppColors.error),
                                              label: const Text('Cancelar',
                                                  style: TextStyle(
                                                      color: AppColors.error)),
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                  ),
                                );
                              },
                            ),
                          ),
          ),
        ],
      ),
    );
  }
}

// T1.1: Payment breakdown badges shown inline in admin order list.
/// 10/11/2026 pagar-na-loja: nome curto (PT-BR) da situação da loja na lista.
String _rotuloLojaCurto(String? estado) => switch (estado) {
      'ja_pago' => 'Já pago pelo app (o entregador não paga nem cobra)',
      'fazer_compra' => 'Fazer compra (loja não parceira)',
      'parceiro_chamou' => 'Parceiro chamou entregador',
      'ir_buscar' => 'Retirada no balcão (takeaway)',
      _ => '',
    };

class _PaymentBreakdownBadges extends StatelessWidget {
  const _PaymentBreakdownBadges({required this.order});
  final Map<String, dynamic> order;

  @override
  Widget build(BuildContext context) {
    final wallet = (order['wallet_applied_cents'] as num?)?.toInt() ?? 0;
    final tokensCount = (order['tokens_applied_count'] as num?)?.toInt() ?? 0;
    final tokensValue =
        (order['tokens_applied_value_cents'] as num?)?.toInt() ?? 0;
    final stripe = (order['stripe_charge_cents'] as num?)?.toInt() ?? 0;

    if (wallet == 0 && tokensCount == 0 && stripe == 0) {
      return const SizedBox.shrink();
    }

    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Wrap(
        spacing: 6,
        runSpacing: 4,
        children: [
          if (wallet > 0)
            _badge('wallet €${(wallet / 100).toStringAsFixed(2)}',
                Colors.green),
          if (tokensCount > 0)
            _badge('$tokensCount tokens (€${(tokensValue / 100).toStringAsFixed(2)})',
                Colors.deepPurple),
          if (stripe > 0)
            _badge('Stripe €${(stripe / 100).toStringAsFixed(2)}', Colors.blue),
        ],
      ),
    );
  }

  Widget _badge(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        text,
        style: TextStyle(fontSize: 11, color: color, fontWeight: FontWeight.w600),
      ),
    );
  }
}
