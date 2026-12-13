import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/bora_tema.dart';
import '../models/cart_item.dart';
import '../models/partner_product.dart';
import '../models/product_variant.dart';
import '../models/secao_loja.dart';
import '../services/pesquisa_aprendizagem.dart';
import '../services/pricing_service.dart';
import '../services/registo_pesquisa.dart';
import '../stores/cart_store.dart';
import '../stores/favorite_store.dart';
import '../stores/restaurant_store.dart';
import '../utils/cart_feedback.dart';
import '../utils/lupa_sugestoes.dart';
import '../utils/pesquisa_lupa.dart';
import '../utils/pesquisa_resultados.dart';
import '../widgets/loja_erro_tentar_de_novo.dart';
import '../widgets/lupa_sugestoes_painel.dart';
import '../widgets/pesquisa_sem_resultado.dart';
import '../widgets/bora/bora_product_card.dart';
import '../widgets/bora/maior_18.dart';
import '../widgets/bora/peso_variavel_nota.dart';
import '../widgets/bora/weight_price_text.dart';
import '../widgets/bora/bora_screen_app_bar.dart';
import '../widgets/bora/coming_soon.dart';
import '../widgets/bora/foto_rede.dart';
import '../widgets/bora_assistant_fab.dart';
import '../widgets/deposito_volta_nota.dart';
import '../widgets/entrega_gratis_da_loja.dart';
import 'cart_screen.dart';
import 'product_detail_screen.dart';

import '../l10n/tr.dart';
import '../widgets/farmacia/farmacia_botoes_topo.dart';
import '../widgets/impressao/impressao_botoes_topo.dart';
import '../utils/euros.dart';

class StoreProductsScreen extends StatefulWidget {
  final String restaurantId;
  final String storeName;
  final String? initialCategory;
  final bool isPartnerStore;

  const StoreProductsScreen({
    super.key,
    required this.restaurantId,
    required this.storeName,
    required this.isPartnerStore,
    this.initialCategory,
  });

  @override
  State<StoreProductsScreen> createState() => _StoreProductsScreenState();
}

class _StoreProductsScreenState extends State<StoreProductsScreen> {
  late String _selectedCategory;
  String _searchQuery = '';
  final TextEditingController _searchController = TextEditingController();
  // B2 (20/10): o que se procura na loja também conta no painel "KPIs de pesquisa".
  final RegistoPesquisa _registo = RegistoPesquisa();
  // RPC-backed search (robust to accents/case via server-side normalization).
  // 17/11 (servidor-busca-leve): pesquisa quando a pessoa pára 400 ms, só
  // conta a última resposta, e a mesma pesquisa nos últimos 5 min (em
  // qualquer loja aberta depois) vem da memória do telemóvel.
  static final MemoriaPesquisa<List<Map<String, dynamic>>> _memoriaPesquisa =
      MemoriaPesquisa<List<Map<String, dynamic>>>();
  late final LupaAgendada<List<Map<String, dynamic>>> _lupa =
      LupaAgendada<List<Map<String, dynamic>>>(
    buscar: _pedirAoServidor,
    memoria: _memoriaPesquisa,
  );
  List<Map<String, dynamic>> _rpcRows = const [];
  bool _rpcLoading = false;
  // m11 (09/11): o texto da última pesquisa que o servidor respondeu — só
  // com ela respondida é que se mostra "Não encontrei X aqui".
  String? _rpcQuery;
  CartStore? _cart;
  late final RestaurantStore _restaurantStore;
  bool _abriuLoja = false;

  // 14/11/2026 (farmacias-loja B4): a capa (avisos + botões da farmácia) sai
  // do ecrã ao descer e fica presa em cima uma barra fina com a lupa e as
  // categorias, como no Glovo e na Uber Eats.
  final ScrollController _scroll = ScrollController();
  final FocusNode _searchFocus = FocusNode();
  final GlobalKey _capaKey = GlobalKey();
  final GlobalKey _botaoReceitaKey = GlobalKey();
  // O servidor disse que esta farmácia mostra "Tenho receita".
  bool _farmaciaVisivel = false;
  // O botão grande "Tenho receita" já saiu do ecrã → o chip fica na barra fina.
  bool _botaoReceitaEscondido = false;

  /// Com 1+ letras a lista dá lugar à lupa: sugestões com 1-2 letras
  /// (lupa-sugestoes 17/11), resultados do servidor a partir de 3.
  bool get _emPesquisa => modoDaLupa(_searchQuery) != ModoLupa.vazio;

  // ── Normalise: remove accents + lowercase ──────────────────────────────────
  String _normalize(String text) {
    const accents = 'àáâãäåèéêëìíîïòóôõöùúûüýñçÀÁÂÃÄÅÈÉÊËÌÍÎÏÒÓÔÕÖÙÚÛÜÝÑÇ';
    const normal = 'aaaaaaeeeeiiiioooooouuuuyncaaaaaaeeeeiiiioooooouuuuync';
    String result = text.toLowerCase();
    for (int i = 0; i < accents.length; i++) {
      result = result.replaceAll(accents[i], normal[i]);
    }
    return result;
  }

