// nota-90 B37 (06/12/2026) — Casa no automático: um plano da casa num só
// calendário (limpezas dos planos, cabaz semanal do mercado e lembretes da
// farmácia). Model → Store → Screen: aqui só os dados e as contas puras.
//
// O servidor (plano_casa_calendario / plano_casa_cabazes) é a fonte; nada aqui
// calcula preços nem compra: o cabaz confirmado vai para o carrinho pelo
// "Pedir de novo" de sempre e o cliente paga no checkout.

import '../l10n/tr.dart';

/// O que aparece no calendário.
enum TipoEventoCasa {
  limpeza,
  cabaz,
  farmacia;

  static TipoEventoCasa? deTexto(String? s) => switch (s) {
        'limpeza' => TipoEventoCasa.limpeza,
        'cabaz' => TipoEventoCasa.cabaz,
        'farmacia' => TipoEventoCasa.farmacia,
        _ => null,
      };
}

DateTime? _data(Object? v) {
  if (v == null) return null;
  final d = DateTime.tryParse('$v');
  return d == null ? null : DateTime(d.year, d.month, d.day);
}

/// Um acontecimento da casa num dia (data de Lisboa).
class EventoCasa {
  const EventoCasa({
    required this.tipo,
    required this.data,
    this.hora,
    this.nome,
    required this.refId,
    this.itens,
    this.estado = '',
    this.precisaConfirmar = false,
    this.confirmado = false,
  });

  final TipoEventoCasa tipo;
  final DateTime data;

  /// "10:00" nas limpezas; nulo no cabaz e na farmácia (todo o dia).
  final String? hora;

  /// Loja do cabaz ou farmácia do lembrete.
  final String? nome;

  /// Plano de limpeza, cabaz ou lembrete a que pertence.
  final String refId;

  /// Quantos artigos tem o cabaz.
  final int? itens;

  /// limpeza: estado da visita ou "plano"; cabaz: agendado / por_confirmar /
  /// confirmado; farmácia: "lembrete".
  final String estado;
  final bool precisaConfirmar;
  final bool confirmado;

  bool get cabazPorConfirmar =>
      tipo == TipoEventoCasa.cabaz && estado == 'por_confirmar';

  static EventoCasa? deMapa(Map<String, dynamic> m) {
    final tipo = TipoEventoCasa.deTexto(m['tipo'] as String?);
    final data = _data(m['data']);
    if (tipo == null || data == null) return null;
    final hora = (m['hora'] as String?)?.trim();
    return EventoCasa(
      tipo: tipo,
      data: data,
      hora: hora == null || hora.isEmpty ? null : hora,
      nome: (m['nome'] as String?)?.trim().isEmpty ?? true
          ? null
          : (m['nome'] as String).trim(),
      refId: '${m['ref_id'] ?? ''}',
      itens: (m['itens'] as num?)?.toInt(),
      estado: '${m['estado'] ?? ''}',
      precisaConfirmar: m['precisa_confirmar'] == true,
      confirmado: m['confirmado'] == true,
    );
  }

  /// Lê a lista do servidor; o que não se perceber fica de fora.
  static List<EventoCasa> daLista(Object? lista) {
    final out = <EventoCasa>[];
    if (lista is! List) return out;
    for (final x in lista) {
      if (x is! Map) continue;
      final e = deMapa(Map<String, dynamic>.from(x));
      if (e != null) out.add(e);
    }
    return out;
  }
}

/// Um artigo do cabaz (só para mostrar; o carrinho usa o pedido original).
class ArtigoCabaz {
  const ArtigoCabaz(this.nome, this.quantidade);
  final String nome;
  final num quantidade;

  String get rotulo {
    final q = quantidade == quantidade.roundToDouble()
        ? quantidade.toInt().toString()
        : quantidade.toString();
    return '$q× $nome';
  }
}

/// Cabaz semanal: um pedido antigo entregue que se repete num dia da semana.
class CabazCasa {
  const CabazCasa({
    required this.id,
    required this.nome,
    required this.orderId,
    this.loja,
    this.itens = const [],
    required this.diaSemana,
    this.ativo = true,
    required this.proximaEntrega,
    this.confirmadoPara,
  });

