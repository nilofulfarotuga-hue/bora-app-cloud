import '../l10n/tr.dart';

/// nota-90 B16 (06/12/2026) · SAÚDE DA LOJA.
///
/// O que a RPC `loja_saude(loja, dias, ate)` devolve (PROPOSTA
/// `supabase/migrations/PROPOSTA_20261206_nota90_b16_saude_loja.sql`), já
/// arrumado para o ecrã do parceiro e para o CSV. Tudo aqui é puro: os testes
/// não precisam de rede.

num _n(Object? v) {
  if (v is num) return v;
  if (v is String) return num.tryParse(v) ?? 0;
  return 0;
}

num? _nOuNulo(Object? v) {
  if (v == null) return null;
  if (v is num) return v;
  if (v is String) return num.tryParse(v);
  return null;
}

List<Map<String, dynamic>> _lista(Object? v) => v is List
    ? [for (final e in v) if (e is Map) Map<String, dynamic>.from(e)]
    : const [];

/// Os números de uma janela (a atual ou a anterior do mesmo tamanho).
class NumerosSaude {
  const NumerosSaude({
    this.pedidos = 0,
    this.entregues = 0,
    this.cancelados = 0,
    this.faturacao = 0,
    this.ticketMedio = 0,
    this.clientesNovos = 0,
    this.clientesRepetidos = 0,
    this.aceitacaoMin,
    this.preparacaoMin,
    this.avaliacaoMedia,
    this.avaliacoes = 0,
  });

  factory NumerosSaude.deJson(Object? j) {
    final m = j is Map ? j : const {};
    return NumerosSaude(
      pedidos: _n(m['pedidos']).toInt(),
      entregues: _n(m['entregues']).toInt(),
      cancelados: _n(m['cancelados']).toInt(),
      faturacao: _n(m['faturacao']).toDouble(),
      ticketMedio: _n(m['ticket_medio']).toDouble(),
      clientesNovos: _n(m['clientes_novos']).toInt(),
      clientesRepetidos: _n(m['clientes_repetidos']).toInt(),
      aceitacaoMin: _nOuNulo(m['aceitacao_min'])?.toDouble(),
      preparacaoMin: _nOuNulo(m['preparacao_min'])?.toDouble(),
      avaliacaoMedia: _nOuNulo(m['avaliacao_media'])?.toDouble(),
      avaliacoes: _n(m['avaliacoes_n']).toInt(),
    );
  }

  final int pedidos;
  final int entregues;
  final int cancelados;
  final double faturacao;
  final double ticketMedio;
  final int clientesNovos;
  final int clientesRepetidos;
  final double? aceitacaoMin;
  final double? preparacaoMin;
  final double? avaliacaoMedia;
  final int avaliacoes;

  /// Parte dos pedidos que acabou cancelada ou recusada (0 a 1).
  double get taxaCancelamento => pedidos == 0 ? 0 : cancelados / pedidos;
}

class PratoPoucoPedido {
  const PratoPoucoPedido(this.id, this.nome, this.vistas, this.pedidos);
  final String id;
  final String nome;
  final int vistas;
  final int pedidos;
}

class SaudeLoja {
  const SaudeLoja({
    required this.lojaId,
    required this.lojaNome,
    required this.dias,
    required this.atual,
    required this.anterior,
    this.porHora = const [],
    this.porDia = const [],
    this.cancelamentos = const [],
    this.pratos = const [],
    this.estrelas = const {},
    this.de,
    this.ate,
  });

