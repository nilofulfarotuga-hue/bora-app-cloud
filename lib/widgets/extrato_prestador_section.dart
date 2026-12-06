// Contas claras (20/09/2026) — o extrato do estafeta e do motorista.
//
// Regra dura: o Flutter NÃO faz contas de dinheiro. Tudo o que está aqui vem de
// UMA RPC do servidor (`extrato_prestador`). Um valor que o servidor não souber
// aparece como "—" com a razão, nunca como zero.
//
// Ordem copiada da clareza do Uber/Glovo (docs/REFERENCIA-EXTRATOS.md):
//   1. o que a Bora te deve / o que deves à Bora — cada um com as linhas;
//   2. um trabalho por linha (dia a dia); um toque abre as parcelas;
//   3. dinheiro em mão: o que recebeste do cliente e o que é da Bora;
//   4. o último acerto semanal: quanto, quando, pago?, comprovativo;
//   5. talões (reembolsos) com o nome do caminho por onde foram pagos.
//
// Substitui o antigo WeeklySettlementCard (dois números da mesma semana lado a
// lado liam-se como contradição — PADRAO_BORA §2.5).

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/app_colors.dart';
import '../services/tvde_visibilidade.dart';

import '../l10n/tr.dart';
class ExtratoPrestadorSection extends StatefulWidget {
  const ExtratoPrestadorSection({
    super.key,
    this.userId,
    this.admin = false,
    this.so,
    this.semanas = 4,
  });

  /// Admin: ver o extrato de outra pessoa (a RPC só aceita p_user_id de admin).
  final String? userId;

  /// Admin: esconde o botão de alterar o MB Way (é da pessoa, não do painel).
  final bool admin;

  /// ganhos-simples 04/12/2026: mostrar só uma parte do extrato, para as
  /// sub-secções fechadas de "Histórico e detalhes" do ecrã Ganhos.
  /// Valores: 'contas', 'trabalhos', 'dinheiro', 'acertos', 'taloes'.
  /// `null` = o extrato inteiro, como antes.
  final Set<String>? so;

  /// Quantas semanas pedir ao servidor ao abrir.
  final int semanas;

  @override
  State<ExtratoPrestadorSection> createState() =>
      _ExtratoPrestadorSectionState();
}

class _ExtratoPrestadorSectionState extends State<ExtratoPrestadorSection> {
  Map<String, dynamic>? _x;
  bool _loading = true;
  String? _error;
  String? _mbwayPhone;
  int _semanas = 4;

  @override
  void initState() {
    super.initState();
    _semanas = widget.semanas;
    _load();
  }

