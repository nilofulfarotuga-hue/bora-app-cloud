/// Modelos da secção "Descobrir" do cliente (nota-90-2026-12-05, bloco B9):
/// coleções de lojas que mudam sozinhas e listas prontas de mercado.
///
/// Só dados e funções puras: nada aqui vai à rede nem calcula preços.
library;

import 'partner_product.dart';
import 'restaurant_model.dart';

/// As seis coleções. A [chave] é a que o servidor devolve em
/// `descobrir_colecoes` e a que está na configuração do painel.
enum ColecaoDescobrir {
  aBombarHoje('a_bombar_hoje'),
  bemAvaliados('bem_avaliados'),
  osDaTerra('os_da_terra'),
  baratosEBons('baratos_e_bons'),
  novosNoBora('novos_no_bora'),
  paraOFrio('para_o_frio');

  const ColecaoDescobrir(this.chave);
  final String chave;

  static ColecaoDescobrir? daChave(Object? v) {
    final s = '${v ?? ''}'.trim();
    for (final c in values) {
      if (c.chave == s) return c;
    }
    return null;
  }
}

/// Uma coleção tal como o servidor a devolve: SÓ a ordem das lojas. Nunca
/// traz contagens de pedidos nem dados de clientes.
class ColecaoLojas {
  const ColecaoLojas({
    required this.colecao,
    required this.lojaIds,
    this.janelaHoras,
    this.ligada = true,
    this.visivel = true,
  });

  final ColecaoDescobrir colecao;

  /// Ids de loja pela ordem em que aparecem.
  final List<String> lojaIds;

  /// Só em "A bombar hoje": quantas horas para trás se contaram os pedidos
  /// (24 por omissão; alarga quando a Guarda teve poucos pedidos).
  final int? janelaHoras;

  /// Ligada no painel admin.
  final bool ligada;

  /// O servidor mostra-a ao cliente (ligada e com lojas que cheguem).
  final bool visivel;

  /// `null` quando a linha não é uma coleção que esta versão conhece.
  static ColecaoLojas? fromJson(Map<String, dynamic> m) {
    final c = ColecaoDescobrir.daChave(m['colecao']);
    if (c == null) return null;
    final ids = <String>[];
    final vistos = <String>{};
    if (m['lojas'] is List) {
      for (final e in m['lojas'] as List) {
        final id = '${e ?? ''}'.trim();
        if (id.isNotEmpty && vistos.add(id)) ids.add(id);
      }
    }
    final j = m['janela_horas'];
    return ColecaoLojas(
      colecao: c,
      lojaIds: List.unmodifiable(ids),
      janelaHoras: j is num ? j.toInt() : int.tryParse('${j ?? ''}'),
      ligada: m['ligada'] != false,
      visivel: m['visivel'] != false,
    );
  }
}

/// Uma coleção só aparece ao cliente com pelo menos este número de lojas.
const int kMinimoLojasColecao = 3;

/// As lojas de [c] que a app conhece ([conhecidas] = a lista que o cliente já
/// vê), pela ordem do servidor. Loja que a app não tem (escondida, suspensa
/// entretanto) fica de fora.
List<RestaurantModel> lojasDaColecao(
    ColecaoLojas c, Iterable<RestaurantModel> conhecidas) {
  final porId = {for (final l in conhecidas) l.id: l};
  return [
    for (final id in c.lojaIds)
      if (porId[id] != null) porId[id]!,
  ];
}

/// Uma coleção pronta a desenhar: a coleção e as lojas, já pela ordem.
typedef ColecaoComLojas = ({ColecaoLojas colecao, List<RestaurantModel> lojas});

/// As coleções que o cliente vê: visíveis no servidor e com pelo menos
/// [minimo] lojas que a app conhece. A ordem é a do servidor.
List<ColecaoComLojas> colecoesParaMostrar(
  Iterable<ColecaoLojas> colecoes,
  Iterable<RestaurantModel> conhecidas, {
  int minimo = kMinimoLojasColecao,
}) {
  final lista = conhecidas.toList();
  final out = <ColecaoComLojas>[];
  for (final c in colecoes) {
    if (!c.ligada || !c.visivel) continue;
    final lojas = lojasDaColecao(c, lista);
    if (lojas.length >= minimo) out.add((colecao: c, lojas: lojas));
  }
  return out;
}

/// Um pedido de produto de uma lista pronta ("Leite", procurar por "leite
/// meio gordo", 1 unidade).
class ItemListaPronta {
  const ItemListaPronta({
    required this.nome,
    required this.pesquisa,
    this.unidades = 1,
  });

  /// O que o cliente lê.
  final String nome;

  /// O texto procurado no catálogo do mercado.
  final String pesquisa;
  final int unidades;

