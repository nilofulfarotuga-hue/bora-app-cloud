// 29/11/2026 (missão economia-api-2026-11-29, B5): a ração diária do crédito do Claude.
// Vem da RPC admin_credito_claude_hoje() (migração 20261129193000_economia_api_regra_e_racao.sql).
// Regra do Danilo de 04/12/2026 (substitui a de 29/11): tudo pelo Claude — clientes e a conversa com o
// Danilo em Sonnet, o interno (rondas, torre, fiscal, agentes, Dipsy) em Haiku. O gasto por robô traz o modelo
// (migração 20261204083000_claude_mes_todo_painel.sql).

double _num(Object? v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}') ?? 0;

/// Gasto de hoje de um robô no Claude (uma linha por robô e modelo).
class GastoRoboHoje {
  const GastoRoboHoje(
      {required this.robo, required this.classe, required this.usd, required this.chamadas, this.modelo});

  final String robo;

  /// pessoas · privado · jai · interno
  final String classe;
  final double usd;
  final int chamadas;

  /// claude-haiku-5-5 · claude-sonnet-5-5 · claude-opus-5-5 (nulo nas respostas antigas da RPC)
  final String? modelo;

  factory GastoRoboHoje.fromJson(Map<String, dynamic> j) => GastoRoboHoje(
        robo: '${j['robo'] ?? '—'}',
        classe: '${j['classe'] ?? 'interno'}',
        usd: _num(j['usd']),
        chamadas: _num(j['chamadas']).round(),
        modelo: j['modelo'] == null ? null : '${j['modelo']}',
      );

  /// Nome curto do modelo, para o painel: Haiku, Sonnet, Opus (ou o id tal como veio).
  static String rotuloModelo(String? m) {
    final s = (m ?? '').toLowerCase();
    if (s.contains('haiku')) return 'Haiku';
    if (s.contains('sonnet')) return 'Sonnet';
    if (s.contains('opus')) return 'Opus';
    return m == null || m.isEmpty ? 'modelo ?' : m;
  }

  /// O interno usou Sonnet ou Opus hoje (só deve acontecer quando o Haiku falha 2 vezes no mesmo pedido).
  bool get internoForaDoHaiku => classe == 'interno' && modelo != null && rotuloModelo(modelo) != 'Haiku';

  /// Rótulo PT-BR da classe, para o painel.
  static String rotuloClasse(String c) => switch (c) {
        'pessoas' => 'fala com pessoas: Sonnet',
        'privado' => 'documentos pessoais (sem motor grátis)',
        'jai' => 'site do Jai: Opus dentro da ração',
        _ => 'interno: Haiku',
      };
}

class RacaoClaude {
  const RacaoClaude({
    required this.saldoUsd,
    required this.racaoHojeUsd,
    required this.racaoAutomaticaUsd,
    required this.racaoFixaUsd,
    required this.reservaClientesPct,
    required this.emersonTetoDiaUsd,
    required this.gastoHojeUsd,
    required this.diasAteProximo,
    required this.proximoCredito,
    required this.porRoboHoje,
  });

  final double saldoUsd;
  final double racaoHojeUsd;
  final double racaoAutomaticaUsd;

  /// null = ração automática (saldo ÷ dias até ao próximo crédito).
  final double? racaoFixaUsd;
  final double reservaClientesPct;
  final double emersonTetoDiaUsd;
  final double gastoHojeUsd;
  final int diasAteProximo;
  final DateTime? proximoCredito;
  final List<GastoRoboHoje> porRoboHoje;

  bool get automatica => racaoFixaUsd == null;
  double get sobraHojeUsd => racaoHojeUsd - gastoHojeUsd;

  /// Quanto o robô do Jai pode gastar hoje (a ração menos a fatia guardada para os clientes).
  double get limiteJaiUsd => racaoHojeUsd * (1 - reservaClientesPct / 100);

  factory RacaoClaude.fromJson(Object? raw) {
    final j = raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
    final fixa = j['racao_fixa_usd'];
    final lista = j['por_robo_hoje'];
    return RacaoClaude(
      saldoUsd: _num(j['saldo_usd']),
      racaoHojeUsd: _num(j['racao_hoje_usd']),
      racaoAutomaticaUsd: _num(j['racao_automatica_usd']),
      racaoFixaUsd: fixa == null ? null : _num(fixa),
      reservaClientesPct: j['reserva_clientes_pct'] == null ? 50 : _num(j['reserva_clientes_pct']),
      emersonTetoDiaUsd: _num(j['emerson_teto_dia_usd']),
      gastoHojeUsd: _num(j['gasto_hoje_usd']),
      diasAteProximo: _num(j['dias_ate_proximo']).round(),
      proximoCredito: DateTime.tryParse('${j['proximo_credito'] ?? ''}'),
      porRoboHoje: lista is List
          ? lista.whereType<Map>().map((m) => GastoRoboHoje.fromJson(Map<String, dynamic>.from(m))).toList()
          : const [],
    );
  }
}
