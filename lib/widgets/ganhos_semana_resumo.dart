// Ganhos simples (04/12/2026, missão ganhos-simples-2026-12-04).
//
// O topo do ecrã Ganhos, igual à Uber Driver: semana com setas, total grande,
// gráfico seg–dom, dois números, tipos de trabalho, UM cartão de acerto e a
// lista curta dos trabalhos. O MESMO widget aparece no painel admin, na ficha
// do estafeta (admin: true), para o Danilo ver o que o estafeta vê.
//
// Regra dura: a app NÃO faz contas de dinheiro. Os totais por dia vêm de
// `meus_ganhos_semana` (só leitura) e o acerto vem de `extrato_prestador`
// (estafeta) ou `meu_acerto_semanal` (outros papéis). Aqui só se formata.

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/app_colors.dart';
import '../services/tvde_visibilidade.dart';
import '../l10n/tr.dart';
import '../utils/euros.dart' as euros;

const Color _verde = Color(0xFF16A34A);
const Color _laranja = Color(0xFFF97316);

class GanhosSemanaResumo extends StatefulWidget {
  const GanhosSemanaResumo({
    super.key,
    this.userId,
    this.admin = false,
    this.dadosDeTeste,
    this.extratoDeTeste,
  });

  /// Só para os testes: a resposta de `meus_ganhos_semana` e do
  /// `extrato_prestador`, sem ir ao servidor.
  @visibleForTesting
  final Map<String, dynamic>? dadosDeTeste;
  @visibleForTesting
  final Map<String, dynamic>? extratoDeTeste;

  /// Admin: a pessoa de quem se vêem os ganhos. `null` = eu.
  final String? userId;

  /// Painel admin (PT-BR, sem os botões da pessoa).
  final bool admin;

  @override
  State<GanhosSemanaResumo> createState() => GanhosSemanaResumoState();
}

class GanhosSemanaResumoState extends State<GanhosSemanaResumo> {
  Map<String, dynamic>? _d;
  bool _aCarregar = true;
  String? _erro;
  String? _semana; // segunda-feira pedida; null = a atual
  int? _diaSel;
  int _mostrar = 5;
  bool _verComo = false;

  /// Acerto: extrato do estafeta (semana em curso + acertos fechados).
  Map<String, dynamic>? _extrato;

  /// Acerto de quem não é estafeta (limpeza, lavagem): vista unificada.
  List<Map<String, dynamic>> _acertosOutros = const [];

  @override
  void initState() {
    super.initState();
    final teste = widget.dadosDeTeste;
    if (teste != null) {
      _extrato = widget.extratoDeTeste;
      _aplicar(teste);
      return;
    }
    recarregar();
  }

  void _aplicar(Map<String, dynamic> m) {
    _d = m;
    _semana = m['semana_inicio'] as String?;
    _aCarregar = false;
    _mostrar = 5;
    // Abre já no dia de hoje (semana atual) — como a Uber.
    final dias = (m['dias'] as List?) ?? const [];
    final hoje = m['hoje'];
    final i = dias.indexWhere((e) => (e as Map)['dia'] == hoje);
    _diaSel = (m['e_semana_atual'] == true && i >= 0) ? i : null;
  }

  SupabaseClient get _sb => Supabase.instance.client;

  /// Volta a ler tudo (semana mostrada + acerto). Chamado também pelo ecrã
  /// depois de converter tokens, para o acerto mostrar o valor novo.
  Future<void> recarregar() async {
    await Future.wait([_lerSemana(_semana), _lerAcerto()]);
  }

  Future<void> _lerSemana(String? semana) async {
    setState(() {
      _aCarregar = true;
      _erro = null;
    });
    try {
      final r = await _sb.rpc('meus_ganhos_semana', params: {
        if (semana != null) 'p_semana': semana,
        if (widget.userId != null) 'p_user_id': widget.userId,
      });
      final m = Map<String, dynamic>.from(r as Map);
      if (m['ok'] != true) throw Exception(m['error'] ?? 'sem dados');
      if (!mounted) return;
      setState(() => _aplicar(m));
    } catch (e) {
      debugPrint('[GanhosSemana] meus_ganhos_semana: $e');
      if (!mounted) return;
      setState(() {
        _aCarregar = false;
        _erro = widget.admin
            ? 'Não foi possível carregar os ganhos da semana.'.tr
            : 'Não foi possível carregar os ganhos. Verifica a ligação e tenta de novo.'.tr;
      });
    }
  }

