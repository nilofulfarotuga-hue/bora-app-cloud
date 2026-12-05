/// As regras da página inicial viva (nota-90-2026-12-05 · B10).
///
/// Tudo aqui é PURO: recebe a hora (relógio de Lisboa), o tempo na Guarda, se
/// há evento hoje e se a pessoa já tem pedidos, e devolve o que a página
/// mostra e por que ordem. Nada lê o relógio do telemóvel nem o servidor: quem
/// chama é que os dá, por isso cada faixa horária e cada combinação de tempo
/// tem o seu teste (test/nota90_b10_inicio_vivo_test.dart).
library;

import '../l10n/tr.dart';
import '../models/inicio_vivo.dart';
import 'cozinhas.dart';

// ─── A hora ────────────────────────────────────────────────────────────────

/// As cinco faixas do dia. As horas são do relógio de Lisboa.
enum FaixaHoraria {
  /// 06:00 – 10:59
  pequenoAlmoco,

  /// 11:00 – 14:59
  almoco,

  /// 15:00 – 18:59
  lanche,

  /// 19:00 – 22:59
  jantar,

  /// 23:00 – 05:59
  noite,
}

/// A faixa em que cai [relogioDeLisboa] (só se lê a hora).
FaixaHoraria faixaDaHora(DateTime relogioDeLisboa) {
  final h = relogioDeLisboa.hour;
  if (h >= 6 && h < 11) return FaixaHoraria.pequenoAlmoco;
  if (h >= 11 && h < 15) return FaixaHoraria.almoco;
  if (h >= 15 && h < 19) return FaixaHoraria.lanche;
  if (h >= 19 && h < 23) return FaixaHoraria.jantar;
  return FaixaHoraria.noite;
}

/// "Bom dia, Ana" (06:00–11:59), "Boa tarde, Ana" (12:00–19:59) ou
/// "Boa noite, Ana". Sem nome (visitante) fica só a saudação: "Bom dia!".
String saudacaoDaHora(DateTime relogioDeLisboa, {String? nome}) {
  final h = relogioDeLisboa.hour;
  final primeiro = (nome ?? '').trim().split(RegExp(r'\s+')).first;
  final semNome = primeiro.isEmpty;
  if (h >= 6 && h < 12) {
    return semNome ? 'Bom dia!'.tr : 'Bom dia, {0}'.trArgs([primeiro]);
  }
  if (h >= 12 && h < 20) {
    return semNome ? 'Boa tarde!'.tr : 'Boa tarde, {0}'.trArgs([primeiro]);
  }
  return semNome ? 'Boa noite!'.tr : 'Boa noite, {0}'.trArgs([primeiro]);
}

// ─── O tempo ───────────────────────────────────────────────────────────────

/// Como está o tempo na Guarda, em palavras.
enum EstadoDoTempo { chuvaEFrio, chuva, frio, calor, ameno }

/// O que o tempo "puxa": comida quente, coisas frescas ou nada.
enum PuxaoDoTempo { quentes, frescos, nenhum }

/// `null` sem valor do servidor. Chuva com calor (trovoada de verão) conta
/// como ameno: não puxa sopas nem gelados.
EstadoDoTempo? estadoDoTempo(
  TempoGuarda? tempo, {
  LimitesDoTempo limites = const LimitesDoTempo(),
}) {
  if (tempo == null) return null;
  final frio = tempo.temperatura <= limites.frioAte;
  final calor = tempo.temperatura >= limites.calorDesde;
  if (tempo.chuva && frio) return EstadoDoTempo.chuvaEFrio;
  if (tempo.chuva && !calor) return EstadoDoTempo.chuva;
  if (frio) return EstadoDoTempo.frio;
  if (calor && !tempo.chuva) return EstadoDoTempo.calor;
  return EstadoDoTempo.ameno;
}

/// Chuva e frio puxam sopas e pratos quentes; calor puxa gelados e bebidas.
PuxaoDoTempo puxaoDoTempo(EstadoDoTempo? estado) => switch (estado) {
      EstadoDoTempo.chuvaEFrio ||
      EstadoDoTempo.chuva ||
      EstadoDoTempo.frio =>
        PuxaoDoTempo.quentes,
      EstadoDoTempo.calor => PuxaoDoTempo.frescos,
      EstadoDoTempo.ameno || null => PuxaoDoTempo.nenhum,
    };

// ─── O que mostrar agora ───────────────────────────────────────────────────

/// As secções da página inicial por baixo da pesquisa.
enum SeccaoInicio {
  /// Faixa discreta do evento de hoje (feriado ou outro dia especial).
  evento,

  /// "Os meus habituais".
  habituais,

  /// Sugestão puxada pelo tempo na Guarda.
  tempo,

  /// Destaque da faixa horária (pequeno-almoço, almoço, lanche, jantar, noite).
  destaqueDaHora,

  /// "Para ti": lojas e pratos pelos pedidos da própria pessoa.
  paraTi,

  /// Check-in diário.
  checkin,

