// 29/11/2026 (missão economia-api-2026-11-29, B5): a ração diária do crédito do Claude.
// Vem da RPC admin_credito_claude_hoje() (migração 20261129193000_economia_api_regra_e_racao.sql).
// Regra do Danilo: o Claude é só para o que fala com pessoas; o interno vai aos motores grátis.

double _num(Object? v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}') ?? 0;

/// Gasto de hoje de um robô no Claude.
class GastoRoboHoje {
  const GastoRoboHoje({required this.robo, required this.classe, required this.usd, required this.chamadas});

  final String robo;

  /// pessoas · privado · jai · interno
  final String classe;
  final double usd;
  final int chamadas;

  factory GastoRoboHoje.fromJson(Map<String, dynamic> j) => GastoRoboHoje(
        robo: '${j['robo'] ?? '—'}',
        classe: '${j['classe'] ?? 'interno'}',
        usd: _num(j['usd']),
        chamadas: _num(j['chamadas']).round(),
      );

  /// Rótulo PT-BR da classe, para o painel.
  static String rotuloClasse(String c) => switch (c) {
        'pessoas' => 'fala com pessoas',
        'privado' => 'documentos pessoais (sem motor grátis)',
        'jai' => 'site do Jai',
        _ => 'interno (deveria estar no grátis)',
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
