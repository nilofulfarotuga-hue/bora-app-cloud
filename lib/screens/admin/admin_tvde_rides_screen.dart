import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/app_colors.dart';
import '../../config/app_spacing.dart';
import '../../config/bora_tema.dart';
import '../../services/admin_export_service.dart';
import '../../widgets/admin/confirmar_dinheiro.dart';
import '../../widgets/bora/bora_screen_app_bar.dart';
import 'admin_tvde_cancellations_screen.dart'
    show cobradoDaCompensacao, eurosBr;
import 'admin_tvde_dest_change_dialog.dart';
import '../../utils/hora_lisboa_ext.dart';
import '../../widgets/tvde/filtro_tipo_tvde.dart';
import 'admin_bora_motorista_fechado_screen.dart'
    show AvisoBotaoBoraMotoristaFechado, lerBoraMotoristaAberto;
import 'admin_tvde_acertos_tipo_tab.dart';

/// Bora Motorista (TVDE) — Corridas: ao vivo + histórico + financeiro.
///
/// • Ao Vivo: corridas em curso (atualiza sozinho a cada 15s). Posição do
///   motorista vem de `driver_locations` (mesmo live-ops do delivery).
/// • Histórico: corridas terminadas/canceladas com financeiro por corrida
///   (tarifa total · parte do motorista · parte do Bora · cancelamento) e
///   exportação CSV (reaproveita AdminExportService).
///
/// Lê `admin_tvde_rides_list(scope, limite)` (RPC admin read-only, aditivo).
/// Idioma: PT-BR.
///
/// 17/10/2026 (cancelamento tardio): parte da taxa de cancelamento passa a ir
/// para o motorista (compensação). O resumo financeiro tira-a à Bora e põe-a
/// no motorista (`admin_tvde_cancel_comps`, tolerante a falha), o cartão diz
/// quanto foi para cada um, e uma corrida cobrada por inteiro deixa de
/// aparecer como "POR DEVOLVER" com 0 € e um botão de reembolso.
class AdminTvdeRidesScreen extends StatefulWidget {
  const AdminTvdeRidesScreen({super.key});

  @override
  State<AdminTvdeRidesScreen> createState() => _AdminTvdeRidesScreenState();
}

