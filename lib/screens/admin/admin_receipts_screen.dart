// BLOCO 3.8 — Admin UI para reembolsos pendentes storeShopping v2.
//
// PT-BR (admin é PT-BR — decisão Danilo 2026-05-08).
// Tab 1 (Pendentes) é a TAB PRINCIPAL. Demais tabs (OCR flagged, CASH,
// Todos) são placeholder nesta versão mínima — serão expandidas em sessão
// futura conforme volume real de operação.

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../utils/hora_lisboa_ext.dart';
import '../../config/app_colors.dart';
import '../../config/app_spacing.dart';
import '../../widgets/bora_foto_ecra_inteiro.dart';
import '../../widgets/private_bucket_image.dart';
import '../../widgets/admin/talao_motivos.dart';
import '_admin_rpc_errors.dart';

/// [15/11/2026] O painel ainda não lê `orders` (não há política de leitura de
/// admin): o filtro por entregador e o nome do entregador de cada talão
/// dependem disso. Diz-se por palavras em vez de mostrar vazio.
const String kTalaoFiltroEntregadorSemLeitura =
    'O filtro por entregador ainda não funciona: o servidor não deixa o painel '
    'ler os pedidos (falta permissão de leitura de admin). Escolha "Todos" '
    'para ver os talões.';
const String kTalaoEntregadorSemLeitura =
    'Entregador: o painel ainda não consegue ler este pedido (falta permissão '
    'de leitura de admin no servidor).';

class AdminReceiptsScreen extends StatefulWidget {
  const AdminReceiptsScreen({super.key});

  @override
  State<AdminReceiptsScreen> createState() => _AdminReceiptsScreenState();
}

class _AdminReceiptsScreenState extends State<AdminReceiptsScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Reembolsos / Talões'),
        backgroundColor: AppColors.primary,
        elevation: 0,
        foregroundColor: Colors.white,
        iconTheme: const IconThemeData(color: Colors.white),
        flexibleSpace: const DecoratedBox(
          decoration: BoxDecoration(gradient: AppColors.headerGradient),
        ),
        bottom: TabBar(
          controller: _tabController,
          isScrollable: true,
          labelColor: Colors.white,
          indicatorColor: Colors.white,
          tabs: const [
            Tab(icon: Icon(Icons.notifications_active), text: 'Pendentes'),
            Tab(icon: Icon(Icons.flag), text: 'OCR Flag'),
            Tab(icon: Icon(Icons.history), text: 'Histórico CASH'),
            Tab(icon: Icon(Icons.list), text: 'Todos'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: const [
          _ReceiptsList(filter: _ReceiptFilter.pendingAdmin),
          _ReceiptsList(filter: _ReceiptFilter.ocrFlagged),
          _HistoricoTab(),
          _ReceiptsList(
              filter: _ReceiptFilter.all, paginated: true),
        ],
      ),
    );
  }
}

enum _ReceiptFilter { pendingAdmin, ocrFlagged, cashSettled, all }

class _ReceiptsList extends StatefulWidget {
  const _ReceiptsList({required this.filter, this.paginated = false});
  final _ReceiptFilter filter;
  final bool paginated;

  @override
  State<_ReceiptsList> createState() => _ReceiptsListState();
}

class _ReceiptsListState extends State<_ReceiptsList> {
  static const int _pageSize = 50;

