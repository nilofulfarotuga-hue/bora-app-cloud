import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/etiquetas_dieta.dart';
import '../models/order_model.dart';
import '../models/partner_product.dart';
import '../models/product_variant.dart';
import '../models/restaurant_model.dart';
import '../models/secao_loja.dart';
import '../utils/hora_lisboa.dart';
import '../utils/image_proxy.dart';
import '../services/foreground_service.dart';
import '../services/loja_colunas.dart';
import '../services/opcoes_obrigatorias.dart';
import '../services/prato_do_dia.dart';

class RestaurantStore extends ChangeNotifier {
  final supabase = Supabase.instance.client;

  // Single source of truth — populated only from Supabase.
  final List<RestaurantModel> _restaurants = [];

  RealtimeChannel? _restaurantsChannel;
  RealtimeChannel? _productsChannel;

  RestaurantStore() {
    _uidDoCatalogo = supabase.auth.currentUser?.id;
    _init();
    // Reload restaurants whenever a Supabase auth session becomes active.
    // This handles the case where _init() runs before the anonymous session
    // is established (RLS requires auth.uid() IS NOT NULL for SELECT).
    supabase.auth.onAuthStateChange.listen((data) {
      // baresi 03/12: as lojas escondidas (so_lista_permissao) só chegam a
      // quem está na lista. O catálogo carregado como visitante não as tinha
      // e, ao entrar, a loja abria com "Menu indisponível" até se atualizar a
      // página. Ao entrar, ao sair ou ao trocar de conta recarrega-se tudo.
      final uid = data.session?.user.id;
      if (sessaoMudouDePessoa(_uidDoCatalogo, uid)) {
        _uidDoCatalogo = uid;
        _recargaPorSessao?.cancel();
        _recargaPorSessao = Timer(
            const Duration(milliseconds: 300), recarregarParaNovaSessao);
        return;
      }
      if (data.event == AuthChangeEvent.signedIn ||
          data.event == AuthChangeEvent.tokenRefreshed) {
        if (_restaurants.isEmpty) {
          // B5 (2026-06-12): o load de produtos agora depende da lista de
          // restaurantes (filtra parceiros+restaurantes) — recarregar em
          // cadeia quando a 1ª tentativa correu sem sessão.
          loadRestaurantsFromSupabase().then((_) {
            if (_productsByRestaurant.isEmpty) {
              loadProductsFromSupabase();
            }
          });
        }
      }
    });
  }

  /// Pessoa da sessão para quem o catálogo foi carregado (null = sem sessão).
  String? _uidDoCatalogo;
  Timer? _recargaPorSessao;

  /// true quando a sessão passou a ser de OUTRA pessoa (entrar, sair, trocar
  /// de conta). Renovar o token da mesma pessoa não conta.
  @visibleForTesting
  static bool sessaoMudouDePessoa(String? antes, String? agora) =>
      antes != agora;

  /// Recarrega lojas e produtos para a sessão atual. Uma carga que ainda
  /// estivesse a correr foi pedida com a sessão antiga: espera-se que acabe e
  /// carrega-se de novo (senão a carga partilhada devolvia o catálogo velho).
  Future<void> recarregarParaNovaSessao() async {
    await _restaurantsEmVoo;
    await _produtosEmVoo;
    await loadRestaurantsFromSupabase();
    await loadProductsFromSupabase();
  }

  /// Sequences restaurant load first, then product load, to satisfy the FK
  /// constraint when seeding both tables on first run.
  /// Scraping runs in the background after the core load completes.
  Future<void> _init() async {
    await loadRestaurantsFromSupabase();
    await loadProductsFromSupabase();
    await loadVariantsFromSupabase();
  }

  final Map<String, List<PartnerProduct>> _productsByRestaurant = {};

  /// product_ids that have at least one required option group. The listing
  /// "+" opens the detail screen for these (to choose options) instead of
  /// adding directly. Loaded lightweight (ids only) in loadProductsFromSupabase.
  final Set<String> _requiredOptionProductIds = <String>{};

  /// product_ids com QUALQUER grupo de opções (obrigatório ou opcional).
  /// Regra de 04/12/2026: o "+" nunca salta opções — estes abrem a ficha.
  final Set<String> _comOpcoesProductIds = <String>{};

  /// Resumo curto das opções obrigatórias por produto ("Pequena · Média ·
  /// Grande"), mostrado no cartão do menu. Troca-se junto com
  /// _requiredOptionProductIds (missão tamanhos-menu, 04/12/2026).
  final Map<String, String> _resumoOpcoesPorProduto = <String, String>{};
  final Map<String, List<ProductVariant>> _variantsByProduct = {};

  final Map<String, Map<String, OrderModel>> _ordersByRestaurant = {};
  final Map<String, int> _orderStatusCache = {};

  // ─── Getters ──────────────────────────────────────────────────────────────

  List<RestaurantModel> get restaurants => List.unmodifiable(_restaurants);

  /// `products.category` (prateleira) de um produto já carregado, por id.
  /// Usado no checkout de Festas para saber se o carrinho leva item de
  /// encomenda ("Para festa (encomenda)") — carrinho misto agenda tudo.
  String? productCategoryById(String productId) {
    for (final products in _productsByRestaurant.values) {
      for (final product in products) {
        if (product.id == productId) return product.category;
      }
    }
    return null;
  }

  /// Produto já carregado, por id (null se não estiver na memória).
  PartnerProduct? produtoPorId(String productId) {
    for (final products in _productsByRestaurant.values) {
      for (final product in products) {
        if (product.id == productId) return product;
      }
    }
    return null;
  }

  /// Resumo das opções obrigatórias do produto ("Pequena · Média · Grande")
  /// para o cartão do menu; '' quando não há resumo.
  String resumoOpcoes(String productId) =>
      _resumoOpcoesPorProduto[productId] ?? '';

  /// O produto tem algum grupo de opções (obrigatório ou opcional): o "+"
  /// abre a ficha em vez de juntar ao carrinho (regra de 04/12/2026, para
  /// todas as lojas, como na Glovo/Uber Eats).
  bool temOpcoes(String productId) =>
      // Adendo 2 (13/12/2026): a camisola do Guarda FC abre sempre a ficha
      // (kit, tamanho, nome e número), mesmo antes de as opções chegarem.
      productId.startsWith('gfc-camisola-') ||
      _requiredOptionProductIds.contains(productId) ||
      _comOpcoesProductIds.contains(productId);

  /// Junta os nomes das opções num resumo curto: só as disponíveis, pela
  /// ordem (sort_order), sem o que está entre parênteses nem o que vem depois
  /// de '+', sem repetidos. Menos de 2 nomes dá ''.
  /// Ex.: 'Pequena (12 peças)', 'Média (18 peças)', 'Média (18 peças) +
  /// Pepsi grátis', 'Grande (44 peças)' → 'Pequena · Média · Grande'.
  @visibleForTesting
  static String resumoDeOpcoes(List<dynamic> itens) {
    final disponiveis = itens
        .whereType<Map>()
        .where((i) => i['is_available'] != false)
        .toList()
      ..sort((a, b) => ((a['sort_order'] as num?) ?? 0)
          .compareTo((b['sort_order'] as num?) ?? 0));
    final nomes = <String>[];
    final vistos = <String>{};
    for (final item in disponiveis) {
      var nome = (item['name'] ?? '').toString();
      final mais = nome.indexOf('+');
      if (mais >= 0) nome = nome.substring(0, mais);
      nome = nome.replaceAll(RegExp(r'\([^)]*\)'), '');
      nome = nome.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (nome.isEmpty) continue;
      if (vistos.add(nome.toLowerCase())) nomes.add(nome);
    }
    return nomes.length < 2 ? '' : nomes.join(' · ');
  }

  /// Com [onlyAvailable] (o menu do cliente) também saem os pratos que não
  /// são do dia de hoje em Lisboa (`products.dias_semana`, prato do dia,
  /// 21/12/2026): o prato do dia muda sozinho. [dia] (1..7) só para testes.
  List<PartnerProduct> partnerProductsForRestaurant(
    String restaurantId, {
    bool onlyAvailable = false,
    int? dia,
  }) {
    final products = List<PartnerProduct>.of(
      _productsByRestaurant[restaurantId] ?? const <PartnerProduct>[],
    );
    if (!onlyAvailable) {
      return List.unmodifiable(products);
    }
    final hoje = dia ?? paredeLisboa(DateTime.now()).weekday;
    return List.unmodifiable(
      products.where(
        (product) => product.isAvailable && product.disponivelNoDia(hoje),
      ),
    );
  }

  /// Para testes: põe produtos na memória de uma loja sem ir ao Supabase.
  @visibleForTesting
  void definirProdutosParaTeste(
    String restaurantId,
    List<PartnerProduct> produtos,
  ) {
    _productsByRestaurant[restaurantId] = List.of(produtos);
  }

  // ─── Catálogo de mercados/lojas: full-load on-demand (B5 + hotfix 2026-06-12)
  // Arranque NÃO carrega os ~45k produtos (só parceiros + restaurantes). Ao
  // ABRIR um mercado/loja/farmácia carrega-se a loja INTEIRA on-demand
  // (1000/página) para `_productsByRestaurant` — assim os carrosséis por
  // categoria, a tab Categorias e o filtro por categoria voltam a ver TODAS as
  // categorias (modelo em-memória que sempre funcionou). Memória limitada: só
  // 1 mercado fica carregado de cada vez (eviction dos outros). Pesquisa
  // continua na DB (RPC search_products).
  //
  // Regressão corrigida: o B5 v1 paginava por 30 e os ecrãs agrupavam
  // categorias em memória sobre esse conjunto parcial → só aparecia 1
  // categoria e a tela de categoria ficava em branco (build 288). O full-load
  // ao abrir resolve sem perder o ganho de arranque.

  static const int _storePageSize = 1000; // Supabase: máx 1000 rows/query.
  final Map<String, bool> _storeLoading = {};
  final Map<String, bool> _storeFullyLoaded = {};

  /// Bloco 3c: última linha recebida de cada loja a meio do carregamento
  /// (`sort_order` e `id`), para pedir a página seguinte por cursor.
  final Map<String, ({int? sortOrder, String id})> _storeCursor = {};

