// Missão predio-bora-2026-12-23 (bloco 3) — o prédio dos agentes no painel admin (/admin/predio).
//
// A verdade vem da RPC `admin_predio_estado()` (migração b2): um lugar por agente com o estado em palavras.
// Enquanto a RPC não existir no servidor, a store calcula o mesmo a partir de agentes_estado + agentes_corridas +
// despacho + maquinas, com os andares desta tabela (espelho da página predio-bora-2026-12-23 do livro).
// Regra do conselho de 23/12: nunca animar uma sala por o agente estar só ligado — "a trabalhar" é só com despacho em
// `executando` ou corrida aberta (ok nulo) há menos de 30 minutos.

import '../utils/hora_lisboa.dart';

/// Andar de cada lugar (o primeiro de cada andar é o chefe do andar). Mudar aqui e na migração b1 ao mesmo tempo.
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

/// agente → (andar, chefe). Só para o modo de reserva, quando as colunas ainda não existem no servidor.
const Map<String, (int, String)> kAndarReserva = {
  'claude-ai': (10, 'danilo'), 'emerson': (10, 'claude-ai'), 'dipsy': (10, 'claude-ai'),
  'fiscal': (9, 'claude-ai'), 'seguranca': (9, 'fiscal'),
  'financeiro': (8, 'claude-ai'), 'cobrador': (8, 'financeiro'), 'crescimento': (8, 'financeiro'), 'burocracia': (8, 'financeiro'),
  'claude-code': (7, 'claude-ai'), 'engenheiro': (7, 'claude-code'), 'lancamentos': (7, 'claude-code'), 'zelador': (7, 'claude-code'),
  'muse': (6, 'claude-ai'), 'redes': (6, 'muse'), 'designer': (6, 'muse'),
  'gestor-parceiros': (5, 'emerson'), 'vendedor': (5, 'gestor-parceiros'), 'mercados': (5, 'gestor-parceiros'), 'loja-online': (5, 'gestor-parceiros'),
  'torre': (4, 'emerson'), 'apoio-estafeta': (4, 'torre'), 'gestor-servicos': (4, 'torre'), 'recrutador': (4, 'torre'),
  'atendimento': (3, 'emerson'),
  'batedor': (2, 'claude-ai'), 'arquiteto-sites': (2, 'claude-ai'), 'vendedor-servicos': (2, 'claude-ai'), 'gestor-em-dia': (2, 'claude-ai'),
  'estudio': (2, 'claude-ai'), 'trader': (2, 'claude-ai'),
};

/// Skills de cada agente do Hermes: os ficheiros da pasta `.claude/skills/agentes/<agente>/` (listados a 23/12/2026).
/// O painel não lê o repositório; esta lista é o espelho. Quem acrescenta um ficheiro à pasta acrescenta aqui.
const Map<String, List<String>> kSkillsAgente = {
  'emerson': ['repartir-por-tabela', 'cobrar-resultados', 'o-que-nao-faz'],
  'fiscal': ['prova-independente', 'responder-a-claude-ai', 'risco-e-fraude'],
  'recrutador': ['candidatos-e-documentos', 'fila-de-espera', 'pausas-nunca-banir'],
  'contratador': ['vaga-com-motivo', 'entrevista-20-provas', 'estagio-e-saida'],
};

/// Estado de um lugar, em palavras simples (PT-BR no painel).
enum EstadoLugar {
  aTrabalhar('a-trabalhar', 'Trabalhando agora'),
  acabouHaPouco('acabou-ha-pouco', 'Acabou há pouco'),
  aEspera('a-espera', 'À espera'),
  parado('parado', 'Parado (+24 h)'),
  semTrabalho('sem-trabalho', 'Sem trabalho (+7 dias)'),
  desligado('desligado', 'Desligado'),
  semSinal('sem-sinal', 'Sem sinal'),
  vaga('vaga', 'Vaga');

  const EstadoLugar(this.chave, this.rotulo);
  final String chave;
  final String rotulo;

  static EstadoLugar daChave(Object? v) =>
      EstadoLugar.values.firstWhere((e) => e.chave == '$v', orElse: () => EstadoLugar.semSinal);