  /// `null` quando a resposta diz `ok:false` (por exemplo `desligado`).
  static SaudeLoja? deJson(Object? j) {
    if (j is! Map || j['ok'] != true) return null;
    final loja = j['loja'] is Map ? j['loja'] as Map : const {};
    final per = j['periodo'] is Map ? j['periodo'] as Map : const {};
    return SaudeLoja(
      lojaId: '${loja['id'] ?? ''}',
      lojaNome: '${loja['nome'] ?? ''}',
      dias: _n(per['dias']).toInt(),
      de: DateTime.tryParse('${per['de'] ?? ''}'),
      ate: DateTime.tryParse('${per['ate'] ?? ''}'),
      atual: NumerosSaude.deJson(j['atual']),
      anterior: NumerosSaude.deJson(j['anterior']),
      porHora: [for (final e in _lista(j['por_hora'])) _n(e['pedidos']).toInt()],
      porDia: [for (final e in _lista(j['por_dia'])) _n(e['pedidos']).toInt()],
      cancelamentos: [
        for (final e in _lista(j['cancelamentos']))
          MapEntry('${e['motivo'] ?? 'sem_motivo'}', _n(e['n']).toInt()),
      ],
      pratos: [
        for (final e in _lista(j['pratos_pouco_pedidos']))
          PratoPoucoPedido('${e['product_id'] ?? ''}', '${e['nome'] ?? ''}',
              _n(e['vistas']).toInt(), _n(e['pedidos']).toInt()),
      ],
      estrelas: {
        for (final e in _lista(j['estrelas']))
          _n(e['estrelas']).toInt(): _n(e['n']).toInt(),
      },
    );
  }

  final String lojaId;
  final String lojaNome;
  final int dias;
  final DateTime? de;
  final DateTime? ate;
  final NumerosSaude atual;
  final NumerosSaude anterior;

  /// 24 posições (hora de Lisboa 0–23): pedidos entregues.
  final List<int> porHora;

  /// 7 posições (segunda a domingo): pedidos entregues.
  final List<int> porDia;
  final List<MapEntry<String, int>> cancelamentos;
  final List<PratoPoucoPedido> pratos;

  /// estrelas (1–5) → quantas avaliações.
  final Map<int, int> estrelas;

  /// A hora com mais pedidos entregues (a mais cedo, se empatar), ou `null`.
  int? get horaDePico {
    int? melhor;
    for (var h = 0; h < porHora.length; h++) {
      if (porHora[h] > 0 && (melhor == null || porHora[h] > porHora[melhor])) {
        melhor = h;
      }
    }
    return melhor;
  }
}

/// Variação em % de [anterior] para [atual]; `null` se não há base (anterior 0).
int? variacaoPct(num atual, num anterior) {
  if (anterior == 0) return null;
  return ((atual - anterior) / anterior * 100).round();
}

/// O motivo de cancelamento como o parceiro o lê (PT-PT).
String motivoCancelamentoTexto(String codigo) {
  switch (codigo) {
    case 'client_request':
      return 'Pedido pelo cliente'.tr;
    case 'driver_unavailable':
      return 'Sem estafeta disponível'.tr;
    case 'partner_unable':
      return 'A loja não conseguiu fazer'.tr;
    case 'partner_rejected':
      return 'Recusado pela loja'.tr;
    case 'payment_failed':
      return 'O pagamento falhou'.tr;
    case 'system_error':
      return 'Erro do sistema'.tr;
    case 'address_invalid':
      return 'Morada inválida'.tr;
    case 'food_quality_issue':
      return 'Problema com a comida'.tr;
    case 'fraud_suspected':
      return 'Suspeita de fraude'.tr;
    case 'other':
      return 'Outro motivo'.tr;
  }
  return 'Sem motivo indicado'.tr;
}

String _dec(num v, [int casas = 1]) =>
    v.toStringAsFixed(casas).replaceAll('.', ',');

