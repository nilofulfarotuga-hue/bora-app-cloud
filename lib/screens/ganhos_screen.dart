import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/app_colors.dart';
import '../config/bora_tema.dart';
import '../config/business_rules.dart' show BRTokens;
import '../widgets/bora/bora_screen_app_bar.dart';
import '../widgets/bora_support_fab.dart';
import '../widgets/extrato_prestador_section.dart';
import '../widgets/ganhos_semana_resumo.dart';
import '../widgets/gorjetas_recebidas_section.dart';
import '../widgets/levantar_ja_cartao.dart';
import '../widgets/passa_recibo_ao_cliente.dart';
import '../widgets/recibo_verde_secao.dart';
// M10 2.14 iii (09/11/2026): preços no formato de Portugal ("2,50 €"),
// só a forma de mostrar — os valores são os mesmos.
import '../utils/euros.dart' as euros;
import '../utils/hora_lisboa.dart';
import '../l10n/tr.dart';

/// Icone de uma linha do extracto de ganhos (`driver_earnings_summary`).
/// [17/10/2026] A compensacao de corrida TVDE cancelada vem com tipo `entrega`
/// (categoria do servidor): reconhece-se pela descricao e leva o carro.
IconData iconeDoGanho(Map<String, dynamic> linha) {
  final tipo = linha['tipo'] as String? ?? '';
  final descricao = (linha['descricao'] as String? ?? '').trimLeft();
  if (descricao.startsWith('Compensação · corrida')) {
    return Icons.directions_car_outlined;
  }
  return switch (tipo) {
    'tvde' => Icons.directions_car_outlined,
    'tokens' => Icons.monetization_on_outlined,
    'favor_entrega' => Icons.shopping_bag_outlined,
    _ => Icons.delivery_dining_outlined,
  };
}

/// O erro do servidor ao converter tokens em português simples, nunca em
/// código (Bloco T, 04/12/2026).
String erroConversaoEmPortugues(String msg, {num maxEurSemana = 10}) {
  if (msg.contains('token_withdrawal_weekly_eur_cap_exceeded')) {
    final teto = maxEurSemana == maxEurSemana.roundToDouble()
        ? '${maxEurSemana.round()} €'
        : euros.eur(maxEurSemana);
    return 'Já converteste o máximo de {0} desta semana. Volta na segunda-feira.'.trArgs([teto]);
  }
  if (msg.contains('token_withdrawal_weekly_cap_exceeded')) {
    return 'Já converteste o máximo desta semana. Volta na segunda-feira.'.tr;
  }
  if (msg.contains('INSUFFICIENT_TOKENS')) {
    return 'Não tens tokens suficientes.'.tr;
  }
  return 'Não foi possível converter os tokens. Tenta de novo.'.tr;
}

/// GANHOS — um ecra so, para quem trabalha no que for.
///
/// 04/12/2026 (missão ganhos-simples): o Danilo abriu este ecrã e achou-o
/// confuso demais — Hoje, Esta semana, Acerto, lista longa, "Contas com a
/// Bora" com 9 linhas, trabalhos um a um, talões, 10 semanas de acertos,
/// gorjetas, tokens e prioridade, tudo aberto e empilhado. Agora é como a
/// Uber Driver, de cima para baixo:
///   1. semana com setas, total grande, tokens da semana, gráfico seg–dom;
///   2. dois números (trabalhos, tokens) — "Online" só com registo fiável;
///   3. por tipo de trabalho (os papéis em que a pessoa está inscrita);
///   4. UM cartão de acerto com uma frase e as parcelas fechadas;
///   5. trabalhos desta semana, uma linha cada (5 + "Ver mais");
///   6. tokens numa linha + "Converter"; a prioridade atrás de um botão;
///   7. "Histórico e detalhes", fechado, com o resto.
/// Tudo o que é dinheiro vem do servidor (`meus_ganhos_semana`,
/// `extrato_prestador`); o ecrã só mostra.
class GanhosScreen extends StatefulWidget {
  const GanhosScreen({super.key});