class _AdminTvdeRidesScreenState extends State<AdminTvdeRidesScreen> {
  @override
  Widget build(BuildContext context) {
    // [25/09] Terceiro separador: "Por devolver". Depois do caso da Izilda — 8 EUR pagos
    // por MB Way que ninguem devolveu — tem de haver UM sitio onde o dinheiro esquecido
    // aparece sozinho, sem ninguem se lembrar de ir la ver.
    // [21/10 · A1] Quarto separador: o acerto da semana partido por tipo
    // (passageiros / encomendas), só leitura.
    return const DefaultTabController(
      length: 4,
      child: Scaffold(
        backgroundColor: AppColors.background,
        appBar: BoraScreenAppBar(title: 'Corridas — Bora Motorista'),
        body: Column(
          children: [
            Material(
              color: Colors.white,
              child: TabBar(
                labelColor: AppColors.primary,
                unselectedLabelColor: AppColors.textSecondary,
                indicatorColor: AppColors.primary,
                isScrollable: true,
                tabs: [
                  Tab(text: 'Ao Vivo'),
                  Tab(text: 'Histórico'),
                  Tab(text: 'Por devolver'),
                  Tab(text: 'Acertos por tipo'),
                ],
              ),
            ),
            Expanded(
              child: TabBarView(
                children: [
                  _RidesList(scope: 'live'),
                  _RidesList(scope: 'history'),
                  _RidesList(scope: 'sem_reembolso'),
                  AdminTvdeAcertosTipoTab(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RidesList extends StatefulWidget {
  const _RidesList({required this.scope});
  final String scope; // live | history

  @override
  State<_RidesList> createState() => _RidesListState();
}

class _RidesListState extends State<_RidesList>
    with AutomaticKeepAliveClientMixin {
  List<Map<String, dynamic>> _rows = const [];
  bool _loading = true;
  String? _error;
  Timer? _timer;

  /// [17/10] Compensações ao motorista por id da corrida (vazio se falhar).
  Map<String, Map<String, dynamic>> _comps = const {};

  /// [21/10 · A1] Filtro Passageiros/Encomendas (todos por omissão).
  String _tipo = 'todos';
  List<Map<String, dynamic>> get _visiveis => filtrarPorTipoTvde(_rows, _tipo);

  bool get _isLive => widget.scope == 'live';

  /// app-15-11 (S5): interruptor do Bora Motorista (`null` = a ler), lido
  /// como no ecrã do interruptor. Só o "Ao Vivo" tem botões de ação.
  bool? _bmAberto;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _load();
    if (_isLive) {
      _timer = Timer.periodic(const Duration(seconds: 15), (_) => _load());
      lerBoraMotoristaAberto().then((v) {
        if (mounted) setState(() => _bmAberto = v);
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final res = await Supabase.instance.client.rpc(
        // v2: a mesma lista de sempre, mais o estado do reembolso por corrida. A v1 fica
        // intacta por baixo — se esta falhar, nao leva a outra atras.
        'admin_tvde_rides_list_v2',
        params: {'p_scope': widget.scope, 'p_limit': _isLive ? 200 : 500},
      );
      final list = (res as List?) ?? const [];
      // [17/10] Compensações: só fora do "ao vivo" e sem nunca estragar a lista.
      var comps = _comps;
      if (!_isLive) {
        try {
          final c = await Supabase.instance.client
              .rpc('admin_tvde_cancel_comps', params: {'p_limit': 500});
          comps = {
            for (final m in ((c as List?) ?? const []).whereType<Map>())
              if (m['ride_id'] != null)
                m['ride_id'].toString(): Map<String, dynamic>.from(m),
          };
        } catch (e) {
          debugPrint('admin_tvde_cancel_comps falhou: $e');
        }
      }
      if (!mounted) return;
      setState(() {
        _rows = list
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        _comps = comps;
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  // ── Financeiro agregado (apenas histórico) ──
  ({int fare, int driver, int bora, int cancelled, int finished}) _totals() =>
      totaisDaLista(_visiveis, _comps);

  Future<void> _exportCsv() async {
    if (_visiveis.isEmpty) {
      _toast('Nada para exportar.', AppColors.warning);
      return;
    }
    final headers = [
      'ID',
      'Estado',
      'Criada',
      'Origem',
      'Destino',
      'Distância (km)',
      'Tarifa (€)',
      'Motorista (€)',
      'Bora (€)',
      'Taxa cancelamento (€)',
      'Motivo cancelamento',
      'Cliente',
      'Motorista',
      'Tipo',
    ];
    final rows = _visiveis.map((r) {
      return <dynamic>[
        r['id'],
        _statusLabel(r['status'] as String?),
        _fmtDateTime(r['created_at']),
        r['origin_label'] ?? '',
        r['dest_label'] ?? '',
        r['final_distance_km'] ?? r['est_distance_km'] ?? '',
        _eurRaw(r['final_fare_cents'] ?? r['est_fare_cents']),
        _eurRaw(r['driver_earn_cents']),
        _eurRaw(r['bora_cut_cents']),
        _eurRaw(r['cancel_fee_cents']),
        r['cancel_reason'] ?? '',
        r['client_name'] ?? '',
        r['driver_name'] ?? '',
        rotuloTipoTvde(tipoDaLinhaTvde(r)),
      ];
    }).toList();
    final stamp = DateTime.now().toIso8601String().substring(0, 10);
    await AdminExportService.instance.exportCsv(
      filename: 'bora_motorista_corridas_$stamp.csv',
      headers: headers,
      rows: rows,
      subject: 'Bora Motorista — Histórico de corridas ($stamp)',
    );
  }

  void _toast(String msg, Color color) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), backgroundColor: color),
    );
  }

  /// [Sobreposição 14/09 · Bloco D · item 13] Reatribuir corrida viva a outro
  /// motorista pela RPC `admin_tvde_reassign_ride`: livre → recebe direto;
  /// ocupado → entra na fila dele. É o que hoje (14/09, 15:26) teve de ser
  /// feito à mão por SQL.
  Future<void> _reassign(Map<String, dynamic> ride) async {
    final res = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _ReassignDialog(ride: ride),
    );
    if (!mounted || res == null) return;
    final queued = res['queued'] == true;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(queued
          ? 'Corrida colocada na fila do motorista (entra quando ele terminar a atual).'
          : 'Corrida atribuída diretamente ao motorista.'),
    ));
    await _load();
  }

  /// [Oferta sobreposta 20/09 · Bloco 5] "Forçar nova roda": a corrida ainda
  /// à procura (`solicitada`) volta ao início da roda — a oferta em curso, os
  /// motoristas já tentados e a pausa são limpos e o despacho de sempre
  /// (`tvde_offer_to_next`, intacto) escolhe a quem tocar. Serve quando a
  /// oferta ficou presa num motorista que não vai responder.
  Future<void> _forcarNovaRoda(Map<String, dynamic> ride) async {
    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Forçar nova roda?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'A oferta que está a tocar agora é cancelada, a lista de '
              'motoristas já tentados é limpa e o despacho (a "roda") '
              'recomeça do início, pelo motorista mais perto. Ninguém é '
              'atribuído à força — cada um continua a poder aceitar ou '
              'recusar.',
              style: TextStyle(fontSize: 13.5),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: ctrl,
              decoration: const InputDecoration(
                labelText: 'Motivo (fica no registro de auditoria)',
                hintText: 'ex.: oferta presa num motorista sem resposta',
              ),
              maxLines: 2,
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancelar')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Forçar nova roda')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      final res = await Supabase.instance.client
          .rpc('admin_tvde_force_redispatch', params: {
        'p_ride_id': ride['id']?.toString(),
        'p_motivo': ctrl.text.trim().isEmpty ? null : ctrl.text.trim(),
      });
      final m = res is Map ? Map<String, dynamic>.from(res) : const {};
      if (!mounted) return;
      _toast(
        m['offered'] == true
            ? 'Nova roda iniciada — já está a tocar a outro motorista.'
            : 'Nova roda iniciada, mas não há motorista disponível agora. '
                'O despacho continua a tentar sozinho.',
        m['offered'] == true ? AppColors.success : context.tema.nota,
      );
    } catch (e) {
      if (!mounted) return;
      final txt = '$e';
      _toast(
        txt.contains('ride_not_redispatchable')
            ? 'Esta corrida já não está à procura de motorista.'
            : 'Não consegui forçar a nova roda: $txt',
        AppColors.error,
      );
    }
    await _load();
  }

  /// Reembolsar agora, a mao, pelo painel.
  ///
  /// [25/09] Existe por causa do caso da Izilda: 8 EUR pagos por MB Way numa corrida
  /// cancelada que ninguem devolveu. O automatico passa a tratar disto sozinho, mas tem de
  /// haver forma de resolver um caso a mao sem abrir a Stripe. Usa a MESMA porta do
  /// automatico, por isso herda a protecao contra devolver duas vezes: quem decide quanto
  /// falta devolver e a Stripe, nao este ecra.
  Future<void> _reembolsar(Map<String, dynamic> r) async {
    final devolvido = (r['reembolso_cents'] as num?)?.toInt();
    final jaTratado = const ['devolvido', 'parcial', 'so_taxa']
        .contains(r['reembolso_estado']?.toString());
    final controlo = TextEditingController();
    final total = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Reembolsar esta corrida?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(jaTratado
                ? 'Esta corrida ja aparece como ${r['reembolso_estado']}'
                    '${devolvido != null ? ' (EUR ${(devolvido / 100).toStringAsFixed(2)})' : ''}. '
                    'A Stripe nao devolve duas vezes: se ja foi tudo, nao sai nada.'
                : 'Devolve o que foi pago menos a taxa de cancelamento, se houver.'),
            const SizedBox(height: 12),
            TextField(
              controller: controlo,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Valor parcial em euros (vazio = total)',
                hintText: 'ex.: 4,50',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Nao')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controlo.text.trim()),
            child: const Text('Reembolsar'),
          ),
        ],
      ),
    );
    if (total == null || !mounted) return;

    int? cents;
    if (total.isNotEmpty) {
      final v = double.tryParse(total.replaceAll(',', '.'));
      if (v == null || v <= 0) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Valor invalido. Use por exemplo 4,50.')));
        return;
      }
      cents = (v * 100).round();
    }
    final pago = (r['final_fare_cents'] ?? r['est_fare_cents']) as num?;
    final cliente = (r['client_name'] as String?)?.trim();
    final confirmado = await confirmarDinheiro(
      context,
      titulo: 'Confirmar reembolso',
      nome: (cliente == null || cliente.isEmpty) ? 'Cliente sem nome' : cliente,
      valor: cents != null
          ? 'EUR ${(cents / 100).toStringAsFixed(2)}'
          : 'Total (até EUR ${((pago ?? 0) / 100).toStringAsFixed(2)})',
      detalhe: '${r['origin_label'] ?? '?'} → ${r['dest_label'] ?? '?'}',
      botao: 'Reembolsar',
    );
    if (!confirmado || !mounted) return;
    try {
      await Supabase.instance.client.rpc('admin_tvde_refund_ride', params: {
        'p_ride_id': r['id'],
        'p_valor_cents': cents,
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Reembolso pedido. Atualize daqui a alguns segundos para ver o estado.')));
      await _load();
    } catch (e) {
      if (!mounted) return;
      _toast('Nao consegui pedir o reembolso: $e', AppColors.error);
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return ListView(
        padding: const EdgeInsets.all(24),
        children: [
          const SizedBox(height: 60),
          const Icon(Icons.error_outline, size: 44, color: AppColors.error),
          const SizedBox(height: 12),
          Text('Erro:\n$_error', textAlign: TextAlign.center),
          const SizedBox(height: 16),
          Center(
            child: FilledButton.icon(
              onPressed: _load,
              icon: const Icon(Icons.refresh),
              label: const Text('Tentar de novo'),
            ),
          ),
        ],
      );
    }

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          if (_isLive)
            _LiveHeader(count: _rows.length, onRefresh: _load)
          else
            _FinanceHeader(totals: _totals(), onExport: _exportCsv),
          const SizedBox(height: 8),
          FiltroTipoTvde(
              linhas: _rows,
              valor: _tipo,
              onChanged: (v) => setState(() => _tipo = v)),
          const SizedBox(height: 8),
          if (_visiveis.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 80),
              child: Center(
                child: Text('Nenhuma corrida aqui.',
                    style: TextStyle(color: AppColors.textSecondary)),
              ),
            )
          else
            ..._visiveis.map((r) => _RideCard(
                  data: r,
                  live: _isLive,
                  // [Sobreposição 14/09 · Bloco D] quem está em fila atrás de
                  // quê, e o botão de reatribuir.
                  byId: {for (final x in _rows) x['id']?.toString() ?? '': x},
                  onReassign: _isLive ? () => _reassign(r) : null,
                  onForceRedispatch:
                      _isLive ? () => _forcarNovaRoda(r) : null,
                  onRefund: () => _reembolsar(r),
                  comp: _comps[r['id']?.toString()],
                  bmAberto: _bmAberto,
                )),
        ],
      ),
    );
  }
}

