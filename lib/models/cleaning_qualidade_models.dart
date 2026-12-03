/// LIMPEZA — qualidade e extras (missão limpeza-extras-2026-11-30, Bloco I + adendo 05:47).
///
/// Fotos antes/depois, extras contados em tempo, garantia de 48 h e «Precisa de mais tempo?».
/// O servidor decide tudo (preços, prazos, quem pode): aqui só se lê o que ele devolve.
/// Enquanto as RPCs novas não existirem no servidor, [QualidadeDefs.disponivel] é false e
/// nenhum ecrã mostra estas peças — a app nova pode ir para as lojas antes do servidor.
library;

int _int(dynamic v, int d) => v is num ? v.toInt() : int.tryParse('${v ?? ''}') ?? d;
bool _bool(dynamic v, bool d) => v is bool ? v : (v == 'true' ? true : (v == 'false' ? false : d));
DateTime? _data(dynamic v) => v == null ? null : DateTime.tryParse('$v')?.toLocal();

/// Definições editáveis no painel (tabela cleaning_qualidade_definicoes).
class QualidadeDefs {
  /// true quando o servidor respondeu (as RPCs existem). false = esconder tudo.
  final bool disponivel;
  final bool fotosObrigatorias;
  final int fotosMinAntes;
  final int fotosMinDepois;
  final int fotosMaxPorTipo;
  final bool garantiaLigada;
  final int garantiaHoras;
  final int garantiaAntecedenciaHoras;
  final int garantiaMaxDias;
  final bool extrasLigados;
  final bool tempoExtraLigado;
  final int tempoExtraMaxHoras;
  final int tempoExtraRespostaMin;
  final int tempoExtraMbwayMin;

  const QualidadeDefs({
    this.disponivel = false,
    this.fotosObrigatorias = false,
    this.fotosMinAntes = 1,
    this.fotosMinDepois = 1,
    this.fotosMaxPorTipo = 8,
    this.garantiaLigada = false,
    this.garantiaHoras = 48,
    this.garantiaAntecedenciaHoras = 12,
    this.garantiaMaxDias = 7,
    this.extrasLigados = false,
    this.tempoExtraLigado = false,
    this.tempoExtraMaxHoras = 3,
    this.tempoExtraRespostaMin = 5,
    this.tempoExtraMbwayMin = 10,
  });

  /// Tudo desligado (servidor sem as RPCs, ou erro de rede).
  static const desligado = QualidadeDefs();

  factory QualidadeDefs.fromJson(Map<String, dynamic> m) => QualidadeDefs(
        disponivel: true,
        fotosObrigatorias: _bool(m['fotos_obrigatorias'], false),
        fotosMinAntes: _int(m['fotos_min_antes'], 1),
        fotosMinDepois: _int(m['fotos_min_depois'], 1),
        fotosMaxPorTipo: _int(m['fotos_max_por_tipo'], 8),
        garantiaLigada: _bool(m['garantia_ligada'], false),
        garantiaHoras: _int(m['garantia_horas'], 48),
        garantiaAntecedenciaHoras: _int(m['garantia_antecedencia_horas'], 12),
        garantiaMaxDias: _int(m['garantia_max_dias'], 7),
        extrasLigados: _bool(m['extras_ligados'], false),
        tempoExtraLigado: _bool(m['tempo_extra_ligado'], false),
        tempoExtraMaxHoras: _int(m['tempo_extra_max_horas'], 3),
        tempoExtraRespostaMin: _int(m['tempo_extra_resposta_min'], 5),
        tempoExtraMbwayMin: _int(m['tempo_extra_mbway_min'], 10),
      );

  /// Quantas fotos faltam para a profissional poder concluir (0/0 = pode).
  ({int antes, int depois}) fotosEmFalta({required int antes, required int depois}) {
    if (!disponivel || !fotosObrigatorias) return (antes: 0, depois: 0);
    return (
      antes: (fotosMinAntes - antes).clamp(0, 99),
      depois: (fotosMinDepois - depois).clamp(0, 99),
    );
  }
}

/// Uma foto de uma limpeza (cleaning_photos). [kind]: antes | depois | garantia.
class CleaningPhoto {
  final String id;
  final String bookingId;
  final String kind;
  final String path;
  final String role;
  final DateTime? createdAt;

  const CleaningPhoto({
    required this.id,
    required this.bookingId,
    required this.kind,
    required this.path,
    required this.role,
    this.createdAt,
  });

