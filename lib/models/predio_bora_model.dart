// Missão predio-bora-2026-12-23 (bloco 3; mudança do Danilo 23/12 16:13: prédio em 3D, robôs que andam, nomes de
// 2 ou 3 palavras, 79 lugares) — o prédio dos agentes no painel admin (/admin/predio).
//
// A verdade vem da RPC `admin_predio_estado()` (migração b2 v2). Enquanto a RPC não existir no servidor, a store calcula
// o possível a partir de agentes_estado + agentes_corridas + despacho + maquinas, com os 79 lugares de
// predio_lugares_const.dart (os robôs do relógio e das Edge ficam "sem sinal" nesse modo: só a função do servidor lê o
// cron e o ia_gastos). Regras do Danilo: ninguém dorme; só trabalha à mesa com luz verde quem tem tarefa a correr ou
// sinal há menos de 6 minutos; robô livre anda pela sala; desligado fica de pé, apagado.

import '../utils/hora_lisboa.dart';
import 'predio_lugares_const.dart';

/// Nome de cada andar (10 Direção … 0 Casa das máquinas). Mudar aqui e na migração b1 ao mesmo tempo.
const Map<int, String> kAndaresNomes = {
  10: 'Direção',
  9: 'Auditoria e segurança',
  8: 'Financeiro',
  7: 'Tecnologia',
  6: 'Marketing',
  5: 'Lojas e vendas',
  4: 'Entregas e serviços',
  3: 'Apoio ao cliente',
  2: 'Laboratório e outros negócios',
  1: 'RH e estágio',
  0: 'Casa das máquinas',
};

/// Skills de cada agente do Hermes: os ficheiros da pasta `.claude/skills/agentes/<agente>/` (listados a 23/12/2026).
const Map<String, List<String>> kSkillsAgente = {
  'emerson': ['repartir-por-tabela', 'cobrar-resultados', 'o-que-nao-faz'],
  'fiscal': ['prova-independente', 'responder-a-claude-ai', 'risco-e-fraude'],
  'recrutador': ['candidatos-e-documentos', 'fila-de-espera', 'pausas-nunca-banir'],
  'contratador': ['vaga-com-motivo', 'entrevista-20-provas', 'estagio-e-saida'],
};

/// Estado de um lugar, em palavras simples (PT-BR no painel). As chaves são as da RPC e da cena 3D.
enum EstadoLugar {
  aTrabalhar('a-trabalhar', 'À mesa, a trabalhar'),
  livre('livre', 'Livre, a andar pela sala'),
  parado('parado', 'Parado (+24 h)'),
  semTrabalho('sem-trabalho', 'Sem trabalho (+7 dias)'),
  desligado('desligado', 'Desligado, de pé'),
  semSinal('sem-sinal', 'Sem sinal'),
  vaga('vaga', 'Vaga'),
  candidato('candidato', 'Candidato');

  const EstadoLugar(this.chave, this.rotulo);
  final String chave;
  final String rotulo;

  static EstadoLugar daChave(Object? v) =>
      EstadoLugar.values.firstWhere((e) => e.chave == '$v', orElse: () => EstadoLugar.semSinal);

  /// As mesmas regras da função do servidor (admin_predio_estado, v2).
  static EstadoLugar calcular({
    required String fase,
    required bool ligado,
    required bool arquivado,
    required String fonteSinal,
    required bool tarefaACorrer,
    required DateTime? ultimoSinal,
    required DateTime agora,
    String? horario,
  }) {
    if (fase == 'saiu' || fase == 'suspenso') return EstadoLugar.desligado;
    if (fase == 'vaga') return EstadoLugar.vaga;
    if (fase == 'entrevista' || fase == 'estagio') return EstadoLugar.candidato;
    final idade = ultimoSinal == null ? null : agora.difference(ultimoSinal);
    if (tarefaACorrer || (idade != null && idade < const Duration(minutes: 6))) return EstadoLugar.aTrabalhar;
    if (fonteSinal == 'corridas' && (arquivado || !ligado)) return EstadoLugar.desligado;
    if (idade == null) return horario != null ? EstadoLugar.livre : EstadoLugar.semSinal;
    if (idade < const Duration(hours: 24)) return EstadoLugar.livre;
    if (idade < const Duration(days: 7)) return EstadoLugar.parado;
    return horario != null ? EstadoLugar.livre : EstadoLugar.semTrabalho;
  }
}

