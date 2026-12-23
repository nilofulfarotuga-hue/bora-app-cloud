/// Ordenação das listas de lojas do cliente (nota-90-2026-12-05, bloco B7).
///
/// Função pura: recebe as lojas e, para cada uma, os dados que a lista já
/// mostra (distância, tempo, taxa de entrega, nota) mais a posição em pedidos
/// que vem do servidor. Não vai à rede e não calcula preços.
///
/// Regras, iguais para as cinco ordens:
///  1. lojas abertas antes das fechadas;
///  2. dentro de cada grupo, quem não tem o dado da ordem escolhida vai para
///     o fim (loja sem nota, cliente sem morada…);
///  3. empate desfaz-se pela distância (mais perto primeiro), depois pelo nome
///     e por fim pelo id, para a ordem nunca saltar de uma vez para a outra.
///
/// "Recomendadas" (parceiros-primeiro, 23/12/2026) tem regras próprias, ver
/// [ordenarLojas].
library;

import 'package:latlong2/latlong.dart';

import '../models/ordem_lojas.dart';
import '../models/restaurant_model.dart';
import '../services/order_eta_service.dart';
import '../services/pricing_service.dart';
import 'hora_lisboa.dart';
import 'promessa_entrega.dart';

/// A loja que o painel pôs em primeiro na lista de Restaurantes
/// (`platform_settings.restaurante_em_primeiro`, `{"loja": id, "ate":
/// "AAAA-MM-DD"}`). Vale até ao fim do dia [ate] no relógio de Lisboa;
/// depois a loja roda com os outros parceiros.
class RestauranteEmPrimeiro {
  const RestauranteEmPrimeiro({required this.loja, required this.ate});

  final String loja;

  /// Último dia (de Lisboa) em que a loja fica fixa no topo.
  final DateTime ate;

  /// Lê o valor do painel; null se faltar a loja ou a data (ex.: depois de
  /// "Limpar", que grava `{"loja": null}`).
  static RestauranteEmPrimeiro? fromJson(Object? bruto) {
    if (bruto is! Map) return null;
    final loja = bruto['loja'];
    final ate = bruto['ate'];
    if (loja is! String || loja.trim().isEmpty || ate is! String) return null;
    final d = DateTime.tryParse(ate.trim());
    if (d == null) return null;
    return RestauranteEmPrimeiro(
      loja: loja.trim(),
      ate: DateTime.utc(d.year, d.month, d.day),
    );
  }

  /// A loja em primeiro em [agora], ou null se a data já passou.
  String? lojaEm(DateTime agora) {
    final l = paredeLisboa(agora);
    final hoje = DateTime.utc(l.year, l.month, l.day);
    return hoje.isAfter(ate) ? null : loja;
  }
}

/// Número do dia de Lisboa em [agora] (dias desde 1970-01-01). Igual para
/// todos os clientes no mesmo dia: é o que faz os parceiros rodarem juntos.
int diaDeLisboa(DateTime agora) {
  final l = paredeLisboa(agora);
  return DateTime.utc(l.year, l.month, l.day).millisecondsSinceEpoch ~/
      Duration.millisecondsPerDay;
}

/// O que a ordenação precisa de saber de uma loja.
class DadosOrdenacao {
  const DadosOrdenacao({
    required this.id,
    required this.nome,
    this.aberta = true,
    this.distanciaKm,
    this.minutos,
    this.taxaEntrega,
    this.nota,
    this.posicaoPedidos,
    this.parceiro = false,
  });

  final String id;
  final String nome;
  final bool aberta;

  /// Restaurante parceiro do Bora (`is_partner`). Só conta em "Recomendadas".
  final bool parceiro;

  /// Distância em linha reta cliente↔loja; null sem morada ou sem coordenadas.
  final double? distanciaKm;

  /// Início do intervalo de entrega mostrado no cartão ("20-30 min" → 20).
  final int? minutos;

  /// Taxa de entrega estimada que o cartão mostra.
  final double? taxaEntrega;

  /// Nota média (1 a 5); null se a loja ainda não tem avaliações.
  final double? nota;

  /// Lugar da loja em pedidos entregues (1 = a mais pedida); null sem pedidos.
  final int? posicaoPedidos;
}

