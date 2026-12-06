import '../l10n/tr.dart';

/// nota-90 B23 (06/12/2026) — Assistente do parceiro.
///
/// Os números da loja que a Edge Function `partner-assistente` devolve em
/// `factos` (tirados de `partner_assistente_contexto`, que lê
/// `partner_weekly_report_data`, a mesma função do relatório semanal). A app
/// mostra-os por baixo da resposta da IA ("os números usados") e, se a IA não
/// responder, mostra só estes números: nunca fica em branco.

/// Euros como o parceiro lê: 340.5 -> "340,50 €".
String eurosAssistente(num? v) =>
    '${(v ?? 0).toStringAsFixed(2).replaceAll('.', ',')} €';

int _int(Object? v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}') ?? 0;
int? _intOuNulo(Object? v) =>
    v == null ? null : (v is num ? v.toInt() : int.tryParse('$v'));
double _num(Object? v) =>
    v is num ? v.toDouble() : double.tryParse('${v ?? ''}') ?? 0;
Map<String, dynamic>? _mapa(Object? v) =>
    v is Map ? Map<String, dynamic>.from(v) : null;

/// Prato com contagens (o mais vendido ou o candidato a promoção).
class PratoAssistente {
  const PratoAssistente({
    required this.nome,
    required this.pedidos,
    this.vistas = 0,
    this.conversaoPct,
  });

  final String nome;
  final int pedidos;
  final int vistas;
  final int? conversaoPct;

  static PratoAssistente? fromMap(Object? v) {
    final m = _mapa(v);
    if (m == null || '${m['nome'] ?? ''}'.trim().isEmpty) return null;
    return PratoAssistente(
      nome: '${m['nome']}'.trim(),
      pedidos: _int(m['pedidos']),
      vistas: _int(m['vistas']),
      conversaoPct: _intOuNulo(m['conversao_pct']),
    );
  }
}

class FactosLoja {
  const FactosLoja({
    this.inicioTxt = '',
    this.fimTxt = '',
    this.pedidos = 0,
    this.pedidosSemanaAnterior = 0,
    this.variacaoPct,
    this.vendas = 0,
    this.acertoLiquido = 0,
    this.acertoSentido = 'zero',
    this.pratoTop,
    this.horaPico,
    this.horaPicoPedidos = 0,
    this.estaSemanaInicioTxt = '',
    this.estaSemanaPedidos = 0,
    this.estaSemanaVendas = 0,
    this.promocao,
  });

  final String inicioTxt;
  final String fimTxt;
  final int pedidos;
  final int pedidosSemanaAnterior;
  final int? variacaoPct;
  final double vendas;
  final double acertoLiquido;
  final String acertoSentido;
  final PratoAssistente? pratoTop;
  final int? horaPico;
  final int horaPicoPedidos;
  final String estaSemanaInicioTxt;
  final int estaSemanaPedidos;
  final double estaSemanaVendas;
  final PratoAssistente? promocao;

  factory FactosLoja.fromMap(Object? v) {
    final m = _mapa(v) ?? const <String, dynamic>{};
    final p = _mapa(m['semana_passada']) ?? const <String, dynamic>{};
    final e = _mapa(m['esta_semana']) ?? const <String, dynamic>{};
    final hora = _mapa(p['hora_pico']);
    return FactosLoja(
      inicioTxt: '${p['inicio_txt'] ?? ''}',
      fimTxt: '${p['fim_txt'] ?? ''}',
      pedidos: _int(p['pedidos']),
      pedidosSemanaAnterior: _int(p['pedidos_semana_anterior']),
      variacaoPct: _intOuNulo(p['variacao_pct']),
      vendas: _num(p['vendas']),
      acertoLiquido: _num(p['acerto_liquido']),
      acertoSentido: '${p['acerto_sentido'] ?? 'zero'}',
      pratoTop: PratoAssistente.fromMap(p['prato_top']),
      horaPico: hora == null ? null : _intOuNulo(hora['hora']),
      horaPicoPedidos: hora == null ? 0 : _int(hora['pedidos']),
      estaSemanaInicioTxt: '${e['inicio_txt'] ?? ''}',
      estaSemanaPedidos: _int(e['pedidos']),
      estaSemanaVendas: _num(e['vendas']),
      promocao: PratoAssistente.fromMap(m['promocao']),
    );
  }

  String get _sentidoTxt => switch (acertoSentido) {
        'bora_pays_partner' => 'o Bora paga à loja'.tr,
        'partner_pays_bora' => 'a loja paga ao Bora'.tr,
        _ => 'nada a acertar'.tr,
      };