  @override
  void initState() {
    super.initState();
    _selectedCategory = widget.initialCategory ?? 'Todos';
    _scroll.addListener(_aoRolar);
    // Hotfix (2026-06-12): carrega a loja INTEIRA ao abrir (full-load
    // on-demand). Necessário para o filtro/secções por categoria verem todas
    // as categorias. Idempotente (não recarrega se já carregada).
    // 03/12/2026 (app-leve-sem-fechar, Bloco 3): as lojas grandes abrem por
    // secções (o servidor decide); as outras continuam a vir inteiras.
    _restaurantStore = context.read<RestaurantStore>();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _abriuLoja = true;
      _restaurantStore.abrirLoja(widget.restaurantId);
      // m11 (09/11): o que o cliente põe no carrinho depois de uma pesquisa
      // sem resultado ensina a pesquisa (PesquisaAprendizagem).
      _cart = context.read<CartStore>()..addListener(_aoMudarCarrinho);
      _aoMudarCarrinho();
    });
  }

  void _aoMudarCarrinho() {
    final c = _cart;
    if (c == null) return;
    PesquisaAprendizagem.instance
        .carrinhoMudou(c.items.map((i) => i.productId), c.vendorRestaurantId);
  }

  @override
  void dispose() {
    _cart?.removeListener(_aoMudarCarrinho);
    PesquisaAprendizagem.instance.sairDoEcra();
    _lupa.dispose();
    _registo.dispose();
    _searchController.dispose();
    _scroll.removeListener(_aoRolar);
    _scroll.dispose();
    _searchFocus.dispose();
    if (_abriuLoja) _restaurantStore.sairDaLoja(widget.restaurantId);
    super.dispose();
  }

  // ── Capa que encolhe (14/11/2026) ──────────────────────────────────────────

  /// Altura da capa: o que sai do ecrã antes de a barra fina ficar presa.
  double _alturaCapa() {
    final caixa = _capaKey.currentContext?.findRenderObject();
    return caixa is RenderBox && caixa.hasSize ? caixa.size.height : 0;
  }

  /// Fundo do botão grande "Tenho receita", contado a partir do topo da capa.
  double? _fundoBotaoReceita() {
    final botao = _botaoReceitaKey.currentContext?.findRenderObject();
    final capa = _capaKey.currentContext?.findRenderObject();
    if (botao is! RenderBox || capa is! RenderBox) return null;
    if (!botao.attached || !capa.attached || !botao.hasSize) return null;
    return botao
        .localToGlobal(Offset(0, botao.size.height), ancestor: capa)
        .dy;
  }

  void _aoRolar() {
    if (!_scroll.hasClients) return;
    _talvezCarregarMais();
    final fundo = _farmaciaVisivel ? _fundoBotaoReceita() : null;
    final escondido = fundo != null && fundo > 0 && _scroll.offset >= fundo;
    if (escondido != _botaoReceitaEscondido) {
      setState(() => _botaoReceitaEscondido = escondido);
    }
  }

  /// 03/12/2026 (Bloco 3): loja por secções com uma categoria escolhida —
  /// quando faltam menos de ~2 ecrãs para o fim, pede a página seguinte.
  /// Também corre depois de cada desenho, para encher o ecrã logo à entrada
  /// (a 1.ª página tem só 12). Não repete: o store ignora pedidos enquanto
  /// um está a correr ou quando a secção acabou.
  void _talvezCarregarMais() {
    if (_selectedCategory == 'Todos' || _emPesquisa) return;
    if (!_restaurantStore.lojaPorPartes(widget.restaurantId)) return;
    final secao =
        _restaurantStore.secaoDaLoja(widget.restaurantId, _selectedCategory);
    if (secao == null || secao.carregando || secao.esgotada) return;
    if (_scroll.hasClients && _scroll.position.extentAfter > 1600) return;
    _restaurantStore.carregarMaisDaSecao(
        widget.restaurantId, _selectedCategory);
  }

  void _aoVerFarmacia(bool visivel) {
    if (!mounted || visivel == _farmaciaVisivel) return;
    setState(() => _farmaciaVisivel = visivel);
    _aoRolar();
  }

  /// Leva a lista até [alvo], sem passar do fim.
  void _rolarPara(double alvo, {bool animar = false}) {
    if (!_scroll.hasClients) return;
    final pos = _scroll.position;
    final destino =
        alvo.clamp(pos.minScrollExtent, pos.maxScrollExtent).toDouble();
    if ((pos.pixels - destino).abs() < 0.5) return;
    if (animar) {
      _scroll.animateTo(destino,
          duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
    } else {
      _scroll.jumpTo(destino);
    }
  }

  /// Lupa da barra de cima: a caixa de pesquisa vem para o topo e abre-se o
  /// teclado, esteja a lista onde estiver.
  void _abrirPesquisa() {
    if (!_emPesquisa) _rolarPara(_alturaCapa());
    _searchFocus.requestFocus();
  }

  /// Ao entrar ou sair da pesquisa o conteúdo muda todo: recomeça em cima
  /// (com a caixa de pesquisa à vista se o teclado continua aberto).
  void _aposMudarModo() {
    if (_emPesquisa) {
      // A capa some e a caixa fica no topo: volta já a 0, antes do próximo
      // desenho, para os resultados não aparecerem fora do sítio.
      if (_scroll.hasClients) _scroll.jumpTo(0);
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      _rolarPara(_searchFocus.hasFocus ? _alturaCapa() : 0);
      _aoRolar();
    });
  }

  /// Com a barra presa em cima, a categoria escolhida começa logo por baixo
  /// dela, em vez de a lista ficar a meio.
  void _escolherCategoria(String cat) {
    setState(() => _selectedCategory = cat);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final inicio = _alturaCapa() + _BarraLojaDelegate.alturaCampo;
      if (_scroll.offset > inicio) _rolarPara(inicio);
    });
  }

  /// Limpa a pesquisa (cruz, secção ou produto escolhidos nos resultados).
  void _limparPesquisa({String? categoria}) {
    final antes = _emPesquisa;
    _searchController.clear();
    _lupa.parar();
    setState(() {
      _searchQuery = '';
      _rpcRows = const [];
      _rpcLoading = false;
      if (categoria != null) _selectedCategory = categoria;
    });
    if (antes) _aposMudarModo();
  }

  void _scheduleRpcSearch(String query, {bool ja = false}) {
    final q = query.trim();
    // 1-2 letras: as sugestões (LupaSugestoesPainel) tratam de tudo; a
    // pesquisa completa só a partir de 3 (lupa-sugestoes 17/11).
    if (modoDaLupa(q) != ModoLupa.pesquisa) {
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
          aoComecar: aoComecar,
          aoChegar: (linhas) => _mostrarResultados(q, linhas),
          aoFalhar: aoFalhar);
      return;
    }
    _lupa.escrever(q, chave,
        aoComecar: aoComecar,
        aoChegar: (linhas) => _mostrarResultados(q, linhas),
        aoFalhar: aoFalhar);
  }

  /// Tocou numa sugestão (1-2 letras): secção → abre a secção da loja; o
  /// resto → pesquisa completa com esse texto, já, sem esperar.
  void _escolherSugestao(SugestaoLupa s) {
    _registo.registarJa(s.texto);
    if (s.tipo == TipoSugestao.seccao) {
      _limparPesquisa(categoria: _capitalize(s.ref ?? s.texto));
      return;
    }
    final t = s.texto;
    final antes = _emPesquisa;
    _searchController.value = TextEditingValue(
      text: t,
      selection: TextSelection.collapsed(offset: t.length),
    );
    setState(() => _searchQuery = t);
    if (antes != _emPesquisa) _aposMudarModo();
    _scheduleRpcSearch(t, ja: true);
  }

  /// A pesquisa corre no servidor sobre a loja INTEIRA (867 produtos na
  /// Farmácia da Sé), não só sobre o que está carregado. Tempo limite
  /// (PADRAO 3.15.5): se o servidor não responder, a lupa chama o aoFalhar.
  Future<List<Map<String, dynamic>>> _pedirAoServidor(String query) async {
    final rows = await Supabase.instance.client.rpc(
      'search_products',
      params: {
        'query_text': query,
        'p_restaurant_id': widget.restaurantId,
        'max_results': 50,
      },
    ).timeout(const Duration(seconds: 12));
    // Imutável: a mesma lista fica na memória e pode voltar a ser mostrada.
    return rows is List
        ? List<Map<String, dynamic>>.unmodifiable(
            rows.whereType<Map<String, dynamic>>(),
          )
        : const <Map<String, dynamic>>[];
  }

  void _mostrarResultados(String query, List<Map<String, dynamic>> linhas) {
    if (!mounted) return;
    setState(() {
      _rpcRows = linhas;
      _rpcLoading = false;
      _rpcQuery = query;
    });
    // Com menos de 3 letras o servidor só devolve secções: não é "sem resultado".
    if (letrasDaPesquisa(query) < kLetrasProdutos) return;
    if (separarResultadosPesquisa(linhas).produtos.isEmpty) {
      PesquisaAprendizagem.instance
          .semResultado(query, restaurantId: widget.restaurantId);
    } else {
      PesquisaAprendizagem.instance.comResultado();
    }
  }

  String _categoryOf(PartnerProduct p) {
    // Prefer category_root (grouped mother category, e.g. "Mercearia")
    // over the fragmented leaf category ("mercearia/bolacha/...").
    if (p.categoryRoot.isNotEmpty) return _capitalize(p.categoryRoot);
    if (p.category.isNotEmpty) return _capitalize(p.category);
    // Fallback: derive from product name
    return _capitalize(p.name.split(' ').first);
  }

  String _capitalize(String s) =>
      s.isEmpty ? s : s[0].toUpperCase() + s.substring(1).toLowerCase();

  List<String> _buildCategories(List<PartnerProduct> products) {
    if (products.isEmpty) return ['Todos'];
    final cats = products.map(_categoryOf).toSet().toList()..sort();
    return ['Todos', ...cats];
  }

  List<PartnerProduct> _applyFilters(List<PartnerProduct> products) {
    var result = products;
    if (_searchQuery.isNotEmpty) {
      final q = _normalize(_searchQuery);
      result = result
          .where((p) =>
              _normalize(p.name).contains(q) ||
              _normalize(p.description).contains(q))
          .toList();
    }
    if (_selectedCategory != 'Todos') {
      result =
          result.where((p) => _categoryOf(p) == _selectedCategory).toList();
    }
    return result;
  }

  List<PartnerProduct> _getSuggestions(List<PartnerProduct> products) {
    if (_searchQuery.isEmpty) return [];
    final q = _normalize(_searchQuery);
    return products
        .where((p) => _normalize(p.name).contains(q))
        .take(10)
        .toList();
  }

  bool _isFruitCategory(String category) =>
      category.toLowerCase().contains('frut') ||
      category.toLowerCase().contains('fruit') ||
      category.toLowerCase().contains('legum');

  Map<String, List<PartnerProduct>> _groupByCategory(
      List<PartnerProduct> products) {
    final grouped = <String, List<PartnerProduct>>{};
    for (final p in products) {
      final cat = _categoryOf(p);
      grouped.putIfAbsent(cat, () => []).add(p);
    }
    return Map.fromEntries(
      grouped.entries.toList()..sort((a, b) => a.key.compareTo(b.key)),
    );
  }

  bool get _showSections => _selectedCategory == 'Todos';

  // ── Search bar (vive na barra fina presa em cima) ──────────────────────────
  Widget _caixaPesquisa() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
      child: TextField(
        controller: _searchController,
        focusNode: _searchFocus,
        // Ao tocar na caixa, a capa sai e a caixa sobe para o topo — o
        // teclado nunca a tapa num telemóvel pequeno.
        onTap: () {
          if (!_emPesquisa) _rolarPara(_alturaCapa(), animar: true);
        },
        onChanged: (v) {
          final antes = _emPesquisa;
          setState(() => _searchQuery = v);
          _scheduleRpcSearch(v);
          _registo.aoEscrever(v);
          if (antes != _emPesquisa) _aposMudarModo();
        },
        onSubmitted: _registo.registarJa,
        decoration: InputDecoration(
          hintText: 'Buscar produtos...'.tr,
          hintStyle: TextStyle(color: context.tema.pedra400),
          prefixIcon: Icon(Icons.search, color: context.tema.pedra400),
          suffixIcon: _searchQuery.isNotEmpty
              ? IconButton(
                  icon: const Icon(Icons.clear),
                  tooltip: 'Limpar pesquisa'.tr,
                  onPressed: () => _limparPesquisa(),
                )
              : null,
          filled: true,
          fillColor: context.tema.pedra200,
          contentPadding: const EdgeInsets.symmetric(vertical: 0),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(context.tema.raioMd),
            borderSide: BorderSide.none,
          ),
        ),
      ),
    );
  }

  // ── Category chips (+ "Tenho receita" fixo à esquerda nas farmácias) ───────
  Widget _linhaCategorias(List<String> categories, bool receitaNaBarra) {
    return Row(
      children: [
        if (receitaNaBarra)
          Padding(
            padding: const EdgeInsets.only(left: 16, right: 4),
            child: FarmaciaReceitaChip(
              restaurantId: widget.restaurantId,
              storeName: widget.storeName,
            ),
          ),
        if (!_emPesquisa)
          Expanded(
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: EdgeInsets.fromLTRB(receitaNaBarra ? 8 : 16, 6, 16, 6),
              itemCount: categories.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (_, i) {
                final cat = categories[i];
                final isSelected = cat == _selectedCategory;
                return ChoiceChip(
                  label: Text(cat),
                  selected: isSelected,
                  onSelected: (_) => _escolherCategoria(cat),
                  selectedColor: Theme.of(context).colorScheme.primary,
                  backgroundColor: context.tema.pedra200,
                  labelStyle: TextStyle(
                    color: isSelected
                        ? context.tema.sobreMarca
                        : context.tema.tintaForte,
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  shape: RoundedRectangleBorder(
                      borderRadius:
                          BorderRadius.circular(context.tema.raioXl)),
                );
              },
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final cartStore = context.watch<CartStore>();
    final restaurantStore = context.watch<RestaurantStore>();
    final products = restaurantStore.partnerProductsForRestaurant(
      widget.restaurantId,
      onlyAvailable: true,
    );

    // 03/12/2026 (Bloco 3): loja grande por secções — as categorias vêm do
    // servidor (a loja inteira já não está em memória) e cada categoria
    // mostra o que já desceu, carregando mais ao rolar.
    final porPartes = restaurantStore.lojaPorPartes(widget.restaurantId);
    final secoes = porPartes
        ? restaurantStore.secoesDaLoja(widget.restaurantId)
        : const <SecaoLoja>[];
    final secaoAberta = porPartes && _selectedCategory != 'Todos'
        ? restaurantStore.secaoDaLoja(widget.restaurantId, _selectedCategory)
        : null;
    final categories = porPartes
        ? ['Todos', ...(secoes.map((s) => s.nome).toList()..sort())]
        : _buildCategories(products);
    final filtered = porPartes
        ? (_selectedCategory == 'Todos'
            ? products
            : secaoAberta?.produtos ?? const <PartnerProduct>[])
        : _applyFilters(products);
    final suggestions =
        _searchQuery.trim().length >= 2 ? _getSuggestions(products) : <PartnerProduct>[];
    final isFruit = _isFruitCategory(_selectedCategory);
    final grouped = !_showSections
        ? null
        : porPartes
            ? Map.fromEntries(
                (secoes.map((s) => MapEntry(s.nome, s.produtos)).toList()
                  ..sort((a, b) => a.key.compareTo(b.key))))
            : _groupByCategory(filtered);
    if (porPartes && secaoAberta != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _talvezCarregarMais();
      });
    }
    final emPesquisa = _emPesquisa;
    // "Tenho receita" nunca desaparece: em cima é o botão grande da capa;
    // quando ele sai do ecrã (ou durante a pesquisa) fica o chip na barra fina.
    final receitaNaBarra =
        _farmaciaVisivel && (emPesquisa || _botaoReceitaEscondido);

    return Scaffold(
      backgroundColor: context.tema.pedra100,
      floatingActionButton: const BoraClientFabs(),
      appBar: BoraScreenAppBar(
        title: widget.storeName,
        actions: [
          // 14/11/2026: a lupa fica sempre à mão, mesmo com a capa encolhida.
          IconButton(
            tooltip: 'Pesquisar'.tr,
            icon: const Icon(Icons.search),
            onPressed: _abrirPesquisa,
          ),
          _CartBadge(cartStore: cartStore),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            // 14/11/2026 (farmacias-loja B4): era uma coluna FIXA (avisos +
            // botões da farmácia + pesquisa + categorias ≈ 370 px num
            // telemóvel) e só a grelha rolava. Agora tudo rola junto: a capa
            // sai por cima e ficam presas só a pesquisa (que encolhe também)
            // e a barra de categorias, com a grelha a ocupar o ecrã.
            child: CustomScrollView(
              controller: _scroll,
              // Em pesquisa a caixa fica presa em cima e só os resultados rolam.
              physics: emPesquisa
                  ? const NeverScrollableScrollPhysics()
                  : const BouncingScrollPhysics(),
              slivers: [
                // ── Capa: avisos da loja + botões da farmácia ────────────────
                // SliverOffstage (e não um `if`): durante a pesquisa a capa
                // some mas fica viva — os botões da farmácia não voltam a
                // perguntar ao servidor a cada letra.
                SliverOffstage(
                  offstage: emPesquisa,
                  sliver: SliverToBoxAdapter(
                    child: Column(
                      key: _capaKey,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // "Em breve": banner por baixo do cabeçalho. Produtos
                        // e preços continuam todos visíveis.
                        if (cartStore.vendorComingSoon)
                          ComingSoonBanner(
                              text: cartStore.vendorComingSoonText),
                        // Entrega grátis a partir de X € (28/10/2026), quando a loja tem o mínimo.
                        if (!cartStore.isTakeaway)
                          EntregaGratisDaLoja(
                            restaurantId: widget.restaurantId,
                            fundo: context.tema.superficie,
                            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                          ),
                        // Farmácias (11/11/2026): "Tenho receita", "Peça aqui" e "Repetir todos os meses".
                        // O servidor decide se aparecem (categoria + modo da receita + lista de permissão).
                        FarmaciaBotoesTopo(
                          restaurantId: widget.restaurantId,
                          storeName: widget.storeName,
                          chaveBotaoReceita: _botaoReceitaKey,
                          onVisivel: _aoVerFarmacia,
                        ),
                        // Impressão e personalizados (17/11/2026, A3 Guarda): só aparecem se a loja
                        // tiver o serviço ligado (impressao_lojas; a RLS esconde-o a quem não vê a loja).
                        ImpressaoBotoesTopo(
                          restaurantId: widget.restaurantId,
                          storeName: widget.storeName,
                        ),
                      ],
                    ),
                  ),
                ),

                // ── Barra fina presa em cima: pesquisa + categorias ──────────
                SliverPersistentHeader(
                  pinned: true,
                  delegate: _BarraLojaDelegate(
                    caixa: _caixaPesquisa(),
                    linha: _linhaCategorias(categories, receitaNaBarra),
                    campoFixo: emPesquisa,
                    comLinha: !emPesquisa || receitaNaBarra,
                  ),
                ),

                // ── Search mode: RPC results fill screen / Browse mode: grid ─
                // 2026-06-05: antes os resultados RPC só apareciam num painel 360px
                // que desaparecia ao pressionar Enter. A lista principal usava apenas
                // filtro local (contains), falhando em queries fuzzy (ex: "aguas" →
                // "Água"). Agora quando há query ≥ 2 chars, o painel RPC ocupa o
                // resto do ecrã — funciona para TODAS as lojas, mesmo sem produtos
                // em memória (RPC sintetiza PartnerProduct do row DB directamente).
                if (emPesquisa)
                  SliverFillRemaining(
                    hasScrollBody: true,
                    // 17/11 (lupa-sugestoes): com 1-2 letras, as sugestões
                    // desta loja (palavras, produtos, secções), como a Glovo.
                    child: modoDaLupa(_searchQuery) == ModoLupa.sugestoes
                        ? LupaSugestoesPainel(
                            texto: _searchQuery,
                            restaurantId: widget.restaurantId,
                            aoEscolher: _escolherSugestao,
                          )
                        : _SuggestionsPanel(
                      rpcRows: _rpcRows,
                      rpcLoading: _rpcLoading,
                      respondida: _rpcQuery != null &&
                          _rpcQuery == _searchQuery.trim(),
                      termo: _searchQuery,
                      loja: widget.storeName,
                      // 18/11/2026: mesmo critério dos botões do topo + loja aberta.
                      farmacia: _farmaciaVisivel &&
                              !(restaurantStore
                                      .restaurantById(widget.restaurantId)
                                      ?.fechadaParaCliente ??
                                  false)
                          ? FarmaciaDaPesquisa(
                              restaurantId: widget.restaurantId,
                              nome: widget.storeName,
                            )
                          : null,
                      localFallback: suggestions,
                      loadedProducts: products,
                      isPartnerStore: widget.isPartnerStore,
                      onPickSection: (categoryRoot) {
                        _registo.registarJa(_searchQuery);
                        _limparPesquisa(categoria: _capitalize(categoryRoot));
                      },
                      onPickProduct: (p) {
                        _registo.registarJa(_searchQuery);
                        _limparPesquisa();
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                              builder: (_) => ProductDetailScreen(
                                    product: p,
                                    isPartnerStore: widget.isPartnerStore,
                                  )),
                        );
                      },
                    ),
                  )
                // Hotfix (2026-06-12): a loja é carregada inteira ao abrir
                // (loadFullStoreProducts). Enquanto carrega e ainda não há
                // produtos da categoria → spinner; vazio real → _EmptyState.
                else if (filtered.isEmpty)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: restaurantStore
                            .storeProductsLoading(widget.restaurantId)
                        ? const Center(child: CircularProgressIndicator())
                        : restaurantStore.lojaComErro(widget.restaurantId)
                            ? LojaErroTentarDeNovo(
                                aoTentar: () => restaurantStore
                                    .tentarLojaDeNovo(widget.restaurantId),
                              )
                            : _EmptyState(
                            hasSearch: _searchQuery.isNotEmpty,
                            searchQuery: _searchQuery,
                            onRefresh: () => setState(() {}),
                          ),
                  )
                else if (_showSections)
                  _SectionedView(
                    grouped: grouped!,
                    isFruitCategory: _isFruitCategory,
                    isPartnerStore: widget.isPartnerStore,
                    totais: porPartes
                        ? {for (final s in secoes) s.nome: s.total}
                        : null,
                    aoVerTodos: porPartes ? _escolherCategoria : null,
                  )
                else
                  _FlatGridView(
                    products: filtered,
                    showPerKg: isFruit,
                    isPartnerStore: widget.isPartnerStore,
                    aCarregarMais: secaoAberta != null && !secaoAberta.esgotada,
                  ),
              ],
            ),
          ),

          // ── Fixed "Ver carrinho" button ────────────────────────────────────
          if (cartStore.items.isNotEmpty)
            SafeArea(
              top: false,
              minimum: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const CartScreen()),
                  ),
                  icon: const Icon(Icons.shopping_cart),
                  label: Text(
                    'Ver carrinho · {0} €'.trArgs([cartStore.total.toStringAsFixed(2).replaceAll('.', ',')]),
                    style: const TextStyle(
                        fontWeight: FontWeight.w600, fontSize: 16),
                  ),
                  style: ElevatedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                        borderRadius:
                            BorderRadius.circular(context.tema.raioBotao)),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// ─── Barra fina presa em cima (14/11/2026) ─────────────────────────────────────