/// A última (ou atual) tarefa de um lugar, vinda do despacho.
class TarefaLugar {
  const TarefaLugar({required this.id, this.titulo, this.estado, this.resultado, this.prova, this.origem, this.inicio, this.fim, this.auditada, this.auditoriaNota});

  final int id;
  final String? titulo, estado, resultado, prova, origem, auditoriaNota;
  final DateTime? inicio, fim;
  final bool? auditada;

  static TarefaLugar? deJson(Object? j) {
    if (j is! Map) return null;
    final id = int.tryParse('${j['id']}');
    if (id == null) return null;
    return TarefaLugar(
      id: id,
      titulo: j['titulo']?.toString(),
      estado: j['estado']?.toString(),
      resultado: j['resultado']?.toString(),
      prova: j['prova']?.toString(),
      origem: j['origem']?.toString(),
      inicio: DateTime.tryParse('${j['inicio'] ?? ''}'),
      fim: DateTime.tryParse('${j['fim'] ?? ''}'),
      auditada: j['auditada'] is bool ? j['auditada'] as bool : null,
      auditoriaNota: j['auditoria_nota']?.toString(),
    );
  }

  Map<String, Object?> paraJson() => {
        'id': id, 'titulo': titulo, 'estado': estado, 'resultado': resultado, 'prova': prova, 'origem': origem,
        'inicio': inicio?.toIso8601String(), 'fim': fim?.toIso8601String(), 'auditada': auditada, 'auditoria_nota': auditoriaNota,
      };
}

/// Um lugar do prédio: quem é, onde está, o que está a fazer.
class LugarPredio {
  LugarPredio({
    required this.agente,
    required this.nome,
    required this.andar,
    required this.estado,
    this.chefe,
    this.papel,
    this.fase = 'contratado',
    this.salaAcesa = false,
    this.ultimoSinal,
    this.fonteSinal = 'corridas',
    this.horario,
    this.notaSinal,
    this.ligado = true,
    this.computador,
    this.substituto,
    this.tetoDiaEur,
    this.corridas7d = 0,
    this.falhas7d = 0,
    this.chumbosFiscal7d = 0,
    this.naFila = 0,
    this.custo7dEur = 0,
    this.custo7dUsd = 0,
    this.sinais24h = 0,
    this.tarefa,
    String? estadoCena,
    this.motivoDormir,
    this.diasDormir,
    this.estudo,
    this.casosAbertos = 0,
  }) : estadoCena = estadoCena ?? cenaDoEstado(estado, fase);

  final String agente, nome;
  final int andar;
  final EstadoLugar estado;
  final String? chefe, papel, computador, substituto, fonteSinal, horario, notaSinal;

  /// vigias-painel B5: o que a cena 3D desenha (a-trabalhar, no-sofa, a-estudar, a-dormir, em-revisao, a-chegar).
  /// Vem do servidor (v3); em reserva deriva do estado ([cenaDoEstado]).
  final String estadoCena;
  final String? motivoDormir;
  final int? diasDormir;
  final Map<String, dynamic>? estudo;
  final int casosAbertos;

  bool get emRevisao => estadoCena == 'em-revisao';

  static const Map<String, String> rotulosCena = {
    'a-trabalhar': 'à mesa, a trabalhar', 'no-sofa': 'no sofá, livre', 'a-estudar': 'no sofá, a estudar',
    'a-dormir': 'no quarto, a dormir', 'em-revisao': 'a dormir há 14 dias: em revisão', 'a-chegar': 'a chegar (RH)',
  };
  String get cenaTexto => rotulosCena[estadoCena] ?? estadoCena;

  /// Sem servidor v3: a cena a partir do estado (ninguém dorme por estar só ligado; livre = sofá).
  static String cenaDoEstado(EstadoLugar e, String fase) {
    if (fase == 'vaga' || fase == 'entrevista' || fase == 'estagio') return 'a-chegar';
    return switch (e) {
      EstadoLugar.aTrabalhar => 'a-trabalhar',
      EstadoLugar.livre => 'no-sofa',
      _ => 'a-dormir',
    };
  }
  final String fase;
  final bool salaAcesa, ligado;
  final DateTime? ultimoSinal;
  final double? tetoDiaEur;
  final int corridas7d, falhas7d, chumbosFiscal7d, naFila, sinais24h;
  final double custo7dEur, custo7dUsd;
  final TarefaLugar? tarefa;