  Future<void> _lerAcerto() async {
    try {
      final r = await _sb.rpc('extrato_prestador', params: {
        'p_semanas': 10,
        if (widget.userId != null) 'p_user_id': widget.userId,
      });
      if (r is Map && r['ok'] == true) {
        _extrato = Map<String, dynamic>.from(r);
      }
    } catch (e) {
      debugPrint('[GanhosSemana] extrato_prestador: $e');
    }
    // Quem não é estafeta (só limpeza/lavagem) tem o acerto na vista
    // unificada. Só a própria pessoa a consegue ler.
    if (widget.userId == null) {
      try {
        final a = await _sb.rpc('meu_acerto_semanal', params: {'p_semanas': 10});
        _acertosOutros = ((a as List?) ?? const [])
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
      } catch (e) {
        debugPrint('[GanhosSemana] meu_acerto_semanal: $e');
      }
    }
    if (mounted) setState(() {});
  }

  void _mudarSemana(int dias) {
    final s = _semana;
    if (s == null) return;
    final d = DateTime.parse(s).add(Duration(days: dias));
    final iso = '${d.year.toString().padLeft(4, '0')}-'
        '${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    _lerSemana(iso);
  }

  // ─── textos ───────────────────────────────────────────────────────────

  String _eur(num? cents) => euros.eurCents(cents ?? 0);

  static Map<String, String> get _diaInteiro => {
    'seg': 'Segunda'.tr,
    'ter': 'Terça'.tr,
    'qua': 'Quarta'.tr,
    'qui': 'Quinta'.tr,
    'sex': 'Sexta'.tr,
    'sáb': 'Sábado'.tr,
    'dom': 'Domingo'.tr,
  };

  static String _ddmm(String iso) =>
      iso.length >= 10 ? '${iso.substring(8, 10)}/${iso.substring(5, 7)}' : iso;

  static String _mbway(String? n) {
    final d = (n ?? '').replaceAll(RegExp(r'\D'), '');
    if (d.length != 9) return n ?? '';
    return '${d.substring(0, 3)} ${d.substring(3, 6)} ${d.substring(6)}';
  }

  String _trabalhos(int n) => n == 1 ? '1 trabalho'.tr : '{0} trabalhos'.trArgs([n]);