  factory CleaningPhoto.fromJson(Map<String, dynamic> m) => CleaningPhoto(
        id: '${m['id'] ?? ''}',
        bookingId: '${m['booking_id'] ?? ''}',
        kind: '${m['kind'] ?? ''}',
        path: '${m['path'] ?? ''}',
        role: '${m['role'] ?? ''}',
        createdAt: _data(m['created_at']),
      );

  /// Caminho no bucket privado cleaning-photos: <booking>/<kind>/<nome>.
  static String caminho(String bookingId, String kind, String nome) => '$bookingId/$kind/$nome';
}

/// Um extra do catálogo (cleaning_extras): contado em tempo ao preço/h.
class CleaningExtra {
  final String codigo;
  final String nome;
  final String descricao;
  final int minutos;
  final bool ativo;
  final int ordem;

  const CleaningExtra({
    required this.codigo,
    required this.nome,
    this.descricao = '',
    required this.minutos,
    this.ativo = true,
    this.ordem = 0,
  });

  factory CleaningExtra.fromJson(Map<String, dynamic> m) => CleaningExtra(
        codigo: '${m['codigo'] ?? ''}',
        nome: '${m['nome'] ?? ''}',
        descricao: '${m['descricao'] ?? ''}',
        minutos: _int(m['minutos'], 30),
        ativo: _bool(m['ativo'], true),
        ordem: _int(m['ordem'], 0),
      );

  /// Preço deste extra a [centsPorHora] (a mesma conta do servidor: arredonda ao cêntimo).
  int cents(int centsPorHora) => (minutos * centsPorHora / 60).round();
}

/// Soma dos extras escolhidos — só para MOSTRAR; o valor cobrado vem do servidor.
({int minutos, int cents}) somaExtras(Iterable<CleaningExtra> escolhidos, int centsPorHora) {
  final min = escolhidos.fold<int>(0, (s, e) => s + e.minutos);
  return (minutos: min, cents: (min * centsPorHora / 60).round());
}

/// "30 min", "1 h", "1 h 30".
String duracaoCurta(int minutos) {
  final h = minutos ~/ 60, m = minutos % 60;
  if (h == 0) return '$m min';
  return m == 0 ? '$h h' : '$h h $m';
}

/// "6,00 €".
String euros(int cents) => '${(cents / 100).toStringAsFixed(2).replaceAll('.', ',')} €';

/// Um pedido de tempo extra (cleaning_tempo_extra).
class TempoExtraPedido {
  final String id;
  final int horas;
  final int cents;
  final int proCents;
  final String metodo; // card | mbway | cash
  final String estado; // pedido | recusado | expirado | a_cobrar | pago | falhou | cancelado
  final DateTime? responderAte;
  final DateTime? pagarAte;
  final String? erro;

  /// 01/12: o banco pediu confirmação (3D Secure) ao cobrar o cartão guardado.
  final bool requerAutenticacao;

  /// 01/12: uma resposta por profissional (equipa). resposta = null | 'aceite' | 'recusado'.
  final List<({String bookingId, String? resposta})> vagas;

  const TempoExtraPedido({
    required this.id,
    required this.horas,
    required this.cents,
    required this.proCents,
    required this.metodo,
    required this.estado,
    this.responderAte,
    this.pagarAte,
    this.erro,
    this.requerAutenticacao = false,
    this.vagas = const [],
  });

  factory TempoExtraPedido.fromJson(Map<String, dynamic> m) => TempoExtraPedido(
        id: '${m['id'] ?? ''}',
        horas: _int(m['horas'], 1),
        cents: _int(m['cents'], 0),
        proCents: _int(m['pro_cents'], 0),
        metodo: '${m['metodo'] ?? 'cash'}',
        estado: '${m['estado'] ?? 'pedido'}',
        responderAte: _data(m['responder_ate']),
        pagarAte: _data(m['pagar_ate']),
        erro: m['erro'] as String?,
        requerAutenticacao: _bool(m['requer_autenticacao'], false),
        vagas: [
          for (final v in (m['vagas'] as List? ?? const []))
            if (v is Map) (bookingId: '${v['booking_id'] ?? ''}', resposta: v['resposta'] as String?),
        ],
      );

  /// Ainda à espera (da profissional ou do pagamento).
  bool get aberto => estado == 'pedido' || estado == 'a_cobrar';