  /// Filtro `or` do PostgREST para "as linhas que vêm DEPOIS de
  /// ([sortOrder], [id])" na ordem `sort_order` crescente (vazios no fim),
  /// depois `id` crescente: maior `sort_order`, ou o mesmo com `id` maior, ou
  /// sem `sort_order` (esses vêm todos depois dos que têm). Conferido em
  /// produção a 14/11 com o Continente: depois da linha 1000 ficam 18 808 e a
  /// primeira é a 1001. Quando a última linha já não tem `sort_order` o
  /// filtro é outro (só `id` maior entre os vazios) e não passa por aqui.
  @visibleForTesting
  static String filtroDepoisDoCursor(int sortOrder, String id) {
    final idSeguro = id.replaceAll(r'\', r'\\').replaceAll('"', r'\"');
    return 'sort_order.gt.$sortOrder,'
        'and(sort_order.eq.$sortOrder,id.gt."$idSeguro"),'
        'sort_order.is.null';
  }

  bool storeProductsLoading(String restaurantId) =>
      _storeLoading[restaurantId] ?? false;

  bool storeFullyLoaded(String restaurantId) =>
      _storeFullyLoaded[restaurantId] ?? false;

  int storeLoadedCount(String restaurantId) =>
      _productsByRestaurant[restaurantId]?.length ?? 0;

  /// Carrega TODOS os produtos disponíveis de uma loja de mercado on-demand.
  /// Idempotente (flag _storeFullyLoaded). notifyListeners por página → os
  /// carrosséis preenchem progressivamente. Limita memória: ao abrir um
  /// mercado descarrega os outros mercados (parceiros/restaurantes do arranque
  /// NUNCA entram em _storeFullyLoaded → ficam sempre intactos).
  Future<void> loadFullStoreProducts(String restaurantId) async {
    if (restaurantId.isEmpty) return;
    if (_storeFullyLoaded[restaurantId] == true) return;
    if (_storeLoading[restaurantId] == true) return;

    // Eviction de outros mercados já carregados (mantém 1 loja de cada vez).
    _libertarOutrasLojas(restaurantId);

    _storeLoading[restaurantId] = true;
    notifyListeners();
    try {
      final list = _productsByRestaurant.putIfAbsent(
          restaurantId, () => <PartnerProduct>[]);
      final seen = <String>{for (final e in list) e.id};
      // fechar-app-15-11 (Bloco 3c): páginas por CURSOR, não por offset. Com
      // offset o Continente (19 808 produtos) fazia o servidor ordenar a loja
      // inteira 20 vezes e a última página saltava 19 000 linhas; a 14/11 isso
      // acabou em erro 500 (statement timeout). Agora cada página pede "o que
      // vem depois da última linha que recebi", na mesma ordem de sempre.
      // O cursor fica guardado por loja: se a rede cair a meio, a próxima
      // tentativa continua de onde ficou (antes recomeçava por contagem, que
      // falha quando há linhas repetidas ou ignoradas).
      // Lista vazia = começa-se do princípio (alguém limpou os produtos desta
      // loja entretanto; continuar a meio deixava a primeira parte de fora).
      if (list.isEmpty) _storeCursor.remove(restaurantId);
      var cursor = _storeCursor[restaurantId];
      var tentativas = 0;
      while (true) {
        final List<dynamic> page;
        try {
          page = await _lerProdutos((projecao) {
            var consulta = supabase
                .from('products')
                .select('$projecao,sort_order')
                .eq('restaurant_id', restaurantId)
                .eq('is_available', true);
            final c = cursor;
            if (c != null) {
              consulta = c.sortOrder == null
                  ? consulta.isFilter('sort_order', null).gt('id', c.id)
                  : consulta.or(filtroDepoisDoCursor(c.sortOrder!, c.id));
            }
            return consulta
                .order('sort_order', ascending: true, nullsFirst: false)
                .order('id', ascending: true)
                .limit(_storePageSize);
          });
          tentativas = 0;
        } catch (e) {
          // Uma página que falha (rede, servidor ocupado) tenta-se mais uma
          // vez antes de desistir; o que já chegou fica no ecrã.
          if (++tentativas > 1) rethrow;
          await Future<void>.delayed(const Duration(seconds: 1));
          continue;
        }
        for (final record in page) {
          final product = _productFromRow(record as Map<String, dynamic>);
          if (product == null) continue;
          if (!seen.add(product.id)) continue; // dedupe O(1)
          list.add(product);
        }
        if (page.isNotEmpty) {
          final ultima = page.last as Map<String, dynamic>;
          cursor = (
            sortOrder: (ultima['sort_order'] as num?)?.toInt(),
            id: ultima['id'].toString(),
          );
          _storeCursor[restaurantId] = cursor;
        }
        notifyListeners(); // carrosséis preenchem à medida que chegam páginas
        if (page.length < _storePageSize) break;
      }
      _storeFullyLoaded[restaurantId] = true;
      _storeCursor.remove(restaurantId);
    } catch (e) {
      debugPrint(
          'RestaurantStore: loadFullStoreProducts($restaurantId) error => $e');
    } finally {
      _storeLoading[restaurantId] = false;
      notifyListeners();
    }
  }

  // ─── Lojas grandes por partes (03/12/2026, app-leve-sem-fechar, Bloco 3) ──
  // O full-load acima puxava os 19 997 produtos do Continente para a memória
  // (20 páginas, 20 reconstruções do ecrã) e num Android de 3 GB o sistema
  // matava a app. Agora, como a Glovo: ao abrir vêm as secções e os primeiros
  // 12 de cada (`loja_secoes`, 1 pedido); cada secção carrega mais ao rolar
  // (`loja_secao_pagina`). Quem decide é o servidor: loja parceira, loja
  // pequena ou interruptor `loja_por_partes_ativa` desligado → `por_partes`
  // false e segue o full-load de sempre. Erro no pedido → repete com espera
  // crescente (1 s, 2 s, 4 s) e depois mostra erro com "Tentar de novo";
  // nunca descarrega a loja inteira como recurso.
  //
  // `_productsByRestaurant[loja]` passa a ter só o que já desceu (primeiras
  // páginas + promoções + mais vendidos), para o carrinho, o "junta mais" e
  // o `productCategoryById` continuarem a funcionar como antes.

  final Map<String, List<SecaoLoja>> _secoesPorLoja = {};
  final Map<String, List<PartnerProduct>> _promocoesPorLoja = {};
  final Map<String, List<PartnerProduct>> _popularesPorLoja = {};

  /// Quantos ecrãs têm cada loja aberta (loja + categoria por cima = 2).
  final Map<String, int> _lojasAbertas = {};

  bool lojaPorPartes(String restaurantId) =>
      _secoesPorLoja.containsKey(restaurantId);

  /// Secções pela ordem da loja (`sort_order` do 1.º produto de cada uma).
  List<SecaoLoja> secoesDaLoja(String restaurantId) =>
      List.unmodifiable(_secoesPorLoja[restaurantId] ?? const <SecaoLoja>[]);

  SecaoLoja? secaoDaLoja(String restaurantId, String categoria) {
    final chave = categoria.toLowerCase();
    for (final s in _secoesPorLoja[restaurantId] ?? const <SecaoLoja>[]) {
      if (s.chave == chave) return s;
    }
    return null;
  }

  List<PartnerProduct> promocoesDaLoja(String restaurantId) =>
      List.unmodifiable(_promocoesPorLoja[restaurantId] ?? const []);

  List<PartnerProduct> popularesDaLoja(String restaurantId) =>
      List.unmodifiable(_popularesPorLoja[restaurantId] ?? const []);

  /// Chamar no `initState` de cada ecrã de loja (e [sairDaLoja] no
  /// `dispose`). Carrega a loja por partes ou inteira, conforme o servidor,
  /// e liga o realtime dos produtos só desta loja (Bloco 5).
  Future<void> abrirLoja(String restaurantId) async {
    if (restaurantId.isEmpty) return;
    _lojasAbertas[restaurantId] = (_lojasAbertas[restaurantId] ?? 0) + 1;
    _atualizarRealtimeProdutos();
    if (lojaPorPartes(restaurantId)) return;
    if (_storeFullyLoaded[restaurantId] == true) return;
    if (_storeLoading[restaurantId] == true) return;
    if (restaurantById(restaurantId)?.isPartner == true) {
      return loadFullStoreProducts(restaurantId);
    }

    await _carregarSecoes(restaurantId);
  }

  /// Lojas cujo `loja_secoes` falhou todas as tentativas: o ecrã mostra
  /// "Tentar de novo" em vez de a app descarregar a loja inteira (07/12/2026,
  /// o servidor afundou quando 23 mil produtos desciam como plano B).
  final Set<String> _lojaComErro = {};

  bool lojaComErro(String restaurantId) => _lojaComErro.contains(restaurantId);

  /// Esperas entre tentativas do `loja_secoes` (1 pedido + 3 repetições).
  @visibleForTesting
  List<Duration> esperasLojaSecoes = const [
    Duration(seconds: 1),
    Duration(seconds: 2),
    Duration(seconds: 4),
  ];

  /// Só para testes: substitui o pedido `loja_secoes`.
  @visibleForTesting
  Future<dynamic> Function(String restaurantId)? pedidoLojaSecoesParaTeste;

  Future<dynamic> _pedirLojaSecoes(String restaurantId) =>
      pedidoLojaSecoesParaTeste?.call(restaurantId) ??
      supabase.rpc('loja_secoes', params: {'p_restaurant_id': restaurantId});

  /// Botão "Tentar de novo" do ecrã da loja.
  Future<void> tentarLojaDeNovo(String restaurantId) async {
    if (restaurantId.isEmpty || _storeLoading[restaurantId] == true) return;
    _lojaComErro.remove(restaurantId);
    await _carregarSecoes(restaurantId);
  }

  Future<void> _carregarSecoes(String restaurantId) async {
    _lojaComErro.remove(restaurantId);
    _storeLoading[restaurantId] = true;
    notifyListeners();
    Map<String, dynamic>? res;
    Object? erro;
    for (var i = 0; i <= esperasLojaSecoes.length; i++) {
      try {
        final raw = await _pedirLojaSecoes(restaurantId);
        if (raw is Map) {
          res = Map<String, dynamic>.from(raw);
          erro = null;
          break;
        }
        erro = 'resposta sem mapa';
      } catch (e) {
        erro = e;
        debugPrint('RestaurantStore: loja_secoes($restaurantId) => $e');
      }
      if (i < esperasLojaSecoes.length) {
        await Future<void>.delayed(esperasLojaSecoes[i]);
      }
    }
    _storeLoading[restaurantId] = false;
    if (res == null) {
      // NUNCA descarregar a loja inteira como recurso: mostra erro.
      _lojaComErro.add(restaurantId);
      debugPrint('RestaurantStore: loja_secoes($restaurantId) esgotou tentativas => $erro');
      notifyListeners();
      return;
    }
    if (res['por_partes'] != true) {
      // O servidor disse que a loja é pequena: full-load de sempre.
      return loadFullStoreProducts(restaurantId);
    }

    _libertarOutrasLojas(restaurantId);
    final porPagina = (res['por_secao'] as num?)?.toInt() ?? 12;
    final secoes = <SecaoLoja>[];
    for (final s in (res['secoes'] as List? ?? const [])) {
      final m = Map<String, dynamic>.from(s as Map);
      final foto = (m['foto'] as String?) ?? '';
      final secao = SecaoLoja(
        chave: (m['chave'] ?? '').toString(),
        total: (m['total'] as num?)?.toInt() ?? 0,
        foto: foto.isEmpty ? null : imagemParaMostrar(foto),
        subcategorias: [
          for (final c in (m['subcategorias'] as List? ?? const []))
            c.toString(),
        ],
        porPagina: porPagina,
      );
      secao.juntar(_itensDeLinhas(m['produtos']), ultimaPagina: false);
      secoes.add(secao);
    }
    _secoesPorLoja[restaurantId] = secoes;
    _promocoesPorLoja[restaurantId] = [
      for (final i in _itensDeLinhas(res['promocoes'])) i.produto,
    ];
    _popularesPorLoja[restaurantId] = [
      for (final i in _itensDeLinhas(res['populares'])) i.produto,
    ];
    _reconstruirListaDaLoja(restaurantId);
    notifyListeners();
  }

  /// Só o realtime (Bloco 5): para ecrãs que já têm os produtos desde o
  /// arranque (menus dos restaurantes) e não precisam de os carregar.
  /// Fecha-se com [sairDaLoja], como o [abrirLoja].
  void seguirLoja(String restaurantId) {
    if (restaurantId.isEmpty) return;
    _lojasAbertas[restaurantId] = (_lojasAbertas[restaurantId] ?? 0) + 1;
    _atualizarRealtimeProdutos();
  }

  /// Página seguinte de uma secção (ao rolar). Não faz nada se já está a
  /// carregar ou se a secção acabou.
  Future<void> carregarMaisDaSecao(String restaurantId, String categoria,
      {int limite = 60}) async {
    final secao = secaoDaLoja(restaurantId, categoria);
    if (secao == null || secao.carregando || secao.esgotada) return;
    secao.carregando = true;
    notifyListeners();
    try {
      final c = secao.cursor;
      final raw = await supabase.rpc('loja_secao_pagina', params: {
        'p_restaurant_id': restaurantId,
        'p_chave': secao.chave,
        'p_depois_sort': c?.sortOrder,
        'p_depois_id': c?.id,
        'p_limite': limite,
      });
      final linhas = raw is List ? raw : const [];
      secao.juntar(_itensDeLinhas(linhas),
          ultimaPagina: linhas.length < limite);
      // A loja pode ter sido trocada entretanto: só mexe na lista se ainda
      // é esta secção que está em memória.
      if (identical(secaoDaLoja(restaurantId, categoria), secao)) {
        _reconstruirListaDaLoja(restaurantId);
      }
    } catch (e) {
      debugPrint('RestaurantStore: loja_secao_pagina($restaurantId) => $e');
    } finally {
      secao.carregando = false;
      notifyListeners();
    }
  }

  /// Chamar no `dispose` do ecrã que chamou [abrirLoja]. Quando o último ecrã
  /// da loja fecha, as páginas extra saem da memória (fica a 1.ª de cada
  /// secção, que o carrinho e o "junta mais" usam) e o realtime desliga.
  void sairDaLoja(String restaurantId) {
    final n = (_lojasAbertas[restaurantId] ?? 0) - 1;
    if (n > 0) {
      _lojasAbertas[restaurantId] = n;
      return;
    }
    _lojasAbertas.remove(restaurantId);
    _atualizarRealtimeProdutos();
    final secoes = _secoesPorLoja[restaurantId];
    if (secoes == null) return;
    for (final s in secoes) {
      s.voltarAPrimeiraPagina();
    }
    _reconstruirListaDaLoja(restaurantId);
    // Sem notifyListeners: quem mostrava esta loja já saiu do ecrã.
  }

  /// Mantém só [manter] entre as lojas grandes em memória (full-load ou por
  /// partes). Parceiros e restaurantes do arranque nunca entram aqui.
  void _libertarOutrasLojas(String manter) {
    for (final otherId in {..._storeFullyLoaded.keys, ..._secoesPorLoja.keys}) {
      if (otherId == manter) continue;
      _productsByRestaurant.remove(otherId);
      _storeFullyLoaded.remove(otherId);
      _secoesPorLoja.remove(otherId);
      _promocoesPorLoja.remove(otherId);
      _popularesPorLoja.remove(otherId);
    }
  }

  /// O realtime mudou um produto: as secções e os carrosséis mostram a
  /// versão nova (têm a sua própria lista).
  void _trocarNasSecoes(String restaurantId, PartnerProduct novo) {
    for (final s in _secoesPorLoja[restaurantId] ?? const <SecaoLoja>[]) {
      s.substituir(novo);
    }
    for (final l in [
      _promocoesPorLoja[restaurantId],
      _popularesPorLoja[restaurantId],
    ]) {
      if (l == null) continue;
      final i = l.indexWhere((p) => p.id == novo.id);
      if (i != -1) l[i] = novo;
    }
  }

  void _reconstruirListaDaLoja(String restaurantId) {
    final vistos = <String>{};
    final lista = <PartnerProduct>[];
    void juntar(Iterable<PartnerProduct> ps) {
      for (final p in ps) {
        if (vistos.add(p.id)) lista.add(p);
      }
    }

    for (final s in _secoesPorLoja[restaurantId] ?? const <SecaoLoja>[]) {
      juntar(s.produtos);
    }
    juntar(_promocoesPorLoja[restaurantId] ?? const []);
    juntar(_popularesPorLoja[restaurantId] ?? const []);
    _productsByRestaurant[restaurantId] = lista;
  }

  List<({PartnerProduct produto, int? sortOrder})> _itensDeLinhas(
      Object? linhas) {
    final out = <({PartnerProduct produto, int? sortOrder})>[];
    for (final l in (linhas is List ? linhas : const [])) {
      final m = Map<String, dynamic>.from(l as Map);
      final p = _productFromRow(m);
      if (p == null) continue;
      out.add((produto: p, sortOrder: (m['sort_order'] as num?)?.toInt()));
    }
    return out;
  }

  // 2026-05-14 perf: projecção explícita evita transferir colunas grandes
  // não usadas (search_normalized, taxonomy_*, needs_review, ...).
  // fecho-tudo-2026-12-07 C2: sem `partner_shelf_price` nem
  // `shelf_price_per_kg` (o que a loja recebe). O cliente nunca os usou e o
  // servidor fecha-os ao público; o dono e o admin recebem-nos por
  // [carregarPrecosBalcao].
  static const String _productProjection =
      'id,restaurant_id,name,description,price,price_low,'
      'photo_url,is_available,category,category_root,is_popular,is_on_sale,'
      'discount_price,allergens,sold_by_weight,diet_tags,'
      'variable_weight,dias_semana';

  /// Depósito Volta (09/11/2026): `products.deposit_units` só existe depois
  /// da migração do servidor, e pedir uma coluna que não existe faz o
  /// PostgREST recusar a consulta INTEIRA — o catálogo ficava vazio. Por isso
  /// pede-se com a coluna e, se o servidor responder que ela não existe,
  /// repete-se sem ela e não se volta a pedir nesta sessão (o produto fica
  /// com `depositUnits` 0; o servidor é que cobra na mesma).
  static bool _pedirDepositoVolta = true;

  Future<T> _lerProdutos<T>(
      Future<T> Function(String projecao) consulta) async {
    if (!_pedirDepositoVolta) return consulta(_productProjection);
    try {
      return await consulta('$_productProjection,deposit_units');
    } catch (e) {
      if (!faltaColunaDeposito(e)) rethrow;
      _pedirDepositoVolta = false;
      return consulta(_productProjection);
    }
  }

  // ─── Loja escondida aberta pela demonstração (14/12/2026) ───────────────
  // O arranque lê lojas e produtos ANTES de o link ligar a chave
  // (`VitrineDemo.ligar`): a loja escondida (so_lista_permissao) nunca entrava
  // na lista — o ecrã da loja ficava com a roda a girar para sempre e o
  // carrinho sem os produtos (aviso de alergénios nas camisolas). O link
  // junta-a aqui, já lida com a chave, e ela fica até a app fechar (a lista
  // de lojas e a de produtos, quando recomeçam, voltam a juntá-la).
  final Map<String, RestaurantModel> _lojasDaDemo = {};

  void juntarLojaDaDemo(RestaurantModel loja) {
    if (loja.id.isEmpty) return;
    _lojasDaDemo[loja.id] = loja;
    _juntarLojasDaDemo();
    notifyListeners();
  }

  void _juntarLojasDaDemo() {
    for (final loja in _lojasDaDemo.values) {
      if (!_restaurants.any((r) => r.id == loja.id)) _restaurants.add(loja);
    }
  }

  // ─── Produtos do carrinho que ainda não estão na loja (14/12/2026) ──────
  // O aviso de alergénios do carrinho só decide depois de saber o que é cada
  // artigo (categoria e alergénios). Os que faltam pedem-se um a um, uma vez.
  final Set<String> _produtosPedidos = {};
  int _produtosRespondidos = 0;

  /// Muda sempre que chega a resposta de um produto pedido pelo carrinho.
  int get produtosRespondidos => _produtosRespondidos;

  /// Ainda à espera de saber o que é este artigo (nem na loja, nem pedido e
  /// respondido)?
  bool produtoPorDecidir(String restaurantId, String productId) {
    final lista = _productsByRestaurant[restaurantId];
    if (lista != null && lista.any((p) => p.id == productId)) return false;
    return !_produtosPedidos.contains(productId) ||
        _produtosEmPedido.contains(productId);
  }

  final Set<String> _produtosEmPedido = {};

  /// Pede ao servidor os artigos do carrinho que ainda não estão na loja e
  /// junta-os à lista dela. Cada um só se pede uma vez.
  Future<void> garantirProdutosDoCarrinho(
      String restaurantId, Iterable<String> productIds) async {
    if (restaurantId.isEmpty) return;
    final faltam = [
      for (final id in productIds.toSet())
        if (!_produtosPedidos.contains(id) &&
            !(_productsByRestaurant[restaurantId]?.any((p) => p.id == id) ??
                false))
          id,
    ];
    if (faltam.isEmpty) return;
    _produtosPedidos.addAll(faltam);
    _produtosEmPedido.addAll(faltam);
    await Future.wait(faltam.map((id) async {
      final p = await (buscarProdutoParaTeste?.call(id) ?? fetchProductById(id));
      _produtosEmPedido.remove(id);
      if (p != null && p.restaurantId == restaurantId) {
        final lista = _productsByRestaurant.putIfAbsent(
            restaurantId, () => <PartnerProduct>[]);
        if (!lista.any((x) => x.id == p.id)) lista.add(p);
      }
      _produtosRespondidos++;
      notifyListeners();
    }));
  }

  /// Só para testes: faz de servidor no [garantirProdutosDoCarrinho].
  @visibleForTesting
  Future<PartnerProduct?> Function(String productId)? buscarProdutoParaTeste;

  /// Um produto pelo id, com a mesma projecção e o mesmo parse do catálogo.
  /// Usado pelas faixas da home e pela pesquisa global (05/10) para abrir a
  /// loja já com o produto aberto. Null se não existir ou falhar a rede.
  Future<PartnerProduct?> fetchProductById(String productId) async {
    if (productId.isEmpty) return null;
    try {
      final row = await _lerProdutos((projecao) => supabase
          .from('products')
          .select(projecao)
          .eq('id', productId)
          .maybeSingle());
      if (row == null) return null;
      return _productFromRow(row);
    } catch (e) {
      debugPrint('RestaurantStore: fetchProductById($productId) error => $e');
      return null;
    }
  }

  /// nota-90 B9 (05/12/2026): o mesmo parse do catálogo, para as listas
  /// prontas de mercado (`descobrir_lista_do_mercado` devolve os produtos no
  /// formato de `loja_produto_json`). Null para linhas sem restaurant_id.
  PartnerProduct? produtoDeLinha(Map<String, dynamic> linha) =>
      _productFromRow(linha);

  /// B5 (2026-06-12): parse partilhado row→PartnerProduct (arranque +
  /// páginas lazy). Devolve null para rows sem restaurant_id.
  PartnerProduct? _productFromRow(Map<String, dynamic> data) {
    final restaurantId = (data['restaurant_id'] ?? '').toString();
    if (restaurantId.isEmpty) return null;

    final productId = (data['id'] ?? '').toString();
    // DB schema uses price_low/price_mid/price_premium; no single 'price'
    // or 'is_available' column. Use price_low as the displayed price.
    final price = double.tryParse(
          data['price_low']?.toString() ?? '',
        ) ??
        double.tryParse(data['price']?.toString() ?? '') ??
        0.0;
    final discountPrice = data['discount_price'] != null
        ? double.tryParse(data['discount_price'].toString())
        : null;
    // B6 (2026-06-12): alergénios UE 1169/2011 (text[] → List<String>).
    final allergens = (data['allergens'] as List?)
            ?.map((e) => e.toString())
            .toList() ??
        const <String>[];
    // Prato do dia (21/12/2026): o carrinho também precisa de saber os dias.
    // Só quando a linha traz a coluna: uma consulta sem ela (pesquisa, RPC)
    // não pode apagar os dias que já se sabiam.
    final dias = data.containsKey('dias_semana')
        ? diasDaLinha(data)
        : PratoDoDia.diasDe(productId);
    if (data.containsKey('dias_semana')) PratoDoDia.lembrar(productId, dias);
    return PartnerProduct(
      id: productId,
      restaurantId: restaurantId,
      name: data['name'] ?? '',
      description: (data['description'] ?? '').toString(),
      price: price,
      partnerShelfPrice: _balcaoDaLinha(data),
      photoUrl: imagemParaMostrar(data['photo_url'] as String?),
      isAvailable: (data['is_available'] as bool?) ?? true,
      category: (data['category'] ?? '').toString(),
      categoryRoot: (data['category_root'] ?? '').toString(),
      isPopular: (data['is_popular'] as bool?) ?? false,
      isOnSale: (data['is_on_sale'] as bool?) ?? false,
      discountPrice: discountPrice,
      source: ProductSource.api,
      // 04/12/2026: true com QUALQUER grupo de opções — o "+" abre a ficha.
      hasRequiredOptions: temOpcoes(productId),
      allergens: allergens,
      soldByWeight: (data['sold_by_weight'] as bool?) ?? false,
      shelfPricePerKg: _porKgDaLinha(data),
      // Missão maiores-18: tolerante a null (coluna pode não existir ainda).
      ageRestricted: (data['age_restricted'] as bool?) ?? false,
      dietTags: etiquetasDeLinha(data['diet_tags']),
      // 31/10/2026: produto ao quilo de mercado não-parceiro (preço aproximado).
      variableWeight: pesoVariavelDaLinha(data),
      depositUnits: unidadesDepositoDaLinha(data),
      diasSemana: dias,
    );
  }

  /// numeric → double, null quando a coluna vem vazia.
  static double? _numFromRow(Map<String, dynamic> data, String key) {
    final raw = data[key];
    if (raw == null) return null;
    return double.tryParse(raw.toString());
  }

  /// `products.partner_shelf_price` (numeric → double), null quando o produto
  /// ainda não tem balcão gravado. Partilhado pelo arranque e pelo realtime
  /// para o parceiro nunca ver o campo "Preço que recebes" vazio por engano.
  static double? _shelfPriceFromRow(Map<String, dynamic> data) {
    final raw = data['partner_shelf_price'];
    if (raw == null) return null;
    return double.tryParse(raw.toString());
  }

  // ─── Preços de balcão (fecho-tudo-2026-12-07, BLOCO C2) ──────────────────
  // `partner_shelf_price` e `shelf_price_per_kg` deixam de vir no catálogo
  // público. O parceiro (dono) e o admin recebem-nos por RPC guardada
  // (`lojas_precos_balcao`), guardados aqui por id de produto — assim uma
  // recarga do catálogo ou o tempo real não os apagam.
  final Map<String, PrecosBalcao> _precosBalcao = {};

  double? _balcaoDaLinha(Map<String, dynamic> data) {
    if (data['partner_shelf_price'] != null) return _shelfPriceFromRow(data);
    return _precosBalcao[(data['id'] ?? '').toString()]?.balcao;
  }

  double? _porKgDaLinha(Map<String, dynamic> data) {
    final daLinha = _numFromRow(data, 'shelf_price_per_kg');
    if (daLinha != null) return daLinha;
    return _precosBalcao[(data['id'] ?? '').toString()]?.porKg;
  }

  /// Lê os preços de balcão da loja do parceiro e põe-nos nos produtos já
  /// carregados. Só o dono e o admin recebem linhas; para os outros não muda
  /// nada. Chamado ao abrir o painel da loja ([verLojaDoParceiro]).
  Future<void> carregarPrecosBalcao(String restaurantId) async {
    if (restaurantId.isEmpty) return;
    final precos = await LojaColunas.precosBalcao(supabase, restaurantId);
    if (precos.isEmpty) return;
    aplicarPrecosBalcao(restaurantId, precos);
  }

  @visibleForTesting
  void aplicarPrecosBalcao(String restaurantId, Map<String, PrecosBalcao> precos) {
    _precosBalcao.addAll(precos);
    final list = _productsByRestaurant[restaurantId];
    if (list == null || list.isEmpty) return;
    var mudou = false;
    for (var i = 0; i < list.length; i++) {
      final p = precos[list[i].id];
      if (p == null) continue;
      list[i] = list[i].copyWith(
        partnerShelfPrice: p.balcao ?? list[i].partnerShelfPrice,
        shelfPricePerKg: p.porKg ?? list[i].shelfPricePerKg,
      );
      mudou = true;
    }
    if (mudou) notifyListeners();
  }

  List<ProductVariant> variantsForProduct(String productId) =>
      List.unmodifiable(
          _variantsByProduct[productId] ?? const <ProductVariant>[]);

  List<OrderModel> ordersForRestaurant(String restaurantId) {
    final orders = _ordersByRestaurant[restaurantId]?.values ??
        const Iterable<OrderModel>.empty();
    return orders
        .where(
          (order) =>
              (order.status == OrderStatus.created &&
                  order.lojaPodeVer) || // 18/12: por pagar não aparece à loja
              order.status == OrderStatus.preparing ||
              order.status == OrderStatus.callingDriver,
        )
        .toList(growable: false)
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  RestaurantModel? restaurantByName(String? vendorName) {
    if (vendorName == null) return null;
    final normalized = vendorName.toLowerCase();
    try {
      return restaurants.firstWhere(
        (restaurant) =>
            restaurant.isPartner && restaurant.name.toLowerCase() == normalized,
      );
    } catch (_) {
      return null;
    }
  }

  RestaurantModel? restaurantById(String? id) {
    if (id == null || id.isEmpty) return null;
    try {
      return restaurants.firstWhere((restaurant) => restaurant.id == id);
    } catch (_) {
      return null;
    }
  }

  /// A loja deste parceiro, pelo DONO. É esta a pergunta certa: "existe uma
  /// loja cujo dono é o utilizador autenticado?".
  ///
  /// Usar isto antes de [restaurantByEmail] — o email da loja é um campo de
  /// contacto que pode estar vazio, e não uma chave de ligação.
  RestaurantModel? restaurantByOwner(String? userId) {
    if (userId == null || userId.isEmpty) return null;
    for (final r in restaurants) {
      if (r.ownerId != null && r.ownerId == userId) return r;
    }
    return null;
  }

  /// Recurso para lojas antigas sem dono gravado. Não usar sozinho.
  ///
  /// fecho-tudo-2026-12-07 C1: o email da loja deixa de vir na lista pública
  /// (fica vazio). A loja sem dono com o email desta conta vem do servidor
  /// (`parceiro_loja_pelo_email`, ver [_procurarLojaPeloEmail]). Email vazio
  /// nunca encontra loja (antes apanhava a primeira loja sem email).
  RestaurantModel? restaurantByEmail(String? email) {
    final normalized = (email ?? '').trim().toLowerCase();
    if (normalized.isEmpty) return null;
    for (final restaurant in restaurants) {
      if (restaurant.email.isNotEmpty &&
          restaurant.email.toLowerCase() == normalized) {
        return restaurant;
      }
    }
    final id = _lojaPeloEmailId;
    final daSessao =
        (supabase.auth.currentUser?.email ?? '').trim().toLowerCase();
    if (id != null && daSessao == normalized) return restaurantById(id);
    return null;
  }

  bool hasPartnerWithEmail(String email) {
    final normalized = email.trim().toLowerCase();
    if (normalized.isEmpty) return false;
    return restaurants
        .any((restaurant) => restaurant.email.toLowerCase() == normalized);
  }

  /// Loja antiga sem dono gravado com o email da conta com sessão (só contas
  /// de parceiro). Ver [restaurantByEmail].
  String? _lojaPeloEmailId;

  Future<void> _procurarLojaPeloEmail() async {
    final user = supabase.auth.currentUser;
    if (user == null) {
      _lojaPeloEmailId = null;
      return;
    }
    if (restaurantByOwner(user.id) != null) return;
    if ((user.userMetadata?['role'] ?? '').toString() != 'partner') return;
    final id = await LojaColunas.lojaPeloMeuEmail(supabase);
    if (id != _lojaPeloEmailId) {
      _lojaPeloEmailId = id;
      notifyListeners();
    }
  }

  /// Checks for a restaurant owned by [userId] regardless of approval_status
  /// (pending/rejected included) — deliberately NOT merged into `_restaurants`
  /// (that list stays approved-only for client browsing). Used by
  /// PartnerEntryScreen to recognise an in-review signup after logout/login
  /// instead of restarting the wizard from zero.
  Future<String?> ownRestaurantApprovalStatus(String userId) async {
    try {
      // .limit(1) em vez de .maybeSingle(): se existirem linhas duplicadas
      // para o mesmo user_id (candidaturas antigas submetidas antes da
      // Edge Function register-partner passar a ser idempotente),
      // .maybeSingle() lança PGRST116 ("multiple rows") e o catch abaixo
      // devolvia null — reabrindo o wizard do zero em vez de reconhecer a
      // candidatura já em curso.
      final records = await supabase
          .from('restaurants')
          .select('approval_status')
          .eq('user_id', userId)
          .order('submitted_at', ascending: false)
          .limit(1);
      final record = (records as List).isEmpty ? null : records.first;
      return record?['approval_status'] as String?;
    } catch (e) {
      debugPrint('RestaurantStore: ownRestaurantApprovalStatus error => $e');
      // app-15-11: um erro de rede NÃO é "sem loja" — antes devolvia null e o
      // parceiro aprovado ia parar ao assistente de criar loja. Quem chama
      // mostra "Tentar de novo".
      rethrow;
    }
  }

  // ─── Load from Supabase ───────────────────────────────────────────────────

  /// Estado da lista pública de lojas (04/10/2026) — para os ecrãs do
  /// cliente distinguirem "a carregar" e "falhou" de "não há lojas".
  bool _restaurantsLoading = false;
  bool _restaurantsLoadFailed = false;
  bool _restaurantsLoadedOnce = false;
  bool get restaurantsLoading => _restaurantsLoading;
  bool get restaurantsLoadFailed => _restaurantsLoadFailed;
  bool get restaurantsLoadedOnce => _restaurantsLoadedOnce;

  // 27/10 (painel da Boom! dizia "112 Total" com 56 produtos): o ouvinte de
  // sessão do construtor e o _init() chamavam estas cargas ao mesmo tempo.
  // Chamadas em paralelo passam a partilhar a mesma carga em voo.
  Future<void>? _restaurantsEmVoo;
  Future<void>? _produtosEmVoo;

  Future<void> loadRestaurantsFromSupabase() =>
      _restaurantsEmVoo ??= _carregarRestaurantes()
          .whenComplete(() => _restaurantsEmVoo = null);

  Future<void> _carregarRestaurantes() async {
    _restaurantsLoading = true;
    _restaurantsLoadFailed = false;
    notifyListeners();
    try {
      // BUG 4 follow-up: hide admin-suspended partners from public reads.
      // Admin can still see suspended ones via admin_partners_screen which
      // queries `restaurants` directly without this filter.
      // fecho-tudo-2026-12-07 C1: colunas escritas, nunca select() — o
      // servidor fecha as colunas privadas (NIF, IBAN, telefone, email…) e
      // um select() inteiro passaria a falhar. Ver LojaColunas.
      final colunas = LojaColunas.doModeloAgora(supabase);
      List<dynamic> response = await supabase
          .from('restaurants')
          .select(colunas)
          .eq('is_active_admin', true)
          .eq('approval_status', 'approved');

      // Seed defaults only when the DB table is empty (first run).
      if (response.isEmpty) {
        await _seedDefaultRestaurants();
        response = await supabase
            .from('restaurants')
            .select(colunas)
            .eq('is_active_admin', true)
            .eq('approval_status', 'approved');
      }

      _restaurants.clear();
      for (final record in response) {
        _restaurants.add(_restaurantFromRecord(record as Map<String, dynamic>));
      }
      _juntarLojasDaDemo();

      _restaurantsLoadedOnce = true;
      _restaurantsLoading = false;
      notifyListeners();
      debugPrint(
          'RestaurantStore: loaded ${_restaurants.length} restaurants from DB');
    } catch (e) {
      debugPrint('RestaurantStore: loadRestaurantsFromSupabase error => $e');
      _restaurantsLoading = false;
      _restaurantsLoadFailed = true;
      notifyListeners();
    }

    _subscribeRestaurantsRealtime();
    // Fire-and-forget: card badges can appear later without blocking.
    unawaited(_loadAverageRatings());
    unawaited(_procurarLojaPeloEmail());
  }

  // ─── Average ratings cache (for restaurant cards) ───────────────────────
  final Map<String, double> _avgRatings = {};

  /// Returns the average rating (1.0–5.0) for a restaurant, or null if none.
  double? avgRatingFor(String restaurantId) => _avgRatings[restaurantId];

  Future<void> _loadAverageRatings() async {
    try {
      final rows = await supabase
          .from('ratings')
          .select('subject_id, rating')
          .eq('subject_type', 'restaurant');

      final buckets = <String, List<int>>{};
      for (final row in (rows as List)) {
        final id = (row['subject_id'] as String?)?.trim();
        final r = (row['rating'] as num?)?.toInt();
        if (id == null || id.isEmpty || r == null) continue;
        buckets.putIfAbsent(id, () => <int>[]).add(r);
      }

      _avgRatings.clear();
      buckets.forEach((id, list) {
        if (list.isEmpty) return;
        final avg = list.reduce((a, b) => a + b) / list.length;
        _avgRatings[id] = avg;
      });

      if (_avgRatings.isNotEmpty) notifyListeners();
      debugPrint(
          'RestaurantStore: loaded ratings for ${_avgRatings.length} restaurants');
    } catch (e) {
      debugPrint('RestaurantStore: _loadAverageRatings error => $e');
    }
  }

  /// Inserts default restaurants into Supabase.
  /// Called only when the restaurants table is empty (first run).
  /// No-op until seed data is provided — insert directly via Supabase dashboard.
  Future<void> _seedDefaultRestaurants() async {
    debugPrint('RestaurantStore: no seed data configured, skipping seed');
  }

  Future<void> loadProductsFromSupabase() =>
      _produtosEmVoo ??= _carregarProdutos()
          .whenComplete(() => _produtosEmVoo = null);

  Future<void> _carregarProdutos() async {
    try {
      // Supabase returns max 1000 rows per query.
      // Paginate until all products are fetched.
      const int pageSize = 1000;
      int offset = 0;
      final List<dynamic> allRecords = [];

      // B5 (2026-06-12): o arranque deixou de puxar os ~45k produtos dos
      // mercados (45 requests + tudo em RAM). Aqui carregam-se APENAS os
      // catálogos pequenos que os ecrãs precisam completos em memória:
      // parceiros (gestão + menus) e restaurantes não-parceiros (menus
      // fast-food). Mercados/lojas/farmácia não-parceiros carregam a loja
      // inteira on-demand ao abrir (loadFullStoreProducts).
      final includeIds = _restaurants
          .where((r) =>
              r.isPartner || r.belongsTo(BusinessCategory.restaurant))
          .map((r) => r.id)
          .toList();
      if (includeIds.isEmpty) {
        debugPrint(
            'RestaurantStore: sem restaurantes carregados — produtos adiados');
        _atualizarRealtimeProdutos();
        return;
      }

      while (true) {
        final List<dynamic> page = await _lerProdutos((projecao) => supabase
            .from('products')
            .select(projecao)
            .inFilter('restaurant_id', includeIds)
            // Ordem de exibição: mercados usam sort_order (sequência da fonte,
            // ex. Glovo); parceiros têm sort_order NULL -> caem no desempate por
            // id (determinístico, paginação estável). 2026-06-06.
            .order('sort_order', ascending: true, nullsFirst: false)
            .order('id', ascending: true)
            .range(offset, offset + pageSize - 1));
        allRecords.addAll(page);
        if (page.length < pageSize) break;
        offset += pageSize;
      }

      // Which products have a required option group (is_required + min>=1).
      // Lightweight: fetch only the product_ids (paginated). The option items
      // themselves stay lazy-loaded by ProductDetailScreen. Drives the "+"
      // button: required-option products open detail instead of adding direct.
      // 27/10: tudo se monta em coleções locais e só se troca no fim, sem
      // awaits pelo meio (antes limpava-se aqui e outra carga enchia depois).
      final obrigatorios = <String>{};
      // 04/12/2026 (missão tamanhos-menu): os nomes das opções vêm na mesma
      // leitura, para o cartão do menu mostrar "Pequena · Média · Grande".
      // Por produto fica o grupo obrigatório de menor sort_order.
      final itensPorProduto = <String, List<dynamic>>{};
      final ordemGrupoPorProduto = <String, int>{};
      try {
        int reqOffset = 0;
        while (true) {
          final List<dynamic> reqPage = await supabase
              .from('product_option_groups')
              .select(
                  'product_id,sort_order,product_option_items(name,is_available,sort_order)')
              .eq('is_required', true)
              .gte('min_choices', 1)
              .order('id', ascending: true)
              .range(reqOffset, reqOffset + pageSize - 1);
          for (final r in reqPage) {
            final linha = r as Map;
            final pid = (linha['product_id'] ?? '').toString();
            if (pid.isEmpty) continue;
            obrigatorios.add(pid);
            final ordem = (linha['sort_order'] as num?)?.toInt() ?? 0;
            final anterior = ordemGrupoPorProduto[pid];
            if (anterior == null || ordem < anterior) {
              ordemGrupoPorProduto[pid] = ordem;
              itensPorProduto[pid] =
                  (linha['product_option_items'] as List?) ?? const [];
            }
          }
          if (reqPage.length < pageSize) break;
          reqOffset += pageSize;
        }
      } catch (e) {
        debugPrint('RestaurantStore: required-options flag load error => $e');
      }

      // 04/12/2026 (acrescento do Danilo, caso Goola Açaí): QUALQUER grupo de
      // opções (obrigatório ou opcional: extras, molhos, bebida) faz o "+"
      // abrir a ficha, como na Glovo/Uber Eats. Só os ids (leve).
      final comOpcoes = <String>{};
      try {
        int grpOffset = 0;
        while (true) {
          final List<dynamic> grpPage = await supabase
              .from('product_option_groups')
              .select('product_id')
              .order('id', ascending: true)
              .range(grpOffset, grpOffset + pageSize - 1);
          for (final r in grpPage) {
            final pid = ((r as Map)['product_id'] ?? '').toString();
            if (pid.isNotEmpty) comOpcoes.add(pid);
          }
          if (grpPage.length < pageSize) break;
          grpOffset += pageSize;
        }
      } catch (e) {
        debugPrint('RestaurantStore: option-groups flag load error => $e');
      }

      // 03/12/2026 (caso Jyosmi, pedido bfefe16b de 28/11): o
      // _productFromRow lê o hasRequiredOptions DESTE conjunto, por isso ele
      // tem de estar trocado ANTES de se montarem os produtos. Antes trocava-se
      // no fim: na primeira carga o conjunto estava vazio, todos os pratos
      // vinham sem opção obrigatória e o "+" do menu juntava a "Caixa de
      // Sushi" ao carrinho sem abrir a escolha do tamanho. Continua sem awaits
      // entre a troca e o fim (regra de 27/10).
      final resumos = <String, String>{};
      itensPorProduto.forEach((pid, itens) {
        final resumo = resumoDeOpcoes(itens);
        if (resumo.isNotEmpty) resumos[pid] = resumo;
      });
      _requiredOptionProductIds
        ..clear()
        ..addAll(obrigatorios);
      // 20/12/2026: o carrinho recusa linhas destes produtos sem escolhas.
      OpcoesObrigatorias.registar(obrigatorios);
      _comOpcoesProductIds
        ..clear()
        ..addAll(comOpcoes)
        ..addAll(obrigatorios);
      _resumoOpcoesPorProduto
        ..clear()
        ..addAll(resumos);

      final porLoja = <String, List<PartnerProduct>>{};
      final vistos = <String>{};
      for (final record in allRecords) {
        final product = _productFromRow(record as Map<String, dynamic>);
        if (product == null || !vistos.add(product.id)) continue;
        porLoja
            .putIfAbsent(product.restaurantId, () => <PartnerProduct>[])
            .add(product);
      }

      _productsByRestaurant
        ..clear()
        ..addAll(porLoja);
      _storeFullyLoaded.clear();
      // As lojas por partes também recomeçam (a lista delas acabou de sair).
      _secoesPorLoja.clear();
      _promocoesPorLoja.clear();
      _popularesPorLoja.clear();
      _storeLoading.clear();
      _lojaComErro.clear();
      // [15/11/2026, revisão] As listas recomeçam do princípio, por isso o
      // ponto onde cada mercado grande ia também: com o ponto antigo, uma
      // nova tentativa retomava mais à frente e saltava produtos.
      _storeCursor.clear();
      notifyListeners();
      // 14/12/2026: a lista acabou de recomeçar sem os produtos das lojas da
      // demonstração que já estavam abertas; voltam a carregar (com a chave).
      for (final id in _lojasDaDemo.keys) {
        unawaited(loadFullStoreProducts(id));
      }
      debugPrint(
          'RestaurantStore: loaded products for ${_productsByRestaurant.length} restaurants');
    } catch (e) {
      debugPrint('RestaurantStore: loadProductsFromSupabase error => $e');
    }

    _atualizarRealtimeProdutos();
  }

  Future<void> loadVariantsFromSupabase() async {
    try {
      final List<dynamic> response =
          await supabase.from('product_variants').select();
      _variantsByProduct.clear();
      for (final record in response) {
        final data = record as Map<String, dynamic>;
        final variant = ProductVariant.fromSupabase(data);
        if (variant.productId.isEmpty) continue;
        _variantsByProduct
            .putIfAbsent(variant.productId, () => <ProductVariant>[])
            .add(variant);
      }
      notifyListeners();
      debugPrint(
          'RestaurantStore: loaded variants for ${_variantsByProduct.length} products');
    } catch (e) {
      debugPrint('RestaurantStore: loadVariantsFromSupabase error => $e');
    }
  }

  // ─── Realtime subscriptions ───────────────────────────────────────────────

  void _subscribeRestaurantsRealtime() {
    if (_restaurantsChannel != null) return;

    _restaurantsChannel = supabase.channel('restaurants_channel')
      ..onPostgresChanges(
        event: PostgresChangeEvent.insert,
        schema: 'public',
        table: 'restaurants',
        callback: (payload) {
          final data = payload.newRecord;
          if (data.isEmpty) return;
          final restaurant = _restaurantFromRecord(data);
          final exists = _restaurants.any((r) => r.id == restaurant.id);
          if (!exists) {
            _restaurants.add(restaurant);
            notifyListeners();
          }
        },
      )
      ..onPostgresChanges(
        event: PostgresChangeEvent.update,
        schema: 'public',
        table: 'restaurants',
        callback: (payload) {
          final data = payload.newRecord;
          if (data.isEmpty) return;
          final updated = _restaurantFromRecord(data);
          final index = _restaurants.indexWhere((r) => r.id == updated.id);
          if (index != -1) {
            _restaurants[index] = updated;
            notifyListeners();
          }
        },
      )
      ..subscribe((status, [error]) {
        debugPrint(
            'RestaurantStore restaurants Realtime: $status${error != null ? ' | $error' : ''}');
      });
  }

  // ─── Realtime dos produtos só das lojas abertas (03/12/2026, Bloco 5) ─────
  // Antes TODOS os telemóveis ouviam a tabela products inteira (63 346
  // produtos): cada robô de preços ou importação chegava a todos e
  // reconstruía o ecrã, a gastar bateria e dados. Agora o canal só existe
  // com uma loja aberta ([abrirLoja]) ou a loja do parceiro selecionada
  // ([verLojaDoParceiro]) e filtra por `restaurant_id`. Fora disso a lista
  // relê-se ao entrar na loja.

  /// Lojas do parceiro com o painel aberto (o parceiro vê as mudanças ao vivo).
  final Set<String> _lojasDoParceiro = {};
  String _chaveRealtimeProdutos = '';

  void verLojaDoParceiro(String? restaurantId) {
    _lojasDoParceiro
      ..clear()
      ..addAll([if (restaurantId != null && restaurantId.isNotEmpty) restaurantId]);
    _atualizarRealtimeProdutos();
    // fecho-tudo C2: o preço de balcão já não vem no catálogo público.
    if (restaurantId != null && restaurantId.isNotEmpty) {
      unawaited(carregarPrecosBalcao(restaurantId));
    }
  }

  /// Só para testes: as lojas que o realtime dos produtos está a ouvir.
  @visibleForTesting
  List<String> get lojasNoRealtime => lojasParaRealtime(
      {for (final e in _lojasAbertas.entries) if (e.value > 0) e.key},
      _lojasDoParceiro);

  @visibleForTesting
  static List<String> lojasParaRealtime(
          Set<String> abertas, Set<String> doParceiro) =>
      ({...abertas, ...doParceiro}.where((id) => id.isNotEmpty).toList()
        ..sort());

  void _atualizarRealtimeProdutos() {
    final ids = lojasNoRealtime;
    final chave = ids.join('|');
    if (chave == _chaveRealtimeProdutos) return;
    _chaveRealtimeProdutos = chave;
    final antigo = _productsChannel;
    _productsChannel = null;
    if (antigo != null) unawaited(supabase.removeChannel(antigo));
    if (ids.isEmpty) return;
    _subscribeProductsRealtime(ids);
  }

  void _subscribeProductsRealtime(List<String> lojas) {
    final filtro = PostgresChangeFilter(
      type: PostgresChangeFilterType.inFilter,
      column: 'restaurant_id',
      value: lojas,
    );
    _productsChannel = supabase.channel('products_lojas_${lojas.join('_').hashCode}')
      ..onPostgresChanges(
        event: PostgresChangeEvent.insert,
        schema: 'public',
        table: 'products',
        filter: filtro,
        callback: (payload) {
          final data = payload.newRecord;
          if (data.isEmpty) return;
          final restaurantId = (data['restaurant_id'] ?? '').toString();
          if (restaurantId.isEmpty) return;
          final productId = (data['id'] ?? '').toString();
          final product = PartnerProduct(
            id: productId,
            restaurantId: restaurantId,
            name: data['name'] ?? '',
            description: (data['description'] ?? '').toString(),
            price: (data['price'] as num? ?? 0).toDouble(),
            partnerShelfPrice: _balcaoDaLinha(data),
            photoUrl: imagemParaMostrar(data['photo_url'] as String?),
            isAvailable: data['is_available'] ?? true,
            category: (data['category'] ?? '').toString(),
            categoryRoot: (data['category_root'] ?? '').toString(),
            isPopular: (data['is_popular'] as bool?) ?? false,
            isOnSale: (data['is_on_sale'] as bool?) ?? false,
            discountPrice: data['discount_price'] != null
                ? double.tryParse(data['discount_price'].toString())
                : null,
            source: ProductSource.api,
            // Um produto ao peso nasce já com o grupo obrigatório das porções
            // (set_product_weight_pricing) — o "+" tem de abrir o detalhe.
            hasRequiredOptions: ((data['sold_by_weight'] as bool?) ?? false) ||
                temOpcoes(productId),
            soldByWeight: (data['sold_by_weight'] as bool?) ?? false,
            shelfPricePerKg: _porKgDaLinha(data),
            ageRestricted: (data['age_restricted'] as bool?) ?? false,
            dietTags: etiquetasDeLinha(data['diet_tags']),
            variableWeight: pesoVariavelDaLinha(data),
            depositUnits: unidadesDepositoDaLinha(data),
            diasSemana: diasDaLinha(data),
          );
          PratoDoDia.lembrar(productId, product.diasSemana);
          final list = _productsByRestaurant.putIfAbsent(
              restaurantId, () => <PartnerProduct>[]);
          final exists = list.any((p) => p.id == product.id);
          if (!exists) {
            list.add(product);
            notifyListeners();
          }
        },
      )
      ..onPostgresChanges(
        event: PostgresChangeEvent.update,
        schema: 'public',
        table: 'products',
        filter: filtro,
        callback: (payload) {
          final data = payload.newRecord;
          if (data.isEmpty) return;
          final restaurantId = (data['restaurant_id'] ?? '').toString();
          if (restaurantId.isEmpty) return;
          final productId = (data['id'] ?? '').toString();
          final list = _productsByRestaurant[restaurantId];
          if (list == null) return;
          final index = list.indexWhere((p) => p.id == productId);
          if (index == -1) return;
          list[index] = PartnerProduct(
            id: productId,
            restaurantId: restaurantId,
            name: data['name'] ?? '',
            description: data['description'] ?? '',
            price: (data['price'] as num? ?? 0).toDouble(),
            // fecho-tudo C2: com as colunas fechadas o tempo real já não as
            // traz — fica o valor que já se sabia.
            partnerShelfPrice: data.containsKey('partner_shelf_price')
                ? _shelfPriceFromRow(data)
                : (_precosBalcao[productId]?.balcao ??
                    list[index].partnerShelfPrice),
            photoUrl: imagemParaMostrar(data['photo_url'] as String?),
            isAvailable: data['is_available'] ?? true,
            category: (data['category'] ?? list[index].category).toString(),
            categoryRoot:
                (data['category_root'] ?? list[index].categoryRoot).toString(),
            source: list[index].source, // preserve original source on update
            hasRequiredOptions: list[index].hasRequiredOptions ||
                ((data['sold_by_weight'] as bool?) ?? false) ||
                temOpcoes(productId),
            allergens: list[index].allergens,
            soldByWeight: (data['sold_by_weight'] as bool?) ??
                list[index].soldByWeight,
            shelfPricePerKg: _numFromRow(data, 'shelf_price_per_kg') ??
                list[index].shelfPricePerKg,
            ageRestricted: (data['age_restricted'] as bool?) ??
                list[index].ageRestricted,
            dietTags: data.containsKey('diet_tags')
                ? etiquetasDeLinha(data['diet_tags'])
                : list[index].dietTags,
            variableWeight: data.containsKey('variable_weight')
                ? pesoVariavelDaLinha(data)
                : list[index].variableWeight,
            depositUnits: data.containsKey('deposit_units')
                ? unidadesDepositoDaLinha(data)
                : list[index].depositUnits,
            diasSemana: data.containsKey('dias_semana')
                ? diasDaLinha(data)
                : list[index].diasSemana,
          );
          PratoDoDia.lembrar(productId, list[index].diasSemana);
          _trocarNasSecoes(restaurantId, list[index]);
          notifyListeners();
        },
      )
      ..onPostgresChanges(
        event: PostgresChangeEvent.delete,
        schema: 'public',
        table: 'products',
        callback: (payload) {
          final old = payload.oldRecord;
          if (old.isEmpty) return;
          final productId = (old['id'] ?? '').toString();
          final restaurantId = (old['restaurant_id'] ?? '').toString();
          final list = _productsByRestaurant[restaurantId];
          if (list == null) return;
          final before = list.length;
          list.removeWhere((p) => p.id == productId);
          if (list.length != before) notifyListeners();
        },
      )
      ..subscribe((status, [error]) {
        debugPrint(
            'RestaurantStore products Realtime: $status${error != null ? ' | $error' : ''}');
      });
  }

  // ─── Mutations ────────────────────────────────────────────────────────────

  /// Código morto — o cadastro de parceiro passou a ser feito pela Edge Function
  /// `register-partner` (supabase/functions/register-partner/index.ts), que grava o
  /// dono nas DUAS colunas (`user_` + `user_id`), valida NIF/IBAN e trata idempotência.
  /// Esta versão gravava só `user_` e gerava um id `partner-<micros>` legado. Sem
  /// chamadores no `lib/`. Mantida só para histórico. Ver licao-dual-owner-column.
  @Deprecated('Usar a Edge Function register-partner; grava user_ + user_id e valida tudo.')
  Future<RestaurantModel> registerPartnerRestaurant({
    required String name,
    required String address,
    required String phone,
    required String email,
    required String photoUrl,
    required String cuisineType,
    required BusinessCategory category,
    double? lat,
    double? lng,
  }) async {
    final normalizedEmail = email.trim().toLowerCase();
    if (hasPartnerWithEmail(normalizedEmail)) {
      throw StateError('Já existe um restaurante parceiro com este email.');
    }

    final trimmedName = name.trim();
    final generatedPhoto = photoUrl.trim().isEmpty
        ? 'https://via.placeholder.com/240x140.png?text=${Uri.encodeComponent(trimmedName)}'
        : photoUrl.trim();

    final restaurant = RestaurantModel(
      id: 'partner-${DateTime.now().microsecondsSinceEpoch}',
      name: trimmedName,
      phone: phone.trim(),
      address: address.trim(),
      email: normalizedEmail,
      photoUrl: generatedPhoto,
      cuisineType: cuisineType.trim().isEmpty ? 'Variado' : cuisineType.trim(),
      isPartner: true,
      category: category,
      lat: lat,
      lng: lng,
    );

    debugPrint('RestaurantStore: registering partner ${restaurant.name}');

    // user_ é o owner do restaurante (auth.uid()). Sem isto o RLS bloqueia
    // tudo o que o parceiro tenta fazer no seu próprio restaurante.
    final ownerUid = supabase.auth.currentUser?.id;
    if (ownerUid == null) {
      throw StateError('Sessão expirada — faz login novamente.');
    }

    try {
      await supabase.from('restaurants').insert({
        'id': restaurant.id,
        'name': restaurant.name,
        'address': restaurant.address,
        'phone': restaurant.phone,
        'email': restaurant.email,
        'photo_url': restaurant.photoUrl,
        'cuisine_type': restaurant.cuisineType,
        'is_partner': restaurant.isPartner,
        'category': restaurant.category.name,
        'is_online': true,
        'business_hours': restaurant.businessHours.toJson(),
        'user_': ownerUid,
        if (restaurant.lat != null) 'lat': restaurant.lat,
        if (restaurant.lng != null) 'lng': restaurant.lng,
      });
      debugPrint('RestaurantStore: partner saved to Supabase');
      await loadRestaurantsFromSupabase();
    } catch (e) {
      debugPrint('RestaurantStore: Supabase insert error => $e');
      // Add locally so the session works even if DB is temporarily down.
      final exists = _restaurants.any((r) => r.id == restaurant.id);
      if (!exists) {
        _restaurants.add(restaurant);
        notifyListeners();
      }
    }

    return restaurant;
  }

  // addPartnerProduct inserts optimistically into local list then awaits
  // Supabase. On DB failure the local insert is rolled back and the error
  // is re-thrown so the calling screen can show feedback.
  Future<PartnerProduct> addPartnerProduct({
    required String restaurantId,
    required String name,
    required String description,
    required double price,
    required String photoUrl,
    required bool isAvailable,
    double? partnerShelfPrice,
    String category = '',
    List<String> allergens = const [],
    bool requiresPrescription = false,
  }) async {
    final trimmedName = name.trim();
    final trimmedDescription = description.trim();
    // Empty photoUrl → use empty string so UI fallback (initials) kicks in.
    // Never depend on via.placeholder.com (external CDN, unreliable in prod).
    final normalizedPhoto = photoUrl.trim();

    final product = PartnerProduct(
      id: 'prod-${DateTime.now().microsecondsSinceEpoch}',
      restaurantId: restaurantId,
      name: trimmedName,
      description: trimmedDescription,
      price: price,
      partnerShelfPrice: partnerShelfPrice,
      photoUrl: normalizedPhoto,
      isAvailable: isAvailable,
      category: category.trim(),
      source: ProductSource.api,
      allergens: allergens,
    );

    // Optimistic insert — UI reflects immediately.
    _productsByRestaurant
        .putIfAbsent(restaurantId, () => <PartnerProduct>[])
        .add(product);
    notifyListeners();

    try {
      await supabase.from('products').insert({
        'id': product.id,
        'restaurant_id': restaurantId,
        'name': product.name,
        'description': product.description,
        'price': product.price,
        // 2026-09-14: o parceiro escreve o balcão (o que recebe) e a app soma
        // a comissão por cima — as duas colunas gravam-se juntas. Null só
        // quando a loja não é parceira (aí `price` é o preço puro, como antes).
        if (product.partnerShelfPrice != null)
          'partner_shelf_price': product.partnerShelfPrice,
        'photo_url': product.photoUrl,
        'is_available': product.isAvailable,
        // BUG 1 (2026-07-17): categoria declarada pelo parceiro no formulário
        // — sem isto o menu do parceiro cai todo em "Outros".
        'category': product.category,
        // B6: alergénios UE 1169/2011 (vazio = não declarado).
        'allergens': product.allergens,
        // Parte 5 (rodada 2) — farmácia: produto que exige receita médica.
        'requires_prescription': requiresPrescription,
      });
      debugPrint('RestaurantStore: product saved to Supabase');
    } catch (e) {
      // Rollback: remove the optimistically-inserted product.
      debugPrint('RestaurantStore: product insert error => $e — rolling back');
      _productsByRestaurant[restaurantId]
          ?.removeWhere((p) => p.id == product.id);
      notifyListeners();
      rethrow;
    }

    return product;
  }

  Future<bool> updatePartnerProduct({
    required String restaurantId,
    required String productId,
    String? name,
    String? description,
    double? price,
    double? partnerShelfPrice,
    String? photoUrl,
    bool? isAvailable,
    String? category,
    List<String>? allergens,
  }) async {
    final list = _productsByRestaurant[restaurantId];
    if (list == null) return false;

    final index = list.indexWhere((item) => item.id == productId);
    if (index == -1) return false;

    final current = list[index];
    final previous = current; // snapshot for rollback

    final updated = current.copyWith(
      name: name?.trim().isEmpty == true ? current.name : name?.trim(),
      description: description?.trim().isEmpty == true
          ? current.description
          : description?.trim(),
      price: price,
      partnerShelfPrice: partnerShelfPrice,
      photoUrl: photoUrl?.trim().isEmpty == true
          ? current.photoUrl
          : photoUrl?.trim(),
      isAvailable: isAvailable,
      category: category?.trim().isEmpty == true
          ? current.category
          : category?.trim(),
      allergens: allergens,
    );

    // Optimistic update.
    list[index] = updated;
    notifyListeners();

    try {
      await supabase
          .from('products')
          .update({
            'name': updated.name,
            'description': updated.description,
            'price': updated.price,
            // 2026-09-14: o balcão só viaja quando quem chama o mandou. Um
            // toggle de disponibilidade nunca pode apagar o balcão na DB.
            if (partnerShelfPrice != null)
              'partner_shelf_price': partnerShelfPrice,
            'photo_url': updated.photoUrl,
            'is_available': updated.isAvailable,
            'category': updated.category,
            'allergens': updated.allergens,
          })
          .eq('id', productId);
      debugPrint('RestaurantStore: product updated in Supabase');
    } catch (e) {
      // Rollback to previous state.
      debugPrint('RestaurantStore: product update error => $e — rolling back');
      list[index] = previous;
      notifyListeners();
      return false;
    }

    return true;
  }

  /// Venda ao peso (2026-09-18): espelha localmente o que
  /// `set_product_weight_pricing` acabou de gravar no servidor (a função é
  /// quem manda no preço e no grupo das porções; aqui só se actualiza a
  /// lista para o parceiro ver logo "desde X" sem esperar pelo realtime).
  void applyWeightPricingLocally({
    required String restaurantId,
    required String productId,
    required bool soldByWeight,
    double? shelfPricePerKg,
    double? price,
    double? partnerShelfPrice,
  }) {
    final list = _productsByRestaurant[restaurantId];
    if (list == null) return;
    final index = list.indexWhere((item) => item.id == productId);
    if (index == -1) return;
    final current = list[index];
    list[index] = PartnerProduct(
      id: current.id,
      restaurantId: current.restaurantId,
      name: current.name,
      description: current.description,
      price: price ?? current.price,
      partnerShelfPrice: partnerShelfPrice ?? current.partnerShelfPrice,
      photoUrl: current.photoUrl,
      isAvailable: current.isAvailable,
      category: current.category,
      categoryRoot: current.categoryRoot,
      isPopular: current.isPopular,
      isOnSale: current.isOnSale,
      discountPrice: current.discountPrice,
      source: current.source,
      hasRequiredOptions: soldByWeight || current.hasRequiredOptions,
      allergens: current.allergens,
      soldByWeight: soldByWeight,
      shelfPricePerKg: soldByWeight ? shelfPricePerKg : null,
      ageRestricted: current.ageRestricted,
      dietTags: current.dietTags,
      variableWeight: current.variableWeight,
      depositUnits: current.depositUnits,
      diasSemana: current.diasSemana,
    );
    if (soldByWeight) _requiredOptionProductIds.add(productId);
    notifyListeners();
  }

  /// Etiquetas do menu (29/10/2026): grava as escolhas do parceiro e espelha-as
  /// na lista local para o cliente as ver logo. Só mexe nas colunas das
  /// etiquetas — nunca em preço, nome nem alergénios. Devolve false se o
  /// servidor recusar (a lista local fica como estava).
  Future<bool> guardarEtiquetasDoProduto({
    required String restaurantId,
    required String productId,
    required List<String> etiquetas,
    String origem = 'parceiro',
  }) async {
    final limpas = normalizarEtiquetas(etiquetas);
    try {
      await supabase.from('products').update({
        'diet_tags': limpas,
        'diet_tags_source': origem,
        'diet_tags_at': DateTime.now().toUtc().toIso8601String(),
      }).eq('id', productId);
    } catch (e) {
      debugPrint('RestaurantStore: guardarEtiquetasDoProduto => $e');
      return false;
    }
    aplicarEtiquetasLocalmente(
        restaurantId: restaurantId, productId: productId, etiquetas: limpas);
    return true;
  }

  /// Prato do dia (21/12/2026): grava os dias da semana em que o produto se
  /// pede (1 = segunda … 7 = domingo; vazio = todos os dias) e espelha-os na
  /// lista local. Só mexe em `dias_semana` — nunca em preço nem nome.
  /// Devolve false se o servidor recusar (a lista local fica como estava).
  Future<bool> guardarDiasDoProduto({
    required String restaurantId,
    required String productId,
    required List<int> dias,
  }) async {
    final limpos = diasDaLinha({'dias_semana': dias});
    try {
      await supabase.from('products').update({
        'dias_semana': limpos.isEmpty ? null : limpos,
      }).eq('id', productId);
    } catch (e) {
      debugPrint('RestaurantStore: guardarDiasDoProduto => $e');
      return false;
    }
    final list = _productsByRestaurant[restaurantId];
    if (list != null) {
      final index = list.indexWhere((item) => item.id == productId);
      if (index != -1) {
        list[index] = list[index].copyWith(diasSemana: limpos);
        PratoDoDia.lembrar(productId, limpos);
        notifyListeners();
      }
    }
    return true;
  }

  /// Espelha na lista local etiquetas que acabaram de ser gravadas.
  void aplicarEtiquetasLocalmente({
    required String restaurantId,
    required String productId,
    required List<String> etiquetas,
  }) {
    final list = _productsByRestaurant[restaurantId];
    if (list == null) return;
    final index = list.indexWhere((item) => item.id == productId);
    if (index == -1) return;
    list[index] = list[index].copyWith(dietTags: normalizarEtiquetas(etiquetas));
    notifyListeners();
  }

  Future<bool> deletePartnerProduct({
    required String restaurantId,
    required String productId,
  }) async {
    final list = _productsByRestaurant[restaurantId];
    if (list == null) return false;

    // Snapshot for rollback before mutation.
    final backup = List<PartnerProduct>.from(list);
    list.removeWhere((item) => item.id == productId);
    if (list.length == backup.length) return false; // not found

    // Optimistic removal.
    notifyListeners();

    try {
      await supabase.from('products').delete().eq('id', productId);
      debugPrint('RestaurantStore: product deleted from Supabase');
    } catch (e) {
      // Rollback: restore the full list.
      debugPrint('RestaurantStore: product delete error => $e — rolling back');
      _productsByRestaurant[restaurantId] = backup;
      notifyListeners();
      return false;
    }

    return true;
  }

  // ─── Online / Offline toggle ─────────────────────────────────────────────

  Future<void> toggleRestaurantOnline(
      String restaurantId, bool isOnline) async {
    final index = _restaurants.indexWhere((r) => r.id == restaurantId);
    final anterior = index != -1 ? _restaurants[index] : null;
    if (index != -1) {
      _restaurants[index] = _restaurants[index].copyWith(isOnline: isOnline);
      notifyListeners();
    }
    try {
      final linhas = await supabase
          .from('restaurants')
          .update({'is_online': isOnline})
          .eq('id', restaurantId)
          .select('id')
          .timeout(const Duration(seconds: 15));
      if ((linhas as List).isEmpty) throw StateError('0 linhas (RLS?)');
    } catch (e) {
      // 2026-10-03: antes o ecrã ficava a dizer Online/Offline sem ter
      // gravado — a loja parecia aberta e não recebia pedidos (ou o
      // contrário). Agora volta ao estado real e quem chamou fica a saber.
      debugPrint('RestaurantStore: toggleRestaurantOnline error => $e');
      if (anterior != null) {
        final i = _restaurants.indexWhere((r) => r.id == restaurantId);
        if (i != -1) {
          _restaurants[i] = anterior;
          notifyListeners();
        }
      }
      rethrow;
    }
    // Sessão 2026-05-17 — foreground service: loja aberta = app sempre activa
    // para receber pedidos (padrão Glovo/Uber Eats partner).
    unawaited(_syncForegroundService(isOnline));
  }

  /// Liga foreground service quando loja vai Online; pára quando offline.
  /// Pede POST_NOTIFICATIONS (Android 13+) se ainda não concedido.
  Future<void> _syncForegroundService(bool online) async {
    try {
      if (online) {
        final granted =
            await BoraForegroundService.ensureNotificationPermission();
        if (!granted) {
          debugPrint(
              '[RestaurantStore] foreground notif perm denied — service não iniciado');
          return;
        }
        await BoraForegroundService.startPartner();
      } else {
        await BoraForegroundService.stop();
      }
    } catch (e) {
      debugPrint('[RestaurantStore] _syncForegroundService error: $e');
    }
  }

  // ─── Reservations opt-in toggle (BR §14.10) ─────────────────────────────
  Future<void> toggleReservationsEnabled(
      String restaurantId, bool enabled) async {
    final index = _restaurants.indexWhere((r) => r.id == restaurantId);
    final previous = index != -1 ? _restaurants[index].reservationsEnabled : null;
    if (index != -1) {
      _restaurants[index] =
          _restaurants[index].copyWith(reservationsEnabled: enabled);
      notifyListeners();
    }
    try {
      await supabase
          .from('restaurants')
          .update({'reservations_enabled': enabled}).eq('id', restaurantId);
    } catch (e) {
      debugPrint('RestaurantStore: toggleReservationsEnabled error => $e');
      // BUG 3 (2026-07-17) — reverter o optimistic update: sem isto o UI
      // mostra "ligado" mesmo quando a escrita na DB falhou (ex.: RLS por
      // sessão Supabase Auth ainda não estabelecida), e o valor volta a
      // "desligado" silenciosamente no próximo login.
      final revertIndex = _restaurants.indexWhere((r) => r.id == restaurantId);
      if (revertIndex != -1 && previous != null) {
        _restaurants[revertIndex] =
            _restaurants[revertIndex].copyWith(reservationsEnabled: previous);
        notifyListeners();
      }
    }
  }

  // ─── Takeaway opt-in toggle (BR §14.9) ──────────────────────────────────
  Future<void> toggleTakeawayEnabled(
      String restaurantId, bool enabled) async {
    final index = _restaurants.indexWhere((r) => r.id == restaurantId);
    final previousTakeaway =
        index != -1 ? _restaurants[index].takeawayEnabled : null;
    final previousCurbside =
        index != -1 ? _restaurants[index].curbsideEnabled : null;
    if (index != -1) {
      _restaurants[index] =
          _restaurants[index].copyWith(takeawayEnabled: enabled);
      // Curbside só faz sentido se takeaway estiver activo — desactivar
      // automaticamente para evitar estado inconsistente na UI cliente.
      if (!enabled) {
        _restaurants[index] =
            _restaurants[index].copyWith(curbsideEnabled: false);
      }
      notifyListeners();
    }
    try {
      final updates = <String, dynamic>{'takeaway_enabled': enabled};
      if (!enabled) updates['curbside_enabled'] = false;
      await supabase
          .from('restaurants')
          .update(updates)
          .eq('id', restaurantId);
    } catch (e) {
      debugPrint('RestaurantStore: toggleTakeawayEnabled error => $e');
      final revertIndex = _restaurants.indexWhere((r) => r.id == restaurantId);
      if (revertIndex != -1 && previousTakeaway != null) {
        _restaurants[revertIndex] = _restaurants[revertIndex].copyWith(
          takeawayEnabled: previousTakeaway,
          curbsideEnabled: previousCurbside ?? false,
        );
        notifyListeners();
      }
    }
  }

  // ─── Curbside opt-in toggle (BR §14.9b) ─────────────────────────────────
  /// Só efectivo se takeawayEnabled=true. UI desactiva o switch quando
  /// takeaway está off.
  Future<void> toggleCurbsideEnabled(
      String restaurantId, bool enabled) async {
    final index = _restaurants.indexWhere((r) => r.id == restaurantId);
    final previous = index != -1 ? _restaurants[index].curbsideEnabled : null;
    if (index != -1) {
      _restaurants[index] =
          _restaurants[index].copyWith(curbsideEnabled: enabled);
      notifyListeners();
    }
    try {
      await supabase
          .from('restaurants')
          .update({'curbside_enabled': enabled}).eq('id', restaurantId);
    } catch (e) {
      debugPrint('RestaurantStore: toggleCurbsideEnabled error => $e');
      final revertIndex = _restaurants.indexWhere((r) => r.id == restaurantId);
      if (revertIndex != -1 && previous != null) {
        _restaurants[revertIndex] =
            _restaurants[revertIndex].copyWith(curbsideEnabled: previous);
        notifyListeners();
      }
    }
  }

  // ─── Default prep minutes (BR §14.9c) ───────────────────────────────────
  /// Aceita 3-60 min. Valores fora desta janela são clamped.
  Future<void> setTakeawayDefaultPrepMinutes(
      String restaurantId, int minutes) async {
    final clamped = minutes.clamp(3, 60);
    final index = _restaurants.indexWhere((r) => r.id == restaurantId);
    if (index != -1) {
      _restaurants[index] = _restaurants[index]
          .copyWith(takeawayDefaultPrepMinutes: clamped);
      notifyListeners();
    }
    try {
      await supabase
          .from('restaurants')
          .update({'takeaway_default_prep_minutes': clamped})
          .eq('id', restaurantId);
    } catch (e) {
      debugPrint(
          'RestaurantStore: setTakeawayDefaultPrepMinutes error => $e');
    }
  }

  // ─── Business hours ──────────────────────────────────────────────────────
  /// Devolve `true` só se a base gravou mesmo (2026-10-03). Antes o erro era
  /// engolido e o ecrã dizia "Horários guardados." sempre — e a RLS de
  /// `restaurants` recusa sem erro (0 linhas), por isso pede-se a linha de
  /// volta. Em falha, o estado local volta ao que estava.
  Future<bool> updateBusinessHours(
      String restaurantId, BusinessHours hours) async {
    final index = _restaurants.indexWhere((r) => r.id == restaurantId);
    final anterior = index != -1 ? _restaurants[index] : null;
    if (index != -1) {
      // nota-90 B21: o servidor só grava a semana e mantém os dias especiais;
      // em memória fica igual, com os dias especiais atuais da loja (o ecrã
      // pode trazer uma cópia antiga, de antes de marcar um dia especial).
      final atual = _restaurants[index].businessHours;
      _restaurants[index] = _restaurants[index].copyWith(
          businessHours: BusinessHours(
        mon: hours.mon,
        tue: hours.tue,
        wed: hours.wed,
        thu: hours.thu,
        fri: hours.fri,
        sat: hours.sat,
        sun: hours.sun,
        specialDates: atual.specialDates,
        nomesDiasEspeciais: atual.nomesDiasEspeciais,
      ));
      notifyListeners();
    }
    try {
      // 04/10/2026: pelo servidor (partner_guardar_horario), que guarda o
      // horário semanal SEM apagar os dias especiais/feriados
      // (business_hours.special_dates) — antes o update direto apagava-os.
      final r = await supabase.rpc('partner_guardar_horario', params: {
        'p_restaurant_id': restaurantId,
        'p_hours': hours.toJson(),
      }).timeout(const Duration(seconds: 15));
      if (r is Map && r['ok'] == true) return true;
      debugPrint('RestaurantStore: updateBusinessHours => $r');
    } catch (e) {
      debugPrint('RestaurantStore: updateBusinessHours error => $e');
    }
    if (anterior != null) {
      final i = _restaurants.indexWhere((r) => r.id == restaurantId);
      if (i != -1) {
        _restaurants[i] = anterior;
        notifyListeners();
      }
    }
    return false;
  }

  // ─── Dias fechados (feriados) — 04/10/2026 ────────────────────────────────
  /// Datas (Lisboa) em que a loja está fechada o dia todo, a partir de hoje.
  Future<List<DateTime>> fetchDiasFechados(String restaurantId) async {
    try {
      final row = await supabase
          .from('restaurants')
          .select('business_hours')
          .eq('id', restaurantId)
          .maybeSingle();
      final bh = row?['business_hours'];
      final sd = bh is Map ? bh['special_dates'] : null;
      if (sd is! List) return const [];
      final out = <DateTime>[];
      for (final e in sd) {
        if (e is! Map) continue;
        if (e['closed'] != true || e['open'] != null) continue;
        final d = DateTime.tryParse('${e['date']}');
        if (d != null) out.add(DateTime(d.year, d.month, d.day));
      }
      out.sort();
      return out;
    } catch (e) {
      debugPrint('RestaurantStore: fetchDiasFechados error => $e');
      return const [];
    }
  }

  /// Substitui a lista de dias fechados (RPC partner_dias_fechados).
  Future<bool> guardarDiasFechados(
      String restaurantId, List<DateTime> datas) async {
    String iso(DateTime d) =>
        '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    try {
      final r = await supabase.rpc('partner_dias_fechados', params: {
        'p_restaurant_id': restaurantId,
        'p_datas': datas.map(iso).toList(),
      });
      return r is Map && r['ok'] == true;
    } catch (e) {
      debugPrint('RestaurantStore: guardarDiasFechados error => $e');
      return false;
    }
  }

  // ─── Horários especiais e feriados — nota-90 B21 (06/12/2026) ─────────────
  /// O horário da loja lido agora do servidor (com os dias especiais e os
  /// nomes deles). Null em erro.
  Future<BusinessHours?> fetchHorarioCompleto(String restaurantId) async {
    try {
      final row = await supabase
          .from('restaurants')
          .select('business_hours')
          .eq('id', restaurantId)
          .maybeSingle();
      if (row == null) return null;
      return BusinessHours.fromJson(row['business_hours']);
    } catch (e) {
      debugPrint('RestaurantStore: fetchHorarioCompleto error => $e');
      return null;
    }
  }

  /// Grava (ou, com [apagar], tira) UM dia especial da loja pela RPC
  /// `partner_dia_especial`: fechado o dia todo ou com horário diferente,
  /// com nome opcional ("Natal"). Devolve o código de erro do servidor
  /// (null quando correu bem). Com sucesso, a loja em memória recebe o novo
  /// horário, para o cliente no mesmo aparelho ver logo.
  Future<String?> guardarDiaEspecial(
    String restaurantId, {
    required DateTime data,
    bool fechado = true,
    String? abre,
    String? fecha,
    String? nome,
    bool apagar = false,
  }) async {
    final chave = '${data.year.toString().padLeft(4, '0')}-'
        '${data.month.toString().padLeft(2, '0')}-'
        '${data.day.toString().padLeft(2, '0')}';
    try {
      final r = await supabase.rpc('partner_dia_especial', params: {
        'p_restaurant_id': restaurantId,
        'p_data': chave,
        'p_fechado': fechado,
        'p_abre': fechado ? null : abre,
        'p_fecha': fechado ? null : fecha,
        'p_nome': nome,
        'p_apagar': apagar,
      }).timeout(const Duration(seconds: 15));
      if (r is! Map || r['ok'] != true) {
        return r is Map ? (r['error']?.toString() ?? 'erro') : 'erro';
      }
    } catch (e) {
      debugPrint('RestaurantStore: guardarDiaEspecial error => $e');
      return 'erro';
    }
    final i = _restaurants.indexWhere((r) => r.id == restaurantId);
    if (i != -1) {
      final h = _restaurants[i].businessHours;
      final dias = Map<String, DayHours>.of(h.specialDates)..remove(chave);
      final nomes = Map<String, String>.of(h.nomesDiasEspeciais)..remove(chave);
      if (!apagar) {
        dias[chave] = fechado
            ? const DayHours(closed: true)
            : DayHours(open: abre ?? '09:00', close: fecha ?? '18:00');
        final n = nome?.trim() ?? '';
        if (n.isNotEmpty) nomes[chave] = n;
      }
      _restaurants[i] = _restaurants[i].copyWith(
        businessHours: BusinessHours(
          mon: h.mon,
          tue: h.tue,
          wed: h.wed,
          thu: h.thu,
          fri: h.fri,
          sat: h.sat,
          sun: h.sun,
          specialDates: dias,
          nomesDiasEspeciais: nomes,
        ),
      );
      notifyListeners();
    }
    return null;
  }

  // ─── BR §6.7 — Partner open/closed status (rich) ──────────────────────────
  /// Calls public.is_partner_open(restaurant_id, NOW()). Returns the JSONB
  /// payload `{is_open, override_active, closes_in_minutes, opens_at}`.
  /// Returns null on error so callers can fall back to client-side
  /// `RestaurantModel.isOpenNow()`.
  Future<Map<String, dynamic>?> fetchPartnerOpenStatus(String restaurantId) async {
    try {
      final res = await supabase.rpc('is_partner_open', params: {
        'p_restaurant_id': restaurantId,
        'p_at': DateTime.now().toUtc().toIso8601String(),
      });
      if (res is Map) return Map<String, dynamic>.from(res);
      if (res is bool) return {'is_open': res};
      return null;
    } catch (e) {
      debugPrint('RestaurantStore: fetchPartnerOpenStatus error => $e');
      return null;
    }
  }

  /// Admin RPC: force-close or force-open a partner.
  Future<Map<String, dynamic>> adminSetPartnerOverride({
    required String restaurantId,
    required String state, // 'open' | 'closed'
    required String reason,
    DateTime? endsAt,
  }) async {
    final res = await supabase.rpc('admin_set_partner_override', params: {
      'p_restaurant_id': restaurantId,
      'p_state': state,
      'p_reason': reason,
      'p_ends_at': endsAt?.toUtc().toIso8601String(),
    });
    return Map<String, dynamic>.from(res as Map);
  }

  Future<Map<String, dynamic>> adminClearPartnerOverride(
      String restaurantId) async {
    final res = await supabase.rpc('admin_clear_partner_override',
        params: {'p_restaurant_id': restaurantId});
    return Map<String, dynamic>.from(res as Map);
  }

  Future<Map<String, dynamic>> adminUpdatePartnerHours({
    required String restaurantId,
    required BusinessHours hours,
  }) async {
    final res = await supabase.rpc('admin_update_partner_hours', params: {
      'p_restaurant_id': restaurantId,
      'p_hours': hours.toJson(),
    });
    // Update local cache.
    final index = _restaurants.indexWhere((r) => r.id == restaurantId);
    if (index != -1) {
      _restaurants[index] = _restaurants[index].copyWith(businessHours: hours);
      notifyListeners();
    }
    return Map<String, dynamic>.from(res as Map);
  }

  /// T15 — Admin updates partner identity fields. Pass null for fields you
  /// don't want to change. Returns audit diff in the response.
  Future<Map<String, dynamic>> adminUpdatePartnerData({
    required String restaurantId,
    String? name,
    String? address,
    String? category, // 'restaurant' | 'supermarket' | 'store' | 'pharmacy'
    String? phone,
  }) async {
    final res = await supabase.rpc('admin_update_partner_data', params: {
      'p_restaurant_id': restaurantId,
      'p_name': name,
      'p_address': address,
      'p_category': category,
      'p_phone': phone,
    });
    final result = Map<String, dynamic>.from(res as Map);
    // Update local cache if any field changed.
    final index = _restaurants.indexWhere((r) => r.id == restaurantId);
    if (index != -1 && result['no_changes'] != true) {
      final old = _restaurants[index];
      // copyWith, e nao um RestaurantModel(...) a mao: a versao a mao so
      // reescrevia os campos que alguem se lembrou de listar, e apagava em
      // memoria tudo o resto — capa, logotipo, dono, "em breve". Bastava um
      // parceiro editar o perfil para a loja ficar sem imagens ate reiniciar.
      // Campo novo no modelo passa a sobreviver aqui sozinho.
      _restaurants[index] = old.copyWith(
        name: name,
        phone: phone,
        address: address,
        category: category == null
            ? null
            : BusinessCategory.values.firstWhere((e) => e.name == category,
                orElse: () => old.category),
      );
      notifyListeners();
    }
    return result;
  }

  Future<Map<String, dynamic>> adminSetPartnerSpecialDate({
    required String restaurantId,
    required DateTime date,
    required Map<String, dynamic> dayHours,
  }) async {
    final dateStr = '${date.year.toString().padLeft(4, '0')}-'
        '${date.month.toString().padLeft(2, '0')}-'
        '${date.day.toString().padLeft(2, '0')}';
    final res = await supabase.rpc('admin_set_partner_special_date', params: {
      'p_restaurant_id': restaurantId,
      'p_date': dateStr,
      'p_day_hours': dayHours,
    });
    return Map<String, dynamic>.from(res as Map);
  }

  // ─── Order sync ───────────────────────────────────────────────────────────

  void syncPartnerOrders(List<OrderModel> orders) {
    final grouped = <String, Map<String, OrderModel>>{};
    final statusCache = <String, int>{};

    for (final order in orders) {
      if (!_isRestaurantPartnerOrder(order)) continue;
      if (!_shouldKeepOrder(order)) continue;

      final restaurant = restaurantByName(order.vendorName);
      if (restaurant == null) continue;

      final bucket = grouped.putIfAbsent(
        restaurant.id,
        () => <String, OrderModel>{},
      );
      bucket[order.id] = order;
      statusCache[order.id] = _fingerprintOrder(order);
    }

    final structureChanged = !_hasSameStructure(grouped);
    final statusChanged = !_hasSameStatusCache(statusCache);

    if (structureChanged || statusChanged) {
      _ordersByRestaurant
        ..clear()
        ..addEntries(
          grouped.entries.map(
            (entry) => MapEntry(
              entry.key,
              Map<String, OrderModel>.from(entry.value),
            ),
          ),
        );
      _orderStatusCache
        ..clear()
        ..addAll(statusCache);
      notifyListeners();
    }
  }

  // ─── Dispose ──────────────────────────────────────────────────────────────

  @override
  void dispose() {
    _recargaPorSessao?.cancel();
    _restaurantsChannel?.unsubscribe();
    _productsChannel?.unsubscribe();
    super.dispose();
  }

  // ─── Private helpers ──────────────────────────────────────────────────────

  RestaurantModel _restaurantFromRecord(Map<String, dynamic> data) =>
      lojaDaLinha(data);

  /// A loja a partir de uma linha de `restaurants` (sem tocar no store).
  /// 26/10 (adendo A5): o painel usa-a para "aberta agora?" em TODAS as lojas,
  /// também as pendentes e desligadas que o store do cliente não carrega.
  static RestaurantModel lojaDaLinha(Map<String, dynamic> data) {
    final categoryStr = data['category'] as String? ?? 'restaurant';
    final category = BusinessCategory.values.firstWhere(
      (e) => e.name == categoryStr,
      orElse: () => BusinessCategory.restaurant,
    );
    return RestaurantModel(
      id: (data['id'] ?? '').toString(),
      name: data['name'] ?? '',
      address: data['address'] ?? '',
      phone: data['phone'] ?? '',
      email: data['email'] ?? '',
      // As duas colunas de dono coexistem; lê-se sempre ambas.
      ownerId: (data['user_id'] ?? data['user_'])?.toString(),
      photoUrl: imagemParaMostrar(data['photo_url'] as String?),
      cuisineType: data['cuisine_type'] ?? '',
      isPartner: data['is_partner'] ?? true,
      category: category,
      // 2026-07-21 — mesma loja pode aparecer em mais do que uma secção do
      // cliente (ex.: restaurant + supermarket). Ver RestaurantModel.belongsTo.
      extraCategories: RestaurantModel.parseExtraCategories(
        data['extra_categories'],
        category,
      ),
      isOnline: data['is_online'] ?? true,
      lat: (data['lat'] as num?)?.toDouble(),
      lng: (data['lng'] as num?)?.toDouble(),
      reservationsEnabled: data['reservations_enabled'] as bool? ?? false,
      takeawayEnabled: data['takeaway_enabled'] as bool? ?? false,
      curbsideEnabled: data['curbside_enabled'] as bool? ?? false,
      takeawayDefaultPrepMinutes:
          (data['takeaway_default_prep_minutes'] as num?)?.toInt() ?? 15,
      // 16/12/2026 entrega própria (Ovos Fulfaro): a loja entrega ela própria.
      entregaPropria: data['entrega_propria'] as bool? ?? false,
      businessHours: BusinessHours.fromJson(data['business_hours']),
      avgRating: (data['avg_rating'] as num?)?.toDouble(),
      ratingsCount: (data['ratings_count'] as num?)?.toInt() ?? 0,
      heroImageUrl: imagemParaMostrarOpcional(data['hero_image_url'] as String?),
      comingSoon: data['coming_soon'] as bool? ?? false,
      comingSoonText: data['coming_soon_text'] as String?,
      appMarkupPct: double.tryParse(data['app_markup_pct']?.toString() ?? ''),
      // 04/10: pausa do parceiro — tolerante se a coluna ainda não existir.
      pausaAte: RestaurantModel.parsePausaAte(data['pausa_ate']),
      // C6 (29/10): modo ocupado — tolerante se as colunas ainda não existirem.
      busyExtraMinutes: (data['busy_extra_minutes'] as num?)?.toInt() ?? 0,
      busyUntil: RestaurantModel.parseBusyUntil(data['busy_until']),
    );
  }

  bool _isRestaurantPartnerOrder(OrderModel order) {
    // 2026-05-14 fix: takeaway tambem e' um pedido de partner-restaurant
    // (mesmo balcao, mesmo dashboard — apenas sem estafeta). Sem este OR,
    // pedidos com service_type='takeaway' eram silenciosamente excluidos
    // do bucket _ordersByRestaurant e o parceiro nao os via no dashboard.
    return (order.serviceType == OrderServiceType.restaurant ||
            order.serviceType == OrderServiceType.takeaway) &&
        order.isPartnerStore;
  }

  bool _shouldKeepOrder(OrderModel order) {
    return order.status.index <= OrderStatus.callingDriver.index;
  }

  bool _hasSameStructure(Map<String, Map<String, OrderModel>> next) {
    if (_ordersByRestaurant.length != next.length) return false;
    for (final entry in _ordersByRestaurant.entries) {
      final nextBucket = next[entry.key];
      if (nextBucket == null) return false;
      if (entry.value.length != nextBucket.length) return false;
      for (final orderId in entry.value.keys) {
        if (!nextBucket.containsKey(orderId)) return false;
      }
    }
    return true;
  }

  bool _hasSameStatusCache(Map<String, int> next) {
    if (_orderStatusCache.length != next.length) return false;
    for (final entry in _orderStatusCache.entries) {
      if (next[entry.key] != entry.value) return false;
    }
    return true;
  }

  int _fingerprintOrder(OrderModel order) {
    return Object.hash(
      order.status,
      order.assignedDriverId,
      order.currentDriverOfferId,
      order.driverOfferHistory.length,
      order.pickupWarningIssued,
    );
  }
}