  List<Map<String, dynamic>> _rows = [];
  bool _loading = true;
  bool _hasMore = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool append = false}) async {
    setState(() {
      _loading = true;
      _error = null;
      if (!append) _rows = [];
    });
    try {
      var q = Supabase.instance.client
          .from('order_receipts_v2')
          .select('id, order_id, photo_url, driver_typed_total_cents, '
              'ocr_extracted_total_cents, ocr_diff_cents, ocr_flagged, '
              'ocr_ran_at, reimbursement_status, reimbursement_amount_cents, '
              'reimbursement_admin_notes, created_at, '
              // Contas claras (20/09) — como e quando o reembolso foi pago
              'reimbursement_method, reimbursement_external_paid_at, '
              'reimbursement_external_reference, reimbursement_processed_at, '
              // Fase 6 — campos OCR estruturados (gemini-2.5-flash)
              'receipt_parsed, receipt_parsed_total_cents, receipt_parsed_store, receipt_match');
      switch (widget.filter) {
        case _ReceiptFilter.pendingAdmin:
          q = q.eq('reimbursement_status', 'pending_admin');
          break;
        case _ReceiptFilter.ocrFlagged:
          // Decisão TODO 5: ocr_flagged=true OU abs(diff_cents) > 100
          q = q.or('ocr_flagged.eq.true,ocr_diff_cents.gt.100,ocr_diff_cents.lt.-100');
          break;
        case _ReceiptFilter.cashSettled:
          q = q.eq('reimbursement_status', 'cash_settled');
          break;
        case _ReceiptFilter.all:
          break;
      }
      final pendingAscending = widget.filter == _ReceiptFilter.pendingAdmin;
      final from = append ? _rows.length : 0;
      final to = from + _pageSize - 1;
      final builder = q.order('created_at', ascending: pendingAscending);
      final data = widget.paginated
          ? await builder.range(from, to)
          : await builder;
      final fresh = List<Map<String, dynamic>>.from(data);
      if (mounted) {
        setState(() {
          _rows = append ? [..._rows, ...fresh] : fresh;
          _hasMore = widget.paginated && fresh.length == _pageSize;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = humanizeAdminRpcError(e);
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return Center(child: Text(_error!));
    }
    if (_rows.isEmpty) {
      return Center(
        child: Text(
          'Nenhum talão neste filtro.',
          style: TextStyle(color: AppColors.textSecondary),
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: () => _load(),
      child: ListView.builder(
        padding: const EdgeInsets.all(12),
        itemCount: _rows.length + (widget.paginated && _hasMore ? 1 : 0),
        itemBuilder: (_, i) {
          if (i >= _rows.length) {
            return Padding(
              padding: const EdgeInsets.all(16),
              child: Center(
                child: OutlinedButton.icon(
                  onPressed: _loading ? null : () => _load(append: true),
                  icon: const Icon(Icons.expand_more),
                  label: Text(_loading ? 'A carregar...' : 'Carregar mais 50'),
                ),
              ),
            );
          }
          return _ReceiptCard(
            row: _rows[i],
            onAfterAction: () => _load(),
          );
        },
      ),
    );
  }
}

// ─── Tab 3: Histórico com filtros ──────────────────────────────────────────

class _HistoricoTab extends StatefulWidget {
  const _HistoricoTab();

  @override
  State<_HistoricoTab> createState() => _HistoricoTabState();
}

class _HistoricoTabState extends State<_HistoricoTab> {
  DateTimeRange? _dateRange;
  String? _driverIdFilter;
  String _statusFilter = 'todos';
  List<Map<String, dynamic>> _drivers = [];
  List<Map<String, dynamic>> _rows = [];
  bool _loading = false;
  String? _error;

  /// [15/11/2026] true quando o filtro por entregador não leu nenhum pedido
  /// dos talões encontrados: o servidor ainda não deixa o painel ler `orders`.
  bool _filtroSemLeitura = false;

  static const _statusOptions = {
    'todos': 'Todos',
    'admin_paid': 'Pago',
    'rejected': 'Rejeitado',
    'cash_settled': 'CASH',
  };

  @override
  void initState() {
    super.initState();
    _loadDrivers();
    _load();
  }

  Future<void> _loadDrivers() async {
    try {
      final data = await Supabase.instance.client
          .from('drivers')
          .select('id, name')
          .order('name');
      if (mounted) {
        setState(() => _drivers = List<Map<String, dynamic>>.from(data));
      }
    } catch (_) {/* silent */}
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      var q = Supabase.instance.client
          .from('order_receipts_v2')
          .select('id, order_id, photo_url, driver_typed_total_cents, '
              'ocr_extracted_total_cents, ocr_diff_cents, ocr_flagged, '
              'ocr_ran_at, reimbursement_status, reimbursement_amount_cents, '
              'reimbursement_admin_notes, created_at, '
              // Contas claras (20/09) — como e quando o reembolso foi pago
              'reimbursement_method, reimbursement_external_paid_at, '
              'reimbursement_external_reference, reimbursement_processed_at, '
              // Fase 6 — campos OCR estruturados (gemini-2.5-flash)
              'receipt_parsed, receipt_parsed_total_cents, receipt_parsed_store, receipt_match');

      if (_statusFilter == 'todos') {
        q = q.inFilter('reimbursement_status',
            ['admin_paid', 'rejected', 'cash_settled']);
      } else {
        q = q.eq('reimbursement_status', _statusFilter);
      }
      if (_dateRange != null) {
        q = q
            .gte('created_at', _dateRange!.start.toIso8601String())
            .lte('created_at', _dateRange!.end
                .add(const Duration(days: 1))
                .toIso8601String());
      }
      // Driver filter via JOIN orders: filtramos client-side por simplicidade
      final data = await q.order('created_at', ascending: false).limit(200);
      var rows = List<Map<String, dynamic>>.from(data);
      var semLeitura = false;

      if (_driverIdFilter != null && _driverIdFilter!.isNotEmpty) {
        // Lookup driver assignments
        final orderIds = rows.map((r) => r['order_id'] as String).toList();
        if (orderIds.isNotEmpty) {
          final orders = await Supabase.instance.client
              .from('orders')
              .select('id, assigned_driver_id')
              .inFilter('id', orderIds);
          // Há talões mas nenhum pedido voltou: o servidor não deixou ler.
          semLeitura = orders.isEmpty;
          final keepIds = (orders as List)
              .where((o) => o['assigned_driver_id'] == _driverIdFilter)
              .map((o) => o['id'] as String)
              .toSet();
          rows = rows.where((r) => keepIds.contains(r['order_id'])).toList();
        }
      }

      if (mounted) {
        setState(() {
          _rows = rows;
          _filtroSemLeitura = semLeitura;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = humanizeAdminRpcError(e);
          _loading = false;
        });
      }
    }
  }

  void _resetFilters() {
    setState(() {
      _dateRange = null;
      _driverIdFilter = null;
      _statusFilter = 'todos';
    });
    _load();
  }

  Future<void> _pickDateRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2024),
      lastDate: now,
      initialDateRange: _dateRange ??
          DateTimeRange(
            start: now.subtract(const Duration(days: 30)),
            end: now,
          ),
    );
    if (picked != null) {
      setState(() => _dateRange = picked);
      _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Container(
          padding: const EdgeInsets.all(8),
          color: AppColors.surface,
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              OutlinedButton.icon(
                onPressed: _pickDateRange,
                icon: const Icon(Icons.date_range, size: 16),
                label: Text(
                  _dateRange == null
                      ? 'Período'
                      : '${_fmt(_dateRange!.start)} → ${_fmt(_dateRange!.end)}',
                ),
              ),
              SizedBox(
                width: 200,
                child: DropdownButtonFormField<String?>(
                  initialValue: _driverIdFilter,
                  decoration: const InputDecoration(
                    labelText: 'Entregador',
                    isDense: true,
                    border: OutlineInputBorder(),
                    contentPadding:
                        EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                  ),
                  items: [
                    const DropdownMenuItem<String?>(
                        value: null, child: Text('Todos')),
                    ..._drivers.map((d) => DropdownMenuItem<String?>(
                          value: d['id'] as String,
                          child: Text((d['name'] as String?) ?? '—'),
                        )),
                  ],
                  onChanged: (v) {
                    setState(() => _driverIdFilter = v);
                    _load();
                  },
                ),
              ),
              SizedBox(
                width: 160,
                child: DropdownButtonFormField<String>(
                  initialValue: _statusFilter,
                  decoration: const InputDecoration(
                    labelText: 'Status',
                    isDense: true,
                    border: OutlineInputBorder(),
                    contentPadding:
                        EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                  ),
                  items: _statusOptions.entries
                      .map((e) => DropdownMenuItem(
                            value: e.key,
                            child: Text(e.value),
                          ))
                      .toList(),
                  onChanged: (v) {
                    if (v == null) return;
                    setState(() => _statusFilter = v);
                    _load();
                  },
                ),
              ),
              TextButton.icon(
                onPressed: _resetFilters,
                icon: const Icon(Icons.refresh, size: 16),
                label: const Text('Resetar'),
              ),
            ],
          ),
        ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null
                  ? Center(child: Text(_error!))
                  : _rows.isEmpty
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Text(
                                _filtroSemLeitura
                                    ? kTalaoFiltroEntregadorSemLeitura
                                    : 'Sem resultados.',
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                    color: AppColors.textSecondary)),
                          ),
                        )
                      : RefreshIndicator(
                          onRefresh: _load,
                          child: ListView.builder(
                            padding: const EdgeInsets.all(12),
                            itemCount: _rows.length,
                            itemBuilder: (_, i) => _ReceiptCard(
                              row: _rows[i],
                              onAfterAction: _load,
                            ),
                          ),
                        ),
        ),
      ],
    );
  }

  String _fmt(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}';
}

