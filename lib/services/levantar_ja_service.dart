import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../l10n/tr.dart';
import '../utils/euros.dart' as euros;
import '../utils/hora_lisboa.dart';

/// nota-90 B30 (06/12/2026) — "Levantar já" do estafeta.
///
/// O estafeta pede o saldo JÁ GANHO da semana (entregas feitas, descontado o
/// dinheiro que tem em mão) quando quiser: mínimo 10 €, sem taxa, uma vez por
/// dia. Tudo o que é dinheiro vem do servidor (`levantar_ja_saldo`,
/// `levantar_ja_pedir`); a app só mostra e pede.
///
/// Nasce DESLIGADO (`feature_levantar_ja`): sem a migração do bloco, o servidor
/// nem tem estas funções e o cartão não aparece.

/// Contas do "Levantar já", em cêntimos (vêm do acerto oficial do servidor).
class LevantarJaContas {
  const LevantarJaContas({
    required this.ganhoCents,
    required this.dinheiroEmMaoCents,
    required this.reembolsosCents,
    required this.tokensConvertidosCents,
    required this.levantadoSemanaCents,
    required this.liquidoSemanaCents,
    required this.dividasAntigasCents,
    required this.disponivelCents,
    required this.entregas,
  });

  final int ganhoCents;
  final int dinheiroEmMaoCents;
  final int reembolsosCents;
  final int tokensConvertidosCents;
  final int levantadoSemanaCents;
  final int liquidoSemanaCents;
  final int dividasAntigasCents;
  final int disponivelCents;
  final int entregas;

  static int _i(Object? v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;

  factory LevantarJaContas.fromJson(Map<String, dynamic> j) => LevantarJaContas(
        ganhoCents: _i(j['ganho_cents']),
        dinheiroEmMaoCents: _i(j['dinheiro_em_mao_cents']),
        reembolsosCents: _i(j['reembolsos_cents']),
        tokensConvertidosCents: _i(j['tokens_convertidos_cents']),
        levantadoSemanaCents: _i(j['levantado_semana_cents']),
        liquidoSemanaCents: _i(j['liquido_semana_cents']),
        dividasAntigasCents: _i(j['dividas_antigas_cents']),
        disponivelCents: _i(j['disponivel_cents']),
        entregas: _i(j['entregas']),
      );
}

/// Um levantamento já pedido.
class LevantamentoJa {
  const LevantamentoJa({
    required this.id,
    required this.valorCents,
    required this.estado,
    required this.via,
    this.criadoEm,
    this.prazoAte,
    this.pagoEm,
    this.motivo,
  });

  final String id;
  final int valorCents;

  /// na_fila | a_transferir | pago | recusado
  final String estado;

  /// stripe | fila
  final String via;
  final DateTime? criadoEm;
  final DateTime? prazoAte;
  final DateTime? pagoEm;
  final String? motivo;

  static DateTime? _d(Object? v) => v == null ? null : DateTime.tryParse('$v');

  factory LevantamentoJa.fromJson(Map<String, dynamic> j) => LevantamentoJa(
        id: '${j['id'] ?? ''}',
        valorCents: LevantarJaContas._i(j['valor_cents']),
        estado: '${j['estado'] ?? ''}',
        via: '${j['via'] ?? 'fila'}',
        criadoEm: _d(j['criado_em']),
        prazoAte: _d(j['prazo_ate']),
        pagoEm: _d(j['pago_em']),
        motivo: j['motivo'] as String?,
      );
}

/// Resposta de `levantar_ja_saldo`.
class LevantarJaSaldo {
  const LevantarJaSaldo({
    required this.ligado,
    this.minimoCents = 1000,
    this.prazoHoras = 24,
    this.via = 'fila',
    this.bloqueio,
    this.contas,
    this.ultimos = const [],
  });

  /// Desligado (ou sem resposta): o cartão não aparece.
  static const desligado = LevantarJaSaldo(ligado: false);

  final bool ligado;
  final int minimoCents;
  final int prazoHoras;
  final String via;

  /// Porque não pode levantar agora (null = pode).
  final String? bloqueio;
  final LevantarJaContas? contas;
  final List<LevantamentoJa> ultimos;

  bool get pode => ligado && bloqueio == null && contas != null;

