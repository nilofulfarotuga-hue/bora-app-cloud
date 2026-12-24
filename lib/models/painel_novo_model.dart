// Missão vigias-painel-2026-12-23 (blocos 3 e 4) — modelos do painel de empresa grande (PT-BR).
// Tudo vem do servidor em JSON (admin_painel_hoje, admin_casos_listar, admin_ficha_estafeta, admin_ficha_loja,
// admin_robo_perguntar); aqui só se lê, com zero quando falta (skill painel-admin-limpo: hora de Lisboa e sem
// demonstração são do servidor, nunca de DateTime.now()).

Map<String, dynamic> mapaDe(Object? v) => v is Map ? Map<String, dynamic>.from(v) : const <String, dynamic>{};
List<Map<String, dynamic>> listaDe(Object? v) => [for (final x in (v is List ? v : const [])) if (x is Map) Map<String, dynamic>.from(x)];
int inteiroDe(Object? v) => v == null ? 0 : (v is num ? v.toInt() : int.tryParse('$v') ?? 0);
double decimalDe(Object? v) => v == null ? 0 : (v is num ? v.toDouble() : double.tryParse('$v') ?? 0);
String eurosDeCents(Object? cents) => '${(inteiroDe(cents) / 100).toStringAsFixed(2).replaceAll('.', ',')} €';

/// Uma coisa que precisa do Danilo (lista "Precisa de ti").
class PrecisaDeTi {
  const PrecisaDeTi({required this.chave, required this.titulo, required this.quantos, this.rota, this.detalhe});
  final String chave, titulo;
  final int quantos;
  final String? rota, detalhe;
}

/// Um pedido ao vivo.
class PedidoAoVivo {
  const PedidoAoVivo({required this.id, required this.fase, required this.minutos, this.loja, this.estafeta, this.tipo});
  final String id, fase;
  final int minutos;
  final String? loja, estafeta, tipo;

  static const Map<String, String> fases = {
    'created': 'à espera da loja', 'preparing': 'a preparar', 'callingDriver': 'a chamar estafeta',
    'driverAccepted': 'estafeta a caminho da loja', 'pickedUp': 'recolhido', 'onTheWay': 'a caminho do cliente',
  };
  String get faseTexto => fases[fase] ?? fase;
}

class PontoDia {
  const PontoDia(this.rotulo, this.entregues, this.cancelados);
  final String rotulo;
  final int entregues, cancelados;
}

class PontoSemana {
  const PontoSemana(this.rotulo, this.valor, {this.semDados = false});
  final String rotulo;
  final double valor;

  /// Semana sem entregas: o gráfico de tempo não desenha ponto nem linha (uma linha a zero seria falsa).
  final bool semDados;
}

/// Títulos PT-BR do "Precisa de você" (o servidor manda os seus; aqui falamos como o painel fala, sem códigos P0/P1).
const Map<String, String> kTitulosPrecisaDeVoce = {
  'casos_p0': 'Casos urgentes (dinheiro ou pedido em risco)',
  'espera_danilo': 'Casos à sua espera (dinheiro)',
  'acertos': 'Acertos da semana por pagar',
  'presos': 'Pedidos presos sem entregador',
  'marcacoes': 'Marcações por confirmar',
  'retido': 'Dinheiro retido por falta',
  'autorizacoes': 'Pedidos de autorização do Hermes',
  'aprovacoes_estafetas': 'Entregadores à espera de aprovação',
};

/// O ecrã "Hoje" do painel novo.
class PainelHoje {
  const PainelHoje({
    required this.rotuloDia, required this.rotuloSemana, required this.precisaDeTi, required this.pedidosAoVivo,
    required this.estafetasLigados, required this.lojasAbertas, required this.lojasParceiras, required this.receitaHojeCents,
    required this.receitaSemanaCents, required this.casosPorArea, required this.pedidosPorDia, required this.receitaPorSemana,
    required this.tempoPorSemana, this.modoReserva = false, this.lidoEm,
  });