class _LiveHeader extends StatelessWidget {
  const _LiveHeader({required this.count, required this.onRefresh});
  final int count;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 0,
      color: AppColors.primary.withValues(alpha: 0.08),
      shape:
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.lg)),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            const Icon(Icons.bolt, color: AppColors.primary),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                '$count corrida(s) em curso · atualiza a cada 15s',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            IconButton(
              icon: const Icon(Icons.refresh, color: AppColors.primary),
              onPressed: onRefresh,
              tooltip: 'Atualizar agora',
            ),
          ],
        ),
      ),
    );
  }
}

class _FinanceHeader extends StatelessWidget {
  const _FinanceHeader({required this.totals, required this.onExport});
  final ({int fare, int driver, int bora, int cancelled, int finished}) totals;
  final Future<void> Function() onExport;

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 2,
      shape:
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.lg)),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text('Financeiro (corridas listadas)',
                      style: TextStyle(fontWeight: FontWeight.w700)),
                ),
                OutlinedButton.icon(
                  onPressed: onExport,
                  icon: const Icon(Icons.download, size: 18),
                  label: const Text('CSV'),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              children: [
                _stat('Concluídas', '${totals.finished}', AppColors.primary),
                _stat('Tarifa total', _eur(totals.fare), AppColors.textPrimary),
                _stat('Parte motorista', _eur(totals.driver), Colors.blue),
                _stat('Parte Bora', _eur(totals.bora), AppColors.primary),
                _stat('Canceladas', '${totals.cancelled}', AppColors.error),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _stat(String label, String value, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label,
              style: const TextStyle(
                  fontSize: 11, color: AppColors.textSecondary)),
          const SizedBox(height: 2),
          Text(value,
              style: TextStyle(
                  fontSize: 15, fontWeight: FontWeight.w700, color: color)),
        ],
      ),
    );
  }
}

class _RideCard extends StatelessWidget {
  const _RideCard({
    required this.data,
    required this.live,
    this.onRefund,
    this.byId = const {},
    this.onReassign,
    this.onForceRedispatch,
    this.comp,
    this.bmAberto,
  });
  final Map<String, dynamic> data;
  final bool live;

  /// app-15-11 (S5): interruptor do Bora Motorista (`null` = a ler). Só com
  /// `true` os botões Reatribuir e Forçar nova roda funcionam; com `false`
  /// ficam travados e aparece a frase por baixo.
  final bool? bmAberto;

  /// [17/10] Compensação ao motorista desta corrida (cancelamento tardio).
  final Map<String, dynamic>? comp;

  /// Pedido de reembolso a mao (so aparece quando ha dinheiro online por devolver).
  final VoidCallback? onRefund;

  /// Linhas carregadas, por id — para escrever "atrás de quê" com nome e rota.
  final Map<String, Map<String, dynamic>> byId;
  final VoidCallback? onReassign;

  /// [20/09] Só faz sentido em `solicitada` (ainda à procura).
  final VoidCallback? onForceRedispatch;

  static const _reassignable = {
    'solicitada',
    'sem_motorista',
    'motorista_atribuido',
    'motorista_a_caminho',
    'motorista_chegou',
  };

  String _resumo(String? id) {
    if (id == null || id.isEmpty) return '—';
    final r = byId[id];
    if (r == null) return id.substring(0, 8);
    final cliente = (r['client_name'] as String?)?.trim();
    return '${(cliente == null || cliente.isEmpty) ? 'cliente' : cliente} · '
        '${r['origin_label'] ?? '?'} → ${r['dest_label'] ?? '?'}';
  }

