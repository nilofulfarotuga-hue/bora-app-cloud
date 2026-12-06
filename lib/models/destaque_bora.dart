// Destaque Bora — anúncios dos parceiros (nota-90 B18, 06/12/2026).
//
// O parceiro compra destaque no topo de uma categoria, na faixa da página
// inicial ou no topo da pesquisa, por 7, 14 ou 30 dias. O preço é por semana
// (platform_settings) e fica fixo quando o parceiro pede; o valor final é
// SEMPRE o que o servidor devolve (`destaque_pedir`). [valorEstimado] só serve
// para o ecrã mostrar a conta antes de pedir, com a mesma regra do servidor.
// O cliente vê sempre a etiqueta "Patrocinado".

/// Onde aparece o destaque. O [chave] é o valor gravado no servidor.
enum DestaqueLugar {
  categoria('categoria'),
  inicio('inicio'),
  pesquisa('pesquisa');

  const DestaqueLugar(this.chave);
  final String chave;

  static DestaqueLugar? deChave(String? v) {
    for (final l in values) {
      if (l.chave == v) return l;
    }
    return null;
  }
}

/// Estado do pedido de destaque (servidor: destaques_bora.estado).
enum DestaqueEstado {
  pendente('pendente'),
  aprovado('aprovado'),
  recusado('recusado'),
  cancelado('cancelado'),
  suspenso('suspenso');

  const DestaqueEstado(this.chave);
  final String chave;

  static DestaqueEstado deChave(String? v) {
    for (final e in values) {
      if (e.chave == v) return e;
    }
    return DestaqueEstado.pendente;
  }
}

/// As categorias onde se pode comprar o topo (as chaves de `categoriasDestino`
/// com lojas de entrega).
const List<String> kDestaqueCategorias = <String>[
  'restaurantes',
  'supermercados',
  'farmacia',
  'lojas',
];

/// Durações que se podem comprar.
const List<int> kDestaqueDias = <int>[7, 14, 30];

double _num(Object? v, [double recurso = 0]) {
  if (v is num) return v.toDouble();
  if (v is String) return double.tryParse(v) ?? recurso;
  return recurso;
}

int _int(Object? v, [int recurso = 0]) {
  if (v is num) return v.toInt();
  if (v is String) return int.tryParse(v) ?? recurso;
  return recurso;
}

DateTime? _data(Object? v) => v is String ? DateTime.tryParse(v) : null;

/// Preços e regras em vigor (RPC `destaque_precos`).
class DestaquePrecos {
  const DestaquePrecos({
    required this.ligado,
    required this.semanaCategoria,
    required this.semanaPesquisa,
    required this.semanaInicio,
    required this.maxPorLugar,
  });

  /// Os preços iniciais combinados com o Danilo (5 € / 5 € / 7 €, máximo 3).
  static const DestaquePrecos inicial = DestaquePrecos(
    ligado: false,
    semanaCategoria: 5,
    semanaPesquisa: 5,
    semanaInicio: 7,
    maxPorLugar: 3,
  );

  final bool ligado;
  final double semanaCategoria;
  final double semanaPesquisa;
  final double semanaInicio;
  final int maxPorLugar;

  factory DestaquePrecos.fromJson(Map<String, dynamic> j) => DestaquePrecos(
        ligado: j['ligado'] == true,
        semanaCategoria: _num(j['preco_semana_categoria'], 5),
        semanaPesquisa: _num(j['preco_semana_pesquisa'], 5),
        semanaInicio: _num(j['preco_semana_inicio'], 7),
        maxPorLugar: _int(j['max_por_lugar'], 3),
      );

  double porSemana(DestaqueLugar lugar) => switch (lugar) {
        DestaqueLugar.categoria => semanaCategoria,
        DestaqueLugar.pesquisa => semanaPesquisa,
        DestaqueLugar.inicio => semanaInicio,
      };

  /// A mesma conta do servidor: preço por semana × dias ÷ 7, a 2 casas.
  double valorEstimado(DestaqueLugar lugar, int dias) =>
      (porSemana(lugar) * dias / 7 * 100).roundToDouble() / 100;
}

/// Vistas, cliques e pedidos vindos do destaque.
class DestaqueMetricas {
  const DestaqueMetricas({this.vistas = 0, this.cliques = 0, this.pedidos = 0});

  final int vistas;
  final int cliques;
  final int pedidos;

  factory DestaqueMetricas.fromJson(Object? j) {
    if (j is! Map) return const DestaqueMetricas();
    return DestaqueMetricas(
      vistas: _int(j['vistas']),
      cliques: _int(j['cliques']),
      pedidos: _int(j['pedidos']),
    );
  }