//
// Por cima: a caixa de pesquisa, que ao descer encolhe até sumir (a lupa da
// barra verde traz-a de volta). Por baixo: a barra de categorias, sempre à
// vista, com o chip "Tenho receita" à esquerda nas farmácias. Em pesquisa a
// caixa não encolhe e a linha de baixo só leva o chip (se houver).

class _BarraLojaDelegate extends SliverPersistentHeaderDelegate {
  const _BarraLojaDelegate({
    required this.caixa,
    required this.linha,
    required this.campoFixo,
    required this.comLinha,
  });

  static const double alturaCampo = 60;
  static const double alturaLinha = 50;

  final Widget caixa;
  final Widget linha;
  final bool campoFixo;
  final bool comLinha;

  @override
  double get maxExtent => alturaCampo + (comLinha ? alturaLinha : 0);

  @override
  double get minExtent =>
      campoFixo || !comLinha ? maxExtent : alturaLinha;

  @override
  Widget build(
      BuildContext context, double shrinkOffset, bool overlapsContent) {
    final campo = campoFixo || !comLinha
        ? alturaCampo
        : (alturaCampo - shrinkOffset).clamp(0.0, alturaCampo).toDouble();
    return Material(
      color: context.tema.superficie,
      elevation: shrinkOffset > 0 || overlapsContent ? 2 : 0,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            height: campo,
            child: ClipRect(
              child: OverflowBox(
                alignment: Alignment.bottomCenter,
                minHeight: alturaCampo,
                maxHeight: alturaCampo,
                child: caixa,
              ),
            ),
          ),
          if (comLinha) SizedBox(height: alturaLinha, child: linha),
        ],
      ),
    );
  }

  // Leva widgets novos a cada build do ecrã (texto, categoria escolhida,
  // chip da receita): reconstrói sempre — é só uma barra.
  @override
  bool shouldRebuild(covariant _BarraLojaDelegate oldDelegate) => true;
}