  @override
  Widget build(BuildContext context) {
    final status = data['status'] as String?;
    final client = (data['client_name'] as String?)?.trim();
    final clientPhone = (data['client_phone'] as String?)?.trim();
    final driver = (data['driver_name'] as String?)?.trim();
    final fareCents =
        (data['final_fare_cents'] ?? data['est_fare_cents']) as num?;
    final driverCents = (data['driver_earn_cents'] as num?)?.toInt();
    final boraCents = (data['bora_cut_cents'] as num?)?.toInt();
    final cancelReason = (data['cancel_reason'] as String?)?.trim();
    final cancelFee = (data['cancel_fee_cents'] as num?)?.toInt() ?? 0;
    // [17/10] Corrida cobrada por inteiro (cancelamento tardio): nada a
    // devolver — nem "POR DEVOLVER" com 0 €, nem botão de reembolso.
    final estadoReembolso = cobradaPorInteiro(data)
        ? _kCobradaPorInteiro
        : data['reembolso_estado']?.toString();
    final usedSubscriptionRide = data['used_subscription_ride'] == true;
    final locUpdated = data['driver_loc_updated_at'];
    // Back-to-back: corrida aceita em fila enquanto o motorista termina outra.
    final isQueued = data['is_queued'] == true;
    final behindId = data['queued_behind_ride_id']?.toString();
    final nextId = data['queue_next_ride_id']?.toString();
    // [Oferta sobreposta 20/09 · Bloco 5] oferta EM VOO: a quem está a tocar
    // agora e quanto falta para expirar (vem da RPC, calculado no servidor).
    final offerName = (data['offer_driver_name'] as String?)?.trim();
    final offerSecs = (data['offer_seconds_left'] as num?)?.toInt();
    final triedCount = (data['tried_count'] as num?)?.toInt() ?? 0;
    final noDriverSince = data['no_driver_since'];
    // [Oferta na hora · 23/09] atraso do pedido até à 1.ª oferta (e da oferta
    // ao push). Corrida real 1e13a6ea: 33 s + 8 s, o cliente cancelou aos 37.
    final offerDelay = (data['offer_delay_s'] as num?)?.toInt();
    final pushDelay = (data['push_delay_s'] as num?)?.toInt();
    final procurando = live && status == 'solicitada';
    // Paradas adicionais (CAMPO-02). Lê direto do mapa da RPC; se a RPC ainda
    // não trouxer estas colunas, ficam 0 e o bloco não aparece (sem crash).
    final extraStopsCount = (data['extra_stops_count'] as num?)?.toInt() ?? 0;
    final extraStopsFee = (data['extra_stops_fee_cents'] as num?)?.toInt() ?? 0;
    final extraStopsDriver =
        (data['extra_stops_driver_cents'] as num?)?.toInt() ?? 0;

    return Card(
      elevation: 2,
      margin: const EdgeInsets.only(bottom: 10),
      shape:
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.lg)),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                _RideStatusChip(status: status),
                // [21/10 · A1] Encomenda no motor do Bora Motorista.
                if (tipoDaLinhaTvde(data) == 'encomendas') ...[
                  const SizedBox(width: 6),
                  EtiquetaEncomendaTvde(linha: data),
                ],
                // 04/10: o cliente partilhou a viagem em tempo real (link).
                if (data['partilhada'] == true) ...[
                  const SizedBox(width: 6),
                  const Tooltip(
                    message: 'Cliente partilhou a viagem em tempo real',
                    child: Icon(Icons.ios_share,
                        size: 16, color: AppColors.textSecondary),
                  ),
                ],
                if (isQueued && live) ...[
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: context.tema.nota.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text('Em fila (back-to-back)',
                        style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: context.tema.nota)),
                  ),
                ],
                const Spacer(),
                if (usedSubscriptionRide) ...[
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: const Text('Coberta pelo plano',
                        style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: AppColors.primary)),
                  ),
                  const SizedBox(width: 6),
                ],
                Text(
                  fareCents == null
                      ? '—'
                      : _eur(fareCents.toInt()),
                  style: const TextStyle(
                      fontWeight: FontWeight.w700, fontSize: 16),
                ),
              ],
            ),
            const SizedBox(height: 8),
            _route(context, data['origin_label'] as String?,
                data['dest_label'] as String?),
            const SizedBox(height: 8),
            _kv(Icons.person_outline, 'Cliente',
                (client != null && client.isNotEmpty) ? client : '—',
                extra: clientPhone),
            _kv(Icons.local_taxi, 'Motorista',
                (driver != null && driver.isNotEmpty)
                    ? driver
                    : (live ? 'À procura de motorista…' : '—')),
            if (offerDelay != null)
              _AtrasoOferta(
                ofertaS: offerDelay,
                pushS: pushDelay,
                // Cartão/MB Way: o despacho só arranca com o pagamento pago —
                // o atraso inclui o tempo do cliente na app do banco.
                incluiPagamento: data['payment_method'] == 'card' ||
                    data['payment_method'] == 'mbway',
              ),
            if (live && locUpdated != null)
              _kv(Icons.my_location, 'Posição',
                  'atualizada ${_fmtDateTime(locUpdated)} (via driver_locations)'),
            // [Oferta sobreposta 20/09 · Bloco 5] quem está a receber a oferta
            // neste momento, com o tempo que falta — e, quando ninguém está a
            // receber, porquê (quantos já tentados, desde quando está em pausa).
            if (procurando && offerName != null && offerName.isNotEmpty)
              _kv(
                Icons.notifications_active,
                'Oferta a tocar a',
                offerName,
                extra: offerSecs == null
                    ? null
                    : 'expira em ${offerSecs}s'
                        '${triedCount > 0 ? ' · $triedCount já tentado(s)' : ''}',
              ),
            if (procurando && (offerName == null || offerName.isEmpty))
              _kv(
                Icons.notifications_off_outlined,
                'Oferta',
                'ninguém a receber agora',
                extra: [
                  if (triedCount > 0) '$triedCount já tentado(s)',
                  if (noDriverSince != null)
                    'sem motorista desde ${_fmtDateTime(noDriverSince)}',
                ].join(' · '),
              ),
            // [Sobreposição 14/09 · item 12] fila: atrás de quê / leva atrás.
            if (live && isQueued)
              _kv(Icons.queue, 'Em fila atrás de', _resumo(behindId)),
            if (live && nextId != null && nextId.isNotEmpty)
              _kv(Icons.playlist_add_check, 'Leva atrás (fila)', _resumo(nextId)),
            // [25/09] ESTADO DO REEMBOLSO. So aparece quando ha dinheiro online em jogo.
            // Nasceu do caso da Izilda: 8 EUR pagos por MB Way numa corrida cancelada que
            // ninguem devolveu, e nada no painel dizia que faltava devolver.
            // [17/10] Cancelamento tardio: quanto foi para o motorista e
            // quanto fica para a Bora (a taxa já não é toda da Bora).
            if (comp != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.euro, size: 15, color: AppColors.primary),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(linhaDaCompensacao(comp!, corrida: data),
                          style: const TextStyle(
                              fontSize: 12.5, fontWeight: FontWeight.w600)),
                    ),
                  ],
                ),
              ),
            if (estadoReembolso != null) ...[
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(
                  children: [
                    Icon(
                      estadoReembolso == 'pendente'
                          ? Icons.error_outline
                          : estadoReembolso == 'falhou'
                              ? Icons.report_gmailerrorred
                              : Icons.assignment_turned_in_outlined,
                      size: 16,
                      color: estadoReembolso == 'pendente' ||
                              estadoReembolso == 'falhou'
                          ? AppColors.error
                          : AppColors.success,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        {
                              'devolvido': 'Reembolso: devolvido',
                              'parcial': 'Reembolso: parcial (ficou a taxa)',
                              'so_taxa': 'Reembolso: ficou so a taxa',
                              'falhou': 'Reembolso: FALHOU — resolver na Stripe',
                              'pendente': 'Reembolso: POR DEVOLVER',
                              // [17/10] cancelamento tardio: ficou tudo retido.
                              _kCobradaPorInteiro:
                                  'Reembolso: nada a devolver (corrida cobrada por inteiro)',
                            }[estadoReembolso] ??
                            'Reembolso: $estadoReembolso',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: estadoReembolso == 'pendente' ||
                                  estadoReembolso == 'falhou'
                              ? FontWeight.w700
                              : FontWeight.w500,
                          color: estadoReembolso == 'pendente' ||
                                  estadoReembolso == 'falhou'
                              ? AppColors.error
                              : AppColors.textSecondary,
                        ),
                      ),
                    ),
                    if (estadoReembolso != _kCobradaPorInteiro &&
                        (data['reembolso_cents'] as num?) != null)
                      Text(
                        'EUR ${(((data['reembolso_cents'] as num).toInt()) / 100).toStringAsFixed(2)}',
                        style: const TextStyle(
                            fontSize: 13, fontWeight: FontWeight.w700),
                      ),
                  ],
                ),
              ),
              if (onRefund != null && estadoReembolso != _kCobradaPorInteiro)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: OutlinedButton.icon(
                      onPressed: onRefund,
                      icon: const Icon(Icons.undo, size: 16),
                      label: const Text('Reembolsar agora'),
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        foregroundColor:
                            estadoReembolso == 'pendente' ||
                                    estadoReembolso == 'falhou'
                                ? AppColors.error
                                : AppColors.textSecondary,
                      ),
                    ),
                  ),
                ),
            ],
            if (live && onReassign != null && _reassignable.contains(status))
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    OutlinedButton.icon(
                      onPressed: bmAberto == true ? onReassign : null,
                      icon: const Icon(Icons.swap_horiz, size: 16),
                      label: const Text('Reatribuir corrida'),
                      style: OutlinedButton.styleFrom(
                          visualDensity: VisualDensity.compact),
                    ),
                    // [20/09] Só enquanto ainda está à procura: recomeça a
                    // roda do despacho (não atribui ninguém à força).
                    if (procurando && onForceRedispatch != null)
                      OutlinedButton.icon(
                        onPressed:
                            bmAberto == true ? onForceRedispatch : null,
                        icon: const Icon(Icons.replay, size: 16),
                        label: const Text('Forçar nova roda'),
                        style: OutlinedButton.styleFrom(
                            visualDensity: VisualDensity.compact),
                      ),
                    if (bmAberto == false)
                      const AvisoBotaoBoraMotoristaFechado(),
                  ],
                ),
              ),
            if (extraStopsCount > 0)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: _StopsSummary(
                  count: extraStopsCount,
                  feeCents: extraStopsFee,
                  driverCents: extraStopsDriver,
                  rideId: data['id']?.toString(),
                ),
              ),
            // [Mudar destino 30/09] histórico + mudança na corrida de balcão.
            if (data['id'] != null)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => AdminTvdeDestChangeDialog.open(
                      context, data['id'].toString()),
                  icon: const Icon(Icons.edit_location_alt_outlined, size: 16),
                  label: const Text('Destino / mudanças'),
                  style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                ),
              ),
            if (!live && status == 'finalizada') ...[
              const Divider(height: 18),
              Row(
                children: [
                  Expanded(
                    child: _money('Motorista', driverCents, Colors.blue),
                  ),
                  Expanded(
                    child: _money('Bora', boraCents, AppColors.primary),
                  ),
                ],
              ),
            ],
            if (cancelReason != null && cancelReason.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  'Cancelamento: ${_cancelReasonLabel(cancelReason)}'
                  '${cancelFee > 0 ? ' · taxa ${_eur(cancelFee)}' : ''}',
                  style: const TextStyle(
                      fontSize: 12, color: AppColors.error),
                ),
              ),
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(_fmtDateTime(data['created_at']),
                  style: const TextStyle(
                      fontSize: 11, color: AppColors.textSubtle)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _route(BuildContext context, String? origin, String? dest) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(children: [
          const Icon(Icons.trip_origin, size: 14, color: AppColors.primary),
          const SizedBox(width: 6),
          Expanded(
              child: Text(origin ?? '—',
                  style: const TextStyle(fontSize: 13),
                  overflow: TextOverflow.ellipsis)),
        ]),
        Row(children: [
          Icon(Icons.place, size: 14, color: context.tema.nota),
          const SizedBox(width: 6),
          Expanded(
              child: Text(dest ?? '—',
                  style: const TextStyle(fontSize: 13),
                  overflow: TextOverflow.ellipsis)),
        ]),
      ],
    );
  }

  Widget _kv(IconData icon, String key, String value, {String? extra}) {
    return Padding(
      padding: const EdgeInsets.only(top: 3),
      child: Row(
        children: [
          Icon(icon, size: 14, color: AppColors.textSubtle),
          const SizedBox(width: 6),
          Text('$key: ',
              style:
                  const TextStyle(fontSize: 12.5, color: AppColors.textSubtle)),
          Expanded(
            child: Text(
              extra != null && extra.isNotEmpty ? '$value · $extra' : value,
              style: const TextStyle(fontSize: 12.5),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }

  Widget _money(String label, int? cents, Color color) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label,
            style:
                const TextStyle(fontSize: 11, color: AppColors.textSecondary)),
        Text(_eur(cents ?? 0),
            style: TextStyle(
                fontWeight: FontWeight.w700, fontSize: 15, color: color)),
      ],
    );
  }
}