  final String rotuloDia, rotuloSemana;
  final List<PrecisaDeTi> precisaDeTi;
  final List<PedidoAoVivo> pedidosAoVivo;
  final int estafetasLigados, lojasAbertas, lojasParceiras, receitaHojeCents, receitaSemanaCents;
  final Map<String, int> casosPorArea;
  final List<PontoDia> pedidosPorDia;
  final List<PontoSemana> receitaPorSemana, tempoPorSemana;
  final bool modoReserva;
  final DateTime? lidoEm;

  int get casosAbertos => casosPorArea.values.fold(0, (a, b) => a + b);

  factory PainelHoje.deJson(Object? raw) {
    final j = mapaDe(raw);
    return PainelHoje(
      rotuloDia: '${mapaDe(j['hoje'])['label'] ?? ''}',
      rotuloSemana: '${mapaDe(j['semana'])['label'] ?? ''}',
      precisaDeTi: [
        for (final p in listaDe(j['precisa_de_ti']))
          if (inteiroDe(p['quantos']) > 0)
            PrecisaDeTi(chave: '${p['chave']}', titulo: kTitulosPrecisaDeVoce['${p['chave']}'] ?? '${p['titulo']}', quantos: inteiroDe(p['quantos']), rota: p['rota']?.toString(), detalhe: p['detalhe']?.toString()),
      ],
      pedidosAoVivo: [
        for (final p in listaDe(j['pedidos_ao_vivo']))
          PedidoAoVivo(id: '${p['id']}', fase: '${p['status']}', minutos: inteiroDe(p['minutos']), loja: p['loja']?.toString(), estafeta: p['estafeta']?.toString(), tipo: p['tipo']?.toString()),
      ],
      estafetasLigados: inteiroDe(mapaDe(j['agora'])['estafetas_ligados']),
      lojasAbertas: inteiroDe(mapaDe(j['agora'])['lojas_abertas']),
      lojasParceiras: inteiroDe(mapaDe(j['agora'])['lojas_parceiras']),
      receitaHojeCents: inteiroDe(mapaDe(mapaDe(j['dinheiro'])['receita_hoje'])['total_cents']),
      receitaSemanaCents: inteiroDe(mapaDe(mapaDe(j['dinheiro'])['receita_semana'])['total_cents']),
      casosPorArea: {for (final e in mapaDe(j['casos_por_area']).entries) e.key: inteiroDe(e.value)},
      pedidosPorDia: [for (final p in listaDe(mapaDe(j['graficos'])['pedidos_por_dia'])) PontoDia('${p['dia']}', inteiroDe(p['entregues']), inteiroDe(p['cancelados']))],
      receitaPorSemana: [for (final p in listaDe(mapaDe(j['graficos'])['receita_por_semana'])) PontoSemana('${p['semana']}', inteiroDe(p['cents']) / 100)],
      tempoPorSemana: [for (final p in listaDe(mapaDe(j['graficos'])['tempo_por_semana'])) PontoSemana('${p['semana']}', decimalDe(p['minutos']), semDados: inteiroDe(p['entregas']) == 0)],
      modoReserva: j['modo_reserva'] == true,
      lidoEm: DateTime.tryParse('${j['lido_em'] ?? ''}'),
    );
  }