/// Três conselhos simples tirados dos números, por regras (sem IA).
/// Vêm por ordem de importância; se sobrar espaço, entram os conselhos gerais.
List<String> conselhosSaudeLoja(SaudeLoja s) {
  final a = s.atual;
  final b = s.anterior;
  final out = <String>[];

  if (a.pedidos >= 3 && a.taxaCancelamento > 0.15) {
    out.add('{0} de {1} pedidos foram cancelados. Confirma o stock e o horário antes de abrir: cada cancelamento afasta um cliente.'
        .trArgs([a.cancelados, a.pedidos]));
  }
  if (a.aceitacaoMin != null && a.aceitacaoMin! > 5) {
    out.add('Aceitas os pedidos em {0} min em média. Abaixo de 3 min a comida chega mais depressa: liga o som e deixa o tablet à vista.'
        .trArgs([_dec(a.aceitacaoMin!)]));
  }
  if (a.preparacaoMin != null && a.preparacaoMin! > 25) {
    out.add('Da aceitação até o pedido sair da loja passam {0} min em média. Se é o normal, ajusta o tempo de preparação para a promessa ao cliente ser certa.'
        .trArgs([_dec(a.preparacaoMin!)]));
  }
  if (a.avaliacoes >= 3 && (a.avaliacaoMedia ?? 5) < 4.3) {
    out.add('A tua nota média é {0}. Lê os comentários e responde aos clientes: quem é ouvido volta.'
        .trArgs([_dec(a.avaliacaoMedia!, 1)]));
  }
  if (s.pratos.isNotEmpty) {
    final p = s.pratos.first;
    out.add('"{0}" foi visto {1} vezes e pedido {2}. Revê a foto, a descrição ou o preço.'
        .trArgs([p.nome, p.vistas, p.pedidos]));
  }
  final v = variacaoPct(a.pedidos, b.pedidos);
  if (v != null && v <= -20) {
    out.add('Tiveste {0} pedidos contra {1} no período anterior. Uma promoção ou um prato em destaque ajudam a recuperar.'
        .trArgs([a.pedidos, b.pedidos]));
  }
  if (a.entregues >= 5 && a.clientesRepetidos == 0) {
    out.add('Nenhum cliente voltou a comprar neste período. Um cartão de fidelidade ajuda a trazê-los de volta.'.tr);
  }
  final pico = s.horaDePico;
  if (pico != null) {
    out.add('A tua hora mais forte é às {0}h. Garante a loja aberta e a equipa pronta a essa hora.'
        .trArgs([pico]));
  }
  if (v != null && v >= 20) {
    out.add('Boa: mais {0}% de pedidos do que no período anterior. Mantém o ritmo.'.trArgs([v]));
  }
  if (out.length < 3 && a.entregues < 5) {
    out.add('Ainda há poucos pedidos para tirar conclusões. Partilha a tua loja nas redes com o link do Bora.'.tr);
  }
  if (out.length < 3) {
    out.add('Fotos reais, boas descrições e preços certos são o que mais faz um cliente pedir.'.tr);
  }
  if (out.length < 3) {
    out.add('Mantém o horário da app igual ao da porta: loja aberta na app e fechada à porta gera cancelamentos.'.tr);
  }
  return out.take(3).toList();
}

String _csvCampo(Object? c) {
  final s = (c ?? '').toString();
  return RegExp(r'[;"\r\n]').hasMatch(s) ? '"${s.replaceAll('"', '""')}"' : s;
}

String _linha(List<Object?> c) => c.map(_csvCampo).join(';');

/// O relatório inteiro em CSV (separador ';', vírgula decimal: o Excel em
/// português abre em colunas).
String saudeLojaParaCsv(SaudeLoja s) {
  final a = s.atual;
  final b = s.anterior;
  String e(num v) => _dec(v, 2);
  String m(double? v) => v == null ? '' : _dec(v);
  final l = <String>[
    _linha(['Saúde da loja'.tr, s.lojaNome]),
    _linha(['Período (dias)'.tr, s.dias]),
    '',
    _linha(['Indicador'.tr, 'Atual'.tr, 'Período anterior'.tr]),
    _linha(['Pedidos'.tr, a.pedidos, b.pedidos]),
    _linha(['Entregues'.tr, a.entregues, b.entregues]),
    _linha(['Cancelados'.tr, a.cancelados, b.cancelados]),
    _linha(['Faturação (€)'.tr, e(a.faturacao), e(b.faturacao)]),
    _linha(['Ticket médio (€)'.tr, e(a.ticketMedio), e(b.ticketMedio)]),
    _linha(['Clientes novos'.tr, a.clientesNovos, b.clientesNovos]),
    _linha(['Clientes que voltaram'.tr, a.clientesRepetidos, b.clientesRepetidos]),
    _linha(['Aceitação (min)'.tr, m(a.aceitacaoMin), m(b.aceitacaoMin)]),
    _linha(['Preparação (min)'.tr, m(a.preparacaoMin), m(b.preparacaoMin)]),
    _linha(['Avaliação média'.tr, m(a.avaliacaoMedia), m(b.avaliacaoMedia)]),
    _linha(['Avaliações'.tr, a.avaliacoes, b.avaliacoes]),
    '',
    _linha(['Hora'.tr, 'Pedidos'.tr]),
    for (var h = 0; h < s.porHora.length; h++) _linha(['${h}h', s.porHora[h]]),
    '',
    _linha(['Dia da semana'.tr, 'Pedidos'.tr]),
    for (var d = 0; d < s.porDia.length && d < 7; d++)
      _linha([diasDaSemana()[d], s.porDia[d]]),
    '',
    _linha(['Motivo do cancelamento'.tr, 'Pedidos'.tr]),
    for (final c in s.cancelamentos) _linha([motivoCancelamentoTexto(c.key), c.value]),
    '',
    _linha(['Prato visto e pouco pedido'.tr, 'Vistas'.tr, 'Pedidos'.tr]),
    for (final p in s.pratos) _linha([p.nome, p.vistas, p.pedidos]),
    '',
    _linha(['Conselhos'.tr]),
    for (final c in conselhosSaudeLoja(s)) _linha([c]),
  ];
  return '${l.join('\r\n')}\r\n';
}