class _ReceiptCard extends StatefulWidget {
  const _ReceiptCard({required this.row, required this.onAfterAction});
  final Map<String, dynamic> row;
  final VoidCallback onAfterAction;

  @override
  State<_ReceiptCard> createState() => _ReceiptCardState();
}

class _ReceiptCardState extends State<_ReceiptCard> {
  bool _busy = false;
  late final Future<String?> _photoFuture;
  String? _driverMbway;
  String? _driverName;

  /// [15/11/2026] true quando o pedido do talão não veio (o servidor ainda
  /// não deixa o painel ler `orders`): mostra-se a nota em vez de nada.
  bool _pedidoSemLeitura = false;

  @override
  void initState() {
    super.initState();
    final rawUrl = (widget.row['photo_url'] as String?) ?? '';
    _photoFuture =
        rawUrl.isNotEmpty ? _getReceiptSignedUrl(rawUrl) : Future.value(null);
    _loadExtras();
  }

  Future<String?> _getReceiptSignedUrl(String photoUrl) async {
    try {
      // 08/10/2026: antes, um link http (público, de quando o balde era
      // público) passava sem ser assinado e o balde `receipts` é privado.
      // Agora volta a assinar; se não conseguir, mantém o link como estava.
      final assinado = await resolveSignedUrlIfPrivate(
          withPrivateBucketPrefix('receipts', photoUrl));
      if (assinado == null && photoUrl.startsWith('http')) return photoUrl;
      return assinado;
    } catch (e) {
      debugPrint('[AdminReceipts] signed URL error: $e');
      return null;
    }
  }

