import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/app_colors.dart';
import '../config/app_spacing.dart';
import '../l10n/tr.dart';

/// M2 (2026-06-12) — "O meu fecho semanal" do parceiro. SÓ LEITURA, PT-PT.
/// Transparência total: o parceiro vê o que a Bora vê, zero ações.
///
/// Duas variantes (estruturas de backend diferentes):
/// - [PartnerWeeklyCloseoutCard] — restaurantes/lojas parceiras, via RPC
///   `partner_my_weekly_closeout(p_restaurant_id)` (current_week calculado
///   ao momento + histórico de partner_weekly_settlements, 8 semanas).
/// - [ProviderWeeklyPayoutCard] — vertical Serviços/Barbearias, via SELECT
///   direto a `appointment_payouts` (RLS own-read; valores em cents).

String _euros(num v) =>
    '€${v.toDouble().abs().toStringAsFixed(2).replaceAll('.', ',')}';

String _fmtDate(String? iso) {
  final d = iso == null ? null : DateTime.tryParse(iso)?.toLocal();
  if (d == null) return '—';
  return '${d.day.toString().padLeft(2, '0')}/'
      '${d.month.toString().padLeft(2, '0')}';
}

double _num(dynamic v) =>
    v is num ? v.toDouble() : double.tryParse(v?.toString() ?? '') ?? 0.0;

/// "€X a receber da Bora" (verde) / "€X a entregar à Bora" (laranja) /
/// "Sem saldo esta semana" (cinza).
(String, Color) _netLabel(String direction, double net) {
  if (direction.startsWith('bora_pays')) {
    return ('{0} a receber da Bora'.trArgs([_euros(net)]), AppColors.primary);
  }
  if (direction.endsWith('_pays_bora')) {
    return ('{0} a entregar à Bora'.trArgs([_euros(net)]), AppColors.accent);
  }
  return ('Sem saldo esta semana'.tr, AppColors.textSecondary);
}

String _statusPt(String? status) => switch (status) {
      'pending' => 'Pendente'.tr,
      'paid' => 'Pago'.tr,
      'received' => 'Recebido'.tr,
      'disputed' => 'Em análise'.tr,
      _ => status ?? '',
    };

// ─── Restaurantes / lojas parceiras ─────────────────────────────────────────

class PartnerWeeklyCloseoutCard extends StatefulWidget {
  const PartnerWeeklyCloseoutCard({super.key, required this.restaurantId});

  final String restaurantId;

  @override
  State<PartnerWeeklyCloseoutCard> createState() =>
      _PartnerWeeklyCloseoutCardState();
}

class _PartnerWeeklyCloseoutCardState extends State<PartnerWeeklyCloseoutCard> {
  late Future<Map<String, dynamic>> _future;
  bool _showHistory = false;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<Map<String, dynamic>> _load() async {
    final res = await Supabase.instance.client.rpc(
      'partner_my_weekly_closeout',
      params: {'p_restaurant_id': widget.restaurantId},
    );
    final mapa = res is Map ? Map<String, dynamic>.from(res) : <String, dynamic>{};
    // [Fecho semanal 2026-09-07] Quem fica a dever tem de ver PARA ONDE pagar.
    // Antes lia-se "a entregar à Bora" sem número nenhum. Best-effort: se
    // falhar, o cartão aparece na mesma (o recibo por email leva o número).
    try {
      final iban = await Supabase.instance.client.rpc('bora_iban_para_cobranca');
      mapa['bora_iban'] = (iban as String?) ?? '';
    } catch (_) {/* sem número; o resto do cartão continua útil */}
    return mapa;
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Map<String, dynamic>>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const SizedBox.shrink();
        }
        if (snap.hasError || snap.data == null || snap.data!.isEmpty) {
          // Falha silenciosa — cartão informativo não pode partir o dashboard.
          return const SizedBox.shrink();
        }
        final data = snap.data!;
        final current = data['current_week'] is Map
            ? Map<String, dynamic>.from(data['current_week'] as Map)
            : <String, dynamic>{};
        final history = data['history'] is List
            ? (data['history'] as List)
                .map((e) => Map<String, dynamic>.from(e as Map))
                .toList()
            : <Map<String, dynamic>>[];

        final orders = _num(current['total_orders']).toInt();
        final gross = _num(current['gross_sales']);
        final net = _num(current['net_balance']);
        final direction = (current['direction'] as String?) ?? 'zero';
        final (netText, netColor) = _netLabel(direction, net);