  factory ItemListaPronta.fromJson(Map<String, dynamic> m) {
    final nome = '${m['nome'] ?? ''}'.trim();
    final pesquisa = '${m['pesquisa'] ?? ''}'.trim();
    final u = m['unidades'];
    return ItemListaPronta(
      nome: nome,
      pesquisa: pesquisa.isEmpty ? nome : pesquisa,
      unidades:
          (u is num ? u.toInt() : int.tryParse('${u ?? ''}') ?? 1).clamp(1, 20),
    );
  }

  Map<String, dynamic> toJson() =>
      {'nome': nome, 'pesquisa': pesquisa, 'unidades': unidades};
}

/// Uma lista pronta de mercado (linha de `listas_prontas`).
class ListaPronta {
  const ListaPronta({
    required this.slug,
    required this.titulo,
    required this.itens,
    this.id,
    this.descricao = '',
    this.icone = 'cesto',
    this.ordem = 0,
    this.ativa = true,
  });

  /// `null` numa lista nova, ainda por gravar (painel admin).
  final String? id;
  final String slug;
  final String titulo;
  final String descricao;

  /// 'cafe' | 'cesto' | 'panela' | 'brasa' (o desenho ao lado do título).
  final String icone;
  final List<ItemListaPronta> itens;
  final int ordem;
  final bool ativa;

  /// `null` quando falta o essencial (slug, título ou itens).
  static ListaPronta? fromJson(Map<String, dynamic> m) {
    final slug = '${m['slug'] ?? ''}'.trim();
    final titulo = '${m['titulo'] ?? ''}'.trim();
    if (slug.isEmpty || titulo.isEmpty) return null;
    final itens = (m['itens'] is List)
        ? (m['itens'] as List)
            .whereType<Map>()
            .map((e) => ItemListaPronta.fromJson(e.cast<String, dynamic>()))
            .where((e) => e.nome.isNotEmpty)
            .toList()
        : const <ItemListaPronta>[];
    final ordem = m['ordem'];
    final id = '${m['id'] ?? ''}'.trim();
    final icone = '${m['icone'] ?? ''}'.trim();
    return ListaPronta(
      id: id.isEmpty ? null : id,
      slug: slug,
      titulo: titulo,
      descricao: '${m['descricao'] ?? ''}'.trim(),
      icone: icone.isEmpty ? 'cesto' : icone,
      itens: List.unmodifiable(itens),
      ordem: ordem is num ? ordem.toInt() : int.tryParse('${ordem ?? ''}') ?? 0,
      ativa: m['ativa'] != false,
    );
  }
}

/// Um pedido de produto já resolvido no catálogo de um mercado: as opções
/// (marcas) que há, a melhor primeiro. Vazio = o mercado não tem.
class LinhaListaResolvida {
  const LinhaListaResolvida({
    required this.nome,
    required this.unidades,
    required this.opcoes,
  });

  final String nome;
  final int unidades;
  final List<PartnerProduct> opcoes;
}

/// O que `descobrir_lista_do_mercado` devolve, já com os produtos no formato
/// do catálogo.
class ListaResolvida {
  const ListaResolvida({this.linhas = const [], this.erro});

  final List<LinhaListaResolvida> linhas;

  /// `null` se correu bem; senão o motivo do servidor
  /// ('sem_sessao' | 'desligado' | 'lista_desconhecida' | 'mercado_indisponivel').
  final String? erro;

  bool get temProdutos => linhas.any((l) => l.opcoes.isNotEmpty);

  /// [produto] transforma a linha do servidor num produto pelo MESMO caminho
  /// do catálogo da loja (`RestaurantStore.produtoDeLinha`).
  static ListaResolvida fromJson(
    Map<String, dynamic> m,
    PartnerProduct? Function(Map<String, dynamic> linha) produto,
  ) {
    if (m['ok'] != true) {
      return ListaResolvida(erro: '${m['erro'] ?? 'resposta_invalida'}');
    }
    final linhas = <LinhaListaResolvida>[];
    if (m['itens'] is List) {
      for (final e in (m['itens'] as List).whereType<Map>()) {
        final item = e.cast<String, dynamic>();
        final nome = '${item['nome'] ?? ''}'.trim();
        if (nome.isEmpty) continue;
        final u = item['unidades'];
        final opcoes = <PartnerProduct>[];
        final vistos = <String>{};
        if (item['opcoes'] is List) {
          for (final o in (item['opcoes'] as List).whereType<Map>()) {
            final p = produto(o.cast<String, dynamic>());
            if (p != null && p.id.isNotEmpty && vistos.add(p.id)) opcoes.add(p);
          }
        }
        linhas.add(LinhaListaResolvida(
          nome: nome,
          unidades: (u is num ? u.toInt() : int.tryParse('${u ?? ''}') ?? 1)
              .clamp(1, 20),
          opcoes: List.unmodifiable(opcoes),
        ));
      }
    }
    return ListaResolvida(linhas: List.unmodifiable(linhas));
  }
}

/// O produto escolhido para uma linha da lista e quantas unidades leva.
class EscolhaLista {
  const EscolhaLista({required this.produto, required this.unidades});
  final PartnerProduct produto;
  final int unidades;
}
