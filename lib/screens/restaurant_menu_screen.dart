import 'package:cached_network_image/cached_network_image.dart';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/app_colors.dart';
import '../config/app_spacing.dart';
import '../models/business_view_models.dart';
import '../models/cart_item.dart';
import '../models/order_service_type.dart';
import '../models/partner_product.dart';
import '../models/restaurant_model.dart';
import '../services/destaque_loja_service.dart';
import '../services/order_eta_service.dart';
import '../services/pesquisa_aprendizagem.dart';
import '../services/pricing_service.dart';
import '../services/promocoes_service.dart';
import '../services/registo_pesquisa.dart';
import '../stores/cart_store.dart';
import '../stores/favorite_store.dart';
import '../stores/restaurant_store.dart';
import '../utils/cart_feedback.dart';
import '../utils/lupa_sugestoes.dart';
import '../utils/pesquisa_lupa.dart';
import '../utils/pesquisa_resultados.dart';
import '../widgets/avaliacoes/etiqueta_mais_gostado.dart';
import '../widgets/avaliacoes/nota_loja_avaliacoes.dart';
import '../widgets/aviso_da_loja.dart';
import '../widgets/lupa_sugestoes_painel.dart';
import '../widgets/pesquisa_sem_resultado.dart';
import '../widgets/bora/bora.dart';
import '../widgets/bora/maior_18.dart';
import '../widgets/bora/banner_pausa_loja.dart';
import '../widgets/bora/loja_fechada.dart';
import '../widgets/bora/weight_price_text.dart';
import '../widgets/etiquetas_dieta_chips.dart';
import '../widgets/bora_assistant_fab.dart';
import '../widgets/deposito_volta_nota.dart';
import '../widgets/entrega_gratis_da_loja.dart';
import '../widgets/modo_ocupado_ligado.dart';
import '../widgets/preco_com_promocao.dart';
import '../widgets/produto_destaque_loja.dart';
import 'cart_screen.dart';
import 'client/reservation/reservation_availability_screen.dart';
import 'product_detail_screen.dart';

import '../l10n/tr.dart';
import '../widgets/cartao_fidelidade.dart';
import '../utils/euros.dart';
import '../widgets/bora/foto_rede.dart';
import '../config/bora_tema.dart';
import '../utils/promessa_entrega.dart';
import '../widgets/promessa_entrega_widgets.dart';
import '../widgets/bora/aviso_dia_especial.dart';
import '../widgets/cara_nova/cara_nova.dart';

class RestaurantMenuScreen extends StatefulWidget {
  final Restaurant restaurant;

  /// Used to load products with categories and images from [RestaurantStore].
  final String restaurantId;

  const RestaurantMenuScreen({
    super.key,
    required this.restaurant,
    required this.restaurantId,
  });

  @override
  State<RestaurantMenuScreen> createState() => _RestaurantMenuScreenState();

  static const Map<String, String> _categoryEmoji = {
    'burgers': '🍔',
    'hambúrgueres': '🍔',
    'hamburgers': '🍔',
    'chicken': '🍗',
    'frango': '🍗',
    'aves': '🍗',
    'wraps': '🌯',
    'twister': '🌯',
    'pizzas': '🍕',
    'pizza': '🍕',
    'pastas': '🍝',
    'pasta': '🍝',
    'acompanhamentos': '🍟',
    'sides': '🍟',
    'bebidas': '🥤',
    'drinks': '🥤',
    'sobremesas': '🍦',
    'desserts': '🍦',
    'saladas': '🥗',
    'salads': '🥗',
    'happy meal': '🎁',
    'kids': '👶',
    'menus': '🍱',
    'snacks': '🧆',
    'entradas': '🧆',
    'plant-based': '🌱',
    'vegan': '🌱',
    'pequeno-almoço': '☕',
    'breakfast': '☕',
    'mcmenus': '🍱',
    'europoupança': '💶',
    'sopas': '🍲',
    'buckets': '🍗',
    'whopper': '🍔',
    'complementos': '🍞',
    'rodízio': '🍕',
    'ofertas': '🎁',
    // 02/11/2026 (boom-hamburguer-mes): a secção do produto em destaque.
    'hambúrguer do mês': '🔥',
  };

  static String _emojiFor(String category) =>
      _categoryEmoji[category.toLowerCase()] ?? '🍽️';

  static Map<String, List<PartnerProduct>> _groupByCategory(
      List<PartnerProduct> products) {
    // M9 (paridade Glovo): os produtos chegam ordenados por sort_order
    // (sequência da fonte — ex. "Sanduíches e McMenus" primeiro no McDonald's).
    // Preservar a ordem de inserção das categorias em vez de ordenar
    // alfabeticamente, que punha "Acompanhamentos" antes dos menus.
    final grouped = <String, List<PartnerProduct>>{};
    for (final p in products) {
      final cat = p.category.isNotEmpty ? p.category : 'Outros';
      grouped.putIfAbsent(cat, () => []).add(p);
    }
    return grouped;
  }

}

// ─── State ──────────────────────────────────────────────────────────────────────