        return Card(
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(Radii.lg)),
          child: Padding(
            padding: const EdgeInsets.all(Spacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.receipt_long_outlined,
                        size: 18, color: AppColors.primary),
                    SizedBox(width: Spacing.xs),
                    Text('O meu fecho semanal'.tr,
                        style: TextStyle(
                            fontSize: 14, fontWeight: FontWeight.w700)),
                  ],
                ),
                const SizedBox(height: Spacing.xs),
                Text(
                  'Esta semana ({0} → {1}): {2} · {3} brutos'.trArgs([_fmtDate(current['week_start']?.toString()), _fmtDate(current['week_end']?.toString()), orders == 1 ? '1 pedido'.tr : '{0} pedidos'.trArgs([orders]), _euros(gross)]),
                  style: const TextStyle(
                      fontSize: 12, color: AppColors.textSecondary),
                ),
                // Contas claras (20/09/2026): a parte da Bora diz sobre o quê.
                Text(
                  'Parte da Bora {0} sobre {1} de vendas · fica para ti {2}'.trArgs([_euros(_num(current['commission_total'])), _euros(gross), _euros(_num(current['partner_share']))]),
                  style: const TextStyle(
                      fontSize: 12, color: AppColors.textSecondary),
                ),
                // Embalagem da loja (23/11/2026): 100 % da loja, à parte da
                // comissão. O valor vem do acerto (`embalagem_total`).
                if (_num(current['embalagem_total']) > 0)
                  Text(
                    'Embalagem (é da loja): {0}'
                        .trArgs([_euros(_num(current['embalagem_total']))]),
                    key: const Key('fecho_embalagem_da_loja'),
                    style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary),
                  ),
                // nota-90 B18 (06/12/2026): Destaque Bora, linha própria do
                // acerto (`destaque_bora_total`, negativo = a loja paga). Só
                // existe depois da PROPOSTA do acerto aplicada e ligada.
                if (_num(current['destaque_bora_total']) < 0)
                  Text(
                    'Destaque Bora: {0} (descontado)'
                        .trArgs([_euros(-_num(current['destaque_bora_total']))]),
                    key: const Key('fecho_destaque_bora'),
                    style: const TextStyle(
                        fontSize: 12, color: AppColors.textPrimary),
                  ),
                // pagar-na-loja (10/11/2026): o que já recebeste em mão do
                // estafeta na recolha (pedidos da app pagos em dinheiro). Já
                // está descontado do que a Bora te paga.
                if (_num(current['pago_em_mao_na_recolha']) > 0)
                  Text(
                    'Recebido em mão na recolha: {0} (já descontado)'
                        .trArgs([_euros(_num(current['pago_em_mao_na_recolha']))]),
                    key: const Key('fecho_recebido_em_mao'),
                    style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary),
                  ),
                const SizedBox(height: Spacing.xxs),
                Text(netText,
                    style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: netColor)),
                if (direction.endsWith('_pays_bora') &&
                    ((data['bora_iban'] as String?) ?? '').isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: Spacing.xxs),
                    child: Text(
                      'Pague por transferência para o IBAN {0}'.trArgs([data['bora_iban']]),
                      style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textSecondary),
                    ),
                  ),
                Text(
                  'O fecho é feito todas as segundas-feiras.'.tr,
                  style:
                      TextStyle(fontSize: 11, color: AppColors.textSubtle),
                ),
                if (history.isNotEmpty) ...[
                  const SizedBox(height: Spacing.xs),
                  InkWell(
                    onTap: () =>
                        setState(() => _showHistory = !_showHistory),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _showHistory
                              ? 'Esconder semanas anteriores'.tr
                              : 'Ver semanas anteriores ({0})'.trArgs([history.length]),
                          style: const TextStyle(
                              fontSize: 12,
                              color: AppColors.primary,
                              fontWeight: FontWeight.w600),
                        ),
                        Icon(
                          _showHistory
                              ? Icons.expand_less
                              : Icons.expand_more,
                          size: 18,
                          color: AppColors.primary,
                        ),
                      ],
                    ),
                  ),
                  if (_showHistory) ...[
                    const Divider(height: Spacing.lg),
                    ...history.map(_historyLine),
                  ],
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _historyLine(Map<String, dynamic> h) {
    final orders = _num(h['total_orders']).toInt();
    final net = _num(h['net_balance']);
    final direction = (h['direction'] as String?) ?? 'zero';
    final (netText, netColor) = _netLabel(direction, net);
    final status = _statusPt(h['status']?.toString());
    // nota-90 B18: semana fechada com Destaque Bora explica o saldo mais baixo.
    final destaque = _num(h['destaque_bora_total']);
    return Padding(
      padding: const EdgeInsets.only(bottom: Spacing.xs),
      child: Row(
        children: [
          Expanded(
            child: Text(
              'Semana {0} → {1} · {2}'.trArgs([_fmtDate(h['week_start']?.toString()), _fmtDate(h['week_end']?.toString()), orders == 1 ? '1 pedido'.tr : '{0} pedidos'.trArgs([orders])]) +
                  (destaque < 0
                      ? ' · ${'Destaque Bora: {0} (descontado)'.trArgs([_euros(-destaque)])}'
                      : ''),
              style: const TextStyle(
                  fontSize: 11, color: AppColors.textSecondary),
            ),
          ),
          Text(netText,
              style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: netColor)),
          if (status.isNotEmpty) ...[
            const SizedBox(width: Spacing.xs),
            Text('· $status',
                style: const TextStyle(
                    fontSize: 11, color: AppColors.textSubtle)),
          ],
        ],
      ),
    );
  }
}

