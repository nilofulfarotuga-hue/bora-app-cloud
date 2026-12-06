import 'package:flutter/foundation.dart';

/// Cartão-presente Bora (nota-90 · B14, 05/12/2026) — os dados que a app usa.
/// Os valores vêm sempre do servidor; aqui não se calcula dinheiro.

int _inteiro(Object? v, int recurso) {
  if (v is num) return v.toInt();
  if (v is String) return int.tryParse(v.replaceAll('"', '').trim()) ?? recurso;
  return recurso;
}

DateTime? _data(Object? v) =>
    v == null ? null : DateTime.tryParse(v.toString());

/// Valores que o admin configura (`platform_settings`).
@immutable
class CartaoPresenteConfig {
  const CartaoPresenteConfig({
    this.valoresCents = const <int>[1000, 2000, 5000],
    this.minCents = 500,
    this.maxCents = 15000,
    this.validadeMeses = 24,
  });

  /// Os valores prontos a escolher (10 €, 20 €, 50 €).
  final List<int> valoresCents;

  /// Mínimo e máximo do "outro valor".
  final int minCents;
  final int maxCents;

  /// Meses de validade a contar do pagamento.
  final int validadeMeses;

  static const String chaveValores = 'cartao_presente_valores_cents';
  static const String chaveMin = 'cartao_presente_min_cents';
  static const String chaveMax = 'cartao_presente_max_cents';
  static const String chaveValidade = 'cartao_presente_validade_meses';
  static const List<String> chaves = <String>[
    chaveValores,
    chaveMin,
    chaveMax,
    chaveValidade,
  ];

  /// O que veio de `platform_settings`; o que faltar fica com o valor de recurso.
  factory CartaoPresenteConfig.deDefinicoes(Map<String, dynamic> d) {
    const r = CartaoPresenteConfig();
    final min = _inteiro(d[chaveMin], r.minCents);
    final max = _inteiro(d[chaveMax], r.maxCents);
    final lista = d[chaveValores];
    final valores = lista is List
        ? (lista
            .map((e) => _inteiro(e, 0))
            .where((v) => v >= min && v <= max)
            .toSet()
            .toList()
          ..sort())
        : r.valoresCents;
    return CartaoPresenteConfig(
      valoresCents: valores.isEmpty ? r.valoresCents : valores,
      minCents: min,
      maxCents: max < min ? min : max,
      validadeMeses: _inteiro(d[chaveValidade], r.validadeMeses),
    );
  }

  bool valorValido(int cents) => cents >= minCents && cents <= maxCents;
}

/// Uma compra acabada de criar: o que é preciso para pagar e para partilhar.
@immutable
class CartaoPresenteCompra {
  const CartaoPresenteCompra({
    required this.cartaoId,
    required this.codigo,
    required this.url,
    required this.valorCents,
    required this.validadeMeses,
    required this.metodo,
    this.clientSecret,
    this.paymentIntentId,
    this.publishableKey,
  });

  final String cartaoId;

  /// O código em claro. O servidor só o devolve nesta resposta (guarda o hash).
  final String codigo;

  /// O link para enviar a quem recebe.
  final String url;
  final int valorCents;
  final int validadeMeses;

  /// `card` ou `mbway`.
  final String metodo;
  final String? clientSecret;
  final String? paymentIntentId;
  final String? publishableKey;

  factory CartaoPresenteCompra.deMapa(Map<String, dynamic> m) =>
      CartaoPresenteCompra(
        cartaoId: (m['cartao_id'] ?? '').toString(),
        codigo: (m['codigo'] ?? '').toString(),
        url: (m['url'] ?? '').toString(),
        valorCents: _inteiro(m['valor_cents'], 0),
        validadeMeses: _inteiro(m['validade_meses'], 24),
        metodo: (m['mode'] ?? 'card').toString(),
        clientSecret: m['clientSecret']?.toString(),
        paymentIntentId: m['paymentIntentId']?.toString(),
        publishableKey: m['publishable_key']?.toString(),
      );
}

/// O que se vê de um cartão quando se abre o link ou se escreve o código.
@immutable
class CartaoPresenteVisto {
  const CartaoPresenteVisto({
    required this.valorCents,
    required this.podeResgatar,
    this.motivo,
    this.de,
    this.para,
    this.mensagem,
    this.expiraEm,
    this.eMeu = false,
    this.resgatadoPorMim = false,
  });

  final int valorCents;
  final bool podeResgatar;

  /// Porque não se pode resgatar (`ja_resgatado`, `expirado`, `nao_pago`…).
  final String? motivo;

  /// Primeiro nome de quem ofereceu.
  final String? de;
  final String? para;
  final String? mensagem;
  final DateTime? expiraEm;

  /// Fui eu que comprei este cartão.
  final bool eMeu;
  final bool resgatadoPorMim;

  factory CartaoPresenteVisto.deMapa(Map<String, dynamic> m) =>
      CartaoPresenteVisto(
        valorCents: _inteiro(m['valor_cents'], 0),
        podeResgatar: m['pode_resgatar'] == true,
        motivo: m['motivo']?.toString(),
        de: m['de']?.toString(),
        para: m['para']?.toString(),
        mensagem: m['mensagem']?.toString(),
        expiraEm: _data(m['expira_em']),
        eMeu: m['e_meu'] == true,
        resgatadoPorMim: m['resgatado_por_mim'] == true,
      );
}

/// Um cartão que eu comprei (lista "Os cartões que ofereci").
@immutable
class CartaoPresenteMeu {
  const CartaoPresenteMeu({
    required this.id,
    required this.valorCents,
    required this.estado,
    required this.codigoFim,
    this.paraNome,
    this.criadoEm,
    this.expiraEm,
    this.resgatadoEm,
    this.emRevisao = false,
  });

  final String id;
  final int valorCents;

  /// `por_pagar`, `pago`, `resgatado`, `expirado`, `reembolsado`.
  final String estado;

  /// Os 4 últimos caracteres do código (para o reconhecer na lista).
  final String codigoFim;
  final String? paraNome;
  final DateTime? criadoEm;
  final DateTime? expiraEm;
  final DateTime? resgatadoEm;

  /// Há um pedido de reembolso em análise: não dá para resgatar nem reenviar.
  final bool emRevisao;

  /// Ainda está por usar: faz sentido voltar a enviar o link.
  bool get podeReenviar => estado == 'pago' && !emRevisao;

  factory CartaoPresenteMeu.deMapa(Map<String, dynamic> m) => CartaoPresenteMeu(
        id: (m['id'] ?? '').toString(),
        valorCents: _inteiro(m['valor_cents'], 0),
        estado: (m['estado'] ?? '').toString(),
        codigoFim: (m['codigo_fim'] ?? '').toString(),
        paraNome: m['para_nome']?.toString(),
        criadoEm: _data(m['criado_em']),
        expiraEm: _data(m['expira_em']),
        resgatadoEm: _data(m['resgatado_em']),
        emRevisao: m['em_revisao'] == true,
      );
}