// ─── Empty state ───────────────────────────────────────────────────────────────

class _EmptyState extends StatelessWidget {
  const _EmptyState({
    required this.hasSearch,
    required this.searchQuery,
    required this.onRefresh,
  });

  final bool hasSearch;
  final String searchQuery;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              hasSearch ? Icons.search_off_rounded : Icons.inventory_2_outlined,
              size: 72,
              color: context.tema.pedra300,
            ),
            const SizedBox(height: 16),
            Text(
              hasSearch
                  ? 'Sem resultados para "{0}"'.trArgs([searchQuery])
                  : 'Nenhum produto disponível',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: context.tema.pedra600,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              hasSearch
                  ? 'Experimenta outra palavra.'.tr
                  : 'Esta loja ainda não tem produtos.'.tr,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: context.tema.pedra400),
            ),
            if (!hasSearch) ...[
              const SizedBox(height: 24),
              OutlinedButton.icon(
                onPressed: onRefresh,
                icon: const Icon(Icons.refresh),
                label: Text('Atualizar'.tr),
                style: OutlinedButton.styleFrom(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                  shape: RoundedRectangleBorder(
                      borderRadius:
                          BorderRadius.circular(context.tema.raioMd)),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// ─── Loading skeleton ──────────────────────────────────────────────────────────

class _SkeletonLoader extends StatefulWidget {
  const _SkeletonLoader();

  @override
  State<_SkeletonLoader> createState() => _SkeletonLoaderState();
}

class _SkeletonLoaderState extends State<_SkeletonLoader>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _opacity;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat(reverse: true);
    _opacity = Tween<double>(begin: 0.4, end: 1.0).animate(_controller);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _opacity,
      child: ListView.builder(
        padding: const EdgeInsets.all(16),
        itemCount: 5,
        itemBuilder: (_, __) => Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Container(
            height: 110,
            decoration: BoxDecoration(
              color: context.tema.pedra200,
              borderRadius: BorderRadius.circular(context.tema.raioLg),
            ),
          ),
        ),
      ),
    );
  }
}

// ─── Category style lookup ─────────────────────────────────────────────────────