  List<String> get skills => kSkillsAgente[agente] ?? const [];
  String get ultimoSinalTexto => ultimoSinal == null ? 'nunca' : dataHoraLisboa(ultimoSinal!.toIso8601String());
  bool get ePessoaDoHermes => fonteSinal == 'corridas';

  factory LugarPredio.deJson(Map j, int andar) {
    double d(Object? v) => num.tryParse('${v ?? 0}')?.toDouble() ?? 0;
    int i(Object? v) => int.tryParse('${v ?? 0}') ?? 0;
    return LugarPredio(
      agente: '${j['agente']}',
      nome: '${j['nome'] ?? j['agente']}',
      andar: andar,
      estado: EstadoLugar.daChave(j['estado']),
      chefe: j['chefe']?.toString(),
      papel: j['papel']?.toString(),
      fase: '${j['fase'] ?? 'contratado'}',
      salaAcesa: j['sala_acesa'] == true,
      ultimoSinal: DateTime.tryParse('${j['ultimo_sinal'] ?? ''}'),
      fonteSinal: j['fonte_sinal']?.toString(),
      horario: j['horario']?.toString(),
      notaSinal: j['nota_sinal']?.toString(),
      ligado: j['ligado'] != false,
      computador: j['computador']?.toString(),
      substituto: j['substituto']?.toString(),
      tetoDiaEur: j['teto_dia_eur'] == null ? null : d(j['teto_dia_eur']),
      corridas7d: i(j['corridas_7d']),
      falhas7d: i(j['falhas_7d']),
      chumbosFiscal7d: i(j['chumbos_fiscal_7d']),
      naFila: i(j['na_fila']),
      custo7dEur: d(j['custo_7d_eur']),
      custo7dUsd: d(j['custo_7d_usd']),
      sinais24h: i(j['sinais_24h']),
      tarefa: TarefaLugar.deJson(j['tarefa']),
      estadoCena: j['estado_cena']?.toString(),
      motivoDormir: j['motivo_dormir']?.toString(),
      diasDormir: j['dias_dormir'] == null ? null : i(j['dias_dormir']),
      estudo: j['estudo'] is Map ? Map<String, dynamic>.from(j['estudo'] as Map) : null,
      casosAbertos: i(j['casos_abertos']),
    );
  }

  /// O mesmo formato que a RPC devolve (é o que vai à cena 3D por postMessage).
  Map<String, Object?> paraJson() => {
        'agente': agente, 'nome': nome, 'chefe': chefe, 'papel': papel, 'fase': fase, 'estado': estado.chave,
        'estado_cena': estadoCena, 'motivo_dormir': motivoDormir, 'dias_dormir': diasDormir, 'em_revisao': emRevisao, 'estudo': estudo, 'casos_abertos': casosAbertos,
        'sala_acesa': salaAcesa, 'ultimo_sinal': ultimoSinal?.toIso8601String(), 'fonte_sinal': fonteSinal, 'horario': horario,
        'nota_sinal': notaSinal, 'ligado': ligado, 'computador': computador, 'substituto': substituto, 'teto_dia_eur': tetoDiaEur,
        'corridas_7d': corridas7d, 'falhas_7d': falhas7d, 'chumbos_fiscal_7d': chumbosFiscal7d, 'na_fila': naFila,
        'custo_7d_eur': custo7dEur, 'custo_7d_usd': custo7dUsd, 'sinais_24h': sinais24h, 'tarefa': tarefa?.paraJson(),
      };
}

/// Um andar: nome, se está aceso (trabalho nas últimas 24 h) e os lugares.
class AndarPredio {
  const AndarPredio({required this.andar, required this.nome, required this.lugares, this.acesa = false, this.aTrabalhar = false});

  final int andar;
  final String nome;
  final List<LugarPredio> lugares;
  final bool acesa, aTrabalhar;

  LugarPredio? get chefe => lugares.isEmpty ? null : lugares.first;
}