  /// Equipa: quantas já aceitaram e quantas são.
  int get aceites => vagas.where((v) => v.resposta == 'aceite').length;
  int get profissionais => vagas.isEmpty ? 1 : vagas.length;

  /// A resposta desta reserva (profissional): null = ainda não respondeu.
  String? respostaDe(String bookingId) {
    for (final v in vagas) {
      if (v.bookingId == bookingId) return v.resposta;
    }
    return null;
  }

  /// Segundos que faltam para a profissional responder (0 = acabou o tempo).
  int segundosParaResponder(DateTime agora) {
    final a = responderAte;
    if (a == null || estado != 'pedido') return 0;
    return a.difference(agora).inSeconds.clamp(0, 3600);
  }
}

/// Estado do «Precisa de mais tempo?» para uma reserva (cleaning_tempo_extra_estado).
class TempoExtraEstado {
  final bool ligado;
  final bool emCurso;
  final bool equipa;
  final int horasRestantes;
  final int centsPorHora;
  final int proCentsPorHora;
  final String? cartaoLast4;
  final String metodoReserva;
  final List<TempoExtraPedido> pedidos;

  // 01/12 (PROPOSTA-6). Com o servidor antigo vêm vazios e o ecrã comporta-se como antes.
  /// Reserva onde vive o pedido (a vaga 1 da equipa).
  final String? bookingIdPedido;

  /// Profissionais que ficam mais tempo (equipa: todas as que estão em curso).
  final int profissionais;

  /// Hora prevista do fim (começo + duração, já com o tempo extra pago).
  final DateTime? acabaAs;

  /// Pode-se pedir até 15 min depois da hora de fim.
  final bool dentroDaJanela;

  /// 'outra_limpeza' quando a limpeza seguinte da profissional limita as horas.
  final String? limiteMotivo;
  final DateTime? proximaAs;

  /// Em equipa só cartão ou MB Way.
  final bool aceitaDinheiro;

  const TempoExtraEstado({
    this.ligado = false,
    this.emCurso = false,
    this.equipa = false,
    this.horasRestantes = 0,
    this.centsPorHora = 0,
    this.proCentsPorHora = 0,
    this.cartaoLast4,
    this.metodoReserva = 'cash',
    this.pedidos = const [],
    this.bookingIdPedido,
    this.profissionais = 1,
    this.acabaAs,
    this.dentroDaJanela = true,
    this.limiteMotivo,
    this.proximaAs,
    this.aceitaDinheiro = true,
  });

  static const nada = TempoExtraEstado();

  /// O servidor já é o da PROPOSTA-6 (sabe de equipas, hora de fim e conflitos)?
  bool get servidorNovo => acabaAs != null;

  factory TempoExtraEstado.fromJson(Map<String, dynamic> m) => TempoExtraEstado(
        ligado: _bool(m['ligado'], false),
        emCurso: _bool(m['em_curso'], false),
        equipa: _bool(m['equipa'], false),
        horasRestantes: _int(m['horas_restantes'], 0),
        centsPorHora: _int(m['cents_por_hora'], 0),
        proCentsPorHora: _int(m['pro_cents_por_hora'], 0),
        cartaoLast4: (m['cartao_last4'] as String?)?.trim().isEmpty == true ? null : m['cartao_last4'] as String?,
        metodoReserva: '${m['metodo_reserva'] ?? 'cash'}',
        pedidos: [
          for (final p in (m['pedidos'] as List? ?? const []))
            if (p is Map) TempoExtraPedido.fromJson(Map<String, dynamic>.from(p)),
        ],
        bookingIdPedido: m['booking_id'] as String?,
        profissionais: _int(m['profissionais'], 1).clamp(1, 10),
        acabaAs: _data(m['acaba_as']),
        dentroDaJanela: _bool(m['dentro_da_janela'], true),
        limiteMotivo: m['limite_motivo'] as String?,
        proximaAs: _data(m['proxima_as']),
        aceitaDinheiro: _bool(m['aceita_dinheiro'], true),
      );

  /// Preço de 1 hora a mais para o cliente (equipa: vezes o n.º de profissionais).
  int get centsPorHoraTotal => centsPorHora * profissionais;

  /// A limpeza seguinte da profissional não deixa ficar mais tempo nenhum.
  bool get semTempoPorOutraLimpeza => limiteMotivo == 'outra_limpeza' && horasRestantes == 0;