/// [Sobreposição 14/09 · Bloco D · item 13] Escolher o motorista para uma
/// corrida viva. Lista `admin_tvde_drivers_list` e diz, por motorista, se está
/// livre (recebe direto) ou ocupado (a corrida entra na fila dele). Chama
/// `admin_tvde_reassign_ride` (aceita drivers.id ou user_id; grava user_id).
class _ReassignDialog extends StatefulWidget {
  const _ReassignDialog({required this.ride});
  final Map<String, dynamic> ride;

  @override
  State<_ReassignDialog> createState() => _ReassignDialogState();
}

class _ReassignDialogState extends State<_ReassignDialog> {
  List<Map<String, dynamic>> _drivers = const [];
  bool _loading = true;
  bool _sending = false;
  String? _error;
  String? _selectedUserId;
  final _motivo = TextEditingController();

  @override
  void initState() {
    super.initState();
    _loadDrivers();
  }

  @override
  void dispose() {
    _motivo.dispose();
    super.dispose();
  }

  Future<void> _loadDrivers() async {
    try {
      final res =
          await Supabase.instance.client.rpc('admin_tvde_drivers_list');
      final list = ((res as List?) ?? const [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .where((d) =>
              d['approval_status'] == 'approved' &&
              d['is_banned'] != true &&
              d['user_id'] != null &&
              d['user_id'] != widget.ride['driver_id'])
          .toList()
        ..sort((a, b) {
          // online e livres primeiro, depois online ocupados, depois offline
          int peso(Map<String, dynamic> d) {
            final online = d['is_online'] == true;
            final ativas = (d['active_rides'] as num?)?.toInt() ?? 0;
            if (!online) return 2;
            return ativas == 0 ? 0 : 1;
          }
          final c = peso(a).compareTo(peso(b));
          return c != 0
              ? c
              : (a['name'] as String? ?? '').compareTo(b['name'] as String? ?? '');
        });
      if (!mounted) return;
      setState(() {
        _drivers = list;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  String _estado(Map<String, dynamic> d) {
    final online = d['is_online'] == true;
    final ativas = (d['active_rides'] as num?)?.toInt() ?? 0;
    final fila = (d['queued_rides'] as num?)?.toInt() ?? 0;
    final entrega = d['has_active_delivery'] == true;
    if (!online) return 'Offline — vai receber na mesma, mas pode não ver';
    if (ativas == 0 && !entrega) return 'Livre — recebe a corrida direto';
    final partes = <String>[
      if (ativas > 0) '$ativas corrida${ativas == 1 ? '' : 's'} em curso',
      if (fila > 0) '$fila em fila',
      if (entrega) 'entrega em curso',
    ];
    return 'Ocupado (${partes.join(', ')}) — entra na fila dele';
  }

  Future<void> _confirm() async {
    final uid = _selectedUserId;
    if (uid == null || _sending) return;
    setState(() => _sending = true);
    try {
      final res = await Supabase.instance.client
          .rpc('admin_tvde_reassign_ride', params: {
        'p_ride_id': widget.ride['id'],
        'p_driver_id': uid,
        'p_motivo': _motivo.text.trim().isEmpty
            ? 'reatribuída pelo admin no painel'
            : _motivo.text.trim(),
      });
      if (!mounted) return;
      Navigator.of(context)
          .pop(res is Map ? Map<String, dynamic>.from(res) : {'ok': true});
    } catch (e) {
      if (!mounted) return;
      final msg = '$e';
      setState(() {
        _sending = false;
        _error = msg.contains('queue_full')
            ? 'A fila desse motorista já está cheia.'
            : msg.contains('ride_not_reassignable')
                ? 'Esta corrida já não pode ser reatribuída (passageiro a bordo ou terminada).'
                : msg.contains('same_driver')
                    ? 'Esse já é o motorista da corrida.'
                    : 'Não deu: $msg';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.ride;
    return AlertDialog(
      title: const Text('Reatribuir corrida'),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${r['origin_label'] ?? '?'} → ${r['dest_label'] ?? '?'}',
                style: const TextStyle(fontSize: 12.5)),
            Text(
              'Motorista atual: ${(r['driver_name'] as String?)?.trim().isNotEmpty == true ? r['driver_name'] : 'nenhum'}',
              style: const TextStyle(
                  fontSize: 12, color: AppColors.textSecondary),
            ),
            const SizedBox(height: 10),
            if (_loading)
              const Center(
                  child: Padding(
                      padding: EdgeInsets.all(16),
                      child: CircularProgressIndicator()))
            else if (_drivers.isEmpty)
              const Text('Nenhum motorista de passageiros aprovado.')
            else
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 320),
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final d in _drivers)
                      RadioListTile<String>(
                        dense: true,
                        value: d['user_id'].toString(),
                        groupValue: _selectedUserId,
                        onChanged: _sending
                            ? null
                            : (v) => setState(() => _selectedUserId = v),
                        title: Text(
                            '${d['name'] ?? '—'}${d['is_online'] == true ? '' : ' (offline)'}',
                            style: const TextStyle(fontSize: 13.5)),
                        subtitle: Text(_estado(d),
                            style: const TextStyle(fontSize: 11.5)),
                      ),
                  ],
                ),
              ),
            const SizedBox(height: 8),
            TextField(
              controller: _motivo,
              decoration: const InputDecoration(
                labelText: 'Motivo (fica no histórico da corrida)',
                isDense: true,
                border: OutlineInputBorder(),
              ),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_error!,
                    style: const TextStyle(
                        color: AppColors.error, fontSize: 12)),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
            onPressed: _sending ? null : () => Navigator.of(context).pop(),
            child: const Text('Cancelar')),
        FilledButton(
          onPressed: (_selectedUserId == null || _sending) ? null : _confirm,
          child: Text(_sending ? 'A reatribuir…' : 'Reatribuir'),
        ),
      ],
    );
  }
}

/// Resumo das paradas adicionais de uma corrida + botão que abre o detalhe
/// (RPC `admin_tvde_ride_stops`). total = taxa do cliente por todas as paradas,
/// motorista = ganho do motorista, Bora = total − motorista.
class _StopsSummary extends StatelessWidget {
  const _StopsSummary({
    required this.count,
    required this.feeCents,
    required this.driverCents,
    required this.rideId,
  });
  final int count;
  final int feeCents;
  final int driverCents;
  final String? rideId;

