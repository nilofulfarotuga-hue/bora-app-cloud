// Contas claras (20/09/2026) — A FOLHA DO DONO (painel admin, PT-BR).
//
// Responde no dia e no mês: quanto entrou e por que meio, quanto saiu, quanto
// está retido, a quem a Bora deve e quem deve à Bora — com nome, valor e o botão
// de marcar pago. Tudo vem de UMA RPC (admin_extrato_dono); a tela não calcula
// nada. Valor que o servidor não souber aparece como "—".
//
// Botões: acerto de estafeta → admin_marcar_acerto_pago; acerto de parceiro →
// admin_set_partner_settlement_status; talão → tela de Reembolsos (dois caminhos);
// carteira negativa → perdoar dívida (admin_forgive_wallet_debt). TVDE não tem
// botão porque ainda não existe acerto de TVDE (achado desta missão).

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/app_colors.dart';
import '../../services/admin_export_service.dart';
import '../../services/tvde_visibilidade.dart';
import '../../widgets/admin/meio_pagamento_acerto.dart';
import 'admin_receipts_screen.dart';
import 'admin_vigia_dinheiro_screen.dart';
import 'admin_recibo_retido.dart';

class AdminExtratoDonoScreen extends StatefulWidget {
  const AdminExtratoDonoScreen({super.key});

  @override
  State<AdminExtratoDonoScreen> createState() => _AdminExtratoDonoScreenState();
}

enum _Periodo { hoje, semana, mes, personalizado }

/// 04/12/2026 (ordem do Danilo): "antes da empresa estar aberta não tem que
/// aparecer nada". O servidor (admin_extrato_dono) já corta tudo o que é
/// anterior e devolve a data em `empresa_aberta_em` (AAAA-MM-DD); a tela só a
/// mostra. Sem a data, cai na abertura da sociedade (09/10/2026).
String textoContasDesde(String? iso) {
  final d = DateTime.tryParse(iso ?? '') ?? DateTime(2026, 10, 9);
  String dois(int n) => n.toString().padLeft(2, '0');
  return 'Contas a partir de ${dois(d.day)}/${dois(d.month)}/${d.year} — '
      'data de abertura da empresa. Nada anterior aparece aqui; os registros '
      'antigos continuam guardados, só não entram nas contas.';
}