class _RestaurantMenuScreenState extends State<RestaurantMenuScreen>
    with TickerProviderStateMixin {
  // ── Search state (2026-06-05 — RPC fuzzy igual ao padrão StoreProductsScreen)
  String _searchQuery = '';
  final TextEditingController _searchController = TextEditingController();
  // B2 (20/10): o que se procura no menu também conta no painel "KPIs de pesquisa".
  final RegistoPesquisa _registo = RegistoPesquisa();
  // 17/11 (servidor-busca-leve): o menu só mostra produtos, por isso só
  // pergunta ao servidor a partir de 3 letras; espera 400 ms, só conta a
  // última resposta e a mesma pesquisa nos últimos 5 min vem da memória.
  static final MemoriaPesquisa<List<Map<String, dynamic>>> _memoriaPesquisa =
      MemoriaPesquisa<List<Map<String, dynamic>>>();
  late final LupaAgendada<List<Map<String, dynamic>>> _lupa =
      LupaAgendada<List<Map<String, dynamic>>>(
    buscar: _pedirAoServidor,
    memoria: _memoriaPesquisa,
  );
  List<Map<String, dynamic>> _rpcRows = const [];
  bool _rpcLoading = false;
  // m11 (09/11): última pesquisa respondida pelo servidor + carrinho que ensina.
  String? _rpcQuery;
  CartStore? _cart;

  // ── M-C (2026-06-10) — página Glovo: tabs sticky sincronizadas com scroll ──
  static const double _kSectionTabsHeight = 48;

  final ScrollController _menuScroll = ScrollController();
  TabController? _sectionTabs;
  List<GlobalKey> _sectionKeys = const [];
  int _activeSection = 0;
  bool _tabTapScrolling = false;

  // 02/11/2026 (boom-hamburguer-mes, bloco C): produto em destaque no topo.
  DestaqueLoja? _destaque;

  @override
  void initState() {
    super.initState();
    _menuScroll.addListener(_onMenuScroll);
    DestaqueLojaService.instance.daLoja(widget.restaurantId).then((d) {
      if (mounted && d != null) setState(() => _destaque = d);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _cart = context.read<CartStore>()..addListener(_aoMudarCarrinho);
      _aoMudarCarrinho();
      // 03/12/2026 (app-leve-sem-fechar, Bloco 5): o realtime dos produtos
      // já não ouve a tabela inteira — ouve este menu enquanto está aberto.
      _restaurantStore = context.read<RestaurantStore>()
        ..seguirLoja(widget.restaurantId);
    });
  }

  RestaurantStore? _restaurantStore;

  void _aoMudarCarrinho() {
    final c = _cart;
    if (c == null) return;
    PesquisaAprendizagem.instance
        .carrinhoMudou(c.items.map((i) => i.productId), c.vendorRestaurantId);
  }

  /// O produto em destaque, se estiver entre os disponíveis desta loja.
  PartnerProduct? _produtoEmDestaque(
      Map<String, List<PartnerProduct>> grouped) {
    final id = _destaque?.produtoId;
    if (id == null) return null;
    for (final lista in grouped.values) {
      for (final p in lista) {
        if (p.id == id) return p;
      }
    }
    return null;
  }

  @override
  void dispose() {
    _cart?.removeListener(_aoMudarCarrinho);
    PesquisaAprendizagem.instance.sairDoEcra();
    _lupa.dispose();
    _registo.dispose();
    _searchController.dispose();
    _menuScroll.dispose();
    _sectionTabs?.dispose();
    _restaurantStore?.sairDaLoja(widget.restaurantId);
    super.dispose();
  }

  void _scheduleRpcSearch(String query, {bool ja = false}) {
    final q = query.trim();
    // Menos de 3 letras: sugestões do menu (LupaSugestoesPainel, 17/11); a
    // pesquisa completa só a partir de 3.
    if (letrasDaPesquisa(q) < kLetrasProdutos) {
      _lupa.parar();
      if (_rpcRows.isNotEmpty || _rpcLoading) {
        setState(() {
          _rpcRows = const [];
          _rpcLoading = false;
        });
      }
      return;
    }
    void aoComecar() {
      if (mounted) setState(() => _rpcLoading = true);
    }

    void aoChegar(List<Map<String, dynamic>> produtos) {
      if (!mounted) return;
      setState(() {
        _rpcRows = produtos;
        _rpcLoading = false;
        _rpcQuery = q;
      });
      if (produtos.isEmpty) {
        PesquisaAprendizagem.instance
            .semResultado(q, restaurantId: widget.restaurantId);
      } else {
        PesquisaAprendizagem.instance.comResultado();
      }
    }

    void aoFalhar(Object _) {
      if (!mounted) return;
      setState(() {
        _rpcRows = const [];
        _rpcLoading = false;
        _rpcQuery = null;
      });
    }

    final chave = chaveDaPesquisa(q, loja: widget.restaurantId);
    if (ja) {
      _lupa.agora(q, chave,
          aoComecar: aoComecar, aoChegar: aoChegar, aoFalhar: aoFalhar);
      return;
    }
    _lupa.escrever(q, chave,
        aoComecar: aoComecar, aoChegar: aoChegar, aoFalhar: aoFalhar);
  }

  /// Tocou numa sugestão (1-2 letras): pesquisa completa com esse texto, já.
  void _escolherSugestao(SugestaoLupa s) {
    final t = s.texto;
    _searchController.value = TextEditingValue(
      text: t,
      selection: TextSelection.collapsed(offset: t.length),
    );
    setState(() => _searchQuery = t);
    _registo.registarJa(t);
    _scheduleRpcSearch(t, ja: true);
  }

  /// Só os produtos, pela ordem do servidor (m11, 09/11: exato > começa > …).
  /// Tempo limite: sem resposta em 12 s a lupa chama o aoFalhar.
  Future<List<Map<String, dynamic>>> _pedirAoServidor(String query) async {
    final rows = await Supabase.instance.client.rpc(
      'search_products',
      params: {
        'query_text': query,
        'p_restaurant_id': widget.restaurantId,
        'max_results': 50,
      },
    ).timeout(const Duration(seconds: 12));
    final linhas = rows is List
        ? List<Map<String, dynamic>>.from(
            rows.whereType<Map<String, dynamic>>())
        : const <Map<String, dynamic>>[];
    // Imutável: a mesma lista fica na memória e pode voltar a ser mostrada.
    return List<Map<String, dynamic>>.unmodifiable(
        separarResultadosPesquisa(linhas).produtos);
  }

  PartnerProduct _resolveProduct(Map<String, dynamic> row) {
    return PartnerProduct(
      id: (row['id'] ?? '').toString(),
      restaurantId: (row['restaurant_id'] ?? '').toString(),
      name: (row['name'] ?? '').toString(),
      description: (row['description'] ?? '').toString(),
      price: (row['price'] as num?)?.toDouble() ?? 0.0,
      photoUrl: (row['photo_url'] ?? '').toString(),
      isAvailable: true,
      category: (row['category'] ?? '').toString(),
      categoryRoot: (row['category_root'] ?? '').toString(),
      ageRestricted: row['age_restricted'] == true,
    );
  }

  // ── M-C helpers (página Glovo) ─────────────────────────────────────────────

  void _syncSectionTabs(int count) {
    if (_sectionKeys.length == count) return;
    _sectionKeys = List.generate(count, (_) => GlobalKey());
    _sectionTabs?.dispose();
    _sectionTabs =
        count > 0 ? TabController(length: count, vsync: this) : null;
    if (_activeSection >= count) _activeSection = 0;
  }

  double? _revealOffsetOf(int index) {
    final ctx = _sectionKeys[index].currentContext;
    final render = ctx?.findRenderObject();
    if (render == null) return null;
    return RenderAbstractViewport.of(render)
        .getOffsetToReveal(render, 0)
        .offset;
  }

  void _scrollToSection(int index) {
    final reveal = _revealOffsetOf(index);
    if (reveal == null || !_menuScroll.hasClients) return;
    final target = (reveal - _kSectionTabsHeight)
        .clamp(0.0, _menuScroll.position.maxScrollExtent);
    setState(() => _activeSection = index);
    _tabTapScrolling = true;
    _menuScroll
        .animateTo(
          target,
          duration: const Duration(milliseconds: 350),
          curve: Curves.easeOutCubic,
        )
        .whenComplete(() => _tabTapScrolling = false);
  }

  void _onMenuScroll() {
    if (_tabTapScrolling || _sectionKeys.isEmpty || !_menuScroll.hasClients) {
      return;
    }
    final pixels = _menuScroll.position.pixels;
    var active = 0;
    for (var i = 0; i < _sectionKeys.length; i++) {
      final reveal = _revealOffsetOf(i);
      if (reveal == null) continue;
      if (pixels >= reveal - _kSectionTabsHeight - 12) active = i;
    }
    if (active != _activeSection) {
      setState(() => _activeSection = active);
      _sectionTabs?.animateTo(active);
    }
  }

  /// Mesma regra de preço do resto do ecrã: parceiro = preço puro;
  /// não-parceiro = markup runtime. B1 (2026-06-11): unificado em
  /// PricingService.applyMarkup SEM arredondar por unidade (o servidor
  /// arredonda a soma no fim — round unitário divergia ±1 cêntimo com
  /// quantidade > 1). basePrice = puro (product_lines.unit_price).
  void _addToCart(PartnerProduct product) {
    // Missão tamanhos-menu (04/12/2026): com qualquer grupo de opções
    // (tamanho, acompanhamentos, extras) abre-se a ficha; nunca se junta
    // sem escolher.
    if (product.hasRequiredOptions ||
        context.read<RestaurantStore>().temOpcoes(product.id)) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => ProductDetailScreen(
            product: product,
            isPartnerStore: widget.restaurant.isPartner,
          ),
        ),
      );
      return;
    }
    // Promoção ativa (adendo 5 · item 4): o preço de catálogo é o promocional,
    // o mesmo que o servidor cobra. Sem promoção é product.price, como sempre.
    final catalogo = PromocoesLoja.instance
        .precoDeCatalogo(product.restaurantId, product.id, product.price);
    context.read<CartStore>().addItem(CartItem(
          productId: product.id,
          name: product.name,
          price: PricingService.applyMarkup(catalogo, widget.restaurant.isPartner),
          basePrice: catalogo,
          ageRestricted: product.ageRestricted,
          depositUnits: product.depositUnits,
        ));
    showAddedToCartSnack(context, '{0} no carrinho'.trArgs([product.name]));
  }

  Widget _buildGlovoMenu(
    Map<String, List<PartnerProduct>> grouped,
    RestaurantStore restaurantStore,
  ) {
    final sections = grouped.entries.toList();
    _syncSectionTabs(sections.length);
    final model = restaurantStore.restaurantById(widget.restaurantId);
    final destaque = _produtoEmDestaque(grouped);

    return CustomScrollView(
      controller: _menuScroll,
      slivers: [
        SliverToBoxAdapter(
          child: _StoreHeader(
            model: model,
            fallbackName: widget.restaurant.name,
            isPartner: widget.restaurant.isPartner,
          ),
        ),
        // 04/11/2026: aviso da loja (about_text) no topo, ao entrar.
        SliverToBoxAdapter(child: AvisoDaLoja(restaurantId: widget.restaurantId)),
        // 05/12/2026: cartão de fidelidade — só aparece se a loja o ligou.
        if (widget.restaurant.isPartner)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: CartaoFidelidadeClienteBanner(
                  restaurantId: widget.restaurantId),
            ),
          ),
        if (destaque != null)
          SliverToBoxAdapter(
            child: ProdutoDestaqueLoja(
              product: destaque,
              rotulo: _destaque!.rotulo,
              isPartnerStore: widget.restaurant.isPartner,
              onAdd: () => _addToCart(destaque),
            ),
          ),
        SliverPersistentHeader(
          pinned: true,
          delegate: _SectionTabsDelegate(
            height: _kSectionTabsHeight,
            controller: _sectionTabs!,
            labels: [
              for (final e in sections)
                '${RestaurantMenuScreen._emojiFor(e.key)} ${e.key}',
            ],
            onTap: _scrollToSection,
          ),
        ),
        SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < sections.length; i++)
                _MenuSection(
                  key: _sectionKeys[i],
                  title:
                      '${RestaurantMenuScreen._emojiFor(sections[i].key)} ${sections[i].key}',
                  products: sections[i].value,
                  isPartnerStore: widget.restaurant.isPartner,
                  onAdd: _addToCart,
                  onSeeAll: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => _SectionProductsScreen(
                        restaurant: widget.restaurant,
                        categoryLabel:
                            '${RestaurantMenuScreen._emojiFor(sections[i].key)} ${sections[i].key}',
                        products: sections[i].value,
                      ),
                    ),
                  ),
                ),
              const SizedBox(height: 96),
            ],
          ),
        ),
      ],
    );
  }

  @override
  // 07/12/2026 (fecho-tudo, bloco A): a cara nova do cliente pendura-se por
  // cima do ecrã de sempre (só com `feature_cara_nova_cliente` e o visual v2).
  Widget build(BuildContext context) =>
      CaraNovaCliente(builder: _construir);

  Widget _construir(BuildContext context) {
    final cart = context.watch<CartStore>();
    final favorites = context.watch<FavoriteStore>();
    final restaurantStore = context.watch<RestaurantStore>();
    final caraNova = context.tema.ehCaraNova;

    final products = restaurantStore.partnerProductsForRestaurant(
      widget.restaurantId,
      onlyAvailable: true,
    );
    final grouped = RestaurantMenuScreen._groupByCategory(products);

    return Scaffold(
      backgroundColor: context.tema.fundo,
      floatingActionButton: const BoraClientFabs(),
      appBar: AppBar(
        title: Text(
          widget.restaurant.name,
          style: comLetraDeTitulo(
              context, const TextStyle(fontWeight: FontWeight.bold)),
        ),
        backgroundColor: context.tema.barraTopo,
        foregroundColor: context.tema.sobreBarraTopo,
        elevation: 0,
        // Cara nova: a barra é o verde escuro liso do tema (sem o gradiente).
        flexibleSpace: caraNova
            ? null
            : const DecoratedBox(
                decoration: BoxDecoration(gradient: AppColors.headerGradient),
              ),
        actions: [
          IconButton(
            // nota-90 B0.1: rótulo para o leitor de ecrã (TalkBack/VoiceOver).
            tooltip: favorites.isFavoriteStore(widget.restaurantId)
                ? 'Tirar dos favoritos'.tr
                : 'Guardar nos favoritos'.tr,
            onPressed: () =>
                favorites.toggleStore(widget.restaurantId),
            icon: AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              transitionBuilder: (child, anim) =>
                  ScaleTransition(scale: anim, child: child),
              child: Icon(
                favorites.isFavoriteStore(widget.restaurantId)
                    ? Icons.favorite
                    : Icons.favorite_border,
                key: ValueKey(favorites.isFavoriteStore(widget.restaurantId)),
                color:
                    favorites.isFavoriteStore(widget.restaurantId)
                        ? Colors.redAccent
                        : context.tema.sobreBarraTopo,
              ),
            ),
          ),
          _CartBadgeAction(totalItems: cart.totalItems),
        ],
      ),
      body: Column(
        children: [
          // "Em breve": banner fixo por baixo do cabeçalho. O cardápio
          // continua todo visível e navegável — só não aceita pedidos.
          if (cart.vendorComingSoon)
            ComingSoonBanner(text: cart.vendorComingSoonText),
          // Pausa do parceiro (04/10): "Fechada temporariamente — volta às".
          BannerPausaLoja(restaurantId: widget.restaurantId),
          // 26/10 (item 4): fora de horário, "Fechado · abre às …" no topo.
          if (context.watch<RestaurantStore>().restaurantById(widget.restaurantId)
              case final loja?) ...[
            FaixaLojaFechada(loja: loja),
            // nota-90 B21: próximo dia especial (Natal, horário diferente).
            AvisoDiaEspecial(
              loja: loja,
              margem: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            ),
          ],
          // Festas: aviso prévio das encomendas, sempre visível na loja.
          if (cart.vendorIsFestas)
            Container(
              width: double.infinity,
              color: const Color(0xFFFDF2F8),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Text(
                'Encomendas com {0} dia de antecedência · itens "Na hora" saem já'.trArgs([kFestasAvisoDias]),
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF9D174D),
                ),
              ),
            ),
          // ── Search bar (2026-06-05) ─────────────────────────────────────
          Container(
            color: context.tema.superficie,
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: TextField(
              controller: _searchController,
              onChanged: (v) {
                setState(() => _searchQuery = v);
                _scheduleRpcSearch(v);
                _registo.aoEscrever(v);
              },
              onSubmitted: _registo.registarJa,
              decoration: InputDecoration(
                hintText: 'Buscar no menu...'.tr,
                hintStyle: TextStyle(color: context.tema.pedra400),
                prefixIcon: Icon(Icons.search, color: context.tema.pedra400),
                suffixIcon: _searchQuery.isNotEmpty
                    ? IconButton(
                        tooltip: 'Limpar pesquisa'.tr,
                        icon: const Icon(Icons.clear),
                        onPressed: () {
                          _searchController.clear();
                          _lupa.parar();
                          setState(() {
                            _searchQuery = '';
                            _rpcRows = const [];
                            _rpcLoading = false;
                          });
                        },
                      )
                    : null,
                filled: true,
                // v1: o cinzento de hoje. No v2 segue o tema (quente; e no
                // escuro o que se escreve tem de se ler).
                fillColor: context.tema.ehV2
                    ? context.tema.superficie2
                    : const Color(0xFFF0F0F0),
                contentPadding: const EdgeInsets.symmetric(vertical: 0),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(context.tema.raioMd),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),

          if (letrasDaPesquisa(_searchQuery) >= kLetrasProdutos) ...[
            // ── Search mode: RPC results ────────────────────────────────
            Expanded(
              child: _rpcLoading && _rpcRows.isEmpty
                  ? const Center(
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : _rpcRows
                          .where((r) => (r['result_type'] ?? '') == 'product')
                          .isEmpty
                      ? (_rpcQuery != null &&
                              _rpcQuery == _searchQuery.trim() &&
                              !_rpcLoading)
                          // m11 (09/11): nunca beco sem saída.
                          ? PesquisaSemResultado(
                              termo: _searchQuery,
                              loja: widget.restaurant.name,
                            )
                          : const SizedBox.shrink()
                      : ListView.builder(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          itemCount: _rpcRows
                              .where(
                                  (r) => (r['result_type'] ?? '') == 'product')
                              .length,
                          itemBuilder: (context, index) {
                            final productRows = _rpcRows
                                .where(
                                    (r) => (r['result_type'] ?? '') == 'product')
                                .toList();
                            final p = _resolveProduct(productRows[index]);
                            return ListTile(
                              leading: ClipRRect(
                                borderRadius: BorderRadius.circular(context.tema.raioSm),
                                child: p.photoUrl.isNotEmpty
                                    ? FotoRede(p.photoUrl,
                                        largura: 48, altura: 48)
                                    : Container(
                                        width: 48,
                                        height: 48,
                                        color: context.tema.pedra200,
                                        child: Icon(
                                            Icons.fastfood_outlined,
                                            size: 22,
                                            color: context.tema.pedra500),
                                      ),
                              ),
                              title: Text(p.name,
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 14)),
                              subtitle: PrecoComPromocao(
                                restaurantId: widget.restaurantId,
                                productId: p.id,
                                isPartnerStore: widget.restaurant.isPartner,
                                estiloPreco: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: context.tema.marcaTexto),
                                semPromocao: Text(
                                    // B1: exibido = cobrado (markup runtime).
                                    // Ao peso: "desde €X · €Y/kg".
                                    p.soldByWeight
                                        ? '${WeightPriceText.priceLabel(PricingService.applyMarkup(p.price, widget.restaurant.isPartner), true)} · ${WeightPriceText.perKgLabel(PricingService.applyMarkup(p.price, widget.restaurant.isPartner))}'
                                        : eur(PricingService.applyMarkup(p.price, widget.restaurant.isPartner)),
                                    style: const TextStyle(fontSize: 13)),
                              ),
                              onTap: () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                    builder: (_) => ProductDetailScreen(
                                          product: p,
                                          isPartnerStore:
                                              widget.restaurant.isPartner,
                                        )),
                              ),
                            );
                          },
                        ),
            ),
          ] else if (modoDaLupa(_searchQuery) == ModoLupa.sugestoes) ...[
            // ── 1-2 letras: sugestões do menu (lupa-sugestoes 17/11) ────
            Expanded(
              child: LupaSugestoesPainel(
                texto: _searchQuery,
                restaurantId: widget.restaurantId,
                aoEscolher: _escolherSugestao,
              ),
            ),
          ] else ...[
            // ── Browse mode: reservar mesa + normal menu ────────────────
            // BR §14.10 — botão "Reservar mesa" só aparece quando o parceiro
            // activa reservas no painel. Default: oculto.
            // BUG fix pós-takeaway (2026-05-14): se cliente veio pelo fluxo
            // takeaway (Ir buscar), esconder também.
            Builder(builder: (context) {
              final model =
                  restaurantStore.restaurantById(widget.restaurantId);
              if (model == null || !model.reservationsEnabled) {
                return const SizedBox.shrink();
              }
              if (cart.serviceType == OrderServiceType.takeaway) {
                return const SizedBox.shrink();
              }
              return Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () {
                      // "Em breve": a reserva cobra €3 de sinal — não entrar no
                      // fluxo (o mesmo guarda das opções e da lista).
                      if (model.comingSoon) {
                        showComingSoonBlockedSnackBar(context, reserva: true);
                        return;
                      }
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => ReservationAvailabilityScreen(
                            restaurantId: model.id,
                            restaurantName: model.name,
                            restaurantPhotoUrl: model.photoUrl,
                          ),
                        ),
                      );
                    },
                    icon: const Icon(Icons.event_seat_outlined),
                    label: Text('Reservar mesa'.tr),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: context.tema.marcaTexto,
                      side: BorderSide(color: context.tema.marca),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(context.tema.raioMd),
                      ),
                    ),
                  ),
                ),
              );
            }),
            Expanded(
              child: grouped.isEmpty && widget.restaurant.menu.isEmpty
                  ? _EmptyMenu()
                  : grouped.isEmpty
                      // Fallback: flat MenuItem list (no Supabase products yet)
                      ? ListView.builder(
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                          itemCount: widget.restaurant.menu.length,
                          itemBuilder: (context, index) {
                            final item = widget.restaurant.menu[index];
                            final favKey =
                                'menu_${widget.restaurant.name}_${item.name}';
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: _LegacyMenuItemCard(
                                item: item,
                                // B1: exibido = cobrado também no fallback.
                                displayPrice: PricingService.applyMarkup(
                                    item.price, widget.restaurant.isPartner),
                                isFavorite: favorites.isFavorite(favKey),
                                primaryColor:
                                    Theme.of(context).colorScheme.primary,
                                onFavorite: () => favorites.toggle(favKey),
                                onAdd: () {
                                  // Sessão 4C: remover fallback `?? item.name`.
                                  // BusinessMapper sempre passa product.id real
                                  // (Bug-B fix 2026-04-30).
                                  final productId = item.productId;
                                  if (productId == null ||
                                      productId.isEmpty) {
                                    throw StateError(
                                        'MenuItem sem productId: ${item.name}');
                                  }
                                  // 04/12/2026: com opções o "+" abre a
                                  // ficha; nunca junta sem escolher.
                                  final lojaStore =
                                      context.read<RestaurantStore>();
                                  if (lojaStore.temOpcoes(productId)) {
                                    final produto =
                                        lojaStore.produtoPorId(productId);
                                    if (produto != null) {
                                      Navigator.push(
                                        context,
                                        MaterialPageRoute(
                                          builder: (_) => ProductDetailScreen(
                                            product: produto,
                                            isPartnerStore:
                                                widget.restaurant.isPartner,
                                          ),
                                        ),
                                      );
                                    }
                                    return;
                                  }
                                  // B1 (2026-06-11): caminho legacy não
                                  // aplicava markup não-parceiro (BusinessMapper
                                  // passa products.price puro) — display e
                                  // carrinho ficavam abaixo do cobrado.
                                  context
                                      .read<CartStore>()
                                      .addItem(CartItem(
                                          productId: productId,
                                          name: item.name,
                                          price: PricingService.applyMarkup(
                                              item.price,
                                              widget.restaurant.isPartner),
                                          basePrice: item.price));
                                  showAddedToCartSnack(
                                      context, '{0} no carrinho'.trArgs([item.name]));
                                },
                              ),
                            );
                          },
                        )
                      // ── Página Glovo (M-C 2026-06-10): header de loja
                      // + tabs sticky + secções com carrosséis horizontais.
                      : _buildGlovoMenu(grouped, restaurantStore),
            ),
          ],

          // ── Ver carrinho button ────────────────────────────────────────
          if (cart.items.isNotEmpty)
            SafeArea(
              top: false,
              minimum: const EdgeInsets.fromLTRB(
                  Spacing.lg, Spacing.sm, Spacing.lg, Spacing.lg),
              // Cara nova: "Ver carrinho" é o botão principal da loja, o
              // ÚNICO laranja do ecrã. O mesmo botão, no mesmo sítio.
              child: caraNova
                  ? BoraAccentButton(
                      key: const Key('loja_ver_carrinho'),
                      label: 'Ver carrinho · {0} €'.trArgs([cart.total.toStringAsFixed(2).replaceAll('.', ',')]),
                      icon: Icons.shopping_cart,
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => const CartScreen()),
                      ),
                    )
                  : BoraPrimaryButton(
                label: 'Ver carrinho · {0} €'.trArgs([cart.total.toStringAsFixed(2).replaceAll('.', ',')]),
                icon: Icons.shopping_cart,
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const CartScreen()),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// Componente reutilizável: ícone do carrinho com badge numérico.
class _CartBadgeAction extends StatelessWidget {
  const _CartBadgeAction({required this.totalItems});