({Color color, String emoji}) _categoryStyle(String category) {
  final cat = category.toLowerCase();
  if (cat.contains('animal') || cat.contains('pet') || cat.contains('mascot')) {
    return (color: const Color(0xFFFF8C42), emoji: '🐾');
  }
  if (cat.contains('bebida') || cat.contains('drink') || cat.contains('sumo')) {
    return (color: const Color(0xFF4FC3F7), emoji: '🥤');
  }
  if (cat.contains('bebé') || cat.contains('bebe') || cat.contains('baby')) {
    return (color: const Color(0xFFF48FB1), emoji: '👶');
  }
  if (cat.contains('bio') || cat.contains('orgân') || cat.contains('natural')) {
    return (color: const Color(0xFF66BB6A), emoji: '🌿');
  }
  if (cat.contains('casa') || cat.contains('lar') || cat.contains('home')) {
    return (color: const Color(0xFFFFD54F), emoji: '🏠');
  }
  if (cat.contains('chocol') || cat.contains('doce') || cat.contains('sweet')) {
    return (color: const Color(0xFFA1887F), emoji: '🍫');
  }
  if (cat.contains('congelad') ||
      cat.contains('frozen') ||
      cat.contains('gelad')) {
    return (color: const Color(0xFF80DEEA), emoji: '❄️');
  }
  if (cat.contains('fitness') ||
      cat.contains('proteína') ||
      cat.contains('protein')) {
    return (color: const Color(0xFF9CCC65), emoji: '💪');
  }
  if (cat.contains('carne') || cat.contains('meat') || cat.contains('talh')) {
    return (color: const Color(0xFFEF9A9A), emoji: '🥩');
  }
  if (cat.contains('peixe') ||
      cat.contains('fish') ||
      cat.contains('marisco')) {
    return (color: const Color(0xFF4DB6AC), emoji: '🐟');
  }
  if (cat.contains('frut') || cat.contains('fruit')) {
    return (color: const Color(0xFFFFB74D), emoji: '🍎');
  }
  if (cat.contains('legum') ||
      cat.contains('vegeta') ||
      cat.contains('hortal')) {
    return (color: const Color(0xFF81C784), emoji: '🥬');
  }
  if (cat.contains('latic') ||
      cat.contains('leite') ||
      cat.contains('queijo') ||
      cat.contains('dairy')) {
    return (color: const Color(0xFFFFF9C4), emoji: '🥛');
  }
  if (cat.contains('mercearia') || cat.contains('grocer')) {
    return (color: const Color(0xFFBCAAA4), emoji: '🛒');
  }
  if (cat.contains('padaria') ||
      cat.contains('pão') ||
      cat.contains('bakery')) {
    return (color: const Color(0xFFFFCC80), emoji: '🍞');
  }
  if (cat.contains('higiene') ||
      cat.contains('beleza') ||
      cat.contains('beauty')) {
    return (color: const Color(0xFF90CAF9), emoji: '🧴');
  }
  if (cat.contains('limpeza') || cat.contains('clean')) {
    return (color: const Color(0xFF80CBC4), emoji: '🧹');
  }
  if (cat.contains('charcut') ||
      cat.contains('enchid') ||
      cat.contains('frios')) {
    return (color: const Color(0xFFF8BBD0), emoji: '🧀');
  }
  if (cat.contains('snack') ||
      cat.contains('salgado') ||
      cat.contains('bolach')) {
    return (color: const Color(0xFFFFF176), emoji: '🍿');
  }
  return (color: const Color(0xFFCFD8DC), emoji: '🛍️');
}

// ─── Sectioned view (supermarket style — grid 2 colunas por secção) ───────────

class _SectionedView extends StatelessWidget {
  const _SectionedView({
    required this.grouped,
    required this.isFruitCategory,
    required this.isPartnerStore,
    this.totais,
    this.aoVerTodos,
  });

  final Map<String, List<PartnerProduct>> grouped;
  final bool Function(String) isFruitCategory;
  final bool isPartnerStore;

  /// 03/12/2026 (Bloco 3): loja por secções — quantos produtos tem cada
  /// secção no servidor (só os 1ºs 12 estão em memória).
  final Map<String, int>? totais;

  /// Abre a categoria inteira (botão "Ver os N produtos").
  final void Function(String categoria)? aoVerTodos;

  @override
  Widget build(BuildContext context) {
    final restaurantStore = context.watch<RestaurantStore>();
    final sections = grouped.entries.toList();
    final slivers = <Widget>[];

    for (var index = 0; index < sections.length; index++) {
      final category = sections[index].key;
      final items = sections[index].value;
      final showPerKg = isFruitCategory(category);
      final style = _categoryStyle(category);
      final heroPhoto = items
          .firstWhere(
            (p) => p.photoUrl.isNotEmpty,
            orElse: () => items.first,
          )
          .photoUrl;

      final noVariants = <PartnerProduct>[];
      final withVariants = <PartnerProduct>[];
      for (final p in items) {
        if (restaurantStore.variantsForProduct(p.id).isNotEmpty) {
          withVariants.add(p);
        } else {
          noVariants.add(p);
        }
      }

      final total = totais?[category] ?? items.length;
      slivers.add(
        SliverToBoxAdapter(
          child: _SectionHeader(
            category: category,
            count: total,
            style: style,
            heroPhoto: heroPhoto,
          ),
        ),
      );

      if (noVariants.isNotEmpty) {
        slivers.add(
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            sliver: SliverGrid(
              gridDelegate: _gradeProdutos,
              delegate: SliverChildBuilderDelegate(
                (context, i) => _BoraProductCardTile(
                  product: noVariants[i],
                  isPartnerStore: isPartnerStore,
                ),
                childCount: noVariants.length,
              ),
            ),
          ),
        );
      }

      if (withVariants.isNotEmpty) {
        slivers.add(
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            sliver: SliverList(
              delegate: SliverChildBuilderDelegate(
                (context, i) => Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: _ProductCard(
                    product: withVariants[i],
                    showPerKg: showPerKg,
                    isPartnerStore: isPartnerStore,
                  ),
                ),
                childCount: withVariants.length,
              ),
            ),
          ),
        );
      }

      final verTodos = aoVerTodos;
      if (verTodos != null && total > items.length) {
        slivers.add(
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: OutlinedButton(
                onPressed: () => verTodos(category),
                child: Text('Ver os {0} produtos de {1}'
                    .trArgs([total, category])),
              ),
            ),
          ),
        );
      }

      if (index < sections.length - 1) {
        slivers.add(
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: Divider(height: 1, thickness: 1, indent: 16, endIndent: 16),
            ),
          ),
        );
      }
    }

    slivers.add(const SliverToBoxAdapter(child: SizedBox(height: 16)));

    // 14/11/2026: devolve slivers (já não é um CustomScrollView próprio) —
    // rola junto com a capa e a barra fina do ecrã da loja.
    return SliverMainAxisGroup(slivers: slivers);
  }
}

/// Grelha dos produtos: 2 colunas no telemóvel (360 a 430 px, igual a antes),
/// mais colunas em tablet e na web larga — antes eram sempre 2 e na web cada
/// cartão ocupava meio ecrã.
const SliverGridDelegate _gradeProdutos =
    SliverGridDelegateWithMaxCrossAxisExtent(
  maxCrossAxisExtent: 220,
  mainAxisSpacing: 12,
  crossAxisSpacing: 12,
  childAspectRatio: 3 / 4,
);

// ─── Flat grid view (uma categoria seleccionada) ──────────────────────────────

class _FlatGridView extends StatelessWidget {
  const _FlatGridView({
    required this.products,
    required this.showPerKg,
    required this.isPartnerStore,
    this.aCarregarMais = false,
  });

  final List<PartnerProduct> products;
  final bool showPerKg;
  final bool isPartnerStore;

  /// 03/12/2026 (Bloco 3): ainda há mais produtos desta secção no servidor.
  final bool aCarregarMais;