/// Os dados de [loja] para ordenar, tirados dos mesmos sítios que o cartão da
/// lista usa: distância e intervalo de entrega do [OrderEtaService] e taxa
/// estimada do [PricingService] (nenhum preço se calcula aqui).
///
/// [nota] é a média carregada à parte pela lista (ganha à da ficha da loja);
/// [posicaoPedidos] vem de `lojas_mais_pedidas`; [ocupadoLigado] diz se o modo
/// ocupado do parceiro está ligado no painel (só então soma tempo).
///
/// [promessa] (nota-90 · B15, 06/12/2026): com os TEMPOS JUSTOS ligados é a
/// promessa do servidor para esta loja — a MESMA que o cartão mostra — e é ela
/// que ordena "Mais rápido". `null` (interruptor desligado, sem resposta) = a
/// conta de antes.
DadosOrdenacao dadosDaLoja(
  RestaurantModel loja, {
  required LatLng? cliente,
  double? nota,
  int? posicaoPedidos,
  bool ocupadoLigado = false,
  DateTime? agora,
  PromessaEntrega? promessa,
}) {
  final instante = agora ?? DateTime.now();
  final km = OrderEtaService.distanceKmBetween(cliente, loja.location);
  final janela = OrderEtaService.deliveryWindowMinutes(
    clientLocation: cliente,
    restaurantLocation: loja.location,
    extraMinutes: ocupadoLigado ? loja.extraOcupadoEm(instante) : 0,
  );
  return DadosOrdenacao(
    id: loja.id,
    nome: loja.name,
    aberta: loja.isOpenNow(instante),
    distanciaKm: km,
    minutos: promessa?.deMin ?? janela?.$1,
    taxaEntrega: km == null
        ? null
        : PricingService.estimatedDeliveryFee(
            distanceKm: km,
            isPartner: loja.isPartner,
          ),
    nota: nota ?? loja.avgRating,
    posicaoPedidos: posicaoPedidos,
    parceiro: loja.isPartner,
  );
}

/// Devolve [lojas] numa lista nova, pela [ordem] pedida. Não mexe na original.
///
/// "Recomendadas" (parceiros-primeiro, 23/12/2026):
///  1. abertas antes das fechadas (como nas outras ordens);
///  2. dentro de cada grupo, parceiros antes dos não-parceiros;
///  3. entre os parceiros ABERTOS, [emPrimeiro] (a loja do painel, já
///     confirmada dentro da data) no topo;
///  4. os outros parceiros rodam um lugar por dia ([diaDeLisboa] de [agora])
///     numa roda fixa: [roda] = os ids de TODOS os restaurantes parceiros
///     (antes da pesquisa, dos filtros e de abrir/fechar), por ordem de id.
///     Assim o lugar de cada um não salta quando outro abre, fecha ou é
///     filtrado, e é igual para todos os clientes no mesmo dia. Sem [roda]
///     usa os parceiros recebidos;
///  5. não-parceiros por distância (empates como em "mais perto").
List<T> ordenarLojas<T>(
  Iterable<T> lojas,
  OrdemLojas ordem,
  DadosOrdenacao Function(T loja) dados, {
  String? emPrimeiro,
  DateTime? agora,
  Iterable<String>? roda,
}) {
  final pares = [for (final l in lojas) (l, dados(l))];
  if (ordem == OrdemLojas.recomendadas) {
    final dia = diaDeLisboa(agora ?? DateTime.now());
    final ids = (roda?.toSet() ??
            {for (final p in pares) if (p.$2.parceiro) p.$2.id})
        .toList()
      ..sort();
    final n = ids.length;
    // Lugar na roda hoje: 0 = primeiro. Amanhã todos sobem um lugar e o
    // primeiro passa para o fim.
    final lugar = <String, int>{
      for (var i = 0; i < n; i++) ids[i]: ((i - dia) % n + n) % n,
    };
    final abertas = [for (final p in pares) if (p.$2.aberta) p];
    final fechadas = [for (final p in pares) if (!p.$2.aberta) p];
    return [
      ..._recomendadas(abertas, lugar, emPrimeiro),
      ..._recomendadas(fechadas, lugar, null),
    ];
  }
  pares.sort((a, b) => _comparar(a.$2, b.$2, ordem));
  return [for (final p in pares) p.$1];
}