  @override
  Widget build(BuildContext context) {
    final boraCents = feeCents - driverCents;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.primary.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          const Icon(Icons.add_location_alt_outlined,
              size: 18, color: AppColors.primary),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Paradas: $count · ${_eur(feeCents)}',
                    style: const TextStyle(
                        fontSize: 12.5, fontWeight: FontWeight.w700)),
                const SizedBox(height: 1),
                Text(
                  'motorista ${_eur(driverCents)} · Bora ${_eur(boraCents)}',
                  style: const TextStyle(
                      fontSize: 11, color: AppColors.textSecondary),
                ),
              ],
            ),
          ),
          if (rideId != null)
            TextButton.icon(
              onPressed: () => _showStops(context, rideId!),
              icon: const Icon(Icons.list_alt, size: 16),
              label: const Text('Ver paradas'),
            ),
        ],
      ),
    );
  }

  Future<List<Map<String, dynamic>>> _fetchStops(String rideId) async {
    final res = await Supabase.instance.client.rpc(
      'admin_tvde_ride_stops',
      params: {'p_ride_id': rideId},
    );
    final list = (res as List?) ?? const [];
    return list
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }

  void _showStops(BuildContext context, String rideId) {
    showDialog<void>(
      context: context,
      builder: (_) => Dialog(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 520, maxWidth: 480),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.add_location_alt_outlined,
                        size: 20, color: AppColors.primary),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text('Paradas da corrida',
                          style: TextStyle(
                              fontWeight: FontWeight.w700, fontSize: 16)),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.pop(context),
                      tooltip: 'Fechar',
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Flexible(
                  child: FutureBuilder<List<Map<String, dynamic>>>(
                    future: _fetchStops(rideId),
                    builder: (ctx, snap) {
                      if (snap.connectionState != ConnectionState.done) {
                        return const Padding(
                          padding: EdgeInsets.all(28),
                          child: Center(child: CircularProgressIndicator()),
                        );
                      }
                      if (snap.hasError) {
                        return Padding(
                          padding: const EdgeInsets.all(20),
                          child: Text('Erro ao carregar paradas:\n${snap.error}',
                              style: const TextStyle(color: AppColors.error)),
                        );
                      }
                      final stops = snap.data ?? const [];
                      if (stops.isEmpty) {
                        return const Padding(
                          padding: EdgeInsets.all(24),
                          child: Text('Sem paradas registadas.',
                              style: TextStyle(color: AppColors.textSecondary)),
                        );
                      }
                      return ListView.separated(
                        shrinkWrap: true,
                        itemCount: stops.length,
                        separatorBuilder: (_, __) => const Divider(height: 14),
                        itemBuilder: (_, i) => _stopTile(stops[i]),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _stopTile(Map<String, dynamic> s) {
    final seq = (s['seq'] as num?)?.toInt();
    final label = (s['label'] as String?)?.trim();
    final segKm = (s['segment_km'] as num?)?.toDouble();
    final feeC = (s['fee_cents'] as num?)?.toInt() ?? 0;
    final drvC = (s['driver_cents'] as num?)?.toInt() ?? 0;
    final reached = s['reached_at'] != null;
    final removed = s['removed_at'] != null;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CircleAvatar(
          radius: 13,
          backgroundColor: AppColors.primary.withValues(alpha: 0.12),
          child: Text(seq?.toString() ?? '·',
              style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: AppColors.primary)),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                (label != null && label.isNotEmpty) ? label : 'Parada sem nome',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  decoration: removed ? TextDecoration.lineThrough : null,
                  color: removed ? AppColors.textSubtle : AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '${_eur(feeC)} · motorista ${_eur(drvC)}'
                '${segKm != null ? ' · ${segKm.toStringAsFixed(1)} km' : ''}',
                style: const TextStyle(
                    fontSize: 11.5, color: AppColors.textSecondary),
              ),
              const SizedBox(height: 4),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  _tag(reached ? 'Motorista chegou' : 'Não chegou',
                      reached ? AppColors.primary : AppColors.warning),
                  if (removed) _tag('Removida', AppColors.error),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _tag(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(text,
          style: TextStyle(
              fontSize: 10.5, fontWeight: FontWeight.w700, color: color)),
    );
  }
}

class _RideStatusChip extends StatelessWidget {
  const _RideStatusChip({required this.status});
  final String? status;

  @override
  Widget build(BuildContext context) {
    final (label, color) = _statusStyle(status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(label,
          style: TextStyle(
              color: color, fontSize: 11, fontWeight: FontWeight.w600)),
    );
  }
}

// ── Helpers partilhados ──
(String, Color) _statusStyle(String? s) => switch (s) {
      // Corrida criada mas estacionada: o dispatch IGNORA este estado, por isso
      // NÃO está a chamar motorista. Rótulo distinto de "Solicitada" de propósito.
      'aguarda_pagamento' => ('Aguardando pagamento', Colors.orange),
      'solicitada' => ('Solicitada', AppColors.warning),
      'motorista_atribuido' => ('Motorista atribuído', Colors.blue),
      'motorista_a_caminho' => ('A caminho', Colors.blue),
      'motorista_chegou' => ('Chegou', Colors.indigo),
      'em_andamento' => ('Em andamento', AppColors.primary),
      'finalizada' => ('Finalizada', AppColors.primary),
      'cancelada_cliente' => ('Cancelada (cliente)', AppColors.error),
      'cancelada_motorista' => ('Cancelada (motorista)', AppColors.error),
      'no_show' => ('No-show', AppColors.error),
      'sem_motorista' => ('Sem motorista', AppColors.error),
      _ => (s ?? '—', AppColors.textSecondary),
    };

String _statusLabel(String? s) => _statusStyle(s).$1;

/// Motivos de cancelamento gravados por máquina — traduzidos para o admin
/// (PT-BR) em vez de aparecer a string crua. `payment_failed` vem do app
/// (cliente recusou/não concluiu); `payment_timeout` vem do cron que limpa as
/// corridas presas em `aguarda_pagamento`.
String _cancelReasonLabel(String reason) => switch (reason) {
      'payment_failed' => 'Pagamento não concluído',
      'payment_timeout' => 'Pagamento expirou (limpeza automática)',
      _ => reason,
    };

String _eur(int cents) => '€${(cents / 100).toStringAsFixed(2)}';

String _eurRaw(dynamic cents) {
  final n = (cents as num?)?.toInt() ?? 0;
  return (n / 100).toStringAsFixed(2);
}

String _fmtDateTime(dynamic iso) {
  if (iso == null) return '—';
  final d = DateTime.tryParse(iso.toString());
  if (d == null) return iso.toString();
  final l = d.toLisboa();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(l.day)}/${two(l.month)} ${two(l.hour)}:${two(l.minute)}';
}

/// [Oferta na hora · 23/09] "Atraso da oferta (s)": do pedido do cliente até
/// à 1.ª oferta a um motorista, e da oferta até o push sair. Acima de 10 s
/// fica a vermelho — é o sinal de motorista fora do matching (GPS/batimento
/// velho) ou de push lento. Vem calculado da RPC `admin_tvde_rides_list`.
class _AtrasoOferta extends StatelessWidget {
  const _AtrasoOferta(
      {required this.ofertaS, this.pushS, this.incluiPagamento = false});

  final int ofertaS;
  final int? pushS;
  final bool incluiPagamento;

  static const int limiteS = 10;

  @override
  Widget build(BuildContext context) {
    final lento =
        (!incluiPagamento && ofertaS > limiteS) || (pushS ?? 0) > limiteS;
    final cor = lento ? AppColors.error : AppColors.textSubtle;
    return Padding(
      key: const Key('admin_tvde_atraso_oferta'),
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        children: [
          Icon(Icons.timer_outlined, size: 16, color: cor),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              'Atraso da oferta: ${ofertaS}s'
              '${incluiPagamento ? ' (inclui o pagamento online)' : ''}'
              '${pushS == null ? '' : ' · push +${pushS}s'}'
              '${lento ? ' (lento)' : ''}',
              style: TextStyle(
                  fontSize: 13,
                  color: cor,
                  fontWeight: lento ? FontWeight.w700 : FontWeight.w400),
            ),
          ),
        ],
      ),
    );
  }
}