// ─── Serviços / Barbearias (appointment_payouts, valores em cents) ──────────

class ProviderWeeklyPayoutCard extends StatefulWidget {
  const ProviderWeeklyPayoutCard({super.key, required this.providerId});

  final String providerId;

  @override
  State<ProviderWeeklyPayoutCard> createState() =>
      _ProviderWeeklyPayoutCardState();
}

class _ProviderWeeklyPayoutCardState extends State<ProviderWeeklyPayoutCard> {
  late Future<List<Map<String, dynamic>>> _future;
  bool _showHistory = false;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<List<Map<String, dynamic>>> _load() async {
    final rows = await Supabase.instance.client
        .from('appointment_payouts')
        .select(
            'week_start_at, week_end_at, total_appointments, total_service_revenue_cents, net_payout_cents, direction, status, paid_at')
        .eq('provider_id', widget.providerId)
        .order('week_start_at', ascending: false)
        .limit(8);
    return (rows as List)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const SizedBox.shrink();
        }
        final rows = snap.data ?? const [];
        if (snap.hasError || rows.isEmpty) return const SizedBox.shrink();

        final latest = rows.first;
        final history = rows.skip(1).toList();
        final count = _num(latest['total_appointments']).toInt();
        final revenue = _num(latest['total_service_revenue_cents']) / 100.0;
        final net = _num(latest['net_payout_cents']) / 100.0;
        final direction = (latest['direction'] as String?) ?? 'zero';
        final (netText, netColor) = _netLabel(direction, net);
        final status = _statusPt(latest['status']?.toString());

        return Card(
          margin: const EdgeInsets.fromLTRB(
              Spacing.md, Spacing.sm, Spacing.md, Spacing.xxs),
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(Radii.lg)),
          child: Padding(
            padding: const EdgeInsets.all(Spacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.receipt_long_outlined,
                        size: 18, color: AppColors.primary),
                    SizedBox(width: Spacing.xs),
                    Text('O meu fecho semanal'.tr,
                        style: TextStyle(
                            fontSize: 14, fontWeight: FontWeight.w700)),
                  ],
                ),
                const SizedBox(height: Spacing.xs),
                Text(
                  'Último fecho ({0} → {1}): {2} · {3} em serviços'.trArgs([_fmtDate(latest['week_start_at']?.toString()), _fmtDate(latest['week_end_at']?.toString()), count == 1 ? '1 marcação'.tr : '{0} marcações'.trArgs([count]), _euros(revenue)]),
                  style: const TextStyle(
                      fontSize: 12, color: AppColors.textSecondary),
                ),
                const SizedBox(height: Spacing.xxs),
                Row(
                  children: [
                    Expanded(
                      child: Text(netText,
                          style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              color: netColor)),
                    ),
                    if (status.isNotEmpty)
                      Text(status,
                          style: const TextStyle(
                              fontSize: 11, color: AppColors.textSubtle)),
                  ],
                ),
                Text(
                  'O fecho é feito todas as segundas-feiras.'.tr,
                  style:
                      TextStyle(fontSize: 11, color: AppColors.textSubtle),
                ),
                if (history.isNotEmpty) ...[
                  const SizedBox(height: Spacing.xs),
                  InkWell(
                    onTap: () =>
                        setState(() => _showHistory = !_showHistory),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _showHistory
                              ? 'Esconder semanas anteriores'.tr
                              : 'Ver semanas anteriores ({0})'.trArgs([history.length]),
                          style: const TextStyle(
                              fontSize: 12,
                              color: AppColors.primary,
                              fontWeight: FontWeight.w600),
                        ),
                        Icon(
                          _showHistory
                              ? Icons.expand_less
                              : Icons.expand_more,
                          size: 18,
                          color: AppColors.primary,
                        ),
                      ],
                    ),
                  ),
                  if (_showHistory) ...[
                    const Divider(height: Spacing.lg),
                    ...history.map(_historyLine),
                  ],
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _historyLine(Map<String, dynamic> h) {
    final count = _num(h['total_appointments']).toInt();
    final net = _num(h['net_payout_cents']) / 100.0;
    final direction = (h['direction'] as String?) ?? 'zero';
    final (netText, netColor) = _netLabel(direction, net);
    final status = _statusPt(h['status']?.toString());
    return Padding(
      padding: const EdgeInsets.only(bottom: Spacing.xs),
      child: Row(
        children: [
          Expanded(
            child: Text(
              'Semana {0} → {1} · {2}'.trArgs([_fmtDate(h['week_start_at']?.toString()), _fmtDate(h['week_end_at']?.toString()), count == 1 ? '1 marcação'.tr : '{0} marcações'.trArgs([count])]),
              style: const TextStyle(
                  fontSize: 11, color: AppColors.textSecondary),
            ),
          ),
          Text(netText,
              style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: netColor)),
          if (status.isNotEmpty) ...[
            const SizedBox(width: Spacing.xs),
            Text('· $status',
                style: const TextStyle(
                    fontSize: 11, color: AppColors.textSubtle)),
          ],
        ],
      ),
    );
  }
}