/// Um trabalho recente do despacho (separador "Trabalhos" e vista "Segue um trabalho").
class TrabalhoRecente {
  const TrabalhoRecente({required this.id, this.titulo, this.origem, this.para, this.estado, this.criada, this.fim, this.passos = const [], this.fiscal});
  final int id;
  final String? titulo, origem, para, estado, fiscal;
  final DateTime? criada, fim;
  final List<String> passos;

  static TrabalhoRecente? deJson(Object? j) {
    if (j is! Map) return null;
    final id = int.tryParse('${j['id']}');
    if (id == null) return null;
    return TrabalhoRecente(
      id: id,
      titulo: j['titulo']?.toString(),
      origem: j['origem']?.toString(),
      para: j['para']?.toString(),
      estado: j['estado']?.toString(),
      criada: DateTime.tryParse('${j['criada'] ?? ''}'),
      fim: DateTime.tryParse('${j['fim'] ?? ''}'),
      passos: [for (final p in (j['passos'] as List? ?? const [])) '$p'],
      fiscal: j['fiscal']?.toString(),
    );
  }

  Map<String, Object?> paraJson() => {
        'id': id, 'titulo': titulo, 'origem': origem, 'para': para, 'estado': estado, 'criada': criada?.toIso8601String(),
        'fim': fim?.toIso8601String(), 'passos': passos, 'fiscal': fiscal,
      };
}

/// O prédio inteiro, como vem da RPC (ou do cálculo de reserva).
class PredioBora {
  const PredioBora({required this.andares, required this.totais, this.trabalhos = const [], this.lidoEm, this.modoReserva = false, this.estudos, this.espera});

  final List<AndarPredio> andares;
  final Map<String, int> totais;
  final List<TrabalhoRecente> trabalhos;
  final DateTime? lidoEm;

  /// true quando foi calculado no painel por a RPC ainda não existir no servidor.
  final bool modoReserva;

  /// Vídeos do dia (TVs) e pedidos à espera do Danilo (sala dele), tal como vêm da RPC v4. Null = o servidor não mandou:
  /// a cena mostra "?" em vez de inventar um zero.
  final List<Object?>? estudos, espera;

  Iterable<LugarPredio> get lugares => andares.expand((a) => a.lugares);

  LugarPredio? lugar(String agente) {
    for (final l in lugares) {
      if (l.agente == agente) return l;
    }
    return null;
  }

  /// O que vai à cena 3D por postMessage (o mesmo formato da RPC).
  Map<String, Object?> paraCena() => {
        'lido_em': lidoEm?.toIso8601String(),
        'modo_reserva': modoReserva,
        'andares': [
          for (final a in andares)
            {'andar': a.andar, 'nome': a.nome, 'acesa': a.acesa, 'a_trabalhar': a.aTrabalhar, 'lugares': [for (final l in a.lugares) l.paraJson()]},
        ],
        'totais': totais,
        'trabalhos': [for (final t in trabalhos) t.paraJson()],
        if (estudos != null) 'estudos': estudos,
        if (espera != null) 'espera': espera,
      };

  factory PredioBora.deJson(Object? raw) {
    final j = raw is Map ? raw : const {};
    final andares = <AndarPredio>[];
    for (final a in (j['andares'] as List? ?? const [])) {
      if (a is! Map) continue;
      final n = int.tryParse('${a['andar']}') ?? 0;
      andares.add(AndarPredio(
        andar: n,
        nome: '${a['nome'] ?? kAndaresNomes[n] ?? 'Andar $n'}',
        acesa: a['acesa'] == true,
        aTrabalhar: a['a_trabalhar'] == true,
        lugares: [for (final l in (a['lugares'] as List? ?? const [])) if (l is Map) LugarPredio.deJson(l, n)],
      ));
    }
    andares.sort((a, b) => b.andar.compareTo(a.andar));
    final t = <String, int>{};
    (j['totais'] as Map? ?? const {}).forEach((k, v) => t['$k'] = int.tryParse('$v') ?? 0);
    return PredioBora(
      andares: andares,
      totais: t,
      trabalhos: [for (final x in (j['trabalhos'] as List? ?? const [])) if (TrabalhoRecente.deJson(x) != null) TrabalhoRecente.deJson(x)!],
      lidoEm: DateTime.tryParse('${j['lido_em'] ?? ''}'),
      modoReserva: j['modo_reserva'] == true,
      estudos: j['estudos'] is List ? List<Object?>.from(j['estudos'] as List) : null,
      espera: j['espera'] is List ? List<Object?>.from(j['espera'] as List) : null,
    );
  }