  @override
  Widget build(BuildContext context) {
    final restaurantStore = context.watch<RestaurantStore>();
    final noVariants = <PartnerProduct>[];
    final withVariants = <PartnerProduct>[];
    for (final p in products) {
      if (restaurantStore.variantsForProduct(p.id).isNotEmpty) {
        withVariants.add(p);
      } else {
        noVariants.add(p);
      }
    }

    // 14/11/2026: slivers soltos (ver _SectionedView).
    return SliverMainAxisGroup(
      slivers: [
        if (noVariants.isNotEmpty)
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            sliver: SliverGrid(
              gridDelegate: _gradeProdutos,
              delegate: SliverChildBuilderDelegate(
                (context, i) => _BoraProductCardTile(
                  product: noVariants[i],
                  isPartnerStore: isPartnerStore,
                ),
                childCount: noVariants.length,
              ),
            ),
          ),
        if (withVariants.isNotEmpty)
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            sliver: SliverList(
              delegate: SliverChildBuilderDelegate(
                (context, i) => Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: _ProductCard(
                    product: withVariants[i],
                    showPerKg: showPerKg,
                    isPartnerStore: isPartnerStore,
                  ),
                ),
                childCount: withVariants.length,
              ),
            ),
          ),
        if (aCarregarMais)
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: 20),
              child: Center(
                child: SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(strokeWidth: 2.5),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

// ─── Section header (used by _SectionedView) ──────────────────────────────────

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.category,
    required this.count,
    required this.style,
    required this.heroPhoto,
  });

  final String category;
  final int count;
  final ({Color color, String emoji}) style;
  final String heroPhoto;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(context.tema.raioLg),
        child: Stack(
          children: [
            Container(
              width: double.infinity,
              height: 56,
              color: style.color.withValues(alpha: 0.35),
            ),
            if (heroPhoto.isNotEmpty)
              Positioned.fill(
                child: FotoRede(heroPhoto, opacidade: 0.12),
              ),
            SizedBox(
              height: 56,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Row(
                  children: [
                    Text(style.emoji,
                        style: const TextStyle(fontSize: 22)),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        category,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: context.tema.tintaForte,
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        '$count ${count == 1 ? 'produto' : 'produtos'}',
                        style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: context.tema.tintaMedia),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ─── Tile wrapper que liga BoraProductCard a CartStore + FavoriteStore ────────

class _BoraProductCardTile extends StatelessWidget {
  const _BoraProductCardTile({
    required this.product,
    required this.isPartnerStore,
  });

  final PartnerProduct product;
  final bool isPartnerStore;

  @override
  Widget build(BuildContext context) {
    final favoriteStore = context.watch<FavoriteStore>();
    final isFav = favoriteStore.isFavorite(product.id);

    return BoraProductCard(
      product: product,
      // B1 (2026-06-11): preço exibido = preço cobrado. A DB tem o preço BASE
      // do site oficial (a nota de 2026-05-21 estava errada — provado pelo
      // pedido 80ba3a2e); o markup não-parceiro aplica-se em runtime.
      displayPrice: PricingService.applyMarkup(product.price, isPartnerStore),
      isFavorite: isFav,
      onFavoriteToggle: () => favoriteStore.toggle(product.id),
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => ProductDetailScreen(
            product: product,
            isPartnerStore: isPartnerStore,
          ),
        ),
      ),
      onAdd: () {
        if (product.price <= 0) return;
        // 04/12/2026: com qualquer grupo de opções o "+" abre a ficha.
        if (product.hasRequiredOptions ||
            context.read<RestaurantStore>().temOpcoes(product.id)) {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => ProductDetailScreen(
                product: product,
                isPartnerStore: isPartnerStore,
              ),
            ),
          );
          return;
        }
        context.read<CartStore>().addItem(CartItem(
              productId: product.id,
              name: product.name,
              price: PricingService.applyMarkup(product.price, isPartnerStore),
              basePrice: product.price,
              ageRestricted: product.ageRestricted,
              variableWeight: product.variableWeight,
              depositUnits: product.depositUnits,
            ));
        showAddedToCartSnack(context, '{0} no carrinho'.trArgs([product.name]));
      },
    );
  }
}

// ─── Product card ──────────────────────────────────────────────────────────────

class _ProductCard extends StatefulWidget {
  const _ProductCard({
    required this.product,
    required this.showPerKg,
    required this.isPartnerStore,
  });

  final PartnerProduct product;
  final bool showPerKg;
  final bool isPartnerStore;

  @override
  State<_ProductCard> createState() => _ProductCardState();
}