  @override
  State<GanhosScreen> createState() => _GanhosScreenState();
}

class _GanhosScreenState extends State<GanhosScreen> {
  final _resumoKey = GlobalKey<GanhosSemanaResumoState>();
  final _levantarKey = GlobalKey<LevantarJaCartaoState>();

  /// So o estafeta tem tokens, prioridade e extrato.
  bool _souEstafeta = false;

  // ─── tokens (estafeta) ──────────────────────────────────────────────
  int _tokens = 0;
  int _convertidosSemanaTokens = 0;
  int _convertidosSemanaCents = 0;
  int _podeConverterTokens = 0;
  int _podeConverterCents = 0;
  double _valorToken = BRTokens.TOKEN_VALUE_EUR;
  num _maxEurSemana = 10;
  bool _tokensLidos = false;

  /// Mensagem verde depois de converter ("Convertidos ... Entram no acerto").
  String? _msgConversao;
  bool _aConverter = false;

  // ─── prioridade (estafeta) ──────────────────────────────────────────
  DateTime? _priorityUntil;
  final Map<String, int> _priorityCosts = {
    '5min': 50,
    '10min': 90,
    '15min': 125,
    '1hour': 400,
  };
  Timer? _relogio;

  @override
  void initState() {
    super.initState();
    _carregarEstafeta();
    // A contagem "faltam X min" da prioridade anda sozinha.
    _relogio = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted && _priorityRemaining != null) setState(() {});
    });
  }

  @override
  void dispose() {
    _relogio?.cancel();
    super.dispose();
  }

  SupabaseClient get _sb => Supabase.instance.client;

  Future<void> _recarregarTudo() async {
    await Future.wait([
      _resumoKey.currentState?.recarregar() ?? Future.value(),
      _levantarKey.currentState?.recarregar() ?? Future.value(),
      _carregarEstafeta(),
    ]);
  }

  /// Linha do estafeta (prioridade) + tokens. Quem não tem linha em
  /// `drivers` não vê tokens nem prioridade.
  Future<void> _carregarEstafeta() async {
    final uid = _sb.auth.currentUser?.id;
    if (uid == null) return;
    try {
      // F5.4 (doença id/user_id): tolerante às duas chaves.
      final driverRow = await _sb
          .from('drivers')
          .select('priority_until')
          .or('id.eq.$uid,user_id.eq.$uid')
          .maybeSingle();
      if (driverRow == null) return;
      final pu = driverRow['priority_until'] as String?;
      _priorityUntil = pu != null ? DateTime.tryParse(pu) : null;
      _souEstafeta = true;
    } catch (e) {
      debugPrint('[Ganhos] drivers: $e');
      return;
    }
    await _carregarTokens(uid);
    try {
      final cfgRows = await _sb.from('token_config').select('key, value').inFilter(
          'key', [
        'priority_5min_cost',
        'priority_10min_cost',
        'priority_15min_cost',
        'priority_1hour_cost',
      ]);
      for (final row in (cfgRows as List)) {
        final k = row['key'] as String?;
        final v = (row['value'] as num?)?.toInt();
        if (k == null || v == null) continue;
        if (k == 'priority_5min_cost') _priorityCosts['5min'] = v;
        if (k == 'priority_10min_cost') _priorityCosts['10min'] = v;
        if (k == 'priority_15min_cost') _priorityCosts['15min'] = v;
        if (k == 'priority_1hour_cost') _priorityCosts['1hour'] = v;
      }
    } catch (_) {
      // fica com os valores de sempre
    }
    if (mounted) setState(() {});
  }

  /// Saldo de tokens e quanto ainda se pode converter AGORA.
  ///
  /// Bloco T (04/12/2026): depois de converter, o ecrã ficava com o número
  /// antigo porque esta leitura não se repetia — agora repete-se sempre.
  /// O número "até X tokens" vem da RPC só de leitura
  /// `driver_tokens_conversao_estado` (mesmas regras do servidor). Enquanto
  /// ela não estiver aplicada, faz-se a mesma conta com os mesmos dados que
  /// o servidor usa (as regras de `driver_convert_tokens`, que é quem decide).
  Future<void> _carregarTokens(String uid) async {
    try {
      final r = await _sb.rpc('driver_tokens_conversao_estado');
      if (r is Map && r['ok'] == true) {
        _tokens = (r['saldo_tokens'] as num?)?.toInt() ?? 0;
        _convertidosSemanaTokens =
            (r['convertidos_semana_tokens'] as num?)?.toInt() ?? 0;
        _convertidosSemanaCents =
            (r['convertidos_semana_cents'] as num?)?.toInt() ?? 0;
        _podeConverterTokens = (r['pode_converter_tokens'] as num?)?.toInt() ?? 0;
        _podeConverterCents = (r['pode_converter_cents'] as num?)?.toInt() ?? 0;
        _valorToken = (r['valor_token_eur'] as num?)?.toDouble() ?? _valorToken;
        _maxEurSemana = (r['max_eur_semana'] as num?) ?? _maxEurSemana;
        _tokensLidos = true;
        if (mounted) setState(() {});
        return;
      }
    } catch (e) {
      debugPrint('[Ganhos] driver_tokens_conversao_estado (ainda sem ela?): $e');
    }
    await _carregarTokensReserva(uid);
  }

  Future<void> _carregarTokensReserva(String uid) async {
    try {
      final saldo = await _sb.rpc('get_user_tokens', params: {'p_user_id': uid});
      _tokens = (saldo as num?)?.toInt() ?? 0;

      num pct = 50;
      num maxEur = 10;
      num valorX100 = 50;
      try {
        final cfg = await _sb.from('platform_settings').select('key, value').inFilter(
            'key', [
          'token_withdrawal_max_pct_weekly',
          'token_withdrawal_max_eur_weekly',
          'token_value_cents_x100',
        ]);
        for (final row in (cfg as List)) {
          final v = num.tryParse('${row['value']}'.replaceAll('"', ''));
          if (v == null) continue;
          switch (row['key']) {
            case 'token_withdrawal_max_pct_weekly':
              pct = v;
            case 'token_withdrawal_max_eur_weekly':
              maxEur = v;
            case 'token_value_cents_x100':
              valorX100 = v;
          }
        }
      } catch (_) {/* valores de sempre */}
      _valorToken = valorX100 / 10000.0;
      _maxEurSemana = maxEur;

      // A mesma semana do servidor (date_trunc('week', now()) em UTC).
      final now = DateTime.now().toUtc();
      final inicio = DateTime.utc(now.year, now.month, now.day - (now.weekday - 1));
      final rows = await _sb
          .from('driver_transactions')
          .select('amount')
          .eq('driver_id', uid)
          .eq('type', 'token_conversion')
          .eq('status', 'completed')
          .gte('created_at', inicio.toIso8601String());
      final jaEur = (rows as List)
          .fold<double>(0, (s, r) => s + ((r['amount'] as num?)?.toDouble() ?? 0));
      _convertidosSemanaCents = (jaEur * 100).round();
      _convertidosSemanaTokens = (jaEur / _valorToken).round();
      final capPct = (_tokens * pct / 100).floor() - _convertidosSemanaTokens;
      final capEur = ((maxEur - jaEur).clamp(0, double.infinity) / _valorToken).floor();
      final menor = [capPct, capEur, _tokens].reduce((a, b) => a < b ? a : b);
      _podeConverterTokens = menor < 0 ? 0 : menor;
      _podeConverterCents = (_podeConverterTokens * _valorToken * 100).round();
      _tokensLidos = true;
    } catch (e) {
      debugPrint('[Ganhos] tokens: $e');
    }
    if (mounted) setState(() {});
  }

  // ─── converter ──────────────────────────────────────────────────────

  Future<void> _showConvertDialog() async {
    if (_podeConverterTokens <= 0) return;
    int amount = _podeConverterTokens;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialog) {
          return AlertDialog(
            title: Text('Converter tokens em €'.tr),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Tens {0} tokens. Hoje podes converter até {1}.'.trArgs([_tokens, _podeConverterTokens])),
                const SizedBox(height: 12),
                if (_podeConverterTokens > 1)
                  Slider(
                    value: amount.toDouble(),
                    min: 1,
                    max: _podeConverterTokens.toDouble(),
                    divisions: _podeConverterTokens - 1,
                    label: '$amount',
                    onChanged: (v) => setDialog(() => amount = v.round()),
                  ),
                Text(
                  '{0} tokens = {1}'.trArgs([amount, euros.eur(amount * _valorToken)]),
                  style:
                      const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
                ),
                const SizedBox(height: 4),
                Text(
                  'Entra no acerto de segunda-feira.'.tr,
                  style: TextStyle(fontSize: 12, color: context.tema.textoSecundario),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text('Cancelar'.tr),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: context.tema.destaque,
                  foregroundColor: context.tema.sobreDestaque,
                ),
                onPressed: () async {
                  Navigator.pop(ctx);
                  await _convertTokens(amount);
                },
                child: Text('Converter'.tr),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _convertTokens(int tokensToConvert) async {
    final uid = _sb.auth.currentUser?.id;
    if (uid == null || _aConverter) return;
    setState(() => _aConverter = true);
    try {
      // B3b (2026-06-12): conversão atómica no servidor com limite SEMANAL.
      // A RPC valida, consome, regista e credita numa única transação.
      final res = await _sb.rpc(
        'driver_convert_tokens',
        params: {'p_amount': tokensToConvert},
      );
      final amountEur = ((res as Map)['amount_eur'] as num?)?.toDouble() ??
          tokensToConvert * _valorToken;
      final convertidos =
          (res['converted_tokens'] as num?)?.toInt() ?? tokensToConvert;
      _msgConversao = 'Convertidos {0} tokens = {1}. Entram no acerto de segunda-feira.'.trArgs([convertidos, euros.eur(amountEur)]);
      // Bloco T: voltar a ler o saldo, o máximo, os convertidos e o acerto.
      await Future.wait([
        _carregarTokens(uid),
        _resumoKey.currentState?.recarregar() ?? Future.value(),
      ]);
    } catch (e) {
      debugPrint('[Ganhos] converter tokens: $e');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(erroConversaoEmPortugues(e.toString(), maxEurSemana: _maxEurSemana))),
      );
      await _carregarTokens(uid);
    } finally {
      if (mounted) setState(() => _aConverter = false);
    }
  }

  // ─── prioridade ─────────────────────────────────────────────────────

  Duration? get _priorityRemaining {
    if (_priorityUntil == null) return null;
    final diff = _priorityUntil!.difference(DateTime.now().toUtc());
    return diff.isNegative ? null : diff;
  }

  String _hhmm(DateTime t) {
    final l = paredeLisboa(t.toUtc());
    return '${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
  }

  /// 2026-10-03: trava contra duplo toque — cada toque consumia tokens.
  bool _aComprarPrioridade = false;

  Future<void> _buyPriority(String key, int minutes, int cost) async {
    if (_aComprarPrioridade) return;
    _aComprarPrioridade = true;
    try {
      await _buyPriorityUmaVez(key, minutes, cost);
    } finally {
      _aComprarPrioridade = false;
    }
  }

  Future<void> _buyPriorityUmaVez(String key, int minutes, int cost) async {
    final uid = _sb.auth.currentUser?.id;
    if (uid == null) return;
    if (_tokens < cost) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Não tens tokens suficientes.'.tr)),
      );
      return;
    }
    try {
      // O servidor recusa se não houver saldo (consume_tokens devolve false).
      final consumed = await _sb.rpc(
            'consume_tokens',
            params: {'p_user_id': uid, 'p_amount': cost},
          ) as bool? ??
          false;
      if (!consumed) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Não tens tokens suficientes.'.tr)),
        );
        return;
      }
      // Se já há prioridade ativa, o tempo novo soma ao que falta.
      final nowUtc = DateTime.now().toUtc();
      final base = (_priorityUntil != null && _priorityUntil!.isAfter(nowUtc))
          ? _priorityUntil!
          : nowUtc;
      final newUntil = base.add(Duration(minutes: minutes));
      await _sb
          .from('drivers')
          .update({'priority_until': newUntil.toIso8601String()})
          .or('id.eq.$uid,user_id.eq.$uid');
      _priorityUntil = newUntil;
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Prioridade ativa até {0}.'.trArgs([_hhmm(newUntil)]))),
      );
      await _carregarTokens(uid);
    } catch (e) {
      debugPrint('[Ganhos] comprar prioridade: $e');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text('Não foi possível ativar a prioridade. Tenta de novo.'.tr)),
      );
    }
  }

  Future<void> _abrirPrioridade() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: StatefulBuilder(
            builder: (ctx, setSheet) => _PrioritySection(
              tokens: _tokens,
              priorityRemaining: _priorityRemaining,
              ateHora: _priorityUntil == null ? null : _hhmm(_priorityUntil!),
              costs: _priorityCosts,
              onBuy: (k, m, c) async {
                Navigator.pop(ctx);
                await _buyPriority(k, m, c);
              },
            ),
          ),
        ),
      ),
    );
  }

  // ─── UI ─────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.tema.fundo,
      // 04/12/2026: o "?" laranja tapava valores da lista quando flutuava;
      // vive agora na barra de cima, longe da coluna dos números.
      appBar: BoraScreenAppBar(
        title: 'Ganhos'.tr,
        actions: [
          IconButton(
            tooltip: 'Ajuda'.tr,
            icon: Icon(Icons.help_outline, color: context.tema.nota),
            onPressed: () => BoraSupportFab.abrir(context),
          ),
          IconButton(
              tooltip: 'Atualizar'.tr,
              icon: const Icon(Icons.refresh),
              onPressed: _recarregarTudo),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _recarregarTudo,
        child: ListView(
          // Margem no fim: nada fica por baixo de botões que flutuem por cima
          // (os do telemóvel ou de outras apps).
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 120),
          children: [
            GanhosSemanaResumo(key: _resumoKey),
            // nota-90 B30 (06/12/2026): "Levantar já" (só com o interruptor
            // ligado; desligado não ocupa lugar).
            if (_souEstafeta)
              LevantarJaCartao(
                key: _levantarKey,
                depoisDeLevantar: () => _resumoKey.currentState?.recarregar(),
              ),
            if (_souEstafeta) ...[
              const SizedBox(height: 16),
              _cartaoTokens(),
            ],
            // Missão 12 (15/11/2026): recibo verde do mês passado. O servidor
            // decide se aparece; quando não há nada a fazer, não ocupa lugar.
            // 20/12/2026 (fecho-20-12, bloco 6): Limpeza/Lavagem/Casa passam o recibo verde ao
            // CLIENTE (modelo intermediário). Escondido quando não há serviços por tratar.
            const PassaReciboAoCliente(),
            const ReciboVerdeSecao(),
            const SizedBox(height: 16),
            _historico(),
          ],
        ),
      ),
    );
  }

  Widget _cartaoTokens() {
    final valor = (_tokens * _valorToken * 100).round();
    final pode = _podeConverterTokens > 0;
    final resta = _priorityRemaining;
    return Container(
      key: const ValueKey('ganhos_cartao_tokens'),
      padding: const EdgeInsets.fromLTRB(14, 10, 10, 6),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF7ED),
        borderRadius: BorderRadius.circular(context.tema.raioMd),
        border: Border.all(color: const Color(0xFFFED7AA)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.monetization_on, color: context.tema.nota, size: 22),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _tokensLidos
                      ? '{0} tokens ({1})'.trArgs([_tokens, euros.eurCents(valor)])
                      : '— tokens'.tr,
                  key: const ValueKey('ganhos_tokens_saldo'),
                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                ),
              ),
              ElevatedButton(
                key: const ValueKey('ganhos_converter'),
                onPressed: (pode && !_aConverter) ? _showConvertDialog : null,
                style: ElevatedButton.styleFrom(
                  backgroundColor: context.tema.destaque,
                  foregroundColor: context.tema.sobreDestaque,
                  disabledBackgroundColor: context.tema.pedra300,
                  disabledForegroundColor: context.tema.pedra600,
                ),
                child: _aConverter
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : Text('Converter'.tr),
              ),
            ],
          ),
          const SizedBox(height: 4),
          if (_tokensLidos)
            Text(
              // Adendo 04/12 17:2x: DOIS limites por semana — metade dos
              // tokens E no máximo 10 € (platform_settings). X = o menor dos
              // dois, já sem o que se converteu esta semana.
              pode
                  ? 'Podes converter até metade dos teus tokens, no máximo {0} por semana (hoje: até {1} tokens = {2})'.trArgs([_euroCurto(_maxEurSemana), _podeConverterTokens, euros.eurCents(_podeConverterCents)])
                  : (_convertidosSemanaTokens > 0
                      ? 'Já converteste o máximo desta semana. Volta na segunda-feira.'.tr
                      : 'Ainda não tens tokens para converter.'.tr),
              key: const ValueKey('ganhos_tokens_regra'),
              style: TextStyle(fontSize: 12, color: context.tema.textoSecundario),
            ),
          if (_convertidosSemanaTokens > 0 && _msgConversao == null)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                'Esta semana já converteste {0} tokens ({1}). Entram no acerto de segunda-feira.'.trArgs([_convertidosSemanaTokens, euros.eurCents(_convertidosSemanaCents)]),
                style: TextStyle(fontSize: 12, color: context.tema.textoSecundario),
              ),
            ),
          if (_msgConversao != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(_msgConversao!,
                  key: const ValueKey('ganhos_msg_conversao'),
                  style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: context.tema.sucesso)),
            ),
          Row(
            children: [
              if (resta != null)
                Expanded(
                  child: Text(
                    'Prioridade ativa até {0} · faltam {1}'.trArgs([_hhmm(_priorityUntil!), _fmtDuracao(resta)]),
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: context.tema.sucesso),
                  ),
                )
              else
                const Spacer(),
              TextButton.icon(
                key: const ValueKey('ganhos_prioridade'),
                onPressed: _abrirPrioridade,
                icon: const Icon(Icons.flash_on, size: 18),
                label: Text(resta == null
                    ? 'Usar tokens para prioridade'.tr
                    : 'Mais prioridade'.tr),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// "10 €" quando é redondo, "7,50 €" quando não.
  static String _euroCurto(num v) =>
      v == v.roundToDouble() ? '${v.round()} €' : euros.eur(v);

  static String _fmtDuracao(Duration d) {
    if (d.inHours >= 1) return '{0} h {1} min'.trArgs([d.inHours, d.inMinutes % 60]);
    final m = d.inMinutes;
    return m < 1 ? 'menos de 1 min'.tr : '$m min';
  }

  /// Tudo o resto, fechado: só abre (e só lê o servidor) quando se toca.
  Widget _historico() {
    Widget sub(String titulo, Widget filho, {Key? key}) => ExpansionTile(
          key: key,
          tilePadding: const EdgeInsets.symmetric(horizontal: 8),
          childrenPadding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
          title: Text(titulo, style: const TextStyle(fontSize: 14)),
          children: [filho],
        );
    return Card(
      margin: EdgeInsets.zero,
      child: ExpansionTile(
        key: const ValueKey('ganhos_historico'),
        leading: const Icon(Icons.history),
        title: Text('Histórico e detalhes'.tr,
            style: const TextStyle(fontWeight: FontWeight.w700)),
        childrenPadding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
        children: [
          if (_souEstafeta) ...[
            sub('Acertos de semanas anteriores'.tr,
                const ExtratoPrestadorSection(so: {'acertos'}, semanas: 12)),
            sub('Talões e reembolsos'.tr,
                const ExtratoPrestadorSection(so: {'taloes'}, semanas: 12)),
          ],
          sub('Gorjetas (30 dias)'.tr, const GorjetasRecebidasSection()),
          if (_souEstafeta) ...[
            sub('Contas com a Bora'.tr,
                const ExtratoPrestadorSection(so: {'contas', 'dinheiro'})),
            sub('Trabalhos com todas as parcelas'.tr,
                const ExtratoPrestadorSection(so: {'trabalhos'})),
          ],
        ],
      ),
    );
  }
}

class _PrioritySection extends StatelessWidget {
  const _PrioritySection({
    required this.tokens,
    required this.priorityRemaining,
    required this.ateHora,
    required this.costs,
    required this.onBuy,
  });

  final int tokens;
  final Duration? priorityRemaining;
  final String? ateHora;
  final Map<String, int> costs;
  final void Function(String key, int minutes, int cost) onBuy;

  @override
  Widget build(BuildContext context) {
    final options = <_PriorityOption>[
      _PriorityOption('5min', '5 min'.tr, 5, costs['5min'] ?? 50),
      _PriorityOption('10min', '10 min'.tr, 10, costs['10min'] ?? 90),
      _PriorityOption('15min', '15 min'.tr, 15, costs['15min'] ?? 125),
      _PriorityOption('1hour', '1 hora'.tr, 60, costs['1hour'] ?? 400),
    ];

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.flash_on, color: AppColors.primaryMid, size: 22),
            const SizedBox(width: 8),
            Text(
              'Prioridade nos pedidos'.tr,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          'Durante este tempo, entre estafetas à mesma distância, o pedido vai primeiro para ti. Quem já leva um pedido da mesma loja continua à frente.'.tr,
          style: TextStyle(fontSize: 12, color: context.tema.textoSecundario),
        ),
        if (priorityRemaining != null && ateHora != null) ...[
          const SizedBox(height: 6),
          Text(
            'Prioridade ativa até {0}. O tempo que comprares soma ao que falta.'.trArgs([ateHora]),
            style: const TextStyle(
                color: AppColors.primaryMid, fontWeight: FontWeight.w600),
          ),
        ],
        const SizedBox(height: 4),
        Text('Tens {0} tokens.'.trArgs([tokens]),
            style: TextStyle(fontSize: 12, color: context.tema.textoSecundario)),
        const SizedBox(height: 12),
        GridView.count(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          crossAxisCount: 2,
          childAspectRatio: 2.4,
          crossAxisSpacing: 8,
          mainAxisSpacing: 8,
          children: options.map((opt) {
            final enabled = tokens >= opt.cost;
            return ElevatedButton(
              onPressed:
                  enabled ? () => onBuy(opt.key, opt.minutes, opt.cost) : null,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primaryMid,
                foregroundColor: context.tema.sobreAcao,
                disabledBackgroundColor: context.tema.pedra300,
                disabledForegroundColor: context.tema.pedra600,
                padding: const EdgeInsets.symmetric(horizontal: 4),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(opt.label,
                      style: const TextStyle(
                          fontWeight: FontWeight.w700, fontSize: 14)),
                  Text('${opt.cost} tokens', style: const TextStyle(fontSize: 11)),
                ],
              ),
            );
          }).toList(),
        ),
      ],
    );
  }
}

class _PriorityOption {
  const _PriorityOption(this.key, this.label, this.minutes, this.cost);
  final String key;
  final String label;
  final int minutes;
  final int cost;
}