  /// Modo de reserva: os 79 lugares de kLugares79, com o sinal que as tabelas já existentes dão (agentes_estado,
  /// agentes_corridas, despacho, maquinas). Robôs do relógio/Edge/e2e_log ficam sem sinal até a RPC existir.
  factory PredioBora.deReserva({
    required List<Map<String, dynamic>> agentes,
    required List<Map<String, dynamic>> corridas,
    required List<Map<String, dynamic>> despachos,
    required List<Map<String, dynamic>> maquinas,
    required DateTime agora,
  }) {
    final ultimaCorrida = <String, DateTime>{};
    final corridaAberta = <String, bool>{};
    final corridas7d = <String, int>{};
    final falhas7d = <String, int>{};
    final custo7d = <String, double>{};
    for (final c in corridas) {
      final a = '${c['agente'] ?? ''}';
      final q = DateTime.tryParse('${c['quando'] ?? ''}');
      if (a.isEmpty || q == null) continue;
      if (ultimaCorrida[a] == null || q.isAfter(ultimaCorrida[a]!)) ultimaCorrida[a] = q;
      if (c['ok'] == null && agora.difference(q) < const Duration(minutes: 30)) corridaAberta[a] = true;
      if (agora.difference(q) < const Duration(days: 7)) {
        corridas7d[a] = (corridas7d[a] ?? 0) + 1;
        if (c['ok'] == false) falhas7d[a] = (falhas7d[a] ?? 0) + 1;
        custo7d[a] = (custo7d[a] ?? 0) + (num.tryParse('${c['custo_eur'] ?? 0}')?.toDouble() ?? 0);
      }
    }
    final executando = <String, bool>{};
    final ultimaTarefa = <String, Map<String, dynamic>>{};
    final chumbos = <String, int>{};
    final naFila = <String, int>{};
    final recentes = <TrabalhoRecente>[];
    for (final d in despachos) {
      final a = '${d['para'] ?? ''}';
      if (a.isEmpty) continue;
      final ini = DateTime.tryParse('${d['iniciada_em'] ?? ''}');
      if (d['estado'] == 'executando' && ini != null && agora.difference(ini) < const Duration(minutes: 30)) executando[a] = true;
      if (const ['aberta', 'a-espera-do-danilo', 'a-espera-do-pc'].contains(d['estado'])) naFila[a] = (naFila[a] ?? 0) + 1;
      final auditadaEm = DateTime.tryParse('${d['auditada_em'] ?? ''}');
      if (d['auditada'] == false && auditadaEm != null && agora.difference(auditadaEm) < const Duration(days: 7)) chumbos[a] = (chumbos[a] ?? 0) + 1;
      final quando = DateTime.tryParse('${d['terminada_em'] ?? d['iniciada_em'] ?? d['created_at'] ?? ''}');
      final atual = ultimaTarefa[a];
      final atualQuando = atual == null ? null : DateTime.tryParse('${atual['terminada_em'] ?? atual['iniciada_em'] ?? atual['created_at'] ?? ''}');
      if (atual == null || (quando != null && (atualQuando == null || quando.isAfter(atualQuando)))) ultimaTarefa[a] = d;
      if (recentes.length < 14) {
        recentes.add(TrabalhoRecente(
          id: int.tryParse('${d['id']}') ?? 0, titulo: d['titulo']?.toString(), origem: d['origem']?.toString(), para: a,
          estado: d['estado']?.toString(), criada: DateTime.tryParse('${d['created_at'] ?? ''}'), fim: DateTime.tryParse('${d['terminada_em'] ?? ''}'),
          fiscal: d['auditoria_nota'] == null ? null : '${d['auditoria_nota']}'.substring(0, '${d['auditoria_nota']}'.length.clamp(0, 17)),
        ));
      }
    }
    final maq = <String, DateTime?>{for (final m in maquinas) '${m['nome']}': DateTime.tryParse('${m['ultima_vez'] ?? ''}')};
    final porAgente = <String, Map<String, dynamic>>{for (final a in agentes) '${a['agente']}': a};

    final porAndar = <int, List<LugarPredio>>{};
    final vistos = <String>{};
    void poe(LugarConst k, Map<String, dynamic>? a) {
      vistos.add(k.agente);
      final arquivado = a?['arquivado'] == true;
      final fase = '${a?['fase'] ?? (arquivado ? 'saiu' : k.fase)}';
      final ultimo = switch (k.fonte) {
        'maquina' => maq[k.chave ?? k.agente],
        'corridas' => _maisRecente([ultimaCorrida[k.agente], DateTime.tryParse('${a?['ultima_corrida'] ?? ''}')]),
        _ => null, // e2e_log, cron, ia_gastos, radar: só a função do servidor os lê
      };
      final aCorrer = (executando[k.agente] ?? false) || (corridaAberta[k.agente] ?? false);
      final estado = EstadoLugar.calcular(
        fase: fase, ligado: a?['ligado'] != false, arquivado: arquivado, fonteSinal: k.fonte,
        tarefaACorrer: aCorrer, ultimoSinal: ultimo, agora: agora, horario: k.horario,
      );
      final t = ultimaTarefa[k.agente];
      porAndar.putIfAbsent(k.andar, () => []).add(LugarPredio(
        agente: k.agente,
        nome: '${a?['nome_visivel'] ?? k.nome}',
        andar: k.andar,
        estado: estado,
        chefe: a?['chefe']?.toString() ?? k.chefe,
        papel: '${a?['papel'] ?? k.papel}',
        fase: fase,
        salaAcesa: aCorrer || (ultimo != null && agora.difference(ultimo) < const Duration(hours: 24)),
        ultimoSinal: ultimo,
        fonteSinal: k.fonte,
        horario: k.horario,
        notaSinal: k.nota ?? (k.fonte == 'corridas' || k.fonte == 'maquina' ? null : 'Sinal só com a função do servidor (admin_predio_estado)'),
        ligado: a?['ligado'] != false,
        computador: a?['computador']?.toString() ?? k.computador,
        substituto: a?['substituto']?.toString(),
        tetoDiaEur: num.tryParse('${a?['teto_dia_eur'] ?? ''}')?.toDouble(),
        corridas7d: corridas7d[k.agente] ?? 0,
        falhas7d: falhas7d[k.agente] ?? 0,
        chumbosFiscal7d: chumbos[k.agente] ?? 0,
        naFila: naFila[k.agente] ?? 0,
        custo7dEur: custo7d[k.agente] ?? 0,
        motivoDormir: switch (estado) {
          EstadoLugar.desligado => fase == 'saiu' ? 'saiu da empresa' : 'desligado',
          EstadoLugar.semSinal => 'nunca deu sinal${k.nota != null ? ': ${k.nota}' : ''}',
          EstadoLugar.parado || EstadoLugar.semTrabalho => 'sem trabalho há ${ultimo == null ? '?' : agora.difference(ultimo).inDays} dias',
          _ => null,
        },
        diasDormir: ultimo == null ? null : agora.difference(ultimo).inDays,
        tarefa: t == null
            ? null
            : TarefaLugar.deJson({
                'id': t['id'], 'titulo': t['titulo'], 'estado': t['estado'], 'resultado': t['resultado'], 'prova': t['prova'],
                'origem': t['origem'], 'inicio': t['iniciada_em'], 'fim': t['terminada_em'], 'auditada': t['auditada'], 'auditoria_nota': t['auditoria_nota'],
              }),
      ));
    }
    for (final k in kLugares79) {
      poe(k, porAgente[k.agente]);
    }
    // agentes que existem na tabela mas não estão na lista dos 79 (arquivados, antigos): ficam no andar do departamento
    for (final a in agentes) {
      final nome = '${a['agente']}';
      if (vistos.contains(nome)) continue;
      final andar = int.tryParse('${a['andar'] ?? ''}') ?? _andarDoDepartamento('${a['departamento'] ?? ''}');
      poe(LugarConst(nome, nome, '${a['nome_visivel'] ?? nome}', '${a['papel'] ?? ''}', andar, '${a['chefe'] ?? 'claude-ai'}', 'corridas', null, null, null,
          a['arquivado'] == true ? 'saiu' : 'contratado', a['computador']?.toString()), a);
    }
    final andares = <AndarPredio>[];
    for (final n in kAndaresNomes.keys) {
      final ls = List<LugarPredio>.from(porAndar[n] ?? const <LugarPredio>[]);
      andares.add(AndarPredio(andar: n, nome: kAndaresNomes[n]!, lugares: ls, acesa: ls.any((l) => l.salaAcesa), aTrabalhar: ls.any((l) => l.estado == EstadoLugar.aTrabalhar)));
    }
    final todos = andares.expand((a) => a.lugares).toList();
    return PredioBora(
      andares: andares,
      trabalhos: recentes,
      totais: {
        'lugares': todos.where((l) => l.fase != 'saiu').length,
        'a_trabalhar': todos.where((l) => l.estado == EstadoLugar.aTrabalhar).length,
        'livres': todos.where((l) => l.estado == EstadoLugar.livre).length,
        'parados': todos.where((l) => l.estado == EstadoLugar.parado || l.estado == EstadoLugar.semTrabalho).length,
        'sem_sinal': todos.where((l) => l.estado == EstadoLugar.semSinal).length,
        'desligados': todos.where((l) => l.estado == EstadoLugar.desligado && l.fase != 'saiu').length,
        'vagas': todos.where((l) => l.fase == 'vaga').length,
        'em_entrevista': todos.where((l) => l.fase == 'entrevista').length,
        'em_estagio': todos.where((l) => l.fase == 'estagio').length,
      },
      lidoEm: agora,
      modoReserva: true,
    );
  }

