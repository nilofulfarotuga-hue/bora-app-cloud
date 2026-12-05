// Cartão de fidelidade da loja (missão parceiros-fidelidade-relatorio-2026-12-05,
// BLOCO B). Padrão de carimbos da Starbucks/iFood/Glovo: à N.ª compra entregue na
// mesma loja, o cliente ganha um prémio escolhido pela loja.
//
// O servidor dá um carimbo por pedido ENTREGUE (nunca de teste nem cancelado) e
// guarda o prémio como "ganho". Com o desconto no pagamento ligado (B4, AUTORIZO
// do Danilo 05/12/2026 09:18) o prémio sai sozinho do próximo pedido nesta loja e
// a loja paga-o no acerto; desligado, a loja oferece-o à mão.
import '../l10n/tr.dart';

enum TipoPremioCartao {
  /// Um prato à escolha até um valor.
  pratoAte('prato_ate'),

  /// Uma percentagem de desconto.
  descontoPct('desconto_pct');

  const TipoPremioCartao(this.valor);
  final String valor;

  static TipoPremioCartao daString(Object? s) =>
      s?.toString() == 'desconto_pct' ? descontoPct : pratoAte;
}

/// Limites iguais aos da RPC `cartao_fidelidade_guardar`.
class LimitesCartao {
  static const int comprasMin = 5;
  static const int comprasMax = 10;
  static const List<int> valoresEuros = [5, 8, 10, 12, 15, 20];
  static const List<int> percentagens = [5, 10, 15, 20, 25, 30];
}

int _int(Object? v, int padrao) {
  if (v is int) return v;
  if (v is num) return v.toInt();
  return int.tryParse(v?.toString() ?? '') ?? padrao;
}

String _euros(int cents) =>
    '${(cents / 100).toStringAsFixed(2).replaceAll('.', ',')} €';

/// O texto do prémio no idioma ativo ("um prato à escolha até 10,00 €" /
/// "10 % de desconto").
String textoDoPremio(TipoPremioCartao tipo, int valorCents, int pct) =>
    tipo == TipoPremioCartao.descontoPct
        ? '{0} % de desconto'.trArgs([pct])
        : 'um prato à escolha até {0}'.trArgs([_euros(valorCents)]);

/// A regra de uma loja (`cartao_fidelidade_da_loja`).
class RegraCartaoFidelidade {
  const RegraCartaoFidelidade({
    required this.ligado,
    this.comprasNecessarias = 6,
    this.premioTipo = TipoPremioCartao.pratoAte,
    this.premioValorCents = 1000,
    this.premioPct = 10,
    this.clientesComCarimbos = 0,
    this.carimbos = 0,
    this.premiosGanhos = 0,
    this.premiosOferecidos = 0,
  });

  final bool ligado;
  final int comprasNecessarias;
  final TipoPremioCartao premioTipo;
  final int premioValorCents;
  final int premioPct;
  final int clientesComCarimbos;
  final int carimbos;
  final int premiosGanhos;
  final int premiosOferecidos;

  factory RegraCartaoFidelidade.fromJson(Map<String, dynamic> j) =>
      RegraCartaoFidelidade(
        ligado: j['ligado'] == true,
        comprasNecessarias: _int(j['compras_necessarias'], 6),
        premioTipo: TipoPremioCartao.daString(j['premio_tipo']),
        premioValorCents: _int(j['premio_valor_cents'], 1000),
        premioPct: _int(j['premio_pct'], 10),
        clientesComCarimbos:
            _int(j['clientes_com_carimbos'] ?? j['clientes'], 0),
        carimbos: _int(j['carimbos'], 0),
        premiosGanhos: _int(j['premios_ganhos'], 0),
        premiosOferecidos: _int(j['premios_oferecidos'], 0),
      );

  RegraCartaoFidelidade copyWith({
    bool? ligado,
    int? comprasNecessarias,
    TipoPremioCartao? premioTipo,
    int? premioValorCents,
    int? premioPct,
  }) =>
      RegraCartaoFidelidade(
        ligado: ligado ?? this.ligado,
        comprasNecessarias: comprasNecessarias ?? this.comprasNecessarias,
        premioTipo: premioTipo ?? this.premioTipo,
        premioValorCents: premioValorCents ?? this.premioValorCents,
        premioPct: premioPct ?? this.premioPct,
        clientesComCarimbos: clientesComCarimbos,
        carimbos: carimbos,
        premiosGanhos: premiosGanhos,
        premiosOferecidos: premiosOferecidos,
      );