  factory LevantarJaSaldo.fromJson(Map<String, dynamic> j) {
    if (j['ok'] != true || j['ligado'] != true) return desligado;
    final contas = j['contas'];
    return LevantarJaSaldo(
      ligado: true,
      minimoCents: LevantarJaContas._i(j['minimo_cents'] ?? 1000),
      prazoHoras: LevantarJaContas._i(j['prazo_horas'] ?? 24),
      via: '${j['via'] ?? 'fila'}',
      bloqueio: j['bloqueio'] as String?,
      contas: contas is Map
          ? LevantarJaContas.fromJson(Map<String, dynamic>.from(contas))
          : null,
      ultimos: [
        for (final l in (j['ultimos'] as List? ?? const []))
          if (l is Map) LevantamentoJa.fromJson(Map<String, dynamic>.from(l)),
      ],
    );
  }
}

/// O que aconteceu ao pedir.
class LevantarJaResultado {
  const LevantarJaResultado({required this.ok, this.erro, this.levantamento});

  final bool ok;
  final String? erro;
  final LevantamentoJa? levantamento;

  factory LevantarJaResultado.fromJson(Map<String, dynamic> j) {
    final l = j['levantamento'];
    return LevantarJaResultado(
      ok: j['ok'] == true,
      erro: j['erro'] as String?,
      levantamento:
          l is Map ? LevantamentoJa.fromJson(Map<String, dynamic>.from(l)) : null,
    );
  }
}

/// Frase em português (PT-PT) para cada motivo do servidor. Nunca mostra
/// códigos ao estafeta.
String levantarJaMotivo(String? codigo, {int minimoCents = 1000}) {
  switch (codigo) {
    case null:
      return '';
    case 'abaixo_do_minimo':
      return 'Só podes levantar a partir de {0}.'.trArgs([euros.eurCents(minimoCents)]);
    case 'ja_levantou_hoje':
      return 'Já levantaste hoje. Podes voltar a levantar amanhã.'.tr;
    case 'acima_do_disponivel':
      return 'Esse valor é maior do que tens disponível.'.tr;
    case 'semana_fechada':
      return 'O acerto desta semana já foi pago.'.tr;
    case 'bloqueado_por_divida':
      return 'Tens um valor em dívida com a Bora. Acerta primeiro para levantar.'.tr;
    case 'conta_nao_aprovada':
      return 'A tua conta de estafeta ainda não está aprovada.'.tr;
    case 'conta_bloqueada':
      return 'A tua conta está bloqueada. Fala com o apoio.'.tr;
    case 'desligado':
      return 'O levantamento imediato não está disponível agora.'.tr;
    default:
      return 'Não foi possível levantar agora. Tenta de novo.'.tr;
  }
}

/// Estado de um levantamento, em PT-PT.
String levantamentoEstadoTexto(LevantamentoJa l) {
  switch (l.estado) {
    case 'pago':
      return 'Pago'.tr;
    case 'recusado':
      return 'Não foi pago (volta ao acerto de segunda)'.tr;
    case 'a_transferir':
      return 'A transferir para a tua conta'.tr;
    default:
      final prazo = l.prazoAte;
      if (prazo == null) return 'Pedido · pago em até 24 h'.tr;
      return 'Pedido · pago até {0}'.trArgs([levantarJaQuando(prazo)]);
  }
}

/// "07/12 às 14:30", na hora de Lisboa.
String levantarJaQuando(DateTime instante) {
  final l = horaLisboa(instante);
  String dd(int n) => n.toString().padLeft(2, '0');
  return '{0} às {1}'.trArgs(['${dd(l.day)}/${dd(l.month)}', '${dd(l.hour)}:${dd(l.minute)}']);
}

/// As chamadas ao servidor, trocáveis nos testes.
class LevantarJaService {
  const LevantarJaService();

  static const Duration _limite = Duration(seconds: 15);

  SupabaseClient get _sb => Supabase.instance.client;

  Future<LevantarJaSaldo> saldo() async {
    try {
      final r = await _sb.rpc('levantar_ja_saldo').timeout(_limite);
      if (r is Map) return LevantarJaSaldo.fromJson(Map<String, dynamic>.from(r));
    } catch (_) {
      // Sem a função (migração por aplicar) ou sem rede: o cartão não aparece.
    }
    return LevantarJaSaldo.desligado;
  }

  Future<LevantarJaResultado> pedir(int valorCents) async {
    try {
      final r = await _sb.rpc('levantar_ja_pedir',
          params: {'p_valor_cents': valorCents}).timeout(_limite);
      if (r is! Map) return const LevantarJaResultado(ok: false);
      final res = LevantarJaResultado.fromJson(Map<String, dynamic>.from(r));
      final l = res.levantamento;
      if (res.ok && l != null && l.via == 'stripe') {
        // Transferência pela Stripe Connect. Se falhar, o servidor passa-o para
        // a fila do painel (pago em 24 h): o estafeta recebe na mesma.
        unawaited(_sb.functions
            .invoke('levantar-ja', body: {'id': l.id})
            .then((_) {}, onError: (_) {}));
      }
      return res;
    } catch (_) {
      return const LevantarJaResultado(ok: false);
    }
  }
}