  final int totalItems;

  @override
  Widget build(BuildContext context) {
    return Stack(
      alignment: Alignment.center,
      children: [
        IconButton(
          tooltip: 'Ver carrinho'.tr,
          icon: const Icon(Icons.shopping_cart_outlined),
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const CartScreen()),
          ),
        ),
        if (totalItems > 0)
          Positioned(
            top: 8,
            right: 8,
            child: IgnorePointer(
              // Cara nova: o laranja fica só no botão principal; o número do
              // carrinho passa a branco com letra verde.
              child: CircleAvatar(
                radius: 8,
                backgroundColor: context.tema.ehCaraNova
                    ? context.tema.sobreBarraTopo
                    : context.tema.destaque,
                child: Text(
                  '$totalItems',
                  style: TextStyle(
                    fontSize: 10,
                    color: context.tema.ehCaraNova
                        ? context.tema.barraTopo
                        : context.tema.sobreDestaque,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

// ─── Store header (M-C 2026-06-10 — padrão Glovo: capa + logo + métricas) ────

class _StoreHeader extends StatelessWidget {
  const _StoreHeader({
    required this.model,
    required this.fallbackName,
    required this.isPartner,
  });

  final RestaurantModel? model;
  final String fallbackName;
  final bool isPartner;

  @override
  Widget build(BuildContext context) {
    // C6 (29/10/2026): o modo ocupado do parceiro só soma tempo (e mostra o aviso)
    // com o interruptor ligado; desligado (de fábrica) o corpo é o de sempre.
    // nota-90 · B15: com os TEMPOS JUSTOS ligados o tempo é a promessa do
    // servidor, em intervalo e com a hora ("35–45 min · até às 13:10");
    // desligados (de fábrica) `promessa` vem a null e fica o tempo de sempre.
    return ModoOcupadoLigado(
      builder: (context, ocupadoLigado) => PromessaEntregaDaLoja(
        restaurantId: model?.id,
        cliente: context.watch<CartStore>().deliveryLocation,
        builder: (context, promessa) =>
            _corpo(context, ocupadoLigado, promessa),
      ),
    );
  }

  Widget _corpo(
      BuildContext context, bool ocupadoLigado, PromessaEntrega? promessa) {
    final cart = context.watch<CartStore>();
    final store = context.watch<RestaurantStore>();

    final name = model?.name ?? fallbackName;
    final hero = model?.heroImageUrl ?? '';
    final logo = model?.photoUrl ?? '';

    final client = cart.deliveryLocation;
    final pickup = model?.location;
    final distanceKm = OrderEtaService.distanceKmBetween(client, pickup);
    final extraOcupado =
        ocupadoLigado ? (model?.extraOcupadoEm(DateTime.now()) ?? 0) : 0;
    final window = OrderEtaService.deliveryWindowMinutes(
      clientLocation: client,
      restaurantLocation: pickup,
      extraMinutes: extraOcupado,
    );
    final fee = distanceKm == null
        ? null
        : PricingService.estimatedDeliveryFee(
            distanceKm: distanceKm,
            isPartner: isPartner,
          );
    // `model` é campo (não promove com o null-check) — bang seguro sob o guard.
    // nota-90 · B6: sem as avaliações carregadas na loja, vale a média que já vem na lista.
    final rating = model == null
        ? null
        : (store.avgRatingFor(model!.id) ?? model!.avgRating);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Stack(
          clipBehavior: Clip.none,
          children: [
            SizedBox(
              height: 150,
              width: double.infinity,
              child: hero.isNotEmpty
                  ? CachedNetworkImage(
                      imageUrl: hero,
                      fit: BoxFit.cover,
                      fadeInDuration: const Duration(milliseconds: 120),
                      placeholder: (_, __) => const _HeaderFallback(),
                      errorWidget: (_, __, ___) => const _HeaderFallback(),
                    )
                  : const _HeaderFallback(),
            ),
            Positioned(
              left: 16,
              bottom: -28,
              child: Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  color: context.tema.superficie,
                  shape: BoxShape.circle,
                  boxShadow: context.tema.sombraCartao,
                ),
                child: ClipOval(
                  child: SizedBox(
                    width: 56,
                    height: 56,
                    child: logo.isNotEmpty
                        ? CachedNetworkImage(
                            imageUrl: logo,
                            fit: BoxFit.cover,
                            errorWidget: (_, __, ___) =>
                                _LogoFallback(name: name),
                          )
                        : _LogoFallback(name: name),
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 36),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(
            name,
            style: comLetraDeTitulo(
              context,
              TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w800,
                color: context.tema.tintaForte,
              ),
            ),
          ),
        ),
        const SizedBox(height: 6),
        if (context.tema.ehCaraNova)
          // Cara nova: Nota · Chega · Entrega em três caixinhas e, com o
          // pedido em grupo ligado, "Pedir em grupo com amigos". Os valores
          // são os mesmos de sempre (mesma nota, mesma promessa, mesma taxa).
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: CaixaMetricaLoja(
                        rotulo: 'Nota'.tr,
                        valor: rating != null && model != null
                            ? FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: NotaLojaAvaliacoes(
                                  restaurantId: model!.id,
                                  restaurantName: name,
                                  media: rating,
                                  total: model!.ratingsCount,
                                ),
                              )
                            : const Text('—'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: CaixaMetricaLoja(
                        rotulo: 'Chega'.tr,
                        valor: Text(
                          (model?.fechadaParaCliente ?? false)
                              ? model!.faixaFechada
                              : promessa != null
                                  ? textoPromessa(promessa.deMin,
                                      promessa.ateMin, DateTime.now())
                                  : window != null
                                      ? '{0}-{1} min'
                                          .trArgs([window.$1, window.$2])
                                      : '—',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: CaixaMetricaLoja(
                        rotulo: 'Entrega'.tr,
                        valor: Text(fee != null ? eur(fee) : '—'),
                      ),
                    ),
                  ],
                ),
                if (model != null)
                  BotaoPedirEmGrupoLoja(
                    restaurantId: model!.id,
                    lojaNome: name,
                  ),
              ],
            ),
          )
        else
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Wrap(
            spacing: 12,
            runSpacing: 4,
            children: [
              // nota-90 · B6: tocar na nota abre as avaliações da loja (com o
              // interruptor desligado é só a nota, como antes).
              if (rating != null && model != null)
                NotaLojaAvaliacoes(
                  restaurantId: model!.id,
                  restaurantName: name,
                  media: rating,
                  total: model!.ratingsCount,
                ),
              // 26/10 (item 4): loja fechada nunca mostra tempo de entrega.
              if (model?.fechadaParaCliente ?? false)
                _HeaderChip(
                  icon: Icons.schedule,
                  label: model!.faixaFechada,
                )
              else if (promessa != null)
                _HeaderChip(
                  icon: Icons.schedule,
                  label: textoPromessa(
                      promessa.deMin, promessa.ateMin, DateTime.now()),
                )
              else if (window != null)
                _HeaderChip(
                  icon: Icons.schedule,
                  label: '{0}-{1} min'.trArgs([window.$1, window.$2]),
                ),
              if (fee != null)
                _HeaderChip(
                  icon: Icons.delivery_dining,
                  label: eur(fee),
                ),
            ],
          ),
        ),
        // C6: loja em modo ocupado → o tempo de cima já vem maior; avisa porquê.
        if (extraOcupado > 0 && !(model?.fechadaParaCliente ?? false))
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 6, 16, 0),
            child: AvisoTempoMaior(),
          ),
        // Entrega grátis a partir de X € (28/10/2026): parceira ou não, quando
        // a loja tem o mínimo. Quem vai buscar não paga entrega — não se mostra.
        if (!cart.isTakeaway)
          EntregaGratisDaLoja(
            restaurantId: model?.id ?? cart.vendorRestaurantId,
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
          ),
        const SizedBox(height: 10),
      ],
    );
  }
}