  /// Calcula o estado com as mesmas regras da função do servidor (admin_predio_estado).
  static EstadoLugar calcular({
    required String fase,
    required bool ligado,
    required bool arquivado,
    required String fonteSinal,
    required bool aTrabalharAgora,
    required DateTime? ultimoSinal,
    required DateTime agora,
  }) {
    if (fase == 'saiu' || fase == 'suspenso') return EstadoLugar.desligado;
    if (fase == 'vaga') return EstadoLugar.vaga;
    if (aTrabalharAgora) return EstadoLugar.aTrabalhar;
    if (fonteSinal == 'corridas' && (arquivado || !ligado)) return EstadoLugar.desligado;
    if (ultimoSinal == null) return EstadoLugar.semSinal;
    final idade = agora.difference(ultimoSinal);
    if (idade < const Duration(minutes: 15)) return EstadoLugar.acabouHaPouco;
    if (idade < const Duration(hours: 24)) return EstadoLugar.aEspera;
    if (idade < const Duration(days: 7)) return EstadoLugar.parado;
    return EstadoLugar.semTrabalho;
  }
}

/// A última (ou atual) tarefa de um lugar, vinda do despacho.
class TarefaLugar {
  const TarefaLugar({
    required this.id,
    this.titulo,
    this.estado,
    this.resultado,
    this.prova,
    this.origem,
    this.inicio,
    this.fim,
    this.auditada,
    this.auditoriaNota,
  });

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
}

/// Um lugar do prédio (uma sala): quem é, onde está, o que está a fazer.
class LugarPredio {
  const LugarPredio({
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
  });

  final String agente, nome;
  final int andar;
  final EstadoLugar estado;
  final String? chefe, papel, computador, substituto, fonteSinal;
  final String fase;
  final bool salaAcesa, ligado;
  final DateTime? ultimoSinal;
  final double? tetoDiaEur;
  final int corridas7d, falhas7d, chumbosFiscal7d, naFila, sinais24h;
  final double custo7dEur, custo7dUsd;
  final TarefaLugar? tarefa;

  List<String> get skills => kSkillsAgente[agente] ?? const [];

  String get ultimoSinalTexto => ultimoSinal == null ? 'nunca' : dataHoraLisboa(ultimoSinal!.toIso8601String());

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
    );
  }
}

/// Um andar: nome, se está aceso (trabalho nas últimas 24 h) e as salas.
class AndarPredio {
  const AndarPredio({required this.andar, required this.nome, required this.lugares, this.acesa = false, this.aTrabalhar = false});

  final int andar;
  final String nome;
  final List<LugarPredio> lugares;
  final bool acesa, aTrabalhar;

  LugarPredio? get chefe => lugares.isEmpty ? null : lugares.first;
}

/// O prédio inteiro, como vem da RPC (ou do cálculo de reserva).
class PredioBora {
  const PredioBora({required this.andares, required this.totais, this.lidoEm, this.modoReserva = false});

  final List<AndarPredio> andares;
  final Map<String, int> totais;
  final DateTime? lidoEm;

  /// true quando foi calculado no painel por a RPC ainda não existir no servidor.
  final bool modoReserva;

  Iterable<LugarPredio> get lugares => andares.expand((a) => a.lugares);

