/// BORA+ (nota-90 · B32, 06/12/2026) — o que a app mostra no Perfil > Bora+.
///
/// Tudo vem do servidor (`bora_mais_estado`): preços com IVA incluído, mínimo
/// do pedido, primeiro mês grátis (desligado no arranque), a assinatura de
/// hoje e quanto já se poupou. A app não faz contas de dinheiro.
class BoraMaisAssinatura {
  const BoraMaisAssinatura({
    required this.id,
    required this.plano,
    required this.estado,
    required this.precoCents,
    this.fimPeriodo,
    this.cancelarNoFim = false,
  });

  final String id;

  /// 'mensal' ou 'anual'.
  final String plano;

  /// 'em_teste', 'ativa', 'a_terminar' (cancelada, ainda no período pago) ou
  /// 'falhou' (a última cobrança falhou e a Stripe ainda tenta: sem entrega
  /// grátis; o cliente atualiza o cartão ou cancela).
  final String estado;
  final int precoCents;
  final DateTime? fimPeriodo;
  final bool cancelarNoFim;

  bool get anual => plano == 'anual';

  /// Cancelada: mantém o Bora+ até [fimPeriodo] e não volta a cobrar.
  bool get aTerminar => cancelarNoFim || estado == 'a_terminar';

  bool get emTeste => estado == 'em_teste';

  /// A última cobrança falhou: não dá entrega grátis, mas pode cancelar-se.
  bool get falhou => estado == 'falhou';

  static BoraMaisAssinatura? fromMap(Object? m) {
    if (m is! Map) return null;
    final id = m['id']?.toString();
    if (id == null || id.isEmpty) return null;
    return BoraMaisAssinatura(
      id: id,
      plano: m['plano']?.toString() ?? 'mensal',
      estado: m['estado']?.toString() ?? 'ativa',
      precoCents: (m['preco_cents'] as num?)?.toInt() ?? 0,
      fimPeriodo: DateTime.tryParse(m['fim_periodo']?.toString() ?? ''),
      cancelarNoFim: m['cancelar_no_fim'] == true,
    );
  }
}

class BoraMaisEstado {
  const BoraMaisEstado({
    this.ligado = false,
    this.precoMensalCents = 499,
    this.precoAnualCents = 4999,
    this.pedidoMinimoCents = 1500,
    this.primeiroMesGratis = false,
    this.diasGratis = 30,
    this.assinatura,
    this.poupado = 0,
    this.entregasGratis = 0,
    this.porConfirmar = false,
  });

  final bool ligado;
  final int precoMensalCents;
  final int precoAnualCents;
  final int pedidoMinimoCents;
  final bool primeiroMesGratis;
  final int diasGratis;
  final BoraMaisAssinatura? assinatura;

  /// Euros poupados em taxas de entrega desde sempre.
  final double poupado;
  final int entregasGratis;

  /// Há um pagamento aberto no navegador que ainda não foi conferido na
  /// Stripe (ex.: a app morreu depois de pagar). O ecrã pede 'confirmar'.
  final bool porConfirmar;

  /// Tem assinatura (ativa, em teste, a terminar ou com o pagamento em falta).
  bool get assinante => assinatura != null;

  /// Quanto se poupa no anual face a 12 meses (para o selo "poupa X").
  int get poupancaAnualCents =>
      (precoMensalCents * 12 - precoAnualCents).clamp(0, 1 << 30);

  factory BoraMaisEstado.fromMap(Object? m) {
    if (m is! Map) return const BoraMaisEstado();
    int i(String k, int d) => (m[k] as num?)?.toInt() ?? d;
    return BoraMaisEstado(
      ligado: m['ligado'] == true,
      precoMensalCents: i('preco_mensal_cents', 499),
      precoAnualCents: i('preco_anual_cents', 4999),
      pedidoMinimoCents: i('pedido_minimo_cents', 1500),
      primeiroMesGratis: m['primeiro_mes_gratis'] == true,
      diasGratis: i('dias_gratis', 30),
      assinatura: BoraMaisAssinatura.fromMap(m['assinatura']),
      poupado: (m['poupado'] as num?)?.toDouble() ?? 0,
      entregasGratis: i('entregas_gratis', 0),
      porConfirmar: m['por_confirmar'] == true,
    );
  }
}