  /// Enquanto admin_painel_hoje não existe no servidor: o que admin_dashboard_metrics_v2 já dá (sem casos nem gráficos de semanas).
  factory PainelHoje.deMetricsV2(Object? raw) {
    final m = mapaDe(raw);
    final a = mapaDe(m['alertas']);
    final e = mapaDe(m['entregas']);
    return PainelHoje(
      rotuloDia: '${mapaDe(m['hoje'])['label'] ?? ''}',
      rotuloSemana: '${mapaDe(m['semana'])['label'] ?? ''}',
      precisaDeTi: [
        if (inteiroDe(a['acertos_pendentes']) > 0) PrecisaDeTi(chave: 'acertos', titulo: 'Acertos da semana por pagar', quantos: inteiroDe(a['acertos_pendentes']), rota: '/admin/acertos-semana'),
        if (inteiroDe(a['pedidos_presos_sem_estafeta']) > 0) PrecisaDeTi(chave: 'presos', titulo: 'Pedidos presos sem estafeta', quantos: inteiroDe(a['pedidos_presos_sem_estafeta']), rota: '/admin/pedidos'),
        if (inteiroDe(a['marcacoes_por_confirmar']) > 0) PrecisaDeTi(chave: 'marcacoes', titulo: 'Marcações por confirmar', quantos: inteiroDe(a['marcacoes_por_confirmar']), rota: '/admin/marcacoes-por-confirmar'),
        if (inteiroDe(a['dinheiro_retido_falta_n']) > 0) PrecisaDeTi(chave: 'retido', titulo: 'Dinheiro retido por falta', quantos: inteiroDe(a['dinheiro_retido_falta_n']), rota: '/admin/dinheiro-retido-falta'),
      ],
      pedidosAoVivo: const [],
      estafetasLigados: 0,
      lojasAbertas: 0,
      lojasParceiras: 0,
      receitaHojeCents: inteiroDe(mapaDe(mapaDe(m['dinheiro'])['receita_hoje'])['total_cents']),
      receitaSemanaCents: inteiroDe(mapaDe(mapaDe(m['dinheiro'])['receita_semana'])['total_cents']),
      casosPorArea: const {},
      pedidosPorDia: [for (final p in listaDe(m['daily_orders'])) PontoDia('${p['date']}', inteiroDe(p['count']), 0)],
      receitaPorSemana: const [],
      tempoPorSemana: const [],
      modoReserva: true,
      lidoEm: DateTime.tryParse('${m['generated_at'] ?? ''}'),
    ).copiaCom(emCurso: inteiroDe(e['em_curso']));
  }

  PainelHoje copiaCom({int? emCurso}) => this;
}

/// Um caso do vigia.
class CasoVigia {
  const CasoVigia({
    required this.id, required this.area, required this.prioridade, required this.titulo, required this.estado, required this.vezes,
    this.chefe, this.primeiraVez, this.ultimaVez, this.pessoasAfetadas = 0, this.causa, this.conserto, this.prova, this.passos,
    this.motivoIgnorado, this.despachoId, this.tarefaEstado, this.esperaDanilo = false, this.reabertoVezes = 0, this.historia = const [],
    this.dados = const {},
  });

  final int id, vezes, pessoasAfetadas, reabertoVezes;
  final String area, prioridade, titulo, estado;
  final String? chefe, causa, conserto, prova, passos, motivoIgnorado, tarefaEstado;
  final DateTime? primeiraVez, ultimaVez;
  final int? despachoId;
  final bool esperaDanilo;
  final List<Map<String, dynamic>> historia;
  final Map<String, dynamic> dados;

  bool get aberto => estado != 'fechado' && estado != 'ignorado';

  static const Map<String, String> estados = {
    'aberto': 'Aberto', 'com-o-chefe': 'Com o chefe', 'com-a-claude': 'Com a Claude', 'a-consertar': 'A consertar',
    'em-observacao': 'Em observação', 'fechado': 'Fechado', 'ignorado': 'Ignorado com motivo',
  };
  static const Map<String, String> areas = {
    'cliente': 'Cliente', 'estafeta': 'Estafeta', 'loja': 'Loja', 'limpeza': 'Limpeza e lavagem', 'montagem': 'Montagem e casa',
    'dinheiro': 'Dinheiro', 'painel': 'Painel', 'servidor': 'Servidor', 'robos': 'Robôs',
  };
  /// Sem códigos para quem lê: P0 = Urgente, P1 = Importante, P2 = Para ver, P3 = Sem pressa.
  static const Map<String, String> prioridades = {'P0': 'Urgente', 'P1': 'Importante', 'P2': 'Para ver', 'P3': 'Sem pressa'};
  static const Map<String, String> prioridadesDetalhe = {
    'P0': 'dinheiro ou pedido em risco', 'P1': 'alguém impedido', 'P2': 'funciona mal', 'P3': 'sem impacto',
  };
  static String nomePrioridade(String p) => prioridades[p] ?? p;
  String get prioridadeTexto => nomePrioridade(prioridade);
  String get estadoTexto => estados[estado] ?? estado;
  String get areaTexto => areas[area] ?? area;