class _AdminExtratoDonoScreenState extends State<AdminExtratoDonoScreen> {
  _Periodo _periodo = _Periodo.mes;
  DateTime _de = DateTime(DateTime.now().year, DateTime.now().month, 1);
  DateTime _ate = DateTime.now();
  Map<String, dynamic>? _x;
  bool _loading = true;
  String? _erro;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  static String _iso(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  static String _dataPt(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

  /// "12,34 €" a partir de cêntimos do servidor; null → "—".
  static String eur(dynamic cents) {
    if (cents == null) return '—';
    final n = (cents as num).toInt();
    final abs = n.abs();
    return '${n < 0 ? '-' : ''}${abs ~/ 100},${(abs % 100).toString().padLeft(2, '0')} €';
  }

  void _setPeriodo(_Periodo p) {
    final hoje = DateTime.now();
    setState(() {
      _periodo = p;
      switch (p) {
        case _Periodo.hoje:
          _de = DateTime(hoje.year, hoje.month, hoje.day);
          _ate = _de;
          break;
        case _Periodo.semana:
          final seg = DateTime(hoje.year, hoje.month, hoje.day)
              .subtract(Duration(days: hoje.weekday - 1));
          _de = seg;
          _ate = DateTime(hoje.year, hoje.month, hoje.day);
          break;
        case _Periodo.mes:
          _de = DateTime(hoje.year, hoje.month, 1);
          _ate = DateTime(hoje.year, hoje.month, hoje.day);
          break;
        case _Periodo.personalizado:
          break;
      }
    });
    _load();
  }

  Future<void> _escolherDatas() async {
    final r = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2026, 1, 1),
      lastDate: DateTime.now().add(const Duration(days: 1)),
      initialDateRange: DateTimeRange(start: _de, end: _ate),
    );
    if (r == null) return;
    setState(() {
      _periodo = _Periodo.personalizado;
      _de = r.start;
      _ate = r.end;
    });
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _erro = null;
    });
    try {
      final r = await Supabase.instance.client.rpc('admin_extrato_dono',
          params: {'p_de': _iso(_de), 'p_ate': _iso(_ate)});
      final m = Map<String, dynamic>.from(r as Map);
      if (m['ok'] != true) throw Exception(m['error'] ?? 'sem resposta');
      if (!mounted) return;
      setState(() {
        _x = m;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _erro = e.toString();
      });
    }
  }

  // ─── ações ──────────────────────────────────────────────────────────────

  Future<void> _marcarPago(Map<String, dynamic> l, {required bool boraPaga}) async {
    final accao = l['accao'] as Map?;
    final tipo = l['tipo'] as String?;
    if (tipo == 'talao') {
      await Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => const AdminReceiptsScreen()));
      _load();
      return;
    }
    if (accao == null) return;
    final rpc = accao['rpc'] as String? ?? '';
    // 09/11: o meio escolhido vai na referência do acerto — é o que o
    // comprovativo da pessoa diz (antes dizia sempre "MB Way"). Perdoar dívida
    // não é um pagamento: aí não se pergunta o meio.
    final ehAcerto = !rpc.startsWith('admin_forgive_wallet_debt');
    var escolha = const EscolhaMeioPagamento(MeioPagamentoAcerto.naoInformar);
    final refCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(boraPaga ? 'Marcar como pago' : 'Marcar como recebido'),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${l['quem'] ?? '—'} · ${eur(l['cents'])}\n${l['motivo'] ?? ''}'),
            const SizedBox(height: 12),
            if (ehAcerto)
              SeletorMeioPagamento(onChanged: (e) => escolha = e),
            const SizedBox(height: 8),
            TextField(
              controller: refCtrl,
              decoration: InputDecoration(
                  labelText: ehAcerto
                      ? 'Observação (opcional)'
                      : 'Referência (opcional)',
                  border: const OutlineInputBorder()),
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancelar')),
          ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Confirmar')),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      final sb = Supabase.instance.client;
      final referencia = escolha.referencia(observacao: refCtrl.text);
      if (rpc.startsWith('admin_marcar_acerto_pago')) {
        await sb.rpc('admin_marcar_acerto_pago', params: {
          'p_user_id': accao['p_user_id'],
          'p_semana': accao['p_semana'],
          'p_metodo': escolha.codigo,
          'p_referencia': referencia,
        });
      } else if (rpc.startsWith('admin_set_partner_settlement_status')) {
        await sb.rpc('admin_set_partner_settlement_status', params: {
          'p_settlement_id': accao['p_settlement_id'],
          'p_new_status': accao['p_new_status'],
          'p_payment_reference': referencia,
          'p_notes': 'Marcado na folha do dono (contas claras)',
        });
      } else if (rpc.startsWith('admin_set_settlement_state')) {
        // Barbearias (e qualquer acerto semanal): a função única de pago/recebido.
        await sb.rpc('admin_set_settlement_state', params: {
          'p_subject_type': accao['p_subject_type'],
          'p_subject_id': accao['p_subject_id'],
          'p_week_start': accao['p_week_start'],
          'p_payment_reference': referencia,
        });
      } else if (rpc.startsWith('admin_forgive_wallet_debt')) {
        await sb.rpc('admin_forgive_wallet_debt', params: {
          'p_user_id': accao['p_user_id'],
          'p_reason': refCtrl.text.trim().isEmpty
              ? 'Perdoado na folha do dono (contas claras)'
              : refCtrl.text.trim(),
        });
      } else {
        throw Exception('Sem ação automática para $rpc');
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Feito ✅')));
      await _load();
    } catch (e) {
      if (!mounted) return;
      // Missão 12 (15/11/2026): pagamento retido por falta do recibo verde.
      if (eErroReciboVerde(e)) {
        setState(() => _busy = false);
        final unificado = rpc.startsWith('admin_marcar_acerto_pago');
        if (await adminOferecerSoltarDepoisDoErro(context, e,
            subjectType:
                unificado ? 'user' : '${accao['p_subject_type'] ?? ''}',
            subjectId:
                '${(unificado ? accao['p_user_id'] : accao['p_subject_id']) ?? ''}',
            weekStart: adminDataSemana(
                (unificado ? accao['p_semana'] : accao['p_week_start']) ??
                    semanaDoErroReciboVerde(e)))) {
          await _load();
        }
        return;
      }
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Erro: $e')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _exportarCsv() async {
    final x = _x;
    if (x == null) return;
    // Ronda 04/10: CSV a sério — ';', aspas certas, e descarrega (não copia).
    const l = AdminExportService.linhaCsv;
    final b = StringBuffer();
    b.writeln(l(['secao', 'tipo', 'quem', 'motivo', 'valor_eur', 'quando', 'meio', 'ref']));
    for (final r in (x['saidas'] as Map)['linhas'] as List) {
      final m = r as Map;
      b.writeln(l(['saida', m['tipo'], m['quem'], '', eur(m['cents']), m['quando_txt'], m['meio'], m['ref']]));
    }
    for (final r in x['bora_deve'] as List) {
      final m = r as Map;
      b.writeln(l(['bora_deve', m['tipo'], m['quem'], m['motivo'], eur(m['cents']), '', '', m['ref']]));
    }
    for (final r in x['devem_a_bora'] as List) {
      final m = r as Map;
      b.writeln(l(['devem_a_bora', m['tipo'], m['quem'], m['motivo'], eur(m['cents']), '', '', m['ref']]));
    }
    await AdminExportService.instance.exportCsvText(
        filename: 'contas_claras_${DateTime.now().millisecondsSinceEpoch}.csv',
        csv: b.toString());
  }

  // ─── UI ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Contas claras — a folha do dono'),
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        actions: [
          IconButton(
              tooltip: 'Vigia do dinheiro (achados)',
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => const AdminVigiaDinheiroScreen())),
              icon: const Icon(Icons.shield_outlined)),
          IconButton(
              tooltip: 'Exportar CSV',
              onPressed: _x == null ? null : _exportarCsv,
              icon: const Icon(Icons.download_outlined)),
          IconButton(
              tooltip: 'Atualizar',
              onPressed: _load,
              icon: const Icon(Icons.refresh)),
        ],
      ),
      body: Column(
        children: [
          _periodoBar(),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _erro != null
                    ? Center(child: Text('Erro: $_erro'))
                    : RefreshIndicator(
                        onRefresh: _load,
                        child: ListView(
                          padding: const EdgeInsets.all(12),
                          children: [
                            _entradasCard(),
                            const SizedBox(height: 12),
                            _saidasCard(),
                            const SizedBox(height: 12),
                            _retidoCard(),
                            const SizedBox(height: 12),
                            _listaCard('A quem a Bora deve',
                                _x!['bora_deve'] as List, AppColors.error,
                                boraPaga: true),
                            const SizedBox(height: 12),
                            _listaCard('Quem deve à Bora',
                                _x!['devem_a_bora'] as List, AppColors.success,
                                boraPaga: false),
                            const SizedBox(height: 12),
                            // 11/11/2026 (R7): descontos do check-in pagos pela Bora.
                            if (_x!['descontos_checkin'] is Map) ...[
                              _descontosCheckinCard(),
                              const SizedBox(height: 12),
                            ],
                            _arcasCard(),
                          ],
                        ),
                      ),
          ),
        ],
      ),
    );
  }

  Widget _periodoBar() {
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _periodoChips(),
          // 04/12/2026 (ordem do Danilo): nada de antes da abertura da empresa.
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              textoContasDesde(_x?['empresa_aberta_em'] as String?),
              style: const TextStyle(fontSize: 12, color: Colors.black54),
            ),
          ),
        ],
      ),
    );
  }

  Widget _periodoChips() {
    return Row(
        children: [
          Expanded(
            child: Wrap(
              spacing: 6,
              children: [
                ChoiceChip(
                    label: const Text('Hoje'),
                    selected: _periodo == _Periodo.hoje,
                    onSelected: (_) => _setPeriodo(_Periodo.hoje)),
                ChoiceChip(
                    label: const Text('Esta semana'),
                    selected: _periodo == _Periodo.semana,
                    onSelected: (_) => _setPeriodo(_Periodo.semana)),
                ChoiceChip(
                    label: const Text('Este mês'),
                    selected: _periodo == _Periodo.mes,
                    onSelected: (_) => _setPeriodo(_Periodo.mes)),
                ActionChip(
                    label: Text(_periodo == _Periodo.personalizado
                        ? '${_dataPt(_de)} → ${_dataPt(_ate)}'
                        : 'Escolher datas'),
                    onPressed: _escolherDatas),
              ],
            ),
          ),
        ],
    );
  }

  Widget _titulo(String t, {Widget? trailing}) => Row(children: [
        Expanded(
            child: Text(t,
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800))),
        if (trailing != null) trailing,
      ]);

  Widget _linha(String k, String v, {bool bold = false, Color? cor}) => Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Row(children: [
          Expanded(
              child: Text(k,
                  style: TextStyle(
                      fontSize: 13,
                      fontWeight: bold ? FontWeight.w700 : FontWeight.w400))),
          Text(v,
              style: TextStyle(
                  fontSize: 13,
                  fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
                  color: cor)),
        ]),
      );

  static String _meio(String? m) => switch (m) {
        'cash' => 'Dinheiro (nas mãos de quem entregou)',
        'mbway' => 'MB Way',
        'card' => 'Cartão',
        _ => m ?? '—',
      };

  static String _origem(String? o) => switch (o) {
        'pedido' => 'Pedidos (entregas)',
        // 26/11/2026 (arquivo-tvde-total): fechado, as corridas antigas são arquivo.
        'corrida' => TvdeVisibilidade.aberto
            ? 'Corridas TVDE'
            : 'Arquivo (Bora Motorista)',
        'limpeza' => 'Limpezas',
        'lavagem' => 'Lavagens',
        _ => o ?? '—',
      };

  Widget _entradasCard() {
    final e = Map<String, dynamic>.from(_x!['entradas'] as Map);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _titulo('Entrou — ${_dataPt(_de)} → ${_dataPt(_ate)}',
              trailing: Text(eur(e['total_cents']),
                  style: const TextStyle(
                      fontSize: 18, fontWeight: FontWeight.w900, color: AppColors.success))),
          const SizedBox(height: 6),
          _linha('Pago na app (cartão + MB Way) — chegou à Bora', eur(e['online_cents']), bold: true),
          _linha('Pago em dinheiro — ficou nas mãos de quem entregou',
              eur(e['dinheiro_em_mao_de_terceiros_cents']), bold: true),
          _linha('Parte da Bora registada nesses trabalhos', eur(e['parte_bora_registada_cents'])),
          const Divider(height: 18),
          const Text('Por meio', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
          for (final m in (e['por_meio'] as List? ?? const []))
            _linha('${_meio((m as Map)['meio'] as String?)} · ${m['n']}', eur(m['cents'])),
          const SizedBox(height: 6),
          const Text('Por origem', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
          for (final o in (e['por_origem'] as List? ?? const []))
            _linha('${_origem((o as Map)['origem'] as String?)} · ${o['n']} · parte da Bora ${eur(o['parte_bora_cents'])}',
                eur(o['cents'])),
        ]),
      ),
    );
  }

  Widget _saidasCard() {
    final s = Map<String, dynamic>.from(_x!['saidas'] as Map);
    final linhas = (s['linhas'] as List? ?? const []);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _titulo('Saiu — ${s['n'] ?? 0} pagamentos',
              trailing: Text(eur(s['total_cents']),
                  style: const TextStyle(
                      fontSize: 18, fontWeight: FontWeight.w900, color: AppColors.error))),
          const SizedBox(height: 4),
          const Text(
              'Acertos pagos, reembolsos a clientes, talões pagos e créditos dados, no período.',
              style: TextStyle(fontSize: 11, color: AppColors.textSecondary)),
          const Divider(height: 18),
          if (linhas.isEmpty)
            const Text('Nada saiu neste período.',
                style: TextStyle(color: AppColors.textSecondary)),
          for (final l in linhas)
            _linha(
                '${(l as Map)['quando_txt'] ?? ''} · ${l['tipo']} · ${l['quem'] ?? '—'}'
                '${l['meio'] != null ? ' · ${l['meio']}' : ''}',
                eur(l['cents'])),
        ]),
      ),
    );
  }

  Widget _retidoCard() {
    final r = Map<String, dynamic>.from(_x!['retido'] as Map);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _titulo('Retido (hoje, fora do período)'),
          _linha('A Bora deve e ainda não pagou', eur(r['bora_deve_cents']),
              bold: true, cor: AppColors.error),
          _linha('Devem à Bora e ainda não entrou', eur(r['devem_a_bora_cents']),
              bold: true, cor: AppColors.success),
          const SizedBox(height: 4),
          Text(
              TvdeVisibilidade.aberto
                  ? 'Inclui os saldos das carteiras dos clientes (crédito que podem gastar) e o TVDE, que ainda não entra no acerto semanal.'
                  : 'Inclui os saldos das carteiras dos clientes (crédito que podem gastar) e o arquivo do Bora Motorista, que não entra no acerto semanal.',
              style: const TextStyle(fontSize: 11, color: AppColors.textSecondary)),
        ]),
      ),
    );
  }

  /// 11/11/2026 (R7): vales de desconto do check-in no período (a Bora paga o
  /// desconto: sai da comissão dela, o estafeta e a loja recebem igual).
  Widget _descontosCheckinCard() {
    final d = Map<String, dynamic>.from(_x!['descontos_checkin'] as Map);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _titulo('Descontos do check-in (pagos pela Bora)'),
          _linha('Usados no período (${d['usados_n'] ?? 0})', eur(d['usados_cents']),
              bold: true, cor: AppColors.error),
          _linha('Emitidos no período (${d['emitidos_n'] ?? 0})', eur(d['emitidos_cents'])),
          _linha('Por usar hoje (${d['por_usar_n'] ?? 0})', eur(d['por_usar_cents'])),
        ]),
      ),
    );
  }

  Widget _listaCard(String titulo, List linhas, Color cor, {required bool boraPaga}) {
    final total = linhas.fold<int>(0, (s, l) => s + (((l as Map)['cents'] as num?)?.toInt() ?? 0));
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _titulo(titulo,
              trailing: Text(eur(total),
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: cor))),
          const Divider(height: 18),
          if (linhas.isEmpty)
            const Text('Ninguém.', style: TextStyle(color: AppColors.textSecondary)),
          for (final l in linhas)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${(l as Map)['quem'] ?? '—'}',
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                    Text('${l['motivo'] ?? ''}',
                        style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                  ]),
                ),
                Text(eur(l['cents']),
                    style: TextStyle(fontWeight: FontWeight.w800, color: cor)),
                const SizedBox(width: 8),
                if (l['accao'] != null || l['tipo'] == 'talao')
                  ElevatedButton(
                    onPressed: _busy
                        ? null
                        : () => _marcarPago(Map<String, dynamic>.from(l), boraPaga: boraPaga),
                    style: ElevatedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        visualDensity: VisualDensity.compact),
                    child: Text(l['tipo'] == 'talao'
                        ? 'Ver talão'
                        : (boraPaga ? 'Marcar pago' : 'Marcar recebido')),
                  )
                else
                  Text(l['tipo'] == 'tvde'
                          ? (TvdeVisibilidade.aberto ? 'sem acerto TVDE' : 'arquivo (Bora Motorista)')
                          : '',
                      style: const TextStyle(fontSize: 10, color: AppColors.textSecondary)),
              ]),
            ),
        ]),
      ),
    );
  }

  Widget _arcasCard() {
    final a = Map<String, dynamic>.from(_x!['arcas'] as Map);
    final carteirasBatem = a['carteiras_saldo_cents'] == a['carteiras_historico_cents'];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _titulo('As arcas, hoje'),
          _linha('Carteiras dos clientes — saldo', eur(a['carteiras_saldo_cents'])),
          _linha('Carteiras dos clientes — soma do histórico', eur(a['carteiras_historico_cents']),
              cor: carteirasBatem ? AppColors.success : AppColors.error),
          _linha('Estafetas — saldo vitalício das entregas', eur(a['estafetas_saldo_cents'])),
          // 26/11/2026 (arquivo-tvde-total): fechado e a zero, a linha sai;
          // com saldo fica, com o rótulo do arquivo. A conta não muda.
          if (TvdeVisibilidade.aberto || ((a['tvde_saldo_cents'] as num?) ?? 0) != 0)
            _linha(
                TvdeVisibilidade.aberto
                    ? 'TVDE — saldo (negativo = a Bora deve)'
                    : 'Arquivo (Bora Motorista) — saldo (negativo = a Bora deve)',
                eur(a['tvde_saldo_cents'])),
          _linha('Comissão da Bora no livro-razão (pedidos pagos)', eur(a['ledger_comissao_cents'])),
          _linha('Achados do vigia por resolver', '${a['achados_abertos'] ?? '—'}',
              bold: true,
              cor: ((a['achados_abertos'] as num?) ?? 0) > 0 ? AppColors.warning : AppColors.success),
          if (!carteirasBatem)
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text(
                  'Carteiras: histórico e saldo não batem em pelo menos uma pessoa (a Isabel é caso conhecido, fechado por decisão sua). O vigia lista quem.',
                  style: TextStyle(fontSize: 11, color: AppColors.textSecondary)),
            ),
        ]),
      ),
    );
  }
}
