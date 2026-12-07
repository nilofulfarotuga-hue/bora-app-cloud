/// nota-90 B31 (06/12/2026) — Metas da semana do estafeta.
///
/// Só leitura do que o servidor devolve em `metas_semana_meu_progresso`.
/// As contas (quem chegou a cada degrau, o teto semanal de todos, o que entra
/// no acerto) são TODAS do servidor; a app nunca calcula dinheiro.
class DegrauMeta {
  const DegrauMeta({
    required this.degrau,
    required this.entregas,
    required this.bonusCents,
    required this.atingido,
    required this.pagoCents,
    required this.cortado,
  });

  final int degrau;
  final int entregas;
  final int bonusCents;
  final bool atingido;
  final int pagoCents;

  /// Atingiu o degrau mas o teto semanal já tinha acabado (recebe só o que sobrou).
  final bool cortado;

  factory DegrauMeta.fromMap(Map<String, dynamic> m) => DegrauMeta(
        degrau: _int(m['degrau']),
        entregas: _int(m['entregas']),
        bonusCents: _int(m['bonus_cents']),
        atingido: m['atingido'] == true,
        pagoCents: _int(m['pago_cents']),
        cortado: m['cortado'] == true,
      );
}

class MetasSemana {
  const MetasSemana({
    this.ok = false,
    this.ligado = false,
    this.entregas = 0,
    this.degraus = const [],
    this.bonusGanhoCents = 0,
    this.tetoEsgotado = false,
    this.erro,
  });

  final bool ok;
  final bool ligado;
  final int entregas;
  final List<DegrauMeta> degraus;
  final int bonusGanhoCents;
  final bool tetoEsgotado;
  final String? erro;

  /// A barra só aparece quando o servidor diz que há metas esta semana.
  bool get mostrar => ok && ligado && degraus.isNotEmpty;

  /// Próximo degrau ainda por atingir (null = já chegou a todos).
  DegrauMeta? get proximo {
    for (final d in degraus) {
      if (!d.atingido) return d;
    }
    return null;
  }

  int get faltam => proximo == null ? 0 : (proximo!.entregas - entregas).clamp(0, 1 << 30);

  /// Entregas do último degrau (o fim da barra).
  int get alvoFinal => degraus.isEmpty ? 0 : degraus.last.entregas;

  /// 0..1 — quanto da barra está cheio.
  double get progresso => alvoFinal <= 0 ? 0 : (entregas / alvoFinal).clamp(0.0, 1.0);

  /// Bónus total possível (soma dos degraus).
  int get bonusMaximoCents => degraus.fold(0, (s, d) => s + d.bonusCents);

  factory MetasSemana.fromMap(Object? r) {
    if (r is! Map) return const MetasSemana(erro: 'resposta');
    final m = Map<String, dynamic>.from(r);
    if (m['ok'] != true) return MetasSemana(erro: '${m['error'] ?? 'erro'}');
    final lista = (m['degraus'] is List ? m['degraus'] as List : const [])
        .whereType<Map>()
        .map((e) => DegrauMeta.fromMap(Map<String, dynamic>.from(e)))
        .toList()
      ..sort((a, b) => a.entregas.compareTo(b.entregas));
    return MetasSemana(
      ok: true,
      ligado: m['ligado'] == true,
      entregas: _int(m['entregas']),
      degraus: lista,
      bonusGanhoCents: _int(m['bonus_ganho_cents']),
      tetoEsgotado: m['teto_esgotado'] == true,
    );
  }
}

int _int(Object? v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}') ?? 0;

/// "5,00 €" (PT-PT).
String eurosMeta(int cents) {
  final neg = cents < 0;
  final c = cents.abs();
  return '${neg ? '-' : ''}${c ~/ 100},${(c % 100).toString().padLeft(2, '0')} €';
}