  Future<void> _loadExtras() async {
    try {
      // Driver MBWay phone
      final orderId = widget.row['order_id'] as String;
      final ord = await Supabase.instance.client
          .from('orders')
          .select('assigned_driver_id')
          .eq('id', orderId)
          .maybeSingle();
      if (ord == null) {
        if (mounted) setState(() => _pedidoSemLeitura = true);
        return;
      }
      final driverId = ord['assigned_driver_id'] as String?;
      if (driverId != null && driverId.isNotEmpty) {
        // IDENTIDADE (16/09): assigned_driver_id é o user_id (id ≠ user_id
        // nas contas registadas pela app) — por `id` o nome vinha vazio.
        final d = await Supabase.instance.client
            .from('drivers')
            .select('name, mbway_phone')
            .or('user_id.eq.$driverId,id.eq.$driverId')
            .limit(1)
            .maybeSingle();
        if (mounted) {
          setState(() {
            _driverName = d?['name'] as String?;
            _driverMbway = d?['mbway_phone'] as String?;
          });
        }
      }
    } catch (_) {/* silent */}
  }

  /// Caminho A — "Pagar na carteira do estafeta": credita a carteira
  /// (RPC admin_mark_receipt_paid; o saldo acompanha o histórico no servidor).
  Future<void> _markPaid() async {
    if (_busy) return;
    final eur = (valorAPagarTalaoCents(widget.row) / 100).toStringAsFixed(2);
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Pagar na carteira do estafeta'),
        content: Text(
            'Vai creditar €$eur na carteira Bora do estafeta. Ele vê a linha '
            '"reembolso creditado na carteira" no extrato.\n\n'
            'Se já pagaste por MB Way ou em dinheiro, usa o outro botão.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancelar')),
          ElevatedButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Creditar na carteira')),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      await Supabase.instance.client.rpc(
        'admin_mark_receipt_paid',
        params: {
          'p_receipt_id': widget.row['id'],
          'p_admin_notes': 'Creditado na carteira do estafeta (painel admin)',
        },
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Creditado na carteira ✅')),
        );
        widget.onAfterAction();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(humanizeAdminRpcError(e))),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Caminho B — "Já paguei por fora": marca pago com a forma e a data,
  /// SEM creditar a carteira (RPC admin_mark_receipt_paid_external).
  Future<void> _markPaidExternal() async {
    if (_busy) return;
    final eur = (valorAPagarTalaoCents(widget.row) / 100).toStringAsFixed(2);
    String metodo = 'mbway';
    DateTime data = DateTime.now();
    final refCtrl = TextEditingController();
    final notasCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('Já paguei por fora'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Reembolso de €$eur pago fora da app. '
                    'Não credita a carteira — só regista como e quando.'),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: metodo,
                  decoration: const InputDecoration(
                      labelText: 'Como pagaste', border: OutlineInputBorder()),
                  items: const [
                    DropdownMenuItem(value: 'mbway', child: Text('MB Way')),
                    DropdownMenuItem(value: 'cash', child: Text('Dinheiro')),
                    DropdownMenuItem(
                        value: 'transfer', child: Text('Transferência')),
                  ],
                  onChanged: (v) => setLocal(() => metodo = v ?? 'mbway'),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: () async {
                    final d = await showDatePicker(
                      context: ctx,
                      initialDate: data,
                      firstDate: DateTime(2026, 1, 1),
                      lastDate: DateTime.now().add(const Duration(days: 1)),
                    );
                    if (d != null) setLocal(() => data = d);
                  },
                  icon: const Icon(Icons.event, size: 18),
                  label: Text('Data do pagamento: '
                      '${data.day.toString().padLeft(2, '0')}/'
                      '${data.month.toString().padLeft(2, '0')}/${data.year}'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: refCtrl,
                  decoration: const InputDecoration(
                      labelText: 'Referência (opcional)',
                      border: OutlineInputBorder()),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: notasCtrl,
                  decoration: const InputDecoration(
                      labelText: 'Nota (opcional)',
                      border: OutlineInputBorder()),
                  maxLines: 2,
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancelar')),
            ElevatedButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Marcar como pago por fora')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      await Supabase.instance.client.rpc(
        'admin_mark_receipt_paid_external',
        params: {
          'p_receipt_id': widget.row['id'],
          'p_method': metodo,
          'p_paid_at': DateTime(data.year, data.month, data.day, 12)
              .toUtc()
              .toIso8601String(),
          'p_reference': refCtrl.text.trim().isEmpty ? null : refCtrl.text.trim(),
          'p_notes': notasCtrl.text.trim().isEmpty ? null : notasCtrl.text.trim(),
        },
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Marcado como pago por fora ✅')),
        );
        widget.onAfterAction();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(humanizeAdminRpcError(e))),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _reject() async {
    final motivo = await showDialog<String>(
      context: context,
      builder: (_) {
        final ctrl = TextEditingController();
        return AlertDialog(
          title: const Text('Rejeitar reembolso'),
          content: TextField(
            controller: ctrl,
            decoration: const InputDecoration(
              labelText: 'Motivo (obrigatório)',
              border: OutlineInputBorder(),
            ),
            maxLines: 3,
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancelar'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(context, ctrl.text.trim()),
              child: const Text('Confirmar rejeição'),
            ),
          ],
        );
      },
    );
    if (motivo == null || motivo.isEmpty) return;
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await Supabase.instance.client.rpc(
        'admin_reject_receipt',
        params: {'p_receipt_id': widget.row['id'], 'p_motivo': motivo},
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Reembolso rejeitado')),
        );
        widget.onAfterAction();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(humanizeAdminRpcError(e))),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// 2026-09-13 — corrigir à mão o valor do talão, com auditoria
  /// (RPC admin_corrigir_talao: grava em admin_audit_log e na nota do talão).
  Future<void> _corrigirValor() async {
    final atualCents = (widget.row['driver_typed_total_cents'] as int?) ?? 0;
    final valorCtrl =
        TextEditingController(text: (atualCents / 100).toStringAsFixed(2));
    final motivoCtrl = TextEditingController();
    final confirmado = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Corrigir valor do talão'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: valorCtrl,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: 'Novo valor (€)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: motivoCtrl,
              decoration: const InputDecoration(
                labelText: 'Motivo (obrigatório, fica na auditoria)',
                border: OutlineInputBorder(),
              ),
              maxLines: 2,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Guardar correção'),
          ),
        ],
      ),
    );
    if (confirmado != true) return;
    final novo = double.tryParse(valorCtrl.text.trim().replaceAll(',', '.'));
    final motivo = motivoCtrl.text.trim();
    if (novo == null || novo <= 0 || motivo.length < 3) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content: Text('Valor inválido ou motivo em falta (mín. 3 letras)')),
        );
      }
      return;
    }
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await Supabase.instance.client.rpc(
        'admin_corrigir_talao',
        params: {
          'p_receipt_id': widget.row['id'],
          'p_novo_total_cents': (novo * 100).round(),
          'p_motivo': motivo,
        },
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text(
                  'Talão corrigido para €${novo.toStringAsFixed(2)} (auditado)')),
        );
        widget.onAfterAction();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(humanizeAdminRpcError(e))),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openMbway() async {
    final phone = _driverMbway;
    if (phone == null || phone.isEmpty) return;
    final uri = Uri(scheme: 'tel', path: phone);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri);
    }
  }

  @override
  Widget build(BuildContext context) {
    final row = widget.row;
    final status = row['reimbursement_status'] as String;
    final typedCents = (row['driver_typed_total_cents'] as int?) ?? 0;
    final ocrCents = row['ocr_extracted_total_cents'] as int?;
    final diffCents = row['ocr_diff_cents'] as int?;
    final flagged = row['ocr_flagged'] as bool? ?? false;
    final ocrRanAt = row['ocr_ran_at'] as String?;
    final orderId = row['order_id'] as String;
    final eur = (typedCents / 100).toStringAsFixed(2);

    return Card(
      color: flagged ? AppColors.error.withAlpha(15) : AppColors.card,
      margin: const EdgeInsets.symmetric(vertical: 6),
      shape: flagged
          ? RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(Radii.lg),
              side: BorderSide(color: AppColors.error.withAlpha(100), width: 1.5),
            )
          : RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(Radii.lg),
            ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Pedido #${orderId.substring(0, orderId.length > 8 ? 8 : orderId.length).toUpperCase()}',
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, fontSize: 16),
                  ),
                ),
                if (flagged) ...[
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: AppColors.error,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Text('⚠️ OCR',
                        style: TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.bold)),
                  ),
                  const SizedBox(width: 6),
                ],
                _statusChip(status),
              ],
            ),
            const SizedBox(height: 8),
            FutureBuilder<String?>(
              future: _photoFuture,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return Container(
                    height: 40,
                    width: double.infinity,
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: const Center(
                      child: SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                  );
                }
                final signedUrl = snapshot.data;
                if (signedUrl != null) {
                  return GestureDetector(
                    onTap: () => BoraFotoEcraInteiro.abrir(context,
                        urlOrPath: signedUrl, titulo: 'Talão'),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: Image.network(
                        signedUrl,
                        height: 140,
                        width: double.infinity,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) =>
                            const Icon(Icons.broken_image, size: 40),
                      ),
                    ),
                  );
                }
                return Container(
                  height: 40,
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Center(
                    child: Text('Sem foto',
                        style: TextStyle(color: AppColors.textSecondary)),
                  ),
                );
              },
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                const Icon(Icons.euro, size: 18),
                const SizedBox(width: 4),
                Text('Talão entregador: €$eur',
                    style: const TextStyle(
                        fontSize: 18, fontWeight: FontWeight.w600)),
              ],
            ),
            const SizedBox(height: 4),
            _OcrRow(
              flagged: flagged,
              ocrCents: ocrCents,
              typedCents: typedCents,
              diffCents: diffCents,
              ocrRanAt: ocrRanAt,
            ),
            // app-15-11 (caixa 18, ponto 5): o porquê da revisão (loja lida e
            // linhas repetidas), gravado pelo robô do talão em receipt_parsed.
            TalaoMotivos(receiptParsed: row['receipt_parsed']),
            if (_driverName != null) ...[
              const SizedBox(height: 8),
              Text('Entregador: $_driverName',
                  style: const TextStyle(fontWeight: FontWeight.w500)),
              if (_driverMbway != null && _driverMbway!.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Row(
                    children: [
                      const Icon(Icons.phone_iphone, size: 16),
                      const SizedBox(width: 4),
                      Text(_driverMbway!),
                      const Spacer(),
                      TextButton.icon(
                        onPressed: _openMbway,
                        icon: const Icon(Icons.call, size: 16),
                        label: const Text('Abrir telefone'),
                      ),
                    ],
                  ),
                ),
            ],
            if (_pedidoSemLeitura) ...[
              const SizedBox(height: 8),
              const Text(kTalaoEntregadorSemLeitura,
                  style:
                      TextStyle(fontSize: 12, color: AppColors.textSecondary)),
            ],
            if (status == 'pending_admin') ...[
              const Divider(),
              // Contas claras (20/09): dois caminhos com nome — nunca um "Marcar pago" ambíguo.
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: _busy ? null : _markPaid,
                      icon: const Icon(Icons.account_balance_wallet_outlined),
                      label: const Text('Pagar na carteira do estafeta'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.success,
                        foregroundColor: Colors.white,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _busy ? null : _markPaidExternal,
                      icon: const Icon(Icons.payments_outlined),
                      label: const Text('Já paguei por fora (MB Way / dinheiro)'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Align(
                alignment: Alignment.centerRight,
                child: OutlinedButton.icon(
                  onPressed: _busy ? null : _reject,
                  icon: const Icon(Icons.close),
                  label: const Text('Rejeitar'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.error,
                    side: BorderSide(color: AppColors.error),
                  ),
                ),
              ),
            ],
            if (status == 'admin_paid') ...[
              const SizedBox(height: 6),
              Text(_pagoPorTexto(row),
                  style: const TextStyle(fontWeight: FontWeight.w600)),
            ],
            if (status == 'pending_admin' || status == 'cash_settled') ...[
              const SizedBox(height: 6),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: _busy ? null : _corrigirValor,
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  label: const Text('Corrigir valor do talão'),
                ),
              ),
            ],
            if (status != 'pending_admin' &&
                row['reimbursement_admin_notes'] != null) ...[
              const SizedBox(height: 6),
              Text('Notas admin: ${row['reimbursement_admin_notes']}',
                  style: TextStyle(
                      color: AppColors.textSecondary,
                      fontStyle: FontStyle.italic)),
            ],
          ],
        ),
      ),
    );
  }

  /// "Pago por: carteira em 19/09" / "Pago por: MB Way em 19/09 (ref)".
  /// O texto vem só do que está gravado; sem forma gravada diz "—".
  static String _pagoPorTexto(Map<String, dynamic> row) {
    final metodo = row['reimbursement_method'] as String?;
    if (metodo == null) return 'Pago por: — (forma não registada)';
    const nomes = {
      'wallet': 'carteira do estafeta',
      'mbway': 'MB Way',
      'cash': 'dinheiro',
      'transfer': 'transferência',
    };
    final quando = row['reimbursement_external_paid_at'] as String? ??
        row['reimbursement_processed_at'] as String?;
    String data = '';
    if (quando != null) {
      final dt = DateTime.tryParse(quando)?.toLisboa();
      if (dt != null) {
        data = ' em ${dt.day.toString().padLeft(2, '0')}/'
            '${dt.month.toString().padLeft(2, '0')}/${dt.year}';
      }
    }
    final ref = row['reimbursement_external_reference'] as String?;
    return 'Pago por: ${nomes[metodo] ?? metodo}$data'
        '${ref != null && ref.isNotEmpty ? ' ($ref)' : ''}';
  }

  Widget _statusChip(String status) {
    Color color;
    String label;
    switch (status) {
      case 'pending_admin':
        color = AppColors.warning;
        label = 'PENDENTE';
        break;
      case 'admin_paid':
        color = AppColors.success;
        label = 'PAGO';
        break;
      case 'cash_settled':
        color = AppColors.info;
        label = 'CASH';
        break;
      case 'rejected':
        color = AppColors.error;
        label = 'REJEITADO';
        break;
      default:
        color = AppColors.textSecondary;
        label = status.toUpperCase();
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(label,
          style: const TextStyle(
              color: Colors.white,
              fontSize: 11,
              fontWeight: FontWeight.bold)),
    );
  }
}