  List<String> _semana() => [
        'Semana de {0} a {1}: {2} pedidos'.trArgs([inicioTxt, fimTxt, pedidos]),
        'Vendas: {0}'.trArgs([eurosAssistente(vendas)]),
        if (variacaoPct != null)
          'Face à semana antes ({0} pedidos): {1}%'.trArgs([
            pedidosSemanaAnterior,
            variacaoPct! > 0 ? '+$variacaoPct' : '$variacaoPct',
          ]),
      ];

  /// As linhas de números que respondem à pergunta rápida [indice] (0 a 4,
  /// pela ordem de [perguntasRapidasAssistente]). Outro índice (pergunta
  /// escrita pelo parceiro) = o resumo da semana.
  List<String> linhasPara(int? indice) {
    switch (indice) {
      case 1:
        final p = promocao;
        if (p == null) {
          return ['Ainda nenhum prato com vistas suficientes para sugerir promoção.'.tr];
        }
        return [
          '{0}: {1} vistas e {2} pedidos ({3}% dos que viram pediram)'
              .trArgs([p.nome, p.vistas, p.pedidos, p.conversaoPct ?? 0]),
        ];
      case 2:
        final t = pratoTop;
        return [
          t == null
              ? 'Ainda sem pratos vendidos na semana passada.'.tr
              : 'Mais vendido: {0} ({1} pedidos)'.trArgs([t.nome, t.pedidos]),
        ];
      case 3:
        return [
          horaPico == null
              ? 'Ainda sem pedidos para saber a hora mais forte.'.tr
              : 'Hora com mais pedidos: {0}h ({1} pedidos)'
                  .trArgs([horaPico, horaPicoPedidos]),
        ];
      case 4:
        return [
          'Acerto da semana passada: {0} ({1})'
              .trArgs([eurosAssistente(acertoLiquido.abs()), _sentidoTxt]),
          'Esta semana até agora: {0} pedidos, {1}'
              .trArgs([estaSemanaPedidos, eurosAssistente(estaSemanaVendas)]),
        ];
      default:
        return _semana();
    }
  }
}

/// As 5 perguntas rápidas (botões no ecrã do assistente).
List<String> get perguntasRapidasAssistente => [
      'Como correu a semana?'.tr,
      'Que prato devo pôr em promoção?'.tr,
      'Qual foi o prato mais vendido?'.tr,
      'A que horas vendo mais?'.tr,
      'Quanto vou receber esta semana?'.tr,
    ];

/// Resposta da Edge Function `partner-assistente`.
class RespostaAssistente {
  const RespostaAssistente({
    required this.ok,
    this.resposta,
    this.aviso,
    this.factos,
    this.usadas = 0,
    this.racao = 0,
  });

  final bool ok;

  /// Texto da IA (Claude Haiku). `null` quando a IA não respondeu: a app
  /// mostra só os números.
  final String? resposta;

  /// Mensagem para o parceiro quando não deu (ou a IA falhou).
  final String? aviso;
  final FactosLoja? factos;
  final int usadas;
  final int racao;

  factory RespostaAssistente.fromMap(Object? r) {
    if (r is! Map) {
      return RespostaAssistente(
          ok: false, aviso: 'Não foi possível responder agora. Tenta daqui a pouco.'.tr);
    }
    final m = Map<String, dynamic>.from(r);
    final texto = '${m['resposta'] ?? ''}'.trim();
    final ok = m['ok'] == true;
    String? aviso;
    switch (m['reason']) {
      case 'desligado':
        aviso = 'O assistente está desligado de momento.'.tr;
      case 'racao_esgotada':
        aviso = 'Chegaste ao limite de {0} perguntas por hoje. Volta amanhã.'
            .trArgs([_int(m['racao'])]);
      case 'ia_indisponivel':
        aviso = 'A IA não respondeu agora; aqui ficam os números da tua loja.'.tr;
      case 'pergunta_vazia':
        aviso = 'Escreve uma pergunta.'.tr;
      default:
        if (!ok) aviso = 'Não foi possível responder agora. Tenta daqui a pouco.'.tr;
    }
    return RespostaAssistente(
      ok: ok,
      resposta: texto.isEmpty ? null : texto,
      aviso: aviso,
      factos: m['factos'] is Map ? FactosLoja.fromMap(m['factos']) : null,
      usadas: _int(m['usadas']),
      racao: _int(m['racao']),
    );
  }
}