List<T> _recomendadas<T>(
  List<(T, DadosOrdenacao)> grupo,
  Map<String, int> lugar,
  String? emPrimeiro,
) {
  // Parceiro fora da roda (não devia acontecer) vai para o fim dos parceiros.
  int lugarDe(DadosOrdenacao d) => lugar[d.id] ?? (1 << 30);
  final parceiros = [for (final p in grupo) if (p.$2.parceiro) p]
    ..sort((a, b) {
      final c = lugarDe(a.$2).compareTo(lugarDe(b.$2));
      return c != 0 ? c : a.$2.id.compareTo(b.$2.id);
    });
  final outros = [for (final p in grupo) if (!p.$2.parceiro) p]
    ..sort((a, b) => _comparar(a.$2, b.$2, OrdemLojas.maisPerto));

  final topo = <(T, DadosOrdenacao)>[];
  if (emPrimeiro != null) {
    final i = parceiros.indexWhere((p) => p.$2.id == emPrimeiro);
    if (i >= 0) topo.add(parceiros.removeAt(i));
  }
  return [for (final p in [...topo, ...parceiros, ...outros]) p.$1];
}

/// A ordem que vale agora: a escolha do cliente, senão a do painel admin,
/// senão "mais perto". "Mais pedidos" só vale quando o servidor deu a contagem
/// ([temPedidos]); sem ela cai para "mais perto".
///
/// [comRecomendadas] (só a lista de Restaurantes): sem escolha do cliente
/// abre em "Recomendadas" (passa à frente da ordem do painel). Nas outras
/// listas "Recomendadas" — guardada no aparelho ou posta no painel — vale
/// "mais perto".
OrdemLojas ordemEfetiva({
  required OrdemLojas? escolha,
  required OrdemLojas? padrao,
  required bool temPedidos,
  bool comRecomendadas = false,
}) {
  // "Recomendadas" escolhida nos Restaurantes fica guardada para todas as
  // listas; nas outras conta como "sem escolha" (vale a ordem do painel).
  final escolhaValida =
      escolha == OrdemLojas.recomendadas && !comRecomendadas ? null : escolha;
  final ordem = escolhaValida ??
      (comRecomendadas ? OrdemLojas.recomendadas : padrao) ??
      OrdemLojas.maisPerto;
  if (ordem == OrdemLojas.maisPedidos && !temPedidos) {
    return OrdemLojas.maisPerto;
  }
  if (ordem == OrdemLojas.recomendadas && !comRecomendadas) {
    return OrdemLojas.maisPerto;
  }
  return ordem;
}

/// As opções que a folha "Ordenar por" oferece. Sem a contagem do servidor
/// não se oferece "Mais pedidos" (seria uma opção que não muda nada).
/// "Recomendadas" só com [comRecomendadas] (lista de Restaurantes), à cabeça.
List<OrdemLojas> opcoesDeOrdem({
  required bool temPedidos,
  bool comRecomendadas = false,
}) =>
    [
      if (comRecomendadas) OrdemLojas.recomendadas,
      for (final o in OrdemLojas.values)
        if (o != OrdemLojas.recomendadas &&
            (temPedidos || o != OrdemLojas.maisPedidos))
          o,
    ];

int _comparar(DadosOrdenacao a, DadosOrdenacao b, OrdemLojas ordem) {
  if (a.aberta != b.aberta) return a.aberta ? -1 : 1;

  final int c;
  switch (ordem) {
    case OrdemLojas.maisPerto:
    // "Recomendadas" não passa por aqui (ver ordenarLojas); se passar, perto.
    case OrdemLojas.recomendadas:
      c = _compararValor(a.distanciaKm, b.distanciaKm);
    case OrdemLojas.maisRapido:
      c = _compararValor(a.minutos, b.minutos);
    case OrdemLojas.maisBarato:
      c = _compararValor(a.taxaEntrega, b.taxaEntrega);
    case OrdemLojas.melhorNota:
      c = _compararValor(a.nota, b.nota, maiorPrimeiro: true);
    case OrdemLojas.maisPedidos:
      c = _compararValor(a.posicaoPedidos, b.posicaoPedidos);
  }
  if (c != 0) return c;

  final porDistancia = _compararValor(a.distanciaKm, b.distanciaKm);
  if (porDistancia != 0) return porDistancia;
  final porNome = a.nome.toLowerCase().compareTo(b.nome.toLowerCase());
  if (porNome != 0) return porNome;
  return a.id.compareTo(b.id);
}

/// Compara dois valores: o menor à frente (ou o maior, com [maiorPrimeiro]) e
/// o que falta (null, NaN, infinito) sempre no fim.
int _compararValor(num? x, num? y, {bool maiorPrimeiro = false}) {
  final temX = x != null && x.isFinite;
  final temY = y != null && y.isFinite;
  if (!temX && !temY) return 0;
  if (!temX) return 1;
  if (!temY) return -1;
  return maiorPrimeiro ? y.compareTo(x) : x.compareTo(y);
}
