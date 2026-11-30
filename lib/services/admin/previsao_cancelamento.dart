/// PAINEL ADMIN — para onde vai o dinheiro de um cancelamento (30/11/2026,
/// missão cancelar-escolha-reserva, ordem do Danilo de 30/11 05:09).
///
/// Antes de cancelar um pedido pago com cartão ou MB Way, o painel pergunta à
/// Edge `admin-cancel-order` (modo `previsao`, só leitura) quanto voltaria a
/// cada sítio e quanto a Bora perde de taxa da Stripe se o dinheiro voltar ao
/// cartão. Aqui vive o que se lê dessa resposta e os textos (PT-BR, painel).
/// Nenhuma conta de dinheiro é feita aqui: os valores vêm todos do servidor.
library;

const String kDestinoCarteira = 'carteira';
const String kDestinoMeio = 'meio';

/// 'carteira' | 'meio' a partir do que vier (campo da proposta do robô, coluna
/// do pedido, ou o texto "DINHEIRO PARA: SALDO BORA / CARTAO" no motivo).
String? destinoEscolhidoPeloCliente(Object? campo, {Object? motivo}) {
  final c = campo?.toString().trim().toLowerCase();
  if (c == kDestinoCarteira || c == kDestinoMeio) return c;
  final m = motivo?.toString().toUpperCase() ?? '';
  final i = m.indexOf('DINHEIRO PARA');
  if (i < 0) return null;
  final resto = m.substring(i + 'DINHEIRO PARA'.length).replaceFirst(RegExp(r'^\s*:\s*'), '');
  if (resto.startsWith('SALDO') || resto.startsWith('CARTEIRA')) {
    return kDestinoCarteira;
  }
  if (resto.startsWith('CART') || resto.startsWith('MB') || resto.startsWith('MEIO')) {
    return kDestinoMeio;
  }
  return null;
}

String _reais(int cents) =>
    '€ ${(cents / 100).toStringAsFixed(2).replaceAll('.', ',')}';

class PrevisaoCancelamento {
  const PrevisaoCancelamento({
    required this.metodo,
    required this.reservado,
    required this.reservaCents,
    required this.meioStripeCents,
    required this.meioSaldoCents,
    required this.carteiraSaldoCents,
    required this.taxaStripeCents,
    required this.escolhaDoCliente,
  });

  /// 'card' | 'mbway' | 'cash'.
  final String metodo;

  /// O cartão só tem o valor reservado (ainda não foi cobrado).
  final bool reservado;
  final int reservaCents;

  /// Destino "meio": o que volta ao cartão/MB Way e o que volta ao saldo (a
  /// parte que o cliente tinha pago com saldo).
  final int meioStripeCents;
  final int meioSaldoCents;

  /// Destino "carteira": tudo no saldo Bora.
  final int carteiraSaldoCents;

  /// Taxa que a Stripe cobrou neste pagamento e que NÃO volta num reembolso.
  /// `null` = o servidor não conseguiu ler.
  final int? taxaStripeCents;

  /// O que o cliente já tinha escolhido ('carteira' | 'meio'), se escolheu.
  final String? escolhaDoCliente;

  factory PrevisaoCancelamento.fromJson(Map<String, dynamic> j) {
    int n(Object? v) => (v is num) ? v.round() : 0;
    final meio = (j['meio'] as Map?) ?? const {};
    final carteira = (j['carteira'] as Map?) ?? const {};
    final taxa = j['taxa_stripe_cents'];
    return PrevisaoCancelamento(
      metodo: (j['payment_method'] ?? '').toString(),
      reservado: j['reservado'] == true,
      reservaCents: n(j['reserva_cents']),
      meioStripeCents: n(meio['stripe_cents']),
      meioSaldoCents: n(meio['saldo_cents']),
      carteiraSaldoCents: n(carteira['saldo_cents']),
      taxaStripeCents: taxa is num ? taxa.round() : null,
      escolhaDoCliente: destinoEscolhidoPeloCliente(j['escolha_cliente']),
    );
  }

  bool get eMbway => metodo == 'mbway';

  /// Há escolha a fazer? Só quando a Stripe tem dinheiro deste pedido para
  /// devolver. Reservado, dinheiro ou pago só com saldo: não há.
  bool get temEscolha => !reservado && meioStripeCents > 0;

  /// O destino que vem marcado: a escolha do cliente; sem ela, o meio
  /// original (regra de 10/10/2026).
  String destinoInicial([String? escolha]) =>
      escolha ?? escolhaDoCliente ?? kDestinoMeio;

  String get tituloCarteira => 'Saldo Bora do cliente';
  String get detalheCarteira =>
      '${_reais(carteiraSaldoCents)} no saldo, na hora. A Bora não perde a taxa da Stripe.';

  String get tituloMeio => eMbway ? 'Devolver ao MB Way' : 'Devolver ao cartão';
  String get detalheMeio {
    final prazo = eMbway ? 'normalmente na hora' : '5 a 10 dias úteis';
    final saldo = meioSaldoCents > 0
        ? ' Mais ${_reais(meioSaldoCents)} que voltam ao saldo (parte paga com saldo).'
        : '';
    return '${_reais(meioStripeCents)} ${eMbway ? 'ao MB Way' : 'ao cartão'}, $prazo.$saldo';
  }

  /// "A Bora perde € 0,60 de taxa da Stripe se devolver ao cartão."
  String? get avisoTaxa {
    if (!temEscolha) return null;
    final onde = eMbway ? 'ao MB Way' : 'ao cartão';
    final t = taxaStripeCents;
    if (t == null) {
      return 'Se devolver $onde, a Bora perde a taxa da Stripe deste pagamento (não foi possível ler o valor agora).';
    }
    if (t <= 0) return null;
    return 'A Bora perde ${_reais(t)} de taxa da Stripe se devolver $onde.';
  }

  /// Texto para quando o cartão só tem o valor reservado.
  String get textoReservado =>
      'O cartão do cliente só tem o valor reservado (${_reais(reservaCents)}), ainda não foi cobrado. '
      'Cancelar libera a reserva: o cliente não paga nada e a Bora não perde taxa.';

  /// "O cliente escolheu: saldo Bora" (ou o meio), para mostrar ao admin.
  static String? rotuloDaEscolha(String? escolha, {required bool mbway}) {
    if (escolha == kDestinoCarteira) return 'O cliente escolheu: saldo Bora';
    if (escolha == kDestinoMeio) {
      return 'O cliente escolheu: devolver ao ${mbway ? 'MB Way' : 'cartão'}';
    }
    return null;
  }
}