  bool _mostra(String parte) => widget.so == null || widget.so!.contains(parte);

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final supabase = Supabase.instance.client;
      final res = await supabase.rpc('extrato_prestador', params: {
        'p_semanas': _semanas,
        if (widget.userId != null) 'p_user_id': widget.userId,
      });
      final map = Map<String, dynamic>.from(res as Map);
      if (map['ok'] != true) {
        throw Exception(map['error'] ?? 'extrato indisponível');
      }
      String? mbway;
      try {
        final uid = widget.userId ?? supabase.auth.currentUser?.id;
        if (uid != null) {
          final d = await supabase
              .from('drivers')
              .select('mbway_phone')
              .eq('user_id', uid)
              .maybeSingle();
          mbway = d?['mbway_phone'] as String?;
        }
      } catch (_) {/* o número é opcional */}
      if (!mounted) return;
      setState(() {
        _x = map;
        _mbwayPhone = mbway;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  // ─── formatação (só apresentação; sem aritmética de dinheiro) ────────────

  /// "12,34 €" a partir de cêntimos inteiros vindos do servidor; null → "—".
  static String eur(dynamic cents) {
    if (cents == null) return '—';
    final n = (cents as num).toInt();
    final sinal = n < 0 ? '-' : '';
    final abs = n.abs();
    final e = abs ~/ 100;
    final c = (abs % 100).toString().padLeft(2, '0');
    return '$sinal$e,$c €';
  }

  static String _pagamento(String? p) {
    switch (p) {
      case 'cash':
        return 'dinheiro';
      case 'mbway':
        return 'MB Way'.tr;
      case 'card':
        return 'cartão'.tr;
      case null:
        return '';
      default:
        return p;
    }
  }

  static String _diaBonito(String iso) {
    // iso = YYYY-MM-DD (hora de Lisboa, já vinda do servidor)
    final parts = iso.split('-');
    if (parts.length != 3) return iso;
    return '${parts[2]}/${parts[1]}';
  }

  Future<void> _editMbway() async {
    final ctrl = TextEditingController(text: _mbwayPhone ?? '');
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('MB Way para receber os acertos'.tr),
        content: TextField(
          controller: ctrl,
          keyboardType: TextInputType.phone,
          decoration: InputDecoration(
            labelText: 'Número MB Way'.tr,
            hintText: '+351 912 345 678',
            border: const OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text('Cancelar'.tr)),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: Text('Guardar'.tr),
          ),
        ],
      ),
    );
    if (result == null) return;
    try {
      await Supabase.instance.client
          .rpc('update_driver_mbway_phone', params: {'p_phone': result});
      if (!mounted) return;
      setState(() => _mbwayPhone = result.isEmpty ? null : result);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('MB Way actualizado'.tr)),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Erro: {0}'.trArgs([e]))),
      );
    }
  }

  // ─── UI ──────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (_error != null) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              Text('Não foi possível carregar o extrato.'.tr),
              const SizedBox(height: 6),
              Text(_error!,
                  style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
              const SizedBox(height: 8),
              OutlinedButton(onPressed: _load, child: Text('Tentar de novo'.tr)),
            ],
          ),
        ),
      );
    }
    final x = _x!;
    final soUmaParte = widget.so != null && widget.so!.length == 1;
    final semTaloes = !((x['taloes'] as List?)?.isNotEmpty ?? false);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_mostra('contas')) ...[
          if (!soUmaParte) _titulo('Contas com a Bora'.tr),
          _contasCard(x),
          const SizedBox(height: 16),
        ],
        if (_mostra('trabalhos')) ...[
          if (!soUmaParte) _titulo('Trabalhos, um a um'.tr),
          _trabalhosList(x),
          const SizedBox(height: 16),
        ],
        if (_mostra('dinheiro') &&
            (((x['dinheiro_em_mao'] as Map?)?['linhas'] as List?)?.isNotEmpty ??
                false)) ...[
          if (!soUmaParte) _titulo('Dinheiro em mão'.tr),
          _dinheiroEmMaoCard(Map<String, dynamic>.from(x['dinheiro_em_mao'] as Map)),
          const SizedBox(height: 16),
        ],
        if (_mostra('acertos')) ...[
          if (!soUmaParte) _titulo('Acerto semanal'.tr),
          _acertosCard(x),
          const SizedBox(height: 16),
        ],
        if (_mostra('taloes') && !semTaloes) ...[
          if (!soUmaParte) _titulo('Talões (reembolsos)'.tr),
          _taloesCard(x['taloes'] as List),
          const SizedBox(height: 16),
        ],
        if (_mostra('taloes') && semTaloes && soUmaParte)
          Padding(
            padding: const EdgeInsets.all(8),
            child: Text('Sem talões neste período.'.tr,
                style: const TextStyle(color: AppColors.textSecondary)),
          ),
        if (widget.so == null || _mostra('acertos') || _mostra('taloes'))
          _periodoSelector(),
      ],
    );
  }

  Widget _titulo(String t) => Padding(
        padding: const EdgeInsets.only(left: 4, bottom: 6),
        child: Text(t,
            style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: Colors.grey.shade700)),
      );

  // 1) A Bora deve-te / deves à Bora — cada um com as linhas que o compõem
  Widget _contasCard(Map<String, dynamic> x) {
    final deveLhe = Map<String, dynamic>.from(x['deve_lhe_a_bora'] as Map? ?? {});
    final deve = Map<String, dynamic>.from(x['deve_a_bora'] as Map? ?? {});
    final saldo = x['saldo_cents'];
    final positivo = saldo != null && (saldo as num) >= 0;
    return Card(
      color: AppColors.card,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _bloco('A Bora deve-te'.tr, deveLhe, AppColors.success),
            const Divider(height: 22),
            _bloco('Deves à Bora'.tr, deve, AppColors.error),
            const Divider(height: 22),
            Row(
              children: [
                Expanded(
                  child: Text(
                    positivo ? 'No fim, a Bora deve-te'.tr : 'No fim, deves à Bora'.tr,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                Text(
                  eur(saldo == null ? null : (saldo as num).abs()),
                  style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      color: positivo ? AppColors.success : AppColors.error),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              // M10 2.11 (09/11/2026): com o Bora Motorista fechado o
              // estafeta não lê de corridas TVDE; o painel vê o texto inteiro.
              widget.admin || TvdeVisibilidade.aberto
                  ? 'Os acertos fecham à segunda-feira. Desde 20/09 as corridas TVDE entram no acerto; as de semanas anteriores ficam aqui, à parte, até serem pagas.'.tr
                  : 'Os acertos fecham à segunda-feira.'.tr,
              style: const TextStyle(
                  fontSize: 11, color: AppColors.textSecondary),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                const Icon(Icons.phone_android, size: 16, color: AppColors.textSecondary),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'MB Way para receber: {0}'.trArgs([_mbwayPhone ?? '— (por definir)'.tr]),
                    style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                  ),
                ),
                if (!widget.admin)
                  TextButton(onPressed: _editMbway, child: Text('Alterar'.tr)),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _bloco(String titulo, Map<String, dynamic> b, Color cor) {
    final linhas = (b['linhas'] as List? ?? const []);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
                child: Text(titulo,
                    style: const TextStyle(fontWeight: FontWeight.w700))),
            Text(eur(b['total_cents']),
                style: TextStyle(fontWeight: FontWeight.w800, color: cor)),
          ],
        ),
        if (linhas.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text('Nada por acertar.'.tr,
                style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
          ),
        for (final l in linhas)
          Padding(
            padding: const EdgeInsets.only(top: 4, left: 8),
            child: Row(
              children: [
                Expanded(
                    child: Text('• ${(l as Map)['nome']}',
                        style: const TextStyle(fontSize: 13))),
                Text(eur(l['valor_cents']),
                    style: const TextStyle(fontSize: 13)),
              ],
            ),
          ),
      ],
    );
  }

  // 2) trabalhos, um por linha, agrupados por dia; toque abre as parcelas
  Widget _trabalhosList(Map<String, dynamic> x) {
    final trabalhos = (x['trabalhos'] as List? ?? const [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    if (trabalhos.isEmpty) {
      return Card(
        color: AppColors.card,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Text('Sem trabalhos neste período.'.tr,
              style: const TextStyle(color: AppColors.textSecondary)),
        ),
      );
    }
    final widgets = <Widget>[];
    String? diaAtual;
    for (final t in trabalhos) {
      final dia = t['dia'] as String? ?? '';
      if (dia != diaAtual) {
        diaAtual = dia;
        widgets.add(Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 2),
          child: Text(_diaBonito(dia),
              style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textSecondary)),
        ));
      }
      final isCorrida = t['tipo'] == 'corrida';
      final isComp = t['tipo'] == 'compensacao';
      widgets.add(ListTile(
        dense: true,
        onTap: () => _abrirDetalhe(t),
        leading: Icon(
          isCorrida
              ? Icons.directions_car
              : (isComp ? Icons.replay : Icons.delivery_dining),
          color: AppColors.primary,
        ),
        title: Text(t['descricao'] as String? ?? '',
            maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text(
          [
            (t['quando_txt'] as String? ?? '').split(' ').last,
            if ((t['pagamento'] as String?) != null) _pagamento(t['pagamento'] as String?),
            if (t['recebeu_em_mao_cents'] != null &&
                (t['recebeu_em_mao_cents'] as num) > 0)
              'recebeste {0} em mão'.trArgs([eur(t['recebeu_em_mao_cents'])]),
          ].where((s) => s.isNotEmpty).join(' · '),
          style: const TextStyle(fontSize: 11),
        ),
        trailing: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(eur(t['ganhou_cents']),
                style: const TextStyle(
                    fontWeight: FontWeight.w800, color: AppColors.success)),
            if (((t['tokens'] as num?) ?? 0) > 0)
              Text('+{0} tokens'.trArgs([t['tokens']]),
                  style: const TextStyle(fontSize: 10, color: AppColors.textSecondary)),
            // M1 08/11: a gorjeta vem só nas parcelas (informativo:true); sem
            // esta linha ficava invisível na lista.
            if (_gorjetaCents(t) > 0)
              Text('+{0} gorjeta'.trArgs([eur(_gorjetaCents(t))]),
                  style: const TextStyle(fontSize: 10, color: AppColors.success)),
          ],
        ),
      ));
    }
    return Card(
      color: AppColors.card,
      child: Column(children: widgets),
    );
  }

  /// Gorjeta do cliente deste trabalho (parcela "Gorjeta do cliente" que o
  /// servidor manda em `parcelas`); 0 se não houver.
  static int _gorjetaCents(Map<String, dynamic> t) {
    for (final p in (t['parcelas'] as List? ?? const [])) {
      if (p is! Map) continue;
      final nome = p['nome'] as String? ?? '';
      final v = p['valor_cents'];
      if (nome.contains('Gorjeta') && v is num && v > 0) return v.toInt();
    }
    return 0;
  }

  void _abrirDetalhe(Map<String, dynamic> t) {
    final parcelas = (t['parcelas'] as List? ?? const [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final cash = ((t['recebeu_em_mao_cents'] as num?) ?? 0) > 0;
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(t['descricao'] as String? ?? '',
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              const SizedBox(height: 2),
              Text(
                '${t['quando_txt'] ?? ''}'
                '${(t['pagamento'] as String?) != null ? ' · ${_pagamento(t['pagamento'] as String?)}' : ''}',
                style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
              ),
              if ((t['de'] as String? ?? '').isNotEmpty ||
                  (t['para'] as String? ?? '').isNotEmpty) ...[
                const SizedBox(height: 8),
                Text('De: {0}'.trArgs([t['de'] ?? '—']), style: const TextStyle(fontSize: 12)),
                Text('Para: {0}'.trArgs([t['para'] ?? '—']), style: const TextStyle(fontSize: 12)),
              ],
              const Divider(height: 20),
              Text('O que ganhaste'.tr, style: const TextStyle(fontWeight: FontWeight.w700)),
              for (final p in parcelas)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Row(
                    children: [
                      Expanded(child: Text(p['nome'] as String? ?? '')),
                      Text(p['tokens'] != null && p['valor_cents'] == null
                          ? '{0} tokens'.trArgs([p['tokens']])
                          : eur(p['valor_cents'])),
                    ],
                  ),
                ),
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Row(
                  children: [
                    Expanded(
                        child: Text('Ganhaste'.tr,
                            style: const TextStyle(fontWeight: FontWeight.w800))),
                    Text(eur(t['ganhou_cents']),
                        style: const TextStyle(
                            fontWeight: FontWeight.w800, color: AppColors.success)),
                  ],
                ),
              ),
              const Divider(height: 20),
              _linha('O cliente pagou'.tr, eur(t['cliente_pagou_cents'])),
              _linha('Parte da Bora'.tr, eur(t['parte_bora_cents'])),
              if (cash) ...[
                const SizedBox(height: 6),
                Text('Dinheiro em mão'.tr, style: const TextStyle(fontWeight: FontWeight.w700)),
                _linha('Recebeste do cliente'.tr, eur(t['recebeu_em_mao_cents'])),
                if (((t['pagou_na_loja_cents'] as num?) ?? 0) > 0)
                  _linha('Pagaste na loja (talão)'.tr, eur(t['pagou_na_loja_cents'])),
                _linha('Fica para ti'.tr, eur(t['ganhou_cents'])),
                _linha('Fica para a Bora (entregas no acerto)'.tr,
                    eur(t['fica_para_a_bora_cents'])),
              ],
              if ((t['nota'] as String?) != null) ...[
                const SizedBox(height: 10),
                Text(t['nota'] as String,
                    style: const TextStyle(fontSize: 11, color: AppColors.textSecondary)),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _linha(String k, String v) => Padding(
        padding: const EdgeInsets.only(top: 3),
        child: Row(children: [
          Expanded(child: Text(k, style: const TextStyle(fontSize: 13))),
          Text(v, style: const TextStyle(fontSize: 13)),
        ]),
      );

  // 3) dinheiro em mão
  Widget _dinheiroEmMaoCard(Map<String, dynamic> d) {
    final linhas = (d['linhas'] as List? ?? const [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    return Card(
      color: AppColors.card,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _linha('Recebeste dos clientes'.tr, eur(d['total_recebido_cents'])),
            _linha('Pagaste nas lojas (talões)'.tr, eur(d['total_pagou_na_loja_cents'])),
            _linha('Fica para ti'.tr, eur(d['total_fica_para_ela_cents'])),
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(children: [
                Expanded(
                    child: Text('É da Bora (abate no acerto)'.tr,
                        style: const TextStyle(fontWeight: FontWeight.w800))),
                Text(eur(d['total_fica_para_a_bora_cents']),
                    style: const TextStyle(
                        fontWeight: FontWeight.w800, color: AppColors.error)),
              ]),
            ),
            const Divider(height: 18),
            for (final l in linhas)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Row(children: [
                  Expanded(
                    child: Text(
                        '${(l['quando_txt'] as String? ?? '')} · ${l['descricao'] ?? ''}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12)),
                  ),
                  Text('{0} → Bora {1}'.trArgs([eur(l['recebeu_do_cliente_cents']), eur(l['fica_para_a_bora_cents'])]),
                      style: const TextStyle(fontSize: 12)),
                ]),
              ),
          ],
        ),
      ),
    );
  }

  // 4) acertos semanais: o último em destaque, os anteriores em lista
  Widget _acertosCard(Map<String, dynamic> x) {
    final acertos = (x['acertos'] as List? ?? const [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final semana = x['semana_em_curso'];
    final semanaMap = semana is Map ? Map<String, dynamic>.from(semana) : null;
    return Card(
      color: AppColors.card,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (semanaMap != null && semanaMap['erro'] == null) ...[
              Text('Esta semana (previsão, fecha na segunda-feira)'.tr,
                  style: const TextStyle(fontWeight: FontWeight.w700)),
              // 21/09/2026 (contas claras C3): as parcelas vêm do servidor
              // (driver_settlement_parcelas) — as MESMAS do recibo semanal por
              // email, com os mesmos nomes e pela mesma ordem. Nada se soma aqui.
              ..._parcelasLinhas(semanaMap['parcelas'],
                  vazio: 'Ainda sem trabalhos esta semana.'.tr),
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Row(children: [
                  Expanded(
                      child: Text(
                          semanaMap['direction'] == 'driver_pays_bora'
                              ? 'Vais entregar à Bora'.tr
                              : 'A Bora vai pagar-te'.tr,
                          style: const TextStyle(fontWeight: FontWeight.w800))),
                  Text(_eurFromEuros(semanaMap['net_balance'], abs: true),
                      style: TextStyle(
                          fontWeight: FontWeight.w800,
                          color: semanaMap['direction'] == 'driver_pays_bora'
                              ? AppColors.error
                              : AppColors.success)),
                ]),
              ),
              const Divider(height: 18),
            ] else if (semanaMap != null) ...[
              Text('Esta semana: — ({0})'.trArgs([semanaMap['erro']]),
                  style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
              const Divider(height: 18),
            ],
            if (acertos.isEmpty)
              Text('Ainda não há acertos fechados.'.tr,
                  style: const TextStyle(color: AppColors.textSecondary))
            else ...[
              _acertoLinha(acertos.first, destaque: true),
              for (final a in acertos.skip(1)) _acertoLinha(a),
            ],
          ],
        ),
      ),
    );
  }

  /// As parcelas do acerto, tal como o servidor as manda (label, qty?,
  /// value_cents) — iguais ao recibo por email. Negativo = sai (ex.: dinheiro
  /// em mão que se devolve à Bora).
  List<Widget> _parcelasLinhas(dynamic parcelas, {required String vazio}) {
    final lista = (parcelas as List? ?? const [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    if (lista.isEmpty) {
      return [
        Text(vazio,
            style: const TextStyle(
                fontSize: 12, color: AppColors.textSecondary)),
      ];
    }
    return [
      for (final p in lista)
        _linha(
          p['qty'] == null ? '${p['label']}' : '${p['label']} ×${p['qty']}',
          _eurSinal(p['value_cents']),
        ),
    ];
  }

  /// Cêntimos com sinal: −€40,00 quando sai, €5,00 quando entra.
  static String _eurSinal(dynamic cents) {
    if (cents == null) return '—';
    final n = (cents as num).toInt();
    return '${n < 0 ? '−' : ''}${eur(n.abs())}';
  }

  /// O servidor devolve o acerto (fórmula oficial) em euros — só se formata.
  static String _eurFromEuros(dynamic v, {bool abs = false}) {
    if (v == null) return '—';
    var d = (v as num).toDouble();
    if (abs) d = d.abs();
    return '${d.toStringAsFixed(2).replaceAll('.', ',')} €';
  }

  Widget _acertoLinha(Map<String, dynamic> a, {bool destaque = false}) {
    final pago = a['estado'] == 'paid' || a['estado'] == 'received';
    final sentido = a['sentido'] as String?;
    final comp = a['comprovativo'];
    final compTxt = comp is Map && comp['estado'] == 'sent'
        ? 'comprovativo enviado para {0}'.trArgs([comp['para'] ?? 'o teu email'.tr])
        : (pago ? 'sem comprovativo por email'.tr : null);
    return Padding(
      padding: EdgeInsets.only(top: destaque ? 0 : 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Expanded(
                child: Text('Semana {0}'.trArgs([a['semana'] ?? '']),
                    style: TextStyle(
                        fontWeight: destaque ? FontWeight.w800 : FontWeight.w600))),
            Text(eur(a['liquido_cents'] == null ? null : (a['liquido_cents'] as num).abs()),
                style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: destaque ? 18 : 14,
                    color: sentido == 'driver_pays_bora'
                        ? AppColors.error
                        : AppColors.success)),
          ]),
          Text(
            [
              sentido == 'driver_pays_bora' ? 'tu entregas à Bora'.tr : 'a Bora paga-te'.tr,
              pago
                  ? 'pago a {0}{1}'.trArgs([a['pago_em_txt'] ?? '—', a['metodo'] != null ? ' ${'por {0}'.trArgs([_pagamento(a['metodo'] as String?)])}' : ''])
                  : 'por pagar'.tr,
              if ((a['referencia'] as String?)?.isNotEmpty ?? false)
                'ref. ${a['referencia']}',
              if (compTxt != null) compTxt,
            ].join(' · '),
            style: const TextStyle(fontSize: 11, color: AppColors.textSecondary),
          ),
          // As parcelas do recibo (mesmos nomes, mesma ordem, vindas do
          // servidor). O último acerto mostra-as sempre; os anteriores ao toque.
          if (destaque || _acertosAbertos.contains('${a['id']}'))
            Padding(
              padding: const EdgeInsets.only(top: 4, left: 8),
              child: Column(
                children: _parcelasLinhas(a['parcelas'],
                    vazio: 'Sem parcelas nesta semana.'.tr),
              ),
            )
          else
            InkWell(
              onTap: () =>
                  setState(() => _acertosAbertos.add('${a['id']}')),
              child: Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text('ver parcelas'.tr,
                    style: const TextStyle(
                        fontSize: 11,
                        color: AppColors.primary,
                        decoration: TextDecoration.underline)),
              ),
            ),
        ],
      ),
    );
  }

  /// Acertos antigos cujas parcelas o utilizador abriu.
  final Set<String> _acertosAbertos = {};

  // 5) talões
  Widget _taloesCard(List taloes) {
    return Card(
      color: AppColors.card,
      child: Column(
        children: [
          for (final r in taloes)
            ListTile(
              dense: true,
              leading: Icon(
                (r as Map)['estado'] == 'pending_admin'
                    ? Icons.hourglass_top
                    : Icons.receipt_long,
                color: r['estado'] == 'pending_admin'
                    ? AppColors.warning
                    : AppColors.primary,
              ),
              title: Text(r['texto'] as String? ?? ''),
              subtitle: Text('pedido {0}'.trArgs([(r['pedido'] as String? ?? '').substring(0, 8)]),
                  style: const TextStyle(fontSize: 11)),
              trailing: Text(eur(r['valor_cents']),
                  style: const TextStyle(fontWeight: FontWeight.w700)),
            ),
        ],
      ),
    );
  }

  Widget _periodoSelector() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        for (final n in const [4, 8, 12])
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: ChoiceChip(
              label: Text('{0} semanas'.trArgs([n])),
              selected: _semanas == n,
              onSelected: (_) {
                setState(() => _semanas = n);
                _load();
              },
            ),
          ),
      ],
    );
  }
}