  /// Cliques por cada 100 vistas (0 sem vistas).
  double get taxaClique => vistas == 0 ? 0 : cliques * 100 / vistas;
}

/// Um destaque pedido por uma loja (RPCs `destaque_meus` e `admin_destaques_lista`).
class DestaqueBora {
  const DestaqueBora({
    required this.id,
    required this.lugar,
    required this.dias,
    required this.inicio,
    required this.fim,
    required this.fotoUrl,
    required this.precoSemana,
    required this.valorTotal,
    required this.estado,
    this.categoria,
    this.titulo,
    this.motivo,
    this.restaurantId,
    this.loja,
    this.aCorrer = false,
    this.aCobrar,
    this.cobrado = 0,
    this.fotoDaLoja = true,
    this.metricas = const DestaqueMetricas(),
  });

  final String id;
  final DestaqueLugar lugar;
  final String? categoria;
  final int dias;
  final DateTime inicio;
  final DateTime fim;
  final String fotoUrl;
  final String? titulo;
  final double precoSemana;
  final double valorTotal;
  final DestaqueEstado estado;
  final String? motivo;
  final String? restaurantId;
  final String? loja;
  final bool aCorrer;
  final double? aCobrar;

  /// Tranches que já entraram num acerto pago/recebido (só no painel).
  final double cobrado;
  final bool fotoDaLoja;
  final DestaqueMetricas metricas;

  static DestaqueBora? fromJson(Map<String, dynamic> j) {
    final lugar = DestaqueLugar.deChave(j['lugar'] as String?);
    final inicio = _data(j['inicio']);
    final fim = _data(j['fim']);
    final id = j['id'] as String?;
    if (lugar == null || inicio == null || fim == null || id == null) return null;
    return DestaqueBora(
      id: id,
      lugar: lugar,
      categoria: j['categoria'] as String?,
      dias: _int(j['dias'], 7),
      inicio: inicio,
      fim: fim,
      fotoUrl: (j['foto_url'] as String?) ?? '',
      titulo: j['titulo'] as String?,
      precoSemana: _num(j['preco_semana']),
      valorTotal: _num(j['valor_total']),
      estado: DestaqueEstado.deChave(j['estado'] as String?),
      motivo: j['motivo'] as String?,
      restaurantId: j['restaurant_id'] as String?,
      loja: j['loja'] as String?,
      aCorrer: j['a_correr'] == true,
      aCobrar: j.containsKey('a_cobrar') ? _num(j['a_cobrar']) : null,
      cobrado: _num(j['cobrado']),
      fotoDaLoja: j['foto_da_loja'] != false,
      metricas: DestaqueMetricas.fromJson(j['metricas']),
    );
  }

  static List<DestaqueBora> lista(Object? v) {
    if (v is! List) return const [];
    final out = <DestaqueBora>[];
    for (final e in v) {
      if (e is! Map) continue;
      final d = fromJson(Map<String, dynamic>.from(e));
      if (d != null) out.add(d);
    }
    return out;
  }
}

/// Um destaque a correr, como o cliente o vê (RPC `destaques_ativos`).
class DestaqueAtivo {
  const DestaqueAtivo({
    required this.id,
    required this.restaurantId,
    required this.nome,
    required this.fotoUrl,
    this.titulo,
  });

  final String id;
  final String restaurantId;
  final String nome;
  final String fotoUrl;
  final String? titulo;

  static DestaqueAtivo? fromJson(Map<String, dynamic> j) {
    final id = j['id'] as String?;
    final loja = j['restaurant_id'] as String?;
    final foto = j['foto_url'] as String?;
    if (id == null || loja == null || foto == null || foto.isEmpty) return null;
    return DestaqueAtivo(
      id: id,
      restaurantId: loja,
      nome: (j['nome'] as String?) ?? '',
      fotoUrl: foto,
      titulo: j['titulo'] as String?,
    );
  }
}

/// As fotos reais que a loja já tem (as únicas que o servidor aceita).
List<String> fotosReaisDaLoja({
  String? photoUrl,
  String? coverUrl,
  String? heroImageUrl,
  List<String> galeria = const [],
}) {
  final out = <String>[];
  for (final u in [photoUrl, coverUrl, heroImageUrl, ...galeria]) {
    final t = u?.trim() ?? '';
    if (t.isNotEmpty && !out.contains(t)) out.add(t);
  }
  return out;
}