class _HeaderChip extends StatelessWidget {
  const _HeaderChip({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: context.tema.textoSecundario),
        const SizedBox(width: 3),
        Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: context.tema.texto,
          ),
        ),
      ],
    );
  }
}

class _HeaderFallback extends StatelessWidget {
  const _HeaderFallback();

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(gradient: AppColors.headerGradient),
      alignment: Alignment.center,
      child: const Icon(
        Icons.storefront_outlined,
        size: 42,
        color: Colors.white70,
      ),
    );
  }
}

class _LogoFallback extends StatelessWidget {
  const _LogoFallback({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: context.tema.marcaLavada,
      alignment: Alignment.center,
      child: Text(
        name.isEmpty ? '?' : name.substring(0, 1).toUpperCase(),
        style: TextStyle(
          fontSize: 22,
          fontWeight: FontWeight.w800,
          color: context.tema.marcaTexto,
        ),
      ),
    );
  }
}

// ─── Sticky section tabs (M-C) ───────────────────────────────────────────────

class _SectionTabsDelegate extends SliverPersistentHeaderDelegate {
  const _SectionTabsDelegate({
    required this.height,
    required this.controller,
    required this.labels,
    required this.onTap,
  });

  final double height;
  final TabController controller;
  final List<String> labels;
  final ValueChanged<int> onTap;