  static int _andarDoDepartamento(String d) => switch (d) {
        'direcao' => 10, 'administracao' => 8, 'operacao' => 4, 'crescimento' || 'marketing' => 6, 'negocios' => 2, 'rh' => 1,
        'maquinas' => 0, 'tecnologia' => 7, 'seguranca' => 9, _ => 2,
      };

  static DateTime? _maisRecente(List<DateTime?> ds) {
    DateTime? r;
    for (final d in ds) {
      if (d != null && (r == null || d.isAfter(r))) r = d;
    }
    return r;
  }
}

/// O caminho de um trabalho pelos andares (vista "Segue um trabalho"): o despacho e cada corrida, por ordem.
class CaminhoTrabalho {
  const CaminhoTrabalho({required this.despacho, required this.passos});

  final Map<String, dynamic> despacho;
  final List<Map<String, dynamic>> passos;

  factory CaminhoTrabalho.deJson(Object? raw) {
    final j = raw is Map ? raw : const {};
    return CaminhoTrabalho(
      despacho: Map<String, dynamic>.from(j['despacho'] as Map? ?? const {}),
      passos: [for (final p in (j['passos'] as List? ?? const [])) if (p is Map) Map<String, dynamic>.from(p)],
    );
  }

  /// Os andares por onde o trabalho passou, por ordem: origem → quem recebeu → cada agente que correu → fiscal.
  List<String> estacoes() {
    final e = <String>['${despacho['origem'] ?? '?'}', '${despacho['para'] ?? '?'}'];
    for (final p in passos) {
      final a = '${p['agente'] ?? ''}';
      if (a.isNotEmpty && e.last != a) e.add(a);
    }
    if (despacho['auditada'] != null && e.last != 'fiscal') e.add('fiscal');
    return e;
  }
}

/// CSV do prédio (exportar): uma linha por lugar.
String predioCsv(PredioBora p) {
  String c(Object? v) {
    final s = '${v ?? ''}'.replaceAll('"', '""');
    return s.contains(RegExp(r'[;"\n]')) ? '"$s"' : s;
  }
  final b = StringBuffer('andar;andar_nome;agente;nome;chefe;fase;estado;ultimo_sinal;fonte;corridas_7d;falhas_7d;chumbos_fiscal_7d;na_fila;custo_7d_eur;substituto\n');
  for (final a in p.andares) {
    for (final l in a.lugares) {
      b.writeln([a.andar, a.nome, l.agente, l.nome, l.chefe, l.fase, l.estado.chave, l.ultimoSinal?.toIso8601String(), l.fonteSinal,
        l.corridas7d, l.falhas7d, l.chumbosFiscal7d, l.naFila, l.custo7dEur.toStringAsFixed(2), l.substituto].map(c).join(';'));
    }
  }
  return b.toString();
}