// ── [17/10/2026 · cancelamento tardio] funções puras (testes em
// test/admin_tvde_cancelamentos_test.dart) ──

/// Estado de reembolso "local" de uma corrida cobrada por inteiro.
const String _kCobradaPorInteiro = 'cobrada_por_inteiro';

int _cents(Object? v) =>
    v is num ? v.toInt() : (num.tryParse('${v ?? ''}')?.toInt() ?? 0);

/// Resumo financeiro das corridas listadas. A taxa de cancelamento conta para
/// a Bora, MENOS a compensação que foi para o motorista (que passa a contar
/// na parte do motorista). Sem compensações carregadas: as contas de sempre.
({int fare, int driver, int bora, int cancelled, int finished}) totaisDaLista(
  List<Map<String, dynamic>> rows,
  Map<String, Map<String, dynamic>> comps,
) {
  var fare = 0, driver = 0, bora = 0, cancelled = 0, finished = 0;
  for (final r in rows) {
    final status = r['status'] as String?;
    if (status == 'finalizada') {
      finished++;
      fare += _cents(r['final_fare_cents']);
      driver += _cents(r['driver_earn_cents']);
      bora += _cents(r['bora_cut_cents']);
    } else if ((status != null && status.startsWith('cancel')) ||
        status == 'no_show' ||
        status == 'sem_motorista') {
      cancelled++;
    }
    // taxa de cancelamento conta para o Bora…
    final c = comps[r['id']?.toString()];
    bora += _taxaRecebida(r, c);
    // …menos a compensação que foi para o motorista (17/10).
    if (c != null) {
      final paraMotorista = _cents(c['driver_cents']);
      bora -= paraMotorista;
      driver += paraMotorista;
    }
  }
  return (
    fare: fare,
    driver: driver,
    bora: bora,
    cancelled: cancelled,
    finished: finished
  );
}