class _ProductCardState extends State<_ProductCard>
    with SingleTickerProviderStateMixin {
  late AnimationController _scaleController;
  late Animation<double> _scaleAnimation;

  @override
  void initState() {
    super.initState();
    _scaleController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 120),
      lowerBound: 0.97,
      upperBound: 1.0,
      value: 1.0,
    );
    _scaleAnimation = _scaleController;
  }

  @override
  void dispose() {
    _scaleController.dispose();
    super.dispose();
  }

  void _onTapDown(_) => _scaleController.reverse();
  void _onTapUp(_) => _scaleController.forward();
  void _onTapCancel() => _scaleController.forward();

  @override
  Widget build(BuildContext context) {
    final cartStore = context.watch<CartStore>();
    final favoriteStore = context.watch<FavoriteStore>();
    final rawVariants =
        context.watch<RestaurantStore>().variantsForProduct(widget.product.id);
    final variants = [...rawVariants]
      ..sort((a, b) => a.price.compareTo(b.price));
    final primaryColor = Theme.of(context).colorScheme.primary;
    final total = variants.length;
    final isFav = favoriteStore.isFavorite(widget.product.id);

    return GestureDetector(
      onTapDown: _onTapDown,
      onTapUp: _onTapUp,
      onTapCancel: _onTapCancel,
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => ProductDetailScreen(
            product: widget.product,
            isPartnerStore: widget.isPartnerStore,
          ),
        ),
      ),
      child: ScaleTransition(
        scale: _scaleAnimation,
        child: Container(
          decoration: BoxDecoration(
            color: context.tema.superficie,
            borderRadius: BorderRadius.circular(context.tema.raioLg),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.06),
                blurRadius: 8,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // ── Product image + name + favorite ───────────────────────
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Stack(
                      children: [
                        _ProductThumbnail(
                          photoUrl: widget.product.photoUrl,
                          category: widget.product.category,
                        ),
                        // Missão maiores-18: "+18" no canto da miniatura.
                        if (widget.product.ageRestricted)
                          const Positioned(
                            bottom: 2,
                            left: 2,
                            child: Maior18Badge(small: true),
                          ),
                      ],
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        widget.product.name,
                        style: const TextStyle(
                            fontWeight: FontWeight.w800, fontSize: 15),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    GestureDetector(
                      onTap: () => favoriteStore.toggle(widget.product.id),
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 200),
                        transitionBuilder: (child, anim) => ScaleTransition(
                          scale: anim,
                          child: child,
                        ),
                        child: Icon(
                          isFav ? Icons.favorite : Icons.favorite_border,
                          key: ValueKey(isFav),
                          size: 20,
                          color: isFav
                              ? context.tema.erroVivo
                              : context.tema.pedra400,
                        ),
                      ),
                    ),
                  ],
                ),
                // ── Promo badges ───────────────────────────────────────────
                if (widget.product.isPopular || widget.product.isOnSale) ...[
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      if (widget.product.isPopular)
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: _Badge(
                              label: 'Mais vendido'.tr, color: Colors.orange),
                        ),
                      if (widget.product.isOnSale)
                        _Badge(label: 'Promoção'.tr, color: Colors.red),
                    ],
                  ),
                ],
                if (widget.product.description.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    widget.product.description,
                    style: TextStyle(fontSize: 12, color: context.tema.pedra500),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
                // 31/10/2026: produto ao quilo — "Preço aproximado · …".
                PesoVariavelNota(
                  variableWeight: widget.product.variableWeight,
                  margem: const EdgeInsets.only(top: 4),
                ),
                // ── Base price (no variants) ───────────────────────────────
                if (variants.isEmpty) ...[
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        // B1: exibido = cobrado (markup runtime não-parceiro).
                        // Ao peso: "desde €X" + "€Y/kg".
                        child: WeightPriceText(
                          displayPrice: widget.product.price > 0
                              ? PricingService.applyMarkup(
                                  widget.product.price, widget.isPartnerStore)
                              : 0,
                          soldByWeight: widget.product.soldByWeight,
                          unavailableLabel: 'Preço indisponível',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
                            color: widget.product.price > 0
                                ? primaryColor
                                : context.tema.pedra500,
                          ),
                        ),
                      ),
                      _QtyButton(
                        icon: Icons.add,
                        color: primaryColor,
                        semanticId: 'btn_add_carrinho',
                        onTap: () {
                          if (widget.product.price <= 0) return;
                          // 2026-09-18: escolha obrigatória (ex.: ao peso)
                          // → abre o detalhe em vez de adicionar directo.
                          // 04/12/2026: também com opções não obrigatórias.
                          if (widget.product.hasRequiredOptions ||
                              context
                                  .read<RestaurantStore>()
                                  .temOpcoes(widget.product.id)) {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => ProductDetailScreen(
                                  product: widget.product,
                                  isPartnerStore: widget.isPartnerStore,
                                ),
                              ),
                            );
                            return;
                          }
                          context.read<CartStore>().addItem(CartItem(
                                productId: widget.product.id,
                                name: widget.product.name,
                                price: PricingService.applyMarkup(
                                    widget.product.price,
                                    widget.isPartnerStore),
                                basePrice: widget.product.price,
                                ageRestricted: widget.product.ageRestricted,
                                variableWeight: widget.product.variableWeight,
                                depositUnits: widget.product.depositUnits,
                              ));
                          showAddedToCartSnack(
                              context, '{0} no carrinho'.trArgs([widget.product.name]));
                        },
                      ),
                    ],
                  ),
                ],
                // Depósito Volta (09/11/2026): à parte do preço, por lei.
                DepositoVoltaNota(
                  unidades: widget.product.depositUnits,
                  margem: const EdgeInsets.only(top: 2),
                ),
                if (variants.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  ...List.generate(variants.length, (i) {
                    final showCheapest = i == 0 && total > 1;
                    final showPremium = i == total - 1 && total > 1;
                    return Padding(
                      padding: EdgeInsets.only(bottom: i < total - 1 ? 8 : 0),
                      child: _VariantMiniCard(
                        variant: variants[i],
                        productName: widget.product.name,
                        productPhotoUrl: widget.product.photoUrl,
                        depositUnits: widget.product.depositUnits,
                        showPerKg: widget.showPerKg,
                        cartStore: cartStore,
                        primaryColor: primaryColor,
                        showCheapestBadge: showCheapest,
                        showPremiumBadge: showPremium,
                        isPartnerStore: widget.isPartnerStore,
                      ),
                    );
                  }),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ─── Variant mini card ─────────────────────────────────────────────────────────

class _VariantMiniCard extends StatelessWidget {
  const _VariantMiniCard({
    required this.variant,
    required this.productName,
    required this.productPhotoUrl,
    required this.showPerKg,
    required this.cartStore,
    required this.primaryColor,
    required this.showCheapestBadge,
    required this.showPremiumBadge,
    required this.isPartnerStore,
    this.depositUnits = 0,
  });

  final ProductVariant variant;
  final String productName;

  /// Depósito Volta do produto-pai (embalagens por unidade).
  final int depositUnits;
  final String productPhotoUrl;
  final bool showPerKg;
  final CartStore cartStore;
  final Color primaryColor;
  final bool showCheapestBadge;
  final bool showPremiumBadge;
  final bool isPartnerStore;

  // Sessão 4C: ProductVariant.id é UUID válido — usar directamente.
  // Embeber o nome do produto criava productId que falhava lookup na RPC.
  String get _variantKey => variant.id;

  void _addToCart(BuildContext context) {
    // Loja fechada: a linha inteira adiciona ao toque (não só o "+"), por
    // isso o travão tem de estar aqui também.
    if (cartStore.lojaFechada) {
      showLojaFechadaSnackBar(context, cartStore.avisoLojaFechada);
      return;
    }
    // B1 (2026-06-11): variantes podem não existir em `products` — o servidor
    // usa unit_price (basePrice) como fallback e aplica o markup à soma.
    context.read<CartStore>().addItem(CartItem(
          productId: _variantKey,
          name: '$productName (${variant.brandName})',
          price: PricingService.applyMarkup(variant.price, isPartnerStore),
          basePrice: variant.price,
          depositUnits: depositUnits,
        ));
    showAddedToCartSnack(context, '{0} no carrinho'.trArgs([variant.brandName]));
  }

  @override
  Widget build(BuildContext context) {
    final qty = cartStore.items
        .where((i) => i.productId == _variantKey)
        .fold<int>(0, (sum, i) => sum + i.quantity);
    // B1 (2026-06-11): exibido = cobrado. A DB tem preço BASE (a nota de
    // 2026-05-21 estava errada); markup não-parceiro aplicado em runtime.
    final markedPrice =
        PricingService.applyMarkup(variant.price, isPartnerStore);
    final priceLabel = showPerKg
        ? '${eur(markedPrice)}/kg'
        : eur(markedPrice);

    return Material(
      color: context.tema.superficie2,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: qty == 0 ? () => _addToCart(context) : null,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Row(
            children: [
              // ── Variant image ────────────────────────────────────────────
              ClipRRect(
                borderRadius: BorderRadius.circular(context.tema.raioSm),
                child: SizedBox(
                  width: 52,
                  height: 52,
                  child: productPhotoUrl.isNotEmpty
                      ? FotoRede(
                          productPhotoUrl,
                          largura: 52,
                          altura: 52,
                          erro: _PlaceholderImage(),
                        )
                      : _PlaceholderImage(),
                ),
              ),
              const SizedBox(width: 10),

              // ── Brand + badge ────────────────────────────────────────────
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      variant.brandName,
                      style: const TextStyle(
                          fontWeight: FontWeight.w600, fontSize: 13),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (showCheapestBadge) ...[
                      const SizedBox(height: 3),
                      _Badge(
                          label: 'Mais barato'.tr,
                          color: context.tema.sucessoVivo),
                    ] else if (showPremiumBadge) ...[
                      const SizedBox(height: 3),
                      _Badge(label: 'Premium'.tr, color: context.tema.info),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),

              // ── Price ────────────────────────────────────────────────────
              Text(
                priceLabel,
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 14,
                  color: primaryColor,
                ),
              ),
              const SizedBox(width: 8),

              // ── Stepper ──────────────────────────────────────────────────
              if (qty == 0)
                _QtyButton(
                  icon: Icons.add,
                  color: primaryColor,
                  semanticId: 'btn_add_carrinho',
                  onTap: () => _addToCart(context),
                )
              else
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _QtyButton(
                      icon: Icons.remove,
                      color: primaryColor,
                      onTap: () {
                        try {
                          final item = cartStore.items
                              .firstWhere((i) => i.productId == _variantKey);
                          context.read<CartStore>().decreaseQuantity(item);
                        } catch (_) {}
                      },
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Text(
                        '$qty',
                        style: const TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 14),
                      ),
                    ),
                    _QtyButton(
                      icon: Icons.add,
                      color: primaryColor,
                      onTap: () => _addToCart(context),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

// ─── Product thumbnail ─────────────────────────────────────────────────────────

class _ProductThumbnail extends StatelessWidget {
  const _ProductThumbnail({required this.photoUrl, required this.category});

  final String photoUrl;
  final String category;

  IconData get _fallbackIcon {
    final cat = category.toLowerCase();
    if (cat.contains('bebé') || cat.contains('bebe') || cat.contains('baby')) {
      return Icons.child_care;
    }
    if (cat.contains('frut') ||
        cat.contains('legum') ||
        cat.contains('vegeta')) {
      return Icons.eco;
    }
    if (cat.contains('carne') ||
        cat.contains('peixe') ||
        cat.contains('meat')) {
      return Icons.set_meal;
    }
    if (cat.contains('bebida') || cat.contains('drink')) {
      return Icons.local_drink;
    }
    if (cat.contains('limpeza') || cat.contains('higiene')) {
      return Icons.clean_hands;
    }
    if (cat.contains('farmácia') ||
        cat.contains('saúde') ||
        cat.contains('health')) {
      return Icons.medical_services_outlined;
    }
    return Icons.shopping_bag_outlined;
  }

  @override
  Widget build(BuildContext context) {
    if (photoUrl.isNotEmpty) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: SizedBox(
          width: 60,
          height: 60,
          child: FotoRede(
            photoUrl,
            largura: 60,
            altura: 60,
            erro: _iconBox(context),
          ),
        ),
      );
    }
    return _iconBox(context);
  }

  Widget _iconBox(BuildContext context) {
    return Container(
      width: 60,
      height: 60,
      decoration: BoxDecoration(
        color: context.tema.pedra200,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Icon(_fallbackIcon, size: 30, color: context.tema.pedra400),
    );
  }
}

// ─── Badge ─────────────────────────────────────────────────────────────────────

class _Badge extends StatelessWidget {
  const _Badge({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.3), width: 0.8),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w700,
          color: color,
          letterSpacing: 0.2,
        ),
      ),
    );
  }
}