  @override
  double get minExtent => height;

  @override
  double get maxExtent => height;

  @override
  Widget build(
      BuildContext context, double shrinkOffset, bool overlapsContent) {
    return Material(
      color: context.tema.superficie,
      elevation: overlapsContent ? 2 : 0,
      child: TabBar(
        controller: controller,
        isScrollable: true,
        tabAlignment: TabAlignment.start,
        onTap: onTap,
        labelColor: context.tema.marcaTexto,
        unselectedLabelColor: context.tema.textoSecundario,
        indicatorColor: context.tema.marcaTexto,
        indicatorWeight: 3,
        dividerColor: Colors.transparent,
        labelStyle:
            const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
        unselectedLabelStyle:
            const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
        tabs: [for (final l in labels) Tab(text: l)],
      ),
    );
  }

  @override
  bool shouldRebuild(_SectionTabsDelegate oldDelegate) =>
      oldDelegate.controller != controller ||
      oldDelegate.height != height ||
      !listEquals(oldDelegate.labels, labels);
}

// ─── Secção com carrossel horizontal (M-C — padrão Glovo) ────────────────────

class _MenuSection extends StatelessWidget {
  const _MenuSection({
    super.key,
    required this.title,
    required this.products,
    required this.isPartnerStore,
    required this.onAdd,
    required this.onSeeAll,
  });