  factory CasoVigia.deJson(Map<String, dynamic> j) => CasoVigia(
        id: inteiroDe(j['id']),
        area: '${j['area'] ?? 'painel'}',
        prioridade: '${j['prioridade'] ?? 'P3'}',
        titulo: '${j['titulo'] ?? ''}',
        estado: '${j['estado'] ?? 'aberto'}',
        vezes: inteiroDe(j['vezes']),
        chefe: j['chefe']?.toString(),
        primeiraVez: DateTime.tryParse('${j['primeira_vez'] ?? ''}'),
        ultimaVez: DateTime.tryParse('${j['ultima_vez'] ?? ''}'),
        pessoasAfetadas: inteiroDe(j['pessoas_afetadas']),
        causa: j['causa']?.toString(),
        conserto: j['conserto']?.toString(),
        prova: j['prova']?.toString(),
        passos: j['passos']?.toString(),
        motivoIgnorado: j['motivo_ignorado']?.toString(),
        despachoId: j['despacho_id'] == null ? null : inteiroDe(j['despacho_id']),
        tarefaEstado: j['tarefa_estado']?.toString(),
        esperaDanilo: j['espera_danilo'] == true,
        reabertoVezes: inteiroDe(j['reaberto_vezes']),
        historia: listaDe(j['historia']),
        dados: mapaDe(j['dados']),
      );
}

class CasosResposta {
  const CasosResposta({required this.casos, required this.totais, required this.porArea, this.lidoEm});
  final List<CasoVigia> casos;
  final Map<String, int> totais, porArea;
  final DateTime? lidoEm;

  factory CasosResposta.deJson(Object? raw) {
    final j = mapaDe(raw);
    return CasosResposta(
      casos: [for (final c in listaDe(j['casos'])) CasoVigia.deJson(c)],
      totais: {for (final e in mapaDe(j['totais']).entries) e.key: inteiroDe(e.value)},
      porArea: {for (final e in mapaDe(j['por_area']).entries) e.key: inteiroDe(e.value)},
      lidoEm: DateTime.tryParse('${j['lido_em'] ?? ''}'),
    );
  }
}

/// Uma semana da ficha (estafeta ou loja).
class SemanaFicha {
  const SemanaFicha({required this.rotulo, required this.quantos, required this.tempoMin, required this.dinheiroCents, this.cancelados = 0, this.recusas = 0});
  final String rotulo;
  final int quantos, cancelados, recusas, dinheiroCents;
  final double tempoMin;

  factory SemanaFicha.deJson(Map<String, dynamic> j) => SemanaFicha(
        rotulo: '${j['semana'] ?? ''}',
        quantos: inteiroDe(j['quantos']),
        tempoMin: decimalDe(j['tempo_min']),
        dinheiroCents: inteiroDe(j['dinheiro_cents']),
        cancelados: inteiroDe(j['cancelados']),
        recusas: inteiroDe(j['recusas']),
      );
}

/// Ficha de estafeta ou de loja (o mesmo desenho; os rótulos mudam).
class Ficha {
  const Ficha({
    required this.id, required this.nome, required this.tipo, required this.semanas, required this.totalPeriodo,
    this.subtitulo, this.avaliacao, this.avaliacoes = 0, this.cancelamentos = const [], this.acertos = const [],
    this.documentos = const {}, this.casos = const [], this.extra = const {}, this.poucosDados = false, this.periodoSemanas = 12,
  });

  final String id, nome, tipo; // tipo: 'estafeta' | 'loja'
  final String? subtitulo;
  final List<SemanaFicha> semanas;
  final int totalPeriodo, avaliacoes, periodoSemanas;
  final double? avaliacao;
  final List<Map<String, dynamic>> cancelamentos, acertos, casos;
  final Map<String, dynamic> documentos, extra;
  final bool poucosDados;

  double get tempoMedioMin {
    var soma = 0.0, n = 0;
    for (final s in semanas) {
      if (s.quantos > 0) { soma += s.tempoMin * s.quantos; n += s.quantos; }
    }
    return n == 0 ? 0 : soma / n;
  }