  String get textoPremio =>
      textoDoPremio(premioTipo, premioValorCents, premioPct);
}

/// O progresso do cliente numa loja (`cartao_fidelidade_progresso`).
class ProgressoCartao {
  const ProgressoCartao({
    required this.ativo,
    this.comprasNecessarias = 0,
    this.carimbos = 0,
    this.faltam = 0,
    this.premioTipo = TipoPremioCartao.pratoAte,
    this.premioValorCents = 0,
    this.premioPct = 0,
    this.premiosPorUsar = 0,
    this.descontoAutomatico = false,
  });

  static const ProgressoCartao inativo = ProgressoCartao(ativo: false);

  final bool ativo;
  final int comprasNecessarias;
  final int carimbos;
  final int faltam;
  final TipoPremioCartao premioTipo;
  final int premioValorCents;
  final int premioPct;
  final int premiosPorUsar;

  /// true = o prémio desconta sozinho no próximo pedido (B4 ligado).
  final bool descontoAutomatico;

  factory ProgressoCartao.fromJson(Map<String, dynamic>? j) {
    if (j == null || j['ativo'] != true) return inativo;
    final n = _int(j['compras_necessarias'], 0);
    final c = _int(j['carimbos'], 0);
    return ProgressoCartao(
      ativo: true,
      comprasNecessarias: n,
      carimbos: c,
      faltam: _int(j['faltam'], (n - c).clamp(0, n)),
      premioTipo: TipoPremioCartao.daString(j['premio_tipo']),
      premioValorCents: _int(j['premio_valor_cents'], 0),
      premioPct: _int(j['premio_pct'], 0),
      premiosPorUsar: _int(j['premios_por_usar'], 0),
      descontoAutomatico: j['desconto_automatico'] == true,
    );
  }

  String get textoPremio =>
      textoDoPremio(premioTipo, premioValorCents, premioPct);

  /// A frase principal. "Faltam 2 compras para o teu prémio" (1 = "Falta 1 compra").
  String get frase {
    if (premiosPorUsar > 0) {
      return descontoAutomatico
          ? 'Ganhaste o prémio do cartão: {0}. É descontado no teu próximo pedido nesta loja.'
              .trArgs([textoPremio])
          : 'Ganhaste o prémio do cartão: {0}. A loja oferece-to no próximo pedido.'
              .trArgs([textoPremio]);
    }
    if (faltam == 1) return 'Falta 1 compra para o teu prémio'.tr;
    return 'Faltam {0} compras para o teu prémio'.trArgs([faltam]);
  }
}

/// O prémio que um pedido traz (`cartao_fidelidade_premio_do_pedido`), para a loja.
class PremioDoPedido {
  const PremioDoPedido({
    required this.temPremio,
    this.premioId,
    this.estado,
    this.premioTipo = TipoPremioCartao.pratoAte,
    this.premioValorCents = 0,
    this.premioPct = 0,
    this.descontoCents = 0,
  });

  static const PremioDoPedido nenhum = PremioDoPedido(temPremio: false);

  final bool temPremio;
  final String? premioId;
  final String? estado;
  final TipoPremioCartao premioTipo;
  final int premioValorCents;
  final int premioPct;

  /// Quanto foi descontado no pagamento deste pedido (B4). 0 = não descontado.
  final int descontoCents;

  bool get oferecido => estado == 'oferecido';

  /// Descontado no pagamento deste pedido: a loja não tem de dar nada à mão.
  bool get usado => estado == 'usado';

  /// O valor descontado, em texto ("10,00 €").
  String get descontoTexto => _euros(descontoCents);

  factory PremioDoPedido.fromJson(Map<String, dynamic>? j) {
    if (j == null || j['tem_premio'] != true) return nenhum;
    return PremioDoPedido(
      temPremio: true,
      premioId: j['premio_id']?.toString(),
      estado: j['estado']?.toString(),
      premioTipo: TipoPremioCartao.daString(j['premio_tipo']),
      premioValorCents: _int(j['premio_valor_cents'], 0),
      premioPct: _int(j['premio_pct'], 0),
      descontoCents: _int(j['desconto_cents'], 0),
    );
  }

  String get textoPremio =>
      textoDoPremio(premioTipo, premioValorCents, premioPct);
}