  final String title;
  final List<PartnerProduct> products;
  final bool isPartnerStore;
  final void Function(PartnerProduct) onAdd;
  final VoidCallback onSeeAll;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 18, 8, 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: comLetraDeTitulo(
                    context,
                    TextStyle(
                      fontSize: 16.5,
                      fontWeight: FontWeight.w800,
                      color: context.tema.tintaForte,
                    ),
                  ),
                ),
              ),
              TextButton(
                onPressed: onSeeAll,
                child: Text(
                  'Ver todos'.tr,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: context.tema.marcaTexto,
                  ),
                ),
              ),
            ],
          ),
        ),
        AlturaCarrosselPromocao(
          restaurantId: products.isEmpty ? '' : products.first.restaurantId,
          produtosIds: [for (final p in products) p.id],
          altura: 210,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            itemCount: products.length,
            itemBuilder: (context, i) => Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: _GlovoProductCard(
                product: products[i],
                isPartnerStore: isPartnerStore,
                onAdd: () => onAdd(products[i]),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

// ─── Product card vertical do carrossel (M-C) ────────────────────────────────

class _GlovoProductCard extends StatelessWidget {
  const _GlovoProductCard({
    required this.product,
    required this.isPartnerStore,
    required this.onAdd,
  });

  final PartnerProduct product;
  final bool isPartnerStore;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    // Mesma regra de display do _SectionProductCard: exibido = cobrado
    // (B1: fonte única PricingService.applyMarkup).
    final displayPrice =
        PricingService.applyMarkup(product.price, isPartnerStore);
    final comingSoon = context.watch<CartStore>().vendorBlocksAddToCart;
    // Loja fora de horario: o botao fica desativado e diz que esta fechada,
    // em vez de convidar a pedir.
    final fechada = context.watch<CartStore>().lojaFechada;
    final avisoFechada = context.watch<CartStore>().avisoLojaFechada;
    // Missão tamanhos-menu: o conjunto do store também conta (o produto pode
    // ter sido montado antes de ele estar cheio).
    final temOpcoes = product.hasRequiredOptions ||
        context.select<RestaurantStore, bool>(
            (s) => s.temOpcoes(product.id));

    void openDetail() => Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => ProductDetailScreen(
              product: product,
              isPartnerStore: isPartnerStore,
            ),
          ),
        );

    return SizedBox(
      width: 142,
      child: Material(
        color: context.tema.superficie,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: openDetail,
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              boxShadow: context.tema.sombraCartao,
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    height: 104,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        product.photoUrl.isNotEmpty
                            ? CachedNetworkImage(
                                imageUrl: product.photoUrl,
                                fit: BoxFit.cover,
                                // 03/12/2026 (Bloco 4): no tamanho do cartão.
                                memCacheWidth: FotoRede.larguraEmMemoria(
                                    180,
                                    MediaQuery.devicePixelRatioOf(context)),
                                fadeInDuration:
                                    const Duration(milliseconds: 120),
                                placeholder: (_, __) =>
                                    const _CardImageFallback(),
                                errorWidget: (_, __, ___) =>
                                    const _CardImageFallback(),
                              )
                            : const _CardImageFallback(),
                        // Missão maiores-18: "+18" no canto da foto.
                        if (product.ageRestricted)
                          const Positioned(
                            bottom: 6,
                            left: 6,
                            child: Maior18Badge(),
                          ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            product.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: context.tema.tintaForte,
                            ),
                          ),
                          _ResumoOpcoesProduto(product: product),
                          const Spacer(),
                          Row(
                            children: [
                              // Depósito Volta (09/11/2026): nota curta.
                              Expanded(
                                child: DepositoVoltaNota.porBaixoDoPreco(
                                  unidades: product.depositUnits,
                                  preco: PrecoComPromocao(
                                    restaurantId: product.restaurantId,
                                    productId: product.id,
                                    isPartnerStore: isPartnerStore,
                                    estiloPreco: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w700,
                                      color: context.tema.marcaTexto,
                                    ),
                                    semPromocao: WeightPriceText(
                                      displayPrice:
                                          product.price > 0 ? displayPrice : 0,
                                      soldByWeight: product.soldByWeight,
                                      unavailableLabel: 'Sem preço',
                                      style: TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w700,
                                        color: product.price > 0
                                            ? context.tema.marcaTexto
                                            : context.tema.pedra500,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              InkWell(
                                borderRadius: BorderRadius.circular(context.tema.raioSm),
                                // Com opções obrigatórias o "+" abre o
                                // detalhe (escolher menu/extras); sem opções
                                // adiciona direto — regra _SectionProductCard.
                                onTap: fechada
                                    ? () => showLojaFechadaSnackBar(
                                        context, avisoFechada)
                                    : comingSoon
                                    ? () =>
                                        showComingSoonBlockedSnackBar(context)
                                    : (temOpcoes
                                        ? openDetail
                                        : onAdd),
                                child: Container(
                                  width: 28,
                                  height: 28,
                                  decoration: BoxDecoration(
                                    color: (comingSoon || fechada)
                                        ? context.tema.pedra400
                                        : context.tema.marca,
                                    borderRadius: BorderRadius.circular(context.tema.raioSm),
                                  ),
                                  child: Icon(
                                    Icons.add,
                                    size: 16,
                                    color: context.tema.sobreMarca,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Resumo das opções obrigatórias por baixo do nome do prato ("Pequena ·
/// Média · Grande"), para o cliente ver no menu que há tamanhos (missão
/// tamanhos-menu, 04/12/2026). Nada nos artigos ao peso nem sem resumo.
class _ResumoOpcoesProduto extends StatelessWidget {
  const _ResumoOpcoesProduto({required this.product});

  final PartnerProduct product;

  @override
  Widget build(BuildContext context) {
    final resumo = context.select<RestaurantStore, String>(
        (s) => s.resumoOpcoes(product.id));
    if (product.soldByWeight || resumo.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Text(
        resumo,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w500,
          color: context.tema.pedra600,
        ),
      ),
    );
  }
}

class _CardImageFallback extends StatelessWidget {
  const _CardImageFallback();

  @override
  Widget build(BuildContext context) {
    return Container(
      color: context.tema.superficie2,
      alignment: Alignment.center,
      child: Icon(
        Icons.fastfood_rounded,
        size: 30,
        color: context.tema.pedra400,
      ),
    );
  }
}

// ─── Section products screen (Ecrã 2) ────────────────────────────────────────

class _SectionProductsScreen extends StatelessWidget {
  const _SectionProductsScreen({
    required this.restaurant,
    required this.categoryLabel,
    required this.products,
  });

  final Restaurant restaurant;
  final String categoryLabel;
  final List<PartnerProduct> products;

  @override
  Widget build(BuildContext context) {
    final cart = context.watch<CartStore>();
    final primaryColor = Theme.of(context).colorScheme.primary;

    void addToCart(PartnerProduct product) {
      // 04/12/2026: com opções (obrigatórias ou não) abre a ficha.
      if (product.hasRequiredOptions ||
          context.read<RestaurantStore>().temOpcoes(product.id)) {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => ProductDetailScreen(
              product: product,
              isPartnerStore: restaurant.isPartner,
            ),
          ),
        );
        return;
      }
      // B1 (2026-06-11): fonte única applyMarkup (sem round unitário) +
      // basePrice puro para product_lines.unit_price.
      // Promoção ativa (adendo 5 · item 4): catálogo = preço promocional.
      final catalogo = PromocoesLoja.instance
          .precoDeCatalogo(product.restaurantId, product.id, product.price);
      context.read<CartStore>().addItem(CartItem(
            productId: product.id,
            name: product.name,
            price: PricingService.applyMarkup(catalogo, restaurant.isPartner),
            basePrice: catalogo,
            ageRestricted: product.ageRestricted,
            depositUnits: product.depositUnits,
          ));
      showAddedToCartSnack(context, '{0} no carrinho'.trArgs([product.name]));
    }

    return Scaffold(
      backgroundColor: context.tema.fundo,
      appBar: AppBar(
        title: Text(
          categoryLabel,
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        backgroundColor: context.tema.barraTopo,
        foregroundColor: context.tema.sobreBarraTopo,
        elevation: 0,
        flexibleSpace: const DecoratedBox(
          decoration: BoxDecoration(gradient: AppColors.headerGradient),
        ),
        actions: [
          _CartBadgeAction(totalItems: cart.totalItems),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
              itemCount: products.length,
              itemBuilder: (context, i) {
                final product = products[i];
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _SectionProductCard(
                    product: product,
                    primaryColor: primaryColor,
                    isPartnerStore: restaurant.isPartner,
                    onAdd: () => addToCart(product),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => ProductDetailScreen(
                          product: product,
                          isPartnerStore: restaurant.isPartner,
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          if (cart.items.isNotEmpty)
            SafeArea(
              top: false,
              minimum: const EdgeInsets.fromLTRB(
                  Spacing.lg, Spacing.sm, Spacing.lg, Spacing.lg),
              child: BoraPrimaryButton(
                label: 'Ver carrinho · {0} €'.trArgs([cart.total.toStringAsFixed(2).replaceAll('.', ',')]),
                icon: Icons.shopping_cart,
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const CartScreen()),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// ─── Section product card ─────────────────────────────────────────────────────

class _SectionProductCard extends StatelessWidget {
  const _SectionProductCard({
    required this.product,
    required this.primaryColor,
    required this.isPartnerStore,
    required this.onAdd,
    required this.onTap,
  });

  final PartnerProduct product;
  final Color primaryColor;
  final bool isPartnerStore;
  final VoidCallback onAdd;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final comingSoon = context.watch<CartStore>().vendorBlocksAddToCart;
    // Loja fora de horario: o botao fica desativado e diz que esta fechada,
    // em vez de convidar a pedir.
    final fechada = context.watch<CartStore>().lojaFechada;
    final avisoFechada = context.watch<CartStore>().avisoLojaFechada;
    // Missão tamanhos-menu: o conjunto do store também conta.
    final temOpcoes = product.hasRequiredOptions ||
        context.select<RestaurantStore, bool>(
            (s) => s.temOpcoes(product.id));
    return Material(
      color: context.tema.superficie,
      borderRadius: BorderRadius.circular(context.tema.raioLg),
      child: InkWell(
        borderRadius: BorderRadius.circular(context.tema.raioLg),
        onTap: onTap,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(context.tema.raioLg),
            boxShadow: context.tema.sombraCartao,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                Stack(
                  children: [
                    _ProductThumbnail(photoUrl: product.photoUrl),
                    // Missão maiores-18: "+18" no canto da miniatura.
                    if (product.ageRestricted)
                      const Positioned(
                        bottom: 2,
                        left: 2,
                        child: Maior18Badge(small: true),
                      ),
                  ],
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        product.name,
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
                          color: context.tema.tintaForte,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (product.description.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          product.description,
                          style: TextStyle(
                              fontSize: 12, color: Colors.grey.shade500),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                      _ResumoOpcoesProduto(product: product),
                      // nota-90 · B6: um dos (até 3) pratos mais gostados da loja.
                      EtiquetaMaisGostadoSe(
                          restaurantId: product.restaurantId,
                          productId: product.id),
                      // Etiquetas do menu (adendo 4 · item 5).
                      EtiquetasDietaChips(
                          etiquetas: product.dietTags, compacto: true),
                      const SizedBox(height: 4),
                      // B1: fonte única applyMarkup (exibido = cobrado).
                      PrecoComPromocao(
                        restaurantId: product.restaurantId,
                        productId: product.id,
                        isPartnerStore: isPartnerStore,
                        compacto: false,
                        estiloPreco: TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 14,
                          color: primaryColor,
                        ),
                        semPromocao: WeightPriceText(
                          displayPrice: product.price > 0
                              ? PricingService.applyMarkup(
                                  product.price, isPartnerStore)
                              : 0,
                          soldByWeight: product.soldByWeight,
                          unavailableLabel: 'Preço indisponível',
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 14,
                            color:
                                product.price > 0 ? primaryColor : context.tema.pedra500,
                          ),
                        ),
                      ),
                      // Depósito Volta (09/11/2026): à parte do preço, por lei.
                      DepositoVoltaNota(
                        unidades: product.depositUnits,
                        margem: const EdgeInsets.only(top: 2),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Container(
                  decoration: BoxDecoration(
                    color: (comingSoon || fechada)
                        ? context.tema.pedra400
                        : primaryColor,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(10),
                      // Se o produto tem grupos de opção obrigatórios (bebida,
                      // tamanho, acompanhamento...), o "+" abre o detalhe para
                      // o cliente escolher — não adiciona direto. Produtos sem
                      // opções obrigatórias (mercados, bebidas avulsas) seguem
                      // a adicionar direto.
                      onTap: fechada
                          ? () => showLojaFechadaSnackBar(context, avisoFechada)
                          : comingSoon
                          ? () => showComingSoonBlockedSnackBar(context)
                          : (temOpcoes ? onTap : onAdd),
                      child: Padding(
                        padding: const EdgeInsets.all(7),
                        child: Icon(Icons.add,
                            size: 18,
                            color: context.tema.sobreAcao,
                            semanticLabel: 'Adicionar'.tr),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ─── Product image thumbnail ───────────────────────────────────────────────────

class _ProductThumbnail extends StatelessWidget {
  const _ProductThumbnail({required this.photoUrl});

  final String photoUrl;

  @override
  Widget build(BuildContext context) {
    if (photoUrl.isNotEmpty) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: SizedBox(
          width: 64,
          height: 64,
          child: CachedNetworkImage(
            imageUrl: photoUrl,
            fit: BoxFit.cover,
            // 03/12/2026 (Bloco 4): no tamanho do cartão.
            memCacheWidth: FotoRede.larguraEmMemoria(
                180, MediaQuery.devicePixelRatioOf(context)),
            fadeInDuration: const Duration(milliseconds: 120),
            placeholder: (_, __) => _FoodPlaceholder(),
            errorWidget: (_, __, ___) => _FoodPlaceholder(),
          ),
        ),
      );
    }
    return _FoodPlaceholder();
  }
}

class _FoodPlaceholder extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      width: 64,
      height: 64,
      decoration: BoxDecoration(
        color: context.tema.pedra100,
        borderRadius: BorderRadius.circular(10),
      ),
      alignment: Alignment.center,
      child:
          Icon(Icons.fastfood_rounded, size: 28, color: context.tema.pedra400),
    );
  }
}

// ─── Legacy menu item card (fallback, no image) ────────────────────────────────

class _LegacyMenuItemCard extends StatelessWidget {
  const _LegacyMenuItemCard({
    required this.item,
    required this.displayPrice,
    required this.isFavorite,
    required this.primaryColor,
    required this.onFavorite,
    required this.onAdd,
  });

  final MenuItem item;

  /// Preço exibido = preço cobrado (markup runtime em não-parceiro — B1).
  final double displayPrice;
  final bool isFavorite;
  final Color primaryColor;
  final VoidCallback onFavorite;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final comingSoon = context.watch<CartStore>().vendorBlocksAddToCart;
    // Loja fora de horario: o botao fica desativado e diz que esta fechada,
    // em vez de convidar a pedir.
    final fechada = context.watch<CartStore>().lojaFechada;
    final avisoFechada = context.watch<CartStore>().avisoLojaFechada;
    void tapAdd() => fechada
        ? showLojaFechadaSnackBar(context, avisoFechada)
        : comingSoon
            ? showComingSoonBlockedSnackBar(context)
            : onAdd();
    return Material(
      color: context.tema.superficie,
      borderRadius: BorderRadius.circular(context.tema.raioLg),
      child: InkWell(
        borderRadius: BorderRadius.circular(context.tema.raioLg),
        onTap: tapAdd,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(context.tema.raioLg),
            boxShadow: context.tema.sombraCartao,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.name,
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 15,
                          color: context.tema.tintaForte,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        eur(displayPrice),
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 14,
                          color: primaryColor,
                        ),
                      ),
                    ],
                  ),
                ),
                GestureDetector(
                  onTap: onFavorite,
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 200),
                    transitionBuilder: (child, anim) =>
                        ScaleTransition(scale: anim, child: child),
                    child: Icon(
                      isFavorite ? Icons.favorite : Icons.favorite_border,
                      key: ValueKey(isFavorite),
                      size: 20,
                      color: isFavorite ? context.tema.erroVivo : context.tema.pedra400,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Container(
                  decoration: BoxDecoration(
                    color: (comingSoon || fechada)
                        ? context.tema.pedra400
                        : primaryColor,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: tapAdd,
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: Icon(Icons.add, size: 20, color: context.tema.sobreAcao),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ─── Empty menu state ──────────────────────────────────────────────────────────

class _EmptyMenu extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.restaurant_menu_outlined,
                size: 72, color: context.tema.pedra300),
            const SizedBox(height: 16),
            Text(
              'Menu indisponível'.tr,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: context.tema.pedra600,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Este restaurante ainda não adicionou itens ao menu.'.tr,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: context.tema.pedra400),
            ),
          ],
        ),
      ),
    );
  }
}