// ─── Placeholder image ─────────────────────────────────────────────────────────

class _PlaceholderImage extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      color: context.tema.pedra200,
      child: Center(
        child: Icon(Icons.shopping_bag_outlined,
            size: 40, color: context.tema.pedra500),
      ),
    );
  }
}

// ─── Quantity button ───────────────────────────────────────────────────────────

class _QtyButton extends StatelessWidget {
  const _QtyButton(
      {required this.icon,
      required this.color,
      required this.onTap,
      this.semanticId});

  final IconData icon;
  final Color color;
  final VoidCallback onTap;
  // Identificador estável para o botão pequeno de "+" (adicionar ao carrinho).
  // O E2E toca-o por id (btn_add_carrinho) em vez de adivinhar a coordenada do
  // ícone sem texto no canto do card — ver flows/cliente/delivery-mercado-cash.yaml.
  final String? semanticId;

  @override
  Widget build(BuildContext context) {
    // Loja em "Em breve": o "+" fica cinzento e explica porquê ao toque.
    // O "-" (remover) não é afectado.
    final comingSoon = icon == Icons.add &&
        context.watch<CartStore>().vendorBlocksAddToCart;
    // Loja fechada (fora de horário): o "+" pára e diz porquê, com a hora a
    // que abre. Sem isto o carrinho recusava em silêncio e o aviso dizia
    // "no carrinho" na mesma.
    final fechada =
        icon == Icons.add && context.watch<CartStore>().lojaFechada;
    final avisoFechada = context.watch<CartStore>().avisoLojaFechada;
    final effectiveColor =
        (comingSoon || fechada) ? context.tema.pedra500 : color;
    final button = InkWell(
      onTap: fechada
          ? () => showLojaFechadaSnackBar(context, avisoFechada)
          : comingSoon
              ? () => showComingSoonBlockedSnackBar(context)
              : onTap,
      borderRadius: BorderRadius.circular(context.tema.raioSm),
      child: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: effectiveColor.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(context.tema.raioSm),
        ),
        child: Icon(icon, size: 18, color: effectiveColor),
      ),
    );
    return semanticId == null
        ? button
        : Semantics(identifier: semanticId, button: true, child: button);
  }
}

// ─── Cart badge ────────────────────────────────────────────────────────────────

class _CartBadge extends StatelessWidget {
  const _CartBadge({required this.cartStore});

  final CartStore cartStore;

  @override
  Widget build(BuildContext context) {
    return Stack(
      alignment: Alignment.center,
      children: [
        IconButton(
          icon: const Icon(Icons.shopping_cart_outlined),
          tooltip: 'Ver carrinho'.tr,
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const CartScreen()),
          ),
        ),
        if (cartStore.totalItems > 0)
          Positioned(
            top: 8,
            right: 8,
            child: IgnorePointer(
              child: CircleAvatar(
                radius: 8,
                backgroundColor: Colors.red,
                child: Text(
                  '${cartStore.totalItems}',
                  style: const TextStyle(fontSize: 10, color: Colors.white),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

// ─── RPC-powered suggestions (sections + products) ─────────────────────────────

class _SuggestionsPanel extends StatelessWidget {
  const _SuggestionsPanel({
    required this.rpcRows,
    required this.rpcLoading,
    required this.respondida,
    required this.termo,
    required this.loja,
    required this.localFallback,
    required this.loadedProducts,
    required this.onPickSection,
    required this.onPickProduct,
    required this.isPartnerStore,
    this.farmacia,
  });

  final List<Map<String, dynamic>> rpcRows;
  final bool rpcLoading;
  final bool respondida;
  final String termo;
  final String loja;
  final List<PartnerProduct> localFallback;
  final List<PartnerProduct> loadedProducts;
  final ValueChanged<String> onPickSection;
  final ValueChanged<PartnerProduct> onPickProduct;
  final bool isPartnerStore;

  /// 18/11/2026: farmácia aberta que recebe pedidos — "Pedir à farmácia" primeiro.
  final FarmaciaDaPesquisa? farmacia;

  PartnerProduct? _resolveProduct(Map<String, dynamic> row) {
    final id = (row['id'] ?? '').toString();
    if (id.isEmpty) return null;
    for (final p in loadedProducts) {
      if (p.id == id) return p;
    }
    // Synthesize a lightweight product if the RPC returned an id not in memory.
    return PartnerProduct(
      id: id,
      restaurantId: (row['restaurant_id'] ?? '').toString(),
      name: (row['name'] ?? '').toString(),
      description: (row['description'] ?? '').toString(),
      price: (row['price'] as num?)?.toDouble() ?? 0.0,
      photoUrl: (row['photo_url'] ?? '').toString(),
      isAvailable: true,
      category: (row['category'] ?? '').toString(),
      categoryRoot: (row['category_root'] ?? '').toString(),
      ageRestricted: row['age_restricted'] == true,
      variableWeight: pesoVariavelDaLinha(row),
    );
  }

  @override
  Widget build(BuildContext context) {
    final resultados = separarResultadosPesquisa(rpcRows);
    final sections = resultados.seccoes;
    final products = resultados.produtos;

    final hasRpc = sections.isNotEmpty || products.isNotEmpty;

    if (rpcLoading && !hasRpc) {
      return Container(
        color: context.tema.superficie,
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: const Center(
          child: SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    }

    if (!hasRpc && localFallback.isEmpty) {
      // m11 (09/11): nunca beco sem saída — "Não encontrei X aqui" + "Pede ao Amigo".
      if (!rpcLoading && respondida) {
        return Container(
          color: context.tema.superficie,
          child: PesquisaSemResultado(termo: termo, loja: loja, farmacia: farmacia),
        );
      }
      return const SizedBox.shrink();
    }

    return Container(
      color: context.tema.superficie,
      child: ListView(
        padding: const EdgeInsets.symmetric(vertical: 4),
        children: [
          for (final s in sections)
            ListTile(
              dense: true,
              leading: const Icon(Icons.folder_outlined, size: 22),
              title: Text(
                (s['name'] ?? s['category_root'] ?? '').toString(),
                style:
                    const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
              ),
              subtitle: Text('Categoria'.tr,
                  style: TextStyle(fontSize: 11, color: context.tema.pedra500)),
              onTap: () => onPickSection(
                  (s['category_root'] ?? s['name'] ?? '').toString()),
            ),
          if (sections.isNotEmpty && products.isNotEmpty)
            const Divider(height: 1),
          for (final r in products)
            Builder(builder: (_) {
              final p = _resolveProduct(r);
              if (p == null) return const SizedBox.shrink();
              return ListTile(
                dense: true,
                leading: ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: p.photoUrl.isNotEmpty
                      ? FotoRede(p.photoUrl, largura: 36, altura: 36)
                      : Container(
                          width: 36,
                          height: 36,
                          color: context.tema.pedra200,
                          child: Icon(
                              Icons.image_not_supported_outlined,
                              size: 18,
                              color: context.tema.pedra500),
                        ),
                ),
                title: Text(p.name,
                    style: const TextStyle(
                        fontSize: 13, fontWeight: FontWeight.w600)),
                subtitle: Text(
                    // B1: exibido = cobrado (markup runtime não-parceiro).
                    eur(PricingService.applyMarkup(p.price, isPartnerStore)),
                    style: const TextStyle(fontSize: 12)),
                onTap: () => onPickProduct(p),
              );
            }),
          // Local fallback when RPC has no rows yet (e.g. first keystrokes).
          if (!hasRpc)
            for (final p in localFallback)
              ListTile(
                dense: true,
                leading: ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: p.photoUrl.isNotEmpty
                      ? FotoRede(p.photoUrl, largura: 36, altura: 36)
                      : Container(
                          width: 36,
                          height: 36,
                          color: context.tema.pedra200,
                          child: Icon(
                              Icons.image_not_supported_outlined,
                              size: 18,
                              color: context.tema.pedra500),
                        ),
                ),
                title: Text(p.name,
                    style: const TextStyle(
                        fontSize: 13, fontWeight: FontWeight.w600)),
                subtitle: Text(
                    // B1: exibido = cobrado (markup runtime não-parceiro).
                    eur(PricingService.applyMarkup(p.price, isPartnerStore)),
                    style: const TextStyle(fontSize: 12)),
                onTap: () => onPickProduct(p),
              ),
        ],
      ),
    );
  }
}