  /// Grelha de categorias.
  categorias,

  /// Receita do dia.
  receita,

  /// Carrossel de faixas (`home_banners`).
  faixas,

  /// Pede outra vez, Os mais pedidos, Novidades, cozinhas e Todas as lojas.
  lojas,
}

/// A página de sempre, com o interruptor `feature_inicio_vivo` desligado.
const List<SeccaoInicio> ordemDeSempre = [
  SeccaoInicio.habituais,
  SeccaoInicio.checkin,
  SeccaoInicio.categorias,
  SeccaoInicio.receita,
  SeccaoInicio.faixas,
  SeccaoInicio.lojas,
];

/// (hora, tempo, evento, tem pedidos?) → lista ordenada de secções.
///
/// O topo é igual em todas as faixas: o evento do dia, "Os meus habituais",
/// a sugestão do tempo (só quando o tempo puxa alguma coisa) e o destaque da
/// hora. O resto muda de ordem com a hora:
///   · pequeno-almoço: o check-in abre o dia e a receita do dia vem cedo;
///   · almoço e jantar: é hora de comer, as categorias e o "Para ti" sobem;
///   · lanche: a receita do dia sobe (é quando se decide o jantar);
///   · noite: categorias e check-in (o dia novo começa à meia-noite).
/// As lojas ("Todas as lojas" não tem fim) ficam sempre no fim.
List<SeccaoInicio> oQueMostrarAgora({
  required FaixaHoraria faixa,
  required bool temPedidos,
  PuxaoDoTempo tempo = PuxaoDoTempo.nenhum,
  bool temEvento = false,
  bool paraTiLigado = true,
}) {
  final resto = switch (faixa) {
    FaixaHoraria.pequenoAlmoco => const [
        SeccaoInicio.checkin,
        SeccaoInicio.categorias,
        SeccaoInicio.receita,
        SeccaoInicio.paraTi,
        SeccaoInicio.faixas,
      ],
    FaixaHoraria.almoco => const [
        SeccaoInicio.categorias,
        SeccaoInicio.paraTi,
        SeccaoInicio.checkin,
        SeccaoInicio.faixas,
        SeccaoInicio.receita,
      ],
    FaixaHoraria.lanche => const [
        SeccaoInicio.categorias,
        SeccaoInicio.receita,
        SeccaoInicio.paraTi,
        SeccaoInicio.checkin,
        SeccaoInicio.faixas,
      ],
    FaixaHoraria.jantar => const [
        SeccaoInicio.categorias,
        SeccaoInicio.paraTi,
        SeccaoInicio.faixas,
        SeccaoInicio.checkin,
        SeccaoInicio.receita,
      ],
    FaixaHoraria.noite => const [
        SeccaoInicio.categorias,
        SeccaoInicio.checkin,
        SeccaoInicio.paraTi,
        SeccaoInicio.faixas,
        SeccaoInicio.receita,
      ],
  };
  final comParaTi = temPedidos && paraTiLigado;
  return [
    if (temEvento) SeccaoInicio.evento,
    if (temPedidos) SeccaoInicio.habituais,
    if (tempo != PuxaoDoTempo.nenhum) SeccaoInicio.tempo,
    SeccaoInicio.destaqueDaHora,
    for (final s in resto)
      if (s != SeccaoInicio.paraTi || comParaTi) s,
    SeccaoInicio.lojas,
  ];
}

// ─── Os cartões (título + atalhos) ─────────────────────────────────────────

/// Um atalho de um cartão: leva sempre a uma página de venda.
class AtalhoInicio {
  const AtalhoInicio({
    required this.rotulo,
    required this.tipo,
    required this.destino,
  });

  /// Texto do botão, já no idioma da app.
  final String rotulo;

  /// categoria | cozinha | pesquisa (os tipos de `abrirDestino`).
  final String tipo;
  final String destino;

  factory AtalhoInicio.categoria(String rotulo, String chave) =>
      AtalhoInicio(rotulo: rotulo, tipo: 'categoria', destino: chave);

  factory AtalhoInicio.cozinha(String chave) => AtalhoInicio(
      rotulo: nomeCozinha(chave), tipo: 'cozinha', destino: chave);

  factory AtalhoInicio.pesquisa(String rotulo, String termo) =>
      AtalhoInicio(rotulo: rotulo, tipo: 'pesquisa', destino: termo);
}

/// Um cartão da página inicial viva: título, uma linha e atalhos.
class CartaoInicio {
  const CartaoInicio({
    required this.titulo,
    required this.subtitulo,
    required this.atalhos,
  });

  final String titulo;
  final String subtitulo;
  final List<AtalhoInicio> atalhos;
}