// ─── Widget OCR status ──────────────────────────────────────────────────────

class _OcrRow extends StatelessWidget {
  const _OcrRow({
    required this.flagged,
    required this.ocrCents,
    required this.typedCents,
    required this.diffCents,
    required this.ocrRanAt,
  });

  final bool flagged;
  final int? ocrCents;
  final int typedCents;
  final int? diffCents;
  final String? ocrRanAt;

  @override
  Widget build(BuildContext context) {
    // OCR ainda não correu
    if (ocrRanAt == null) {
      return Row(children: [
        const Icon(Icons.sync, size: 16, color: AppColors.textSubtle),
        const SizedBox(width: 6),
        const Text('OCR a processar...',
            style: TextStyle(color: AppColors.textSubtle, fontSize: 13)),
      ]);
    }

    // OCR correu mas não conseguiu ler valor
    if (ocrCents == null) {
      return Row(children: [
        const Icon(Icons.help_outline, size: 16, color: AppColors.textSubtle),
        const SizedBox(width: 6),
        const Text('OCR: não conseguiu ler',
            style: TextStyle(color: AppColors.textSubtle, fontSize: 13)),
      ]);
    }

    final ocrEur = (ocrCents! / 100).toStringAsFixed(2);
    final typedEur = (typedCents / 100).toStringAsFixed(2);
    final diffEur = diffCents != null
        ? (diffCents!.abs() / 100).toStringAsFixed(2)
        : null;

    // OCR flagged — diferença > 50 cents
    if (flagged) {
      return Row(children: [
        const Icon(Icons.warning_amber_rounded, size: 16, color: AppColors.error),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            'OCR: €$ocrEur  (digitado: €$typedEur'
            '${diffEur != null ? " — diferença: €$diffEur" : ""})',
            style: const TextStyle(
                color: AppColors.error, fontSize: 13, fontWeight: FontWeight.w600),
          ),
        ),
      ]);
    }

    // OCR OK
    return Row(children: [
      const Icon(Icons.check_circle_outline, size: 16, color: AppColors.success),
      const SizedBox(width: 6),
      Text('OCR: €$ocrEur ✓',
          style: const TextStyle(
              color: AppColors.success, fontSize: 13, fontWeight: FontWeight.w500)),
    ]);
  }
}

/// Valor que o servidor paga ao estafeta ao marcar o talão como pago
/// (admin_mark_receipt_paid / _external, corrigido a 07/12/2026): o reembolso
/// gravado no fecho (num pedido a dinheiro com prémio do check-in é só o custo
/// do prémio) e, se não houver, o talão escrito pelo estafeta.
int valorAPagarTalaoCents(Map<String, dynamic> row) =>
    (row['reimbursement_amount_cents'] as int?) ??
    (row['driver_typed_total_cents'] as int?) ??
    0;