  // ─── UI ───────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final d = _d;
    if (d == null) {
      if (_aCarregar) {
        return const Padding(
          padding: EdgeInsets.all(32),
          child: Center(child: CircularProgressIndicator()),
        );
      }
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              Text(_erro ?? '', textAlign: TextAlign.center),
              const SizedBox(height: 8),
              OutlinedButton(
                  onPressed: recarregar, child: Text('Tentar de novo'.tr)),
            ],
          ),
        ),
      );
    }
    final dias = ((d['dias'] as List?) ?? const [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _cabecalho(d),
        const SizedBox(height: 8),
        _GraficoSemana(
          dias: dias,
          selecionado: _diaSel,
          aoTocar: (i) => setState(() => _diaSel = _diaSel == i ? null : i),
        ),
        _detalheDoDia(dias),
        const SizedBox(height: 12),
        _numeros(d),
        const SizedBox(height: 16),
        _porTipo(d),
        const SizedBox(height: 16),
        _cartaoAcerto(d),
        const SizedBox(height: 16),
        _listaTrabalhos(d),
      ],
    );
  }

  Widget _cabecalho(Map<String, dynamic> d) {
    final tokens = (d['tokens'] as num?)?.toInt() ?? 0;
    final seguinte = d['tem_semana_seguinte'] == true;
    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            IconButton(
              tooltip: widget.admin ? 'Semana anterior'.tr : 'Semana anterior'.tr,
              onPressed: _aCarregar ? null : () => _mudarSemana(-7),
              icon: const Icon(Icons.chevron_left),
            ),
            Text('${d['semana_txt'] ?? ''}',
                key: const ValueKey('ganhos_semana_txt'),
                style:
                    const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
            IconButton(
              tooltip: 'Semana seguinte'.tr,
              onPressed: (!seguinte || _aCarregar) ? null : () => _mudarSemana(7),
              icon: const Icon(Icons.chevron_right),
            ),
          ],
        ),
        if (_aCarregar)
          const LinearProgressIndicator(minHeight: 2)
        else
          const SizedBox(height: 2),
        const SizedBox(height: 6),
        Text(_eur(d['total_cents'] as num?),
            key: const ValueKey('ganhos_total_semana'),
            style: const TextStyle(
                fontSize: 36, fontWeight: FontWeight.w800, height: 1.1)),
        if (tokens > 0)
          Text('+{0} tokens'.trArgs([tokens]),
              style: const TextStyle(
                  fontSize: 13, fontWeight: FontWeight.w600, color: _laranja)),
      ],
    );
  }

  Widget _detalheDoDia(List<Map<String, dynamic>> dias) {
    final i = _diaSel;
    if (i == null || i >= dias.length) {
      return Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Text(
          widget.admin
              ? 'Toque numa barra para ver o dia.'.tr
              : 'Toca numa barra para ver o dia.'.tr,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
        ),
      );
    }
    final dia = dias[i];
    final n = (dia['trabalhos'] as num?)?.toInt() ?? 0;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Text(
        '${_diaInteiro[dia['rotulo']] ?? dia['rotulo']}, ${_ddmm('${dia['dia']}')}'
        ' · ${_eur(dia['total_cents'] as num?)} · ${_trabalhos(n)}',
        key: const ValueKey('ganhos_dia_detalhe'),
        textAlign: TextAlign.center,
        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
      ),
    );
  }

  Widget _numeros(Map<String, dynamic> d) {
    final n = (d['trabalhos'] as num?)?.toInt() ?? 0;
    final tokens = (d['tokens'] as num?)?.toInt() ?? 0;
    final online = d['online_min'];
    Widget caixa(String valor, String rotulo, {Color? cor}) => Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 10),
            decoration: BoxDecoration(
              color: AppColors.card,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.divider),
            ),
            child: Column(
              children: [
                Text(valor,
                    style: TextStyle(
                        fontSize: 20, fontWeight: FontWeight.w800, color: cor)),
                Text(rotulo,
                    style: const TextStyle(
                        fontSize: 12, color: AppColors.textSecondary)),
              ],
            ),
          ),
        );
    return Row(
      children: [
        caixa('$n', 'Trabalhos'.tr),
        const SizedBox(width: 8),
        caixa('$tokens', 'Tokens ganhos'.tr, cor: _laranja),
        // "Online" só quando o servidor tiver um registo fiável (hoje não tem).
        if (online is num) ...[
          const SizedBox(width: 8),
          caixa('${online ~/ 60}h ${online % 60}m', 'Online'.tr),
        ],
      ],
    );
  }

  Widget _titulo(String t) => Padding(
        padding: const EdgeInsets.only(left: 4, bottom: 6),
        child: Text(t,
            style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: AppColors.textSecondary)),
      );

  static IconData _icone(String papel) => switch (papel) {
        'limpeza' => Icons.cleaning_services_outlined,
        'lavagem' => Icons.local_car_wash_outlined,
        'casa' => Icons.handyman_outlined,
        'gorjetas' => Icons.volunteer_activism_outlined,
        _ => Icons.delivery_dining_outlined,
      };

  Widget _porTipo(Map<String, dynamic> d) {
    final linhas = ((d['por_papel'] as List?) ?? const [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    if (linhas.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _titulo('Por tipo de trabalho'.tr),
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            child: Column(
              children: [
                for (final l in linhas)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      children: [
                        Icon(_icone('${l['papel']}'),
                            size: 20, color: AppColors.textSecondary),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            (l['papel'] == 'entregas' && TvdeVisibilidade.aberto)
                                ? 'Entregas e corridas'.tr
                                : '${l['titulo']}',
                            style: const TextStyle(fontSize: 14),
                          ),
                        ),
                        if (l['papel'] != 'gorjetas')
                          Padding(
                            padding: const EdgeInsets.only(right: 10),
                            child: Text(
                                _trabalhos((l['trabalhos'] as num?)?.toInt() ?? 0),
                                style: const TextStyle(
                                    fontSize: 12,
                                    color: AppColors.textSecondary)),
                          ),
                        Text(_eur(l['total_cents'] as num?),
                            style: const TextStyle(
                                fontSize: 14, fontWeight: FontWeight.w700)),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  // ─── O acerto: UMA frase ────────────────────────────────────────────────

  /// Devolve (frase, cor, parcelas[label, cents], nota) para a semana mostrada.
  ({String frase, Color cor, List<(String, num?)> parcelas, String? nota})?
      _acertoDaSemana(Map<String, dynamic> d) {
    final semana = '${d['semana_inicio']}';
    final atual = d['e_semana_atual'] == true;
    final mb = _mbway(d['bora_mbway'] as String?);
    final adm = widget.admin;
    List<(String, num?)> parc(dynamic lista) => ((lista as List?) ?? const [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .map((p) => (
              p['qty'] == null ? '${p['label']}' : '${p['label']} (${p['qty']})',
              p['value_cents'] as num?
            ))
        .toList();

    final x = _extrato;
    if (x != null) {
      if (atual) {
        final s = x['semana_em_curso'];
        if (s is Map && s['erro'] == null && s['net_balance'] != null) {
          final net = ((s['net_balance'] as num).toDouble() * 100).round();
          final dir = s['direction'];
          if (dir == 'driver_pays_bora' && net != 0) {
            return (
              frase: adm
                  ? 'Ele deve {0} à Bora — MB Way {1}'.trArgs([_eur(net.abs()), mb])
                  : 'Deves {0} à Bora — MB Way {1}'.trArgs([_eur(net.abs()), mb]),
              cor: AppColors.error,
              parcelas: parc(s['parcelas']),
              nota: 'Previsão: a semana fecha no domingo.'.tr,
            );
          }
          if (net == 0) {
            return (
              frase: 'Esta semana não há nada a acertar.'.tr,
              cor: AppColors.textSecondary,
              parcelas: parc(s['parcelas']),
              nota: null,
            );
          }
          return (
            frase: adm
                ? 'A Bora paga {0} na segunda-feira'.trArgs([_eur(net.abs())])
                : 'A Bora paga-te {0} na segunda-feira'.trArgs([_eur(net.abs())]),
            cor: _verde,
            parcelas: parc(s['parcelas']),
            nota: 'Previsão: a semana fecha no domingo.'.tr,
          );
        }
      }
      final acertos = ((x['acertos'] as List?) ?? const [])
          .map((e) => Map<String, dynamic>.from(e as Map));
      for (final a in acertos) {
        if ('${a['week_start']}'.startsWith(semana)) {
          final v = ((a['liquido_cents'] as num?) ?? 0).abs();
          final pago = a['estado'] == 'paid' || a['estado'] == 'received';
          final deve = a['sentido'] == 'driver_pays_bora';
          final quando = a['pago_em_txt'] ?? '';
          final String frase;
          if (deve) {
            frase = pago
                ? (adm
                    ? 'Ele entregou {0} à Bora a {1}'.trArgs([_eur(v), quando])
                    : 'Entregaste {0} à Bora a {1}'.trArgs([_eur(v), quando]))
                : (adm
                    ? 'Ele deve {0} à Bora — MB Way {1}'.trArgs([_eur(v), mb])
                    : 'Deves {0} à Bora — MB Way {1}'.trArgs([_eur(v), mb]));
          } else {
            frase = pago
                ? (adm
                    ? 'A Bora pagou {0} a {1}'.trArgs([_eur(v), quando])
                    : 'A Bora pagou-te {0} a {1}'.trArgs([_eur(v), quando]))
                : (adm
                    ? 'A Bora paga {0} (por pagar)'.trArgs([_eur(v)])
                    : 'A Bora paga-te {0} (por pagar)'.trArgs([_eur(v)]));
          }
          return (
            frase: frase,
            cor: deve && !pago ? AppColors.error : _verde,
            parcelas: parc(a['parcelas']),
            nota: null,
          );
        }
      }
    }

    // Limpeza / lavagem (sem extrato de estafeta): a vista unificada.
    for (final a in _acertosOutros) {
      if ('${a['semana']}'.startsWith(semana)) {
        final total = ((a['total_cents'] as num?) ?? 0).abs();
        final deve = a['sentido'] == 'pessoa_deve';
        final pago = a['tudo_pago'] == true;
        final det = (a['detalhe'] as Map?)?.cast<String, dynamic>() ?? {};
        final parcelas = <(String, num?)>[
          for (final e in det.entries)
            (
              switch (e.key) {
                'cleaner' => 'Limpeza'.tr,
                'washer' => 'Lavagem de carros'.tr,
                'handyman' => 'Casa e manutenção'.tr,
                'driver' => 'Entregas'.tr,
                _ => e.key,
              },
              (e.value as Map)['liquido_cents'] as num?
            ),
          if (((a['divida_cents'] as num?) ?? 0) != 0)
            ('Dinheiro da Bora que ficou contigo'.tr, -((a['divida_cents'] as num).abs())),
        ];
        if (total == 0) {
          return (
            frase: 'Esta semana não há nada a acertar.'.tr,
            cor: AppColors.textSecondary,
            parcelas: parcelas,
            nota: null,
          );
        }
        return (
          frase: deve
              ? 'Deves {0} à Bora — MB Way {1}'.trArgs([_eur(total), mb])
              : pago
                  ? 'A Bora já te pagou {0}'.trArgs([_eur(total)])
                  : 'A Bora paga-te {0} na segunda-feira'.trArgs([_eur(total)]),
          cor: deve ? AppColors.error : _verde,
          parcelas: parcelas,
          nota: null,
        );
      }
    }
    return null;
  }

  Widget _cartaoAcerto(Map<String, dynamic> d) {
    final a = _acertoDaSemana(d);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _titulo('Acerto da semana'.tr),
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  a?.frase ?? 'Ainda não há acerto para esta semana.'.tr,
                  key: const ValueKey('ganhos_acerto_frase'),
                  style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: a?.cor ?? AppColors.textSecondary),
                ),
                if (a?.nota != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(a!.nota!,
                        style: const TextStyle(
                            fontSize: 12, color: AppColors.textSecondary)),
                  ),
                if (a != null && a.parcelas.isNotEmpty) ...[
                  TextButton(
                    style: TextButton.styleFrom(
                        padding: EdgeInsets.zero,
                        alignment: Alignment.centerLeft),
                    onPressed: () => setState(() => _verComo = !_verComo),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                              widget.admin
                                  ? 'Ver como chegamos a este valor'.tr
                                  : 'Ver como chegámos a este valor'.tr,
                              overflow: TextOverflow.ellipsis),
                        ),
                        Icon(_verComo ? Icons.expand_less : Icons.expand_more,
                            size: 18),
                      ],
                    ),
                  ),
                  if (_verComo)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Column(
                        children: [
                          for (final p in a.parcelas)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 3),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                      child: Text(p.$1,
                                          style: const TextStyle(fontSize: 13))),
                                  const SizedBox(width: 12),
                                  Text(
                                    p.$2 == null
                                        ? '—'
                                        : '${p.$2! < 0 ? '−' : ''}${_eur(p.$2!.abs())}',
                                    style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                        color: (p.$2 ?? 0) < 0
                                            ? AppColors.error
                                            : AppColors.textPrimary),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                ] else
                  const SizedBox(height: 8),
              ],
            ),
          ),
        ),
      ],
    );
  }

  // ─── Trabalhos desta semana: uma linha cada ─────────────────────────────

  Widget _listaTrabalhos(Map<String, dynamic> d) {
    final lista = ((d['lista'] as List?) ?? const [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final atual = d['e_semana_atual'] == true;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _titulo(atual ? 'Trabalhos desta semana'.tr : 'Trabalhos da semana'.tr),
        Card(
          margin: EdgeInsets.zero,
          child: lista.isEmpty
              ? Padding(
                  padding: const EdgeInsets.all(14),
                  child: Text('Sem trabalhos nesta semana.'.tr,
                      style: const TextStyle(color: AppColors.textSecondary)),
                )
              : Column(
                  children: [
                    for (final t in lista.take(_mostrar)) _linhaTrabalho(t),
                    if (lista.length > _mostrar)
                      TextButton(
                        key: const ValueKey('ganhos_ver_mais'),
                        onPressed: () => setState(() => _mostrar += 10),
                        child: Text('Ver mais ({0})'.trArgs([lista.length - _mostrar])),
                      ),
                  ],
                ),
        ),
      ],
    );
  }

  Widget _linhaTrabalho(Map<String, dynamic> t) {
    var desc = '${t['descricao'] ?? ''}';
    // "Entrega · Burger King" -> "Burger King" (o tipo já está no ícone).
    for (final p in ['Entrega · ', 'Corrida · ']) {
      if (desc.startsWith(p)) desc = desc.substring(p.length);
    }
    final tokens = (t['tokens'] as num?)?.toInt() ?? 0;
    final mao = (t['recebeu_em_mao_cents'] as num?)?.toInt() ?? 0;
    final partes = [
      '${t['quando_txt']}',
      desc,
      _eur(t['ganhou_cents'] as num?),
      if (tokens > 0) '+{0} tokens'.trArgs([tokens]),
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(_icone('${t['papel']}'),
                size: 18, color: AppColors.textSecondary),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(partes.join(' · '),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13)),
                if (mao > 0)
                  Text(
                      widget.admin
                          ? 'Recebeu em mão: {0}'.trArgs([_eur(mao)])
                          : 'Recebeste em mão: {0}'.trArgs([_eur(mao)]),
                      style: const TextStyle(
                          fontSize: 11, color: AppColors.textSecondary)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Gráfico de barras seg–dom (estilo Uber Driver): uma barra por dia, verde,
/// linha tracejada no melhor dia com o valor escrito. Tocar numa barra
/// escolhe o dia. Sem pacote de gráficos: só caixas e uma linha pintada.
class _GraficoSemana extends StatelessWidget {
  const _GraficoSemana({
    required this.dias,
    required this.selecionado,
    required this.aoTocar,
  });

  final List<Map<String, dynamic>> dias;
  final int? selecionado;
  final ValueChanged<int> aoTocar;

  static const double _altura = 120;
  static const double _topo = 22; // espaço para o valor do melhor dia

  @override
  Widget build(BuildContext context) {
    final valores =
        dias.map((d) => (d['total_cents'] as num?)?.toInt() ?? 0).toList();
    final melhor = valores.isEmpty ? 0 : valores.reduce((a, b) => a > b ? a : b);
    const util = _altura - _topo;
    return SizedBox(
      height: _altura + 22,
      child: Stack(
        children: [
          if (melhor > 0) ...[
            Positioned(
              left: 0,
              right: 0,
              top: _topo,
              child: CustomPaint(
                size: const Size(double.infinity, 1),
                painter: _Tracejado(),
              ),
            ),
            Positioned(
              right: 0,
              top: 2,
              child: Text(euros.eurCents(melhor),
                  style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textSecondary)),
            ),
          ],
          Positioned.fill(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (var i = 0; i < dias.length; i++)
                  Expanded(
                    child: GestureDetector(
                      key: ValueKey('ganhos_barra_$i'),
                      behavior: HitTestBehavior.opaque,
                      onTap: () => aoTocar(i),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          Container(
                            margin: const EdgeInsets.symmetric(horizontal: 6),
                            height: valores[i] <= 0 || melhor <= 0
                                ? 3
                                : (valores[i] / melhor * util).clamp(3, util),
                            decoration: BoxDecoration(
                              color: valores[i] <= 0
                                  ? AppColors.divider
                                  : (selecionado == null || selecionado == i)
                                      ? _verde
                                      : _verde.withValues(alpha: 0.4),
                              borderRadius: const BorderRadius.vertical(
                                  top: Radius.circular(4)),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text('${dias[i]['rotulo']}',
                              style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: selecionado == i
                                      ? FontWeight.w800
                                      : FontWeight.w500,
                                  color: selecionado == i
                                      ? AppColors.textPrimary
                                      : AppColors.textSecondary)),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Tracejado extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = AppColors.textSecondary.withValues(alpha: 0.6)
      ..strokeWidth = 1;
    const traco = 5.0, espaco = 4.0;
    var x = 0.0;
    while (x < size.width) {
      canvas.drawLine(Offset(x, 0), Offset((x + traco).clamp(0, size.width), 0), p);
      x += traco + espaco;
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