/// O destaque de cada faixa horária.
CartaoInicio destaqueDaHora(FaixaHoraria faixa) => switch (faixa) {
      FaixaHoraria.pequenoAlmoco => CartaoInicio(
          titulo: 'Pequeno-almoço na Guarda'.tr,
          subtitulo: 'Começa o dia sem saíres de casa.'.tr,
          atalhos: [
            AtalhoInicio.pesquisa('Pão'.tr, 'pão'),
            AtalhoInicio.pesquisa('Café'.tr, 'café'),
            AtalhoInicio.pesquisa('Sumos'.tr, 'sumo'),
            AtalhoInicio.categoria('Supermercados'.tr, 'supermercados'),
          ],
        ),
      FaixaHoraria.almoco => CartaoInicio(
          titulo: 'Hora do almoço'.tr,
          subtitulo: 'O que te apetece hoje?'.tr,
          atalhos: [
            AtalhoInicio.categoria('Restaurantes'.tr, 'restaurantes'),
            AtalhoInicio.cozinha('hamburguer'),
            AtalhoInicio.cozinha('pizza'),
            AtalhoInicio.cozinha('sushi'),
            AtalhoInicio.cozinha('kebab'),
          ],
        ),
      FaixaHoraria.lanche => CartaoInicio(
          titulo: 'Hora do lanche'.tr,
          subtitulo: 'Um doce ou um café a meio da tarde.'.tr,
          atalhos: [
            AtalhoInicio.categoria('Sobremesas'.tr, 'sobremesas'),
            AtalhoInicio.cozinha('acai'),
            AtalhoInicio.pesquisa('Café'.tr, 'café'),
            AtalhoInicio.pesquisa('Bolos'.tr, 'bolo'),
          ],
        ),
      FaixaHoraria.jantar => CartaoInicio(
          titulo: 'Jantar em casa'.tr,
          subtitulo: 'Pede agora e chega quentinho.'.tr,
          atalhos: [
            AtalhoInicio.cozinha('pizza'),
            AtalhoInicio.cozinha('sushi'),
            AtalhoInicio.cozinha('hamburguer'),
            AtalhoInicio.cozinha('kebab'),
            AtalhoInicio.categoria('Restaurantes'.tr, 'restaurantes'),
          ],
        ),
      FaixaHoraria.noite => CartaoInicio(
          titulo: 'Ainda acordado?'.tr,
          subtitulo: 'Vê o que está aberto a esta hora.'.tr,
          atalhos: [
            AtalhoInicio.categoria('Restaurantes'.tr, 'restaurantes'),
            AtalhoInicio.categoria('Farmácia'.tr, 'farmacia'),
          ],
        ),
    };

/// "6", "-2", "24": graus inteiros, como se dizem.
String grausInteiros(double temperatura) => temperatura.round().toString();

/// A sugestão puxada pelo tempo. `null` quando o tempo não puxa nada (ameno,
/// ou sem valor do servidor): a página fica sem esta parte.
CartaoInicio? sugestaoDoTempo(
  TempoGuarda? tempo, {
  LimitesDoTempo limites = const LimitesDoTempo(),
}) {
  final estado = estadoDoTempo(tempo, limites: limites);
  final puxao = puxaoDoTempo(estado);
  if (tempo == null || puxao == PuxaoDoTempo.nenhum) return null;
  final graus = grausInteiros(tempo.temperatura);
  final titulo = switch (estado) {
    EstadoDoTempo.chuvaEFrio => 'Chuva e frio na Guarda: {0} °C'.trArgs([graus]),
    EstadoDoTempo.chuva => 'Está a chover na Guarda: {0} °C'.trArgs([graus]),
    EstadoDoTempo.frio => 'Está frio na Guarda: {0} °C'.trArgs([graus]),
    _ => 'Está calor na Guarda: {0} °C'.trArgs([graus]),
  };
  if (puxao == PuxaoDoTempo.quentes) {
    return CartaoInicio(
      titulo: titulo,
      subtitulo: 'Sopas e pratos quentes, sem saíres de casa.'.tr,
      atalhos: [
        AtalhoInicio.pesquisa('Sopas'.tr, 'sopa'),
        AtalhoInicio.pesquisa('Chás'.tr, 'chá'),
        AtalhoInicio.categoria('Pratos quentes'.tr, 'restaurantes'),
      ],
    );
  }
  return CartaoInicio(
    titulo: titulo,
    subtitulo: 'Gelados e bebidas frescas a caminho.'.tr,
    atalhos: [
      AtalhoInicio.pesquisa('Gelados'.tr, 'gelado'),
      AtalhoInicio.pesquisa('Sumos'.tr, 'sumo'),
      AtalhoInicio.cozinha('acai'),
    ],
  );
}

/// Tira os atalhos de cozinha que hoje não têm nenhuma loja ([cozinhasComLojas]
/// são as chaves com pelo menos uma loja a vender): um botão que abre uma
/// lista vazia é decoração morta. Categorias e pesquisas ficam sempre.
List<AtalhoInicio> atalhosComSaida(
  List<AtalhoInicio> atalhos,
  Set<String> cozinhasComLojas,
) =>
    [
      for (final a in atalhos)
        if (a.tipo != 'cozinha' || cozinhasComLojas.contains(a.destino)) a,
    ];