  LugarPredio? lugar(String agente) {
    for (final l in lugares) {
      if (l.agente == agente) return l;
    }
    return null;
  }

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
    return PredioBora(andares: andares, totais: t, lidoEm: DateTime.tryParse('${j['lido_em'] ?? ''}'));
  }

  /// Modo de reserva: monta o prédio a partir das tabelas que já existem (agentes_estado, agentes_corridas, despacho,
  /// maquinas) com as mesmas regras da função do servidor. Só para quando a RPC ainda não foi aplicada.
  factory PredioBora.deReserva({
    required List<Map<String, dynamic>> agentes,
    required List<Map<String, dynamic>> corridas,
    required List<Map<String, dynamic>> despachos,
    required List<Map<String, dynamic>> maquinas,
    required DateTime agora,
  }) {
    // sinais por agente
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
    for (final d in despachos) {
      final a = '${d['para'] ?? ''}';
      if (a.isEmpty) continue;
      if (d['estado'] == 'executando') executando[a] = true;
      if (const ['aberta', 'a-espera-do-danilo', 'a-espera-do-pc'].contains(d['estado'])) naFila[a] = (naFila[a] ?? 0) + 1;
      final auditadaEm = DateTime.tryParse('${d['auditada_em'] ?? ''}');
      if (d['auditada'] == false && auditadaEm != null && agora.difference(auditadaEm) < const Duration(days: 7)) {
        chumbos[a] = (chumbos[a] ?? 0) + 1;
      }
      final quando = DateTime.tryParse('${d['terminada_em'] ?? d['iniciada_em'] ?? d['created_at'] ?? ''}');
      final atual = ultimaTarefa[a];
      final atualQuando = atual == null ? null : DateTime.tryParse('${atual['terminada_em'] ?? atual['iniciada_em'] ?? atual['created_at'] ?? ''}');
      if (atual == null || (quando != null && (atualQuando == null || quando.isAfter(atualQuando)))) ultimaTarefa[a] = d;
    }
    final maq = <String, DateTime?>{for (final m in maquinas) '${m['nome']}': DateTime.tryParse('${m['ultima_vez'] ?? ''}')};

    final porAndar = <int, List<LugarPredio>>{};
    for (final a in agentes) {
      final nome = '${a['agente']}';
      final reserva = kAndarReserva[nome];
      final andar = int.tryParse('${a['andar'] ?? ''}') ?? reserva?.$1 ?? _andarDoDepartamento('${a['departamento'] ?? ''}');
      final arquivado = a['arquivado'] == true;
      final fase = '${a['fase'] ?? (arquivado ? 'saiu' : 'contratado')}';
      final fonte = '${a['fonte_sinal'] ?? 'corridas'}';
      final chave = '${a['sinal_chave'] ?? nome}';
      final ultimoSinal = switch (fonte) {
        'maquina' => maq[chave],
        _ => _maisRecente([ultimaCorrida[nome], DateTime.tryParse('${a['ultima_corrida'] ?? ''}')]),
      };
      final aTrabalhar = (executando[nome] ?? false) || (corridaAberta[nome] ?? false);
      final estado = EstadoLugar.calcular(
        fase: fase, ligado: a['ligado'] != false, arquivado: arquivado, fonteSinal: fonte,
        aTrabalharAgora: aTrabalhar, ultimoSinal: ultimoSinal, agora: agora,
      );
      final t = ultimaTarefa[nome];
      porAndar.putIfAbsent(andar, () => []).add(LugarPredio(
        agente: nome,
        nome: '${a['nome_visivel'] ?? nome}',
        andar: andar,
        estado: estado,
        chefe: a['chefe']?.toString() ?? reserva?.$2,
        papel: a['papel']?.toString(),
        fase: fase,
        salaAcesa: aTrabalhar || (ultimoSinal != null && agora.difference(ultimoSinal) < const Duration(hours: 24)),
        ultimoSinal: ultimoSinal,
        fonteSinal: fonte,
        ligado: a['ligado'] != false,
        computador: a['computador']?.toString(),
        substituto: a['substituto']?.toString(),
        tetoDiaEur: num.tryParse('${a['teto_dia_eur'] ?? ''}')?.toDouble(),
        corridas7d: corridas7d[nome] ?? 0,
        falhas7d: falhas7d[nome] ?? 0,
        chumbosFiscal7d: chumbos[nome] ?? 0,
        naFila: naFila[nome] ?? 0,
        custo7dEur: custo7d[nome] ?? 0,
        tarefa: t == null
            ? null
            : TarefaLugar.deJson({
                'id': t['id'], 'titulo': t['titulo'], 'estado': t['estado'], 'resultado': t['resultado'], 'prova': t['prova'],
                'origem': t['origem'], 'inicio': t['iniciada_em'], 'fim': t['terminada_em'], 'auditada': t['auditada'],
                'auditoria_nota': t['auditoria_nota'],
              }),
      ));
    }
    final andares = <AndarPredio>[];
    for (final n in kAndaresNomes.keys) {
      final ls = List<LugarPredio>.from(porAndar[n] ?? const <LugarPredio>[]);
      ls.sort((x, y) {
        final xChefe = ls.any((o) => o.agente == x.chefe) ? 1 : 0;
        final yChefe = ls.any((o) => o.agente == y.chefe) ? 1 : 0;
        return xChefe != yChefe ? xChefe.compareTo(yChefe) : x.agente.compareTo(y.agente);
      });
      andares.add(AndarPredio(
        andar: n,
        nome: kAndaresNomes[n]!,
        lugares: ls,
        acesa: ls.any((l) => l.salaAcesa),
        aTrabalhar: ls.any((l) => l.estado == EstadoLugar.aTrabalhar),
      ));
    }
    final todos = andares.expand((a) => a.lugares).toList();
    return PredioBora(
      andares: andares,
      totais: {
        'lugares': todos.where((l) => l.fase != 'saiu').length,
        'a_trabalhar': todos.where((l) => l.estado == EstadoLugar.aTrabalhar).length,
        'acesas_24h': todos.where((l) => l.salaAcesa).length,
        'sem_sinal': todos.where((l) => l.estado == EstadoLugar.semSinal).length,
        'desligados': todos.where((l) => l.estado == EstadoLugar.desligado).length,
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