  final String id;
  final String nome;
  final String orderId;
  final String? loja;
  final List<ArtigoCabaz> itens;

  /// 1 = segunda … 7 = domingo.
  final int diaSemana;
  final bool ativo;
  final DateTime proximaEntrega;
  final DateTime? confirmadoPara;

  bool get confirmado =>
      confirmadoPara != null && confirmadoPara == proximaEntrega;

  /// Confirma-se na véspera ou no próprio dia (regra do servidor).
  bool podeConfirmar(DateTime hoje) {
    final h = DateTime(hoje.year, hoje.month, hoje.day);
    return !confirmado &&
        !h.isBefore(proximaEntrega.subtract(const Duration(days: 1))) &&
        !h.isAfter(proximaEntrega);
  }

  /// "6× Leite, 2× Pão +3".
  String resumo({int max = 3}) {
    final r = itens.map((i) => i.rotulo).toList();
    if (r.length <= max) return r.join(', ');
    return '${r.take(max).join(', ')} +${r.length - max}';
  }

  static CabazCasa? deMapa(Map<String, dynamic> m) {
    final prox = _data(m['proxima_entrega']);
    final dia = (m['dia_semana'] as num?)?.toInt();
    if (prox == null || dia == null || dia < 1 || dia > 7) return null;
    final itens = m['itens'];
    return CabazCasa(
      id: '${m['id'] ?? ''}',
      nome: '${m['nome'] ?? ''}'.trim().isEmpty
          ? 'Cabaz da semana'
          : '${m['nome']}'.trim(),
      orderId: '${m['order_id'] ?? ''}',
      loja: (m['loja'] as String?)?.trim().isEmpty ?? true
          ? null
          : (m['loja'] as String).trim(),
      itens: [
        if (itens is List)
          for (final i in itens)
            if (i is Map)
              ArtigoCabaz('${i['nome'] ?? '?'}',
                  (i['quantidade'] as num?) ?? 1),
      ],
      diaSemana: dia,
      ativo: m['ativo'] != false,
      proximaEntrega: prox,
      confirmadoPara: _data(m['confirmado_para']),
    );
  }
}

/// Os acontecimentos agrupados por dia, pela ordem do calendário.
List<MapEntry<DateTime, List<EventoCasa>>> agruparPorDia(
    Iterable<EventoCasa> eventos) {
  final porDia = <DateTime, List<EventoCasa>>{};
  for (final e in eventos) {
    (porDia[e.data] ??= <EventoCasa>[]).add(e);
  }
  final dias = porDia.keys.toList()..sort();
  return [for (final d in dias) MapEntry(d, porDia[d]!)];
}

/// Nome do dia da semana (1 = segunda … 7 = domingo), em PT-PT.
String nomeDiaSemana(int dia) => switch (dia) {
      1 => 'Segunda-feira'.tr,
      2 => 'Terça-feira'.tr,
      3 => 'Quarta-feira'.tr,
      4 => 'Quinta-feira'.tr,
      5 => 'Sexta-feira'.tr,
      6 => 'Sábado'.tr,
      _ => 'Domingo'.tr,
    };

/// "Hoje", "Amanhã" ou "Quinta-feira, 10/12".
String rotuloDia(DateTime dia, DateTime hoje) {
  // Conta-se em UTC: entre meias-noites locais, na mudança da hora o dia tem
  // 23 h e o inDays dava 0 ("Hoje" no dia seguinte).
  final diff = DateTime.utc(dia.year, dia.month, dia.day)
      .difference(DateTime.utc(hoje.year, hoje.month, hoje.day))
      .inDays;
  if (diff == 0) return 'Hoje'.tr;
  if (diff == 1) return 'Amanhã'.tr;
  final dd = dia.day.toString().padLeft(2, '0');
  final mm = dia.month.toString().padLeft(2, '0');
  return '${nomeDiaSemana(dia.weekday)}, $dd/$mm';
}

/// Quantas coisas de cada tipo há nos eventos (para o cabeçalho e o resumo).
Map<TipoEventoCasa, int> contarPorTipo(Iterable<EventoCasa> eventos) {
  final c = {for (final t in TipoEventoCasa.values) t: 0};
  for (final e in eventos) {
    c[e.tipo] = c[e.tipo]! + 1;
  }
  return c;
}
