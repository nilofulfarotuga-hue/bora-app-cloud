/// Modelos da página inicial viva (nota-90-2026-12-05 · B10): o tempo na
/// Guarda, os eventos do dia e o "Para ti". Tudo vem do servidor
/// (`inicio_vivo_estado` e `inicio_vivo_para_ti`); a app nunca fala com um
/// serviço de meteorologia.
library;

double? _numero(Object? v) {
  if (v is num) return v.toDouble();
  if (v is String) return double.tryParse(v.trim().replaceAll(',', '.'));
  return null;
}

String? _texto(Object? v) {
  final s = (v ?? '').toString().trim();
  return s.isEmpty ? null : s;
}

/// O tempo na Guarda, tal como o servidor o guardou.
class TempoGuarda {
  const TempoGuarda({
    required this.temperatura,
    required this.chuva,
    this.lidoEm,
  });

  /// Graus Celsius.
  final double temperatura;

  /// Está a chover (ou a nevar) agora.
  final bool chuva;

  /// Quando o servidor leu este valor.
  final DateTime? lidoEm;

  /// `null` quando o servidor não tem valor (sem leitura recente, tempo
  /// desligado no painel) ou a resposta não tem a forma esperada.
  static TempoGuarda? doServidor(Object? v) {
    if (v is! Map) return null;
    final t = _numero(v['temperatura']);
    final chuva = v['chuva'];
    if (t == null || chuva is! bool) return null;
    return TempoGuarda(
      temperatura: t,
      chuva: chuva,
      lidoEm: DateTime.tryParse('${v['lido_em'] ?? ''}'),
    );
  }
}

/// A partir de quantos graus é "frio" e "calor" (definições do painel).
class LimitesDoTempo {
  const LimitesDoTempo({this.frioAte = 10, this.calorDesde = 25});

  final double frioAte;
  final double calorDesde;

  /// Valores sem sentido (frio acima do calor) voltam aos de origem.
  static LimitesDoTempo doServidor(Object? frio, Object? calor) {
    final f = _numero(frio);
    final c = _numero(calor);
    if (f == null || c == null || f >= c) return const LimitesDoTempo();
    return LimitesDoTempo(frioAte: f, calorDesde: c);
  }
}

/// Um evento do dia (feriado, jogo do Guarda FC…), editado no painel admin.
class EventoInicio {
  const EventoInicio({
    required this.id,
    required this.tipo,
    required this.titulo,
    required this.tipoDestino,
    required this.destino,
    this.subtitulo,
    this.tituloEn,
    this.subtituloEn,
  });

  final String id;

  /// feriado_nacional | feriado_municipal | jogo | outro
  final String tipo;
  final String titulo;
  final String? subtitulo;
  final String? tituloEn;
  final String? subtituloEn;

  /// loja | categoria | cozinha | produto | pesquisa
  final String tipoDestino;
  final String destino;

  String tituloNoIdioma({required bool ingles}) =>
      ingles ? (tituloEn ?? titulo) : titulo;

  String? subtituloNoIdioma({required bool ingles}) =>
      ingles ? (subtituloEn ?? subtitulo) : subtitulo;

  /// `null` se faltar o título ou o destino: uma faixa que não leva a lado
  /// nenhum não se mostra.
  static EventoInicio? doServidor(Object? v) {
    if (v is! Map) return null;
    final titulo = _texto(v['titulo']);
    final tipoDestino = _texto(v['tipo_destino']);
    final destino = _texto(v['destino']);
    if (titulo == null || tipoDestino == null || destino == null) return null;
    return EventoInicio(
      id: '${v['id'] ?? ''}',
      tipo: _texto(v['tipo']) ?? 'outro',
      titulo: titulo,
      subtitulo: _texto(v['subtitulo']),
      tituloEn: _texto(v['titulo_en']),
      subtituloEn: _texto(v['subtitulo_en']),
      tipoDestino: tipoDestino,
      destino: destino,
    );
  }
}

/// A resposta de `inicio_vivo_estado`: o tempo e os eventos de hoje.
class EstadoInicioVivo {
  const EstadoInicioVivo({
    this.tempo,
    this.limites = const LimitesDoTempo(),
    this.eventos = const [],
  });

  static const EstadoInicioVivo vazio = EstadoInicioVivo();

  final TempoGuarda? tempo;
  final LimitesDoTempo limites;
  final List<EventoInicio> eventos;

  static EstadoInicioVivo doServidor(Object? v) {
    if (v is! Map || v['ok'] != true) return vazio;
    final eventos = v['eventos'];
    return EstadoInicioVivo(
      tempo: TempoGuarda.doServidor(v['tempo']),
      limites: LimitesDoTempo.doServidor(v['frio_ate'], v['calor_desde']),
      eventos: [
        if (eventos is List)
          for (final e in eventos)
            if (EventoInicio.doServidor(e) case final evento?) evento,
      ],
    );
  }
}

/// Um prato que a pessoa já pediu (para o "Para ti").
class PratoParaTi {
  const PratoParaTi({
    required this.productId,
    required this.restaurantId,
    required this.nome,
    required this.vezes,
  });

  final String productId;
  final String restaurantId;
  final String nome;

  /// Em quantos pedidos entregues este prato entrou.
  final int vezes;
}

/// Uma loja para a pessoa: onde já pede ("habitual") ou parecida com as que
/// pede e onde ainda não pediu ("parecida").
class LojaParaTi {
  const LojaParaTi({required this.id, required this.vezes, required this.habitual});

  final String id;
  final int vezes;
  final bool habitual;
}

/// A resposta de `inicio_vivo_para_ti`. Só traz dados da própria pessoa.
class ParaTi {
  const ParaTi({this.pratos = const [], this.lojas = const []});

  static const ParaTi vazio = ParaTi();

  final List<PratoParaTi> pratos;
  final List<LojaParaTi> lojas;

  bool get semNada => pratos.isEmpty && lojas.isEmpty;

  static ParaTi doServidor(Object? v) {
    if (v is! Map || v['ok'] != true) return vazio;
    final pratos = <PratoParaTi>[];
    final lojas = <LojaParaTi>[];
    if (v['pratos'] case final List lista) {
      for (final p in lista) {
        if (p is! Map) continue;
        final id = _texto(p['product_id']);
        final loja = _texto(p['restaurant_id']);
        final nome = _texto(p['nome']);
        if (id == null || loja == null || nome == null) continue;
        pratos.add(PratoParaTi(
          productId: id,
          restaurantId: loja,
          nome: nome,
          vezes: _numero(p['vezes'])?.toInt() ?? 0,
        ));
      }
    }
    if (v['lojas'] case final List lista) {
      for (final l in lista) {
        if (l is! Map) continue;
        final id = _texto(l['id']);
        if (id == null) continue;
        lojas.add(LojaParaTi(
          id: id,
          vezes: _numero(l['vezes'])?.toInt() ?? 0,
          habitual: l['motivo'] != 'parecida',
        ));
      }
    }
    return ParaTi(pratos: pratos, lojas: lojas);
  }
}