  /// O pedido ainda em aberto (só pode haver um), ou o mais recente.
  TempoExtraPedido? get pedidoAberto {
    for (final p in pedidos) {
      if (p.aberto) return p;
    }
    return null;
  }

  TempoExtraPedido? get ultimo => pedidos.isEmpty ? null : pedidos.first;

  /// Horas já pagas.
  int get horasPagas => pedidos.where((p) => p.estado == 'pago').fold(0, (s, p) => s + p.horas);

  /// +1 h / +2 h, sem passar do máximo que ainda falta.
  List<int> get opcoesHoras => [for (final h in const [1, 2]) if (h <= horasRestantes) h];

  /// Mostra o botão «Precisa de mais tempo?». Equipa só com o servidor novo (que cobra × profissionais);
  /// só até 15 min depois da hora de fim.
  bool get podePedir =>
      ligado &&
      emCurso &&
      (!equipa || servidorNovo) &&
      dentroDaJanela &&
      pedidoAberto == null &&
      opcoesHoras.isNotEmpty;

  /// Formas de pagar: cartão só com cartão guardado (plano); MB Way sempre; dinheiro só sem equipa.
  List<String> get metodos => [if (cartaoLast4 != null) 'card', 'mbway', if (aceitaDinheiro) 'cash'];
}

/// Garantia de uma limpeza (cleaning_garantia_estado).
class GarantiaEstado {
  final bool ligada;
  final bool podePedir;
  final DateTime? ate;
  final String? estado; // pedida | marcada | outra_profissional | feita | cancelada
  final DateTime? quando;

  const GarantiaEstado({this.ligada = false, this.podePedir = false, this.ate, this.estado, this.quando});

  static const nada = GarantiaEstado();

  factory GarantiaEstado.fromJson(Map<String, dynamic> m) {
    final g = m['garantia'] is Map ? Map<String, dynamic>.from(m['garantia'] as Map) : null;
    return GarantiaEstado(
      ligada: _bool(m['ligada'], false),
      podePedir: _bool(m['pode_pedir'], false),
      ate: _data(m['ate']),
      estado: g?['estado'] as String?,
      quando: _data(g?['quando']),
    );
  }

  /// Frase para o cliente sobre a garantia já pedida.
  String? get frase {
    switch (estado) {
      case 'pedida':
        return 'Garantia pedida. Estamos a confirmar a profissional.';
      case 'marcada':
      case 'outra_profissional':
        return 'Garantia marcada. Voltamos sem custo.';
      case 'feita':
        return 'Garantia feita.';
      case 'cancelada':
        return 'Garantia cancelada.';
    }
    return null;
  }
}

/// Mensagens do servidor → texto para as pessoas (PT-PT).
String mensagemQualidade(Object e) {
  final s = e.toString();
  const mapa = {
    'faltam_fotos': 'Faltam as fotos antes e depois para concluir.',
    'fotos_a_mais': 'Já tens o máximo de fotos deste tipo.',
    'fotos_antes_so_ate_comecar': 'As fotos «antes» tiram-se antes de começar.',
    'fotos_depois_so_com_a_limpeza_em_curso': 'As fotos «depois» tiram-se com a limpeza em curso.',
    'maximo_de_horas': 'Já chegaste ao máximo de horas a mais nesta limpeza.',
    'ja_ha_um_pedido_em_curso': 'Já há um pedido de tempo extra à espera.',
    'profissional_tem_outra_limpeza': 'A profissional tem outra limpeza a seguir. Não dá para ficar mais tempo.',
    'sem_cartao_guardado': 'Não tens cartão guardado. Escolhe MB Way ou dinheiro.',
    'so_com_a_limpeza_em_curso': 'Só dá para pedir com a limpeza em curso.',
    'garantia_fora_do_prazo': 'O prazo da garantia já passou.',
    'garantia_hora_invalida': 'Escolhe outra hora para a visita.',
    'extras_so_antes_de_pagar': 'Os extras só se juntam antes de pagar.',
    // 01/12 (PROPOSTA-6)
    'ja_passou_a_hora_de_fim': 'Já passou a hora de fim desta limpeza.',
    'equipa_so_cartao_ou_mbway': 'Em equipa, o tempo extra paga-se com cartão ou MB Way.',
    'confirma_no_telemovel': 'Confirma o pagamento na app do telemóvel.',
  };
  for (final k in mapa.keys) {
    if (s.contains(k)) return mapa[k]!;
  }
  return 'Não foi possível. Tenta de novo.';
}