/// Corrida paga online cancelada tarde e cobrada por inteiro: a taxa cobrada
/// cobre a tarifa toda, logo não há nada a devolver ("só a taxa"/"pendente").
bool cobradaPorInteiro(Map<String, dynamic> r) {
  final estado = r['reembolso_estado']?.toString();
  if (estado != 'so_taxa' && estado != 'pendente') return false;
  final taxa = _cents(r['cancel_fee_cents']);
  final tarifa = _cents(r['final_fare_cents'] ?? r['est_fare_cents']);
  return taxa > 0 && tarifa > 0 && taxa >= tarifa;
}

/// A taxa de cancelamento que entrou mesmo: a da corrida, salvo quando a
/// compensação diz que a cobrança falhou (`nao_cobrado` → 0).
int _taxaRecebida(Map<String, dynamic> r, Map<String, dynamic>? c) =>
    c?['collected_via'] == 'nao_cobrado' ? 0 : _cents(r['cancel_fee_cents']);

/// "Cancelamento tardio · compensação ao motorista 3,75 € · a Bora fica com
/// 3,25 €" — a Bora fica com o que entrou mesmo (a taxa da corrida, 0 se a
/// cobrança falhou) menos a compensação. Mesma conta do resumo financeiro.
String linhaDaCompensacao(Map<String, dynamic> c,
    {Map<String, dynamic> corrida = const {}}) {
  final motorista = _cents(c['driver_cents']);
  final taxa = corrida.containsKey('cancel_fee_cents')
      ? _taxaRecebida(corrida, c)
      : cobradoDaCompensacao(c);
  final bora = taxa - motorista;
  return 'Cancelamento tardio · compensação ao motorista ${eurosBr(motorista)}'
      ' · a Bora fica com ${eurosBr(bora)}';
}