  factory Ficha.deJson(Object? raw, {required String tipo}) {
    final j = mapaDe(raw);
    final semanas = [for (final s in listaDe(j['semanas'])) SemanaFicha.deJson(s)];
    final total = semanas.fold(0, (a, s) => a + s.quantos);
    return Ficha(
      id: '${j['id'] ?? ''}',
      nome: '${j['nome'] ?? j['id'] ?? ''}',
      tipo: tipo,
      subtitulo: j['subtitulo']?.toString(),
      semanas: semanas,
      totalPeriodo: total,
      avaliacao: j['avaliacao'] == null ? null : decimalDe(j['avaliacao']),
      avaliacoes: inteiroDe(j['avaliacoes']),
      cancelamentos: listaDe(j['cancelamentos']),
      acertos: listaDe(j['acertos']),
      documentos: mapaDe(j['documentos']),
      casos: listaDe(j['casos']),
      extra: mapaDe(j['extra']),
      poucosDados: j['poucos_dados'] == true || total < 5,
      periodoSemanas: inteiroDe(j['periodo_semanas']) == 0 ? 12 : inteiroDe(j['periodo_semanas']),
    );
  }
}

/// Resposta do robô (admin_robo_perguntar).
class RespostaRobo {
  const RespostaRobo({required this.texto, required this.sabe, this.tarefaId, this.abrir, this.abrirParams = const {}, this.pelaIa = false});
  final String texto;
  final bool sabe, pelaIa;
  final int? tarefaId;
  final String? abrir;
  final Map<String, dynamic> abrirParams;

  factory RespostaRobo.deJson(Object? raw) {
    final j = mapaDe(raw);
    return RespostaRobo(
      texto: '${j['resposta'] ?? ''}',
      sabe: j['sabe'] == true,
      tarefaId: j['tarefa_id'] == null ? null : inteiroDe(j['tarefa_id']),
      abrir: j['abrir']?.toString(),
      abrirParams: mapaDe(j['abrir_params']),
    );
  }
}

/// O mesmo arrumo de intenções que a função do servidor usa (para testar sem rede e para a caixa saber o que esperar).
String classificarPerguntaAoRobo(String pergunta) {
  final q = _semAcentos(pergunta.toLowerCase());
  bool tem(String re) => RegExp(re).hasMatch(q);
  if (tem(r'\b(faz|faca|trata|tratar|corrige|corrigir|conserta|consertar|manda|mandar|vai|cria|criar|resolve|resolver|verifica|verificar|liga|ligar|publica|publicar)\b') &&
      !tem(r'\b(o que|porque|por que|quanto|quando|quem|como|mostra|abre)\b')) {
    return 'ordem';
  }
  if (tem(r'\b(mostra|mostrar|abre|abrir|ver)\b') && tem(r'\b(contas?|acertos?|dinheiro|pagamentos?|pedidos?|entregas?|predio|robos?|agentes?|casos?|erros?|avisos?|vigia|estafetas?|entregadores?|lojas?|parceiros?|restaurantes?)\b')) {
    return 'abrir';
  }
  if (tem(r'\b(porque|por que|porqu|parad|dorm|desligad|sem sinal|nao trabalhas)')) return 'parado';
  if (tem(r'\b(falh|erro|errad|correu mal|chumb)')) return 'falhou';
  if (tem(r'\b(quanto|cust|gast|dolar|euro)')) return 'custo';
  if (tem(r'\b(quem es|quem e|o que fazes|o que faz|qual e o teu|teu papel|cargo)\b')) return 'quem';
  if (tem(r'\b(o que (fizeste|fez|andaste|andou|fazes)|ultim[ao]s?|hoje|ontem|trabalhaste|resumo)\b')) return 'fez';
  return 'nao_sei';
}

String _semAcentos(String s) {
  const de = 'áàâãéêíóôõúçÁÀÂÃÉÊÍÓÔÕÚÇ';
  const para = 'aaaaeeioooucAAAAEEIOOOUC';
  final b = StringBuffer();
  for (final ch in s.split('')) {
    final i = de.indexOf(ch);
    b.write(i < 0 ? ch : para[i]);
  }
  return b.toString();
}