/// Segunda a domingo, abreviado.
List<String> diasDaSemana() =>
    ['Seg'.tr, 'Ter'.tr, 'Qua'.tr, 'Qui'.tr, 'Sex'.tr, 'Sáb'.tr, 'Dom'.tr];

/// Uma linha da lista do admin (`admin_lojas_saude`), pior primeiro.
class LojaSaudeAdmin {
  const LojaSaudeAdmin({
    required this.id,
    required this.nome,
    this.nota,
    this.pedidos = 0,
    this.pedidosAnterior = 0,
    this.entregues = 0,
    this.cancelados = 0,
    this.taxaCancelamento = 0,
    this.faturacao = 0,
    this.ticketMedio = 0,
    this.aceitacaoMin,
    this.preparacaoMin,
    this.avaliacaoMedia,
  });

  factory LojaSaudeAdmin.deJson(Map<String, dynamic> m) => LojaSaudeAdmin(
        id: '${m['restaurant_id'] ?? ''}',
        nome: '${m['nome'] ?? ''}',
        nota: _nOuNulo(m['nota'])?.toInt(),
        pedidos: _n(m['pedidos']).toInt(),
        pedidosAnterior: _n(m['pedidos_anterior']).toInt(),
        entregues: _n(m['entregues']).toInt(),
        cancelados: _n(m['cancelados']).toInt(),
        taxaCancelamento: _n(m['taxa_cancelamento']).toDouble(),
        faturacao: _n(m['faturacao']).toDouble(),
        ticketMedio: _n(m['ticket_medio']).toDouble(),
        aceitacaoMin: _nOuNulo(m['aceitacao_min'])?.toDouble(),
        preparacaoMin: _nOuNulo(m['preparacao_min'])?.toDouble(),
        avaliacaoMedia: _nOuNulo(m['avaliacao_media'])?.toDouble(),
      );

  final String id;
  final String nome;
  final int? nota;
  final int pedidos;
  final int pedidosAnterior;
  final int entregues;
  final int cancelados;
  final double taxaCancelamento;
  final double faturacao;
  final double ticketMedio;
  final double? aceitacaoMin;
  final double? preparacaoMin;
  final double? avaliacaoMedia;
}

/// Pior primeiro (nota mais baixa); sem nota vai para o fim. Igual à ordem
/// do servidor, para a lista não saltar quando se ordena no ecrã.
List<LojaSaudeAdmin> ordenarPiorPrimeiro(Iterable<LojaSaudeAdmin> lojas) {
  final l = lojas.toList();
  l.sort((x, y) {
    final a = x.nota ?? 1000, b = y.nota ?? 1000;
    if (a != b) return a.compareTo(b);
    if (x.pedidos != y.pedidos) return y.pedidos.compareTo(x.pedidos);
    return x.nome.compareTo(y.nome);
  });
  return l;
}
