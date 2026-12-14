import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';

import '../config/app_colors.dart';
import '../config/bora_tema.dart';
import '../config/ios_launch_flags.dart';
import '../models/business_view_models.dart';
import '../models/order_service_type.dart';
import '../models/restaurant_model.dart';
import '../services/entrega_semanal.dart';
import '../services/registo_pesquisa.dart';
import '../stores/cart_store.dart';
import '../stores/restaurant_store.dart';
import '../utils/business_mapper.dart';
import '../utils/business_opener.dart';
import '../utils/ordenar_lojas.dart';
import '../widgets/bora/bora_screen_app_bar.dart';
import '../widgets/bora/coming_soon.dart';
import '../widgets/bora/lista_estado.dart';
import '../models/destaque_bora.dart';
import '../widgets/bora_assistant_fab.dart';
import '../widgets/destaque_bora_faixa.dart';
import '../widgets/ordem_e_filtros_lojas.dart';
import 'store_categories_screen.dart';
import 'store_products_screen.dart';

import '../l10n/tr.dart';

enum _StoreSort { name, rating }

class StoresScreen extends StatefulWidget {
  const StoresScreen({super.key, this.initialCategory});

  final BusinessCategory? initialCategory;

  @override
  State<StoresScreen> createState() => _StoresScreenState();
}

class _StoresScreenState extends State<StoresScreen>
    with OrdemEFiltrosLojas<StoresScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';
  // B2 (20/10): o que se procura aqui também conta no painel "KPIs de pesquisa".
  final RegistoPesquisa _registo = RegistoPesquisa();
  _StoreSort _sort = _StoreSort.name;

  @override
  void initState() {
    super.initState();
    // Botão "Ordenar" e filtros rápidos (nota-90 B7, 05/12/2026).
    carregarOrdemEFiltros();
    // Entrada directa sem a lista carregada → carrega aqui (04/10).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final store = context.read<RestaurantStore>();
      if (!store.restaurantsLoadedOnce && !store.restaurantsLoading) {
        store.loadRestaurantsFromSupabase();
      }
    });
  }

  @override
  void dispose() {
    _registo.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  /// A categoria do Destaque Bora (nota-90 B18) desta lista; null = sem faixa.
  String? get _categoriaDestaque => switch (widget.initialCategory) {
        BusinessCategory.supermarket => 'supermercados',
        BusinessCategory.pharmacy => 'farmacia',
        BusinessCategory.store => 'lojas',
        _ => null,
      };

  String get _title {
    switch (widget.initialCategory) {
      case BusinessCategory.supermarket:
        return 'Supermercados'.tr;
      case BusinessCategory.store:
        return 'Lojas'.tr;
      case BusinessCategory.pharmacy:
        return 'Farmácias'.tr;
      default:
        return 'Lojas e Farmácias'.tr;
    }
  }

  Widget _buildSearchSortBar(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: _searchCtrl,
          onChanged: (v) {
            setState(() => _query = v);
            _registo.aoEscrever(v);
          },
          onSubmitted: _registo.registarJa,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: 'Pesquisar loja...'.tr,
            prefixIcon: const Icon(Icons.search),
            suffixIcon: _query.isEmpty
                ? null
                : IconButton(
                    icon: const Icon(Icons.clear),
                    tooltip: 'Limpar pesquisa'.tr,
                    onPressed: () {
                      _searchCtrl.clear();
                      setState(() => _query = '');
                    },
                  ),
            filled: true,
            fillColor: context.tema.superficie,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(context.tema.raioMd),
              borderSide: BorderSide.none,
            ),
            contentPadding: const EdgeInsets.symmetric(horizontal: 16),
          ),
        ),
        // Com o botão "Ordenar" novo (nota-90 B7) esta fila antiga sai; volta
        // se o admin desligar `feature_ordenar_lojas`.
        if (!ordenarLigado) ...[
          const SizedBox(height: 12),
          Row(
            children: [
              Text('Ordenar:'.tr,
                  style: TextStyle(color: context.tema.tintaMedia)),
              const SizedBox(width: 8),
              ChoiceChip(
                label: Text('Nome'.tr),
                selected: _sort == _StoreSort.name,
                onSelected: (_) => setState(() => _sort = _StoreSort.name),
              ),
              const SizedBox(width: 8),
              ChoiceChip(
                label: Text('Avaliação'.tr),
                selected: _sort == _StoreSort.rating,
                onSelected: (_) => setState(() => _sort = _StoreSort.rating),
              ),
            ],
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final restaurantStore = context.watch<RestaurantStore>();
    final relevantBusinesses = restaurantStore.restaurants
        .where(
          // belongsTo = categoria principal OU `extra_categories` — a mesma
          // loja pode ser listada em mais do que uma secção.
          (business) =>
              business.belongsTo(BusinessCategory.supermarket) ||
              business.belongsTo(BusinessCategory.store) ||
              business.belongsTo(BusinessCategory.pharmacy),
        )
        .toList();
    // Filtros rápidos e morada do cliente (para ordenar e mostrar a distância).
    final filtradas = filtrarLojas(relevantBusinesses);
    final cliente = ordenarLigado
        ? context.select<CartStore, LatLng?>((c) => c.deliveryLocation)
        : null;

    final supermarketEntries = _buildEntriesForCategory(
      restaurantStore: restaurantStore,
      businesses: filtradas,
      category: BusinessCategory.supermarket,
      cliente: cliente,
    );
    final storeEntries = _buildEntriesForCategory(
      restaurantStore: restaurantStore,
      businesses: filtradas,
      category: BusinessCategory.store,
      cliente: cliente,
    );
    final pharmacyEntries = _buildEntriesForCategory(
      restaurantStore: restaurantStore,
      businesses: filtradas,
      category: BusinessCategory.pharmacy,
      cliente: cliente,
    );

    final showSupermarkets = widget.initialCategory == null ||
        widget.initialCategory == BusinessCategory.supermarket;
    final showStores = widget.initialCategory == null ||
        widget.initialCategory == BusinessCategory.store;
    final showPharmacies = widget.initialCategory == null ||
        widget.initialCategory == BusinessCategory.pharmacy;

    // 04/10: a carregar / falhou ≠ "não há lojas".
    final semDados = relevantBusinesses.isEmpty;
    final aCarregar = semDados &&
        !restaurantStore.restaurantsLoadFailed &&
        (restaurantStore.restaurantsLoading ||
            !restaurantStore.restaurantsLoadedOnce);
    final falhou = semDados && restaurantStore.restaurantsLoadFailed;

    // "A carregar" e "falhou" ocupam a zona da lista inteira (ver o `body`):
    // o esqueleto é ele próprio uma lista e não cabe dentro de outra.
    final sections = <Widget>[];
    if (!aCarregar && !falhou) {
      if (showSupermarkets) {
        sections.addAll(
          _buildSection(
            context: context,
            title: 'Supermercados'.tr,
            entries: supermarketEntries,
          ),
        );
      }
      if (showStores) {
        sections.addAll(
          _buildSection(
            context: context,
            title: 'Lojas'.tr,
            entries: storeEntries,
          ),
        );
      }
      if (showPharmacies) {
        sections.addAll(
          _buildSection(
            context: context,
            title: 'Farmácias'.tr,
            entries: pharmacyEntries,
          ),
        );
      }
    }

    if (sections.isEmpty) {
      sections.add(
        Padding(
          padding: const EdgeInsets.all(24),
          child: Center(
            child: Text(
              filtrosEmUso
                  ? 'Nenhuma loja com estes filtros. Tira um filtro para ver mais.'
                      .tr
                  : 'Nenhuma loja disponível no momento.'.tr,
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: context.tema.fundo,
      floatingActionButton: const BoraClientFabs(),
      appBar: BoraScreenAppBar(title: _title),
      // nota-90 B7: a pesquisa, o botão "Ordenar" e os filtros rápidos ficam
      // fixos no topo; só a lista de lojas rola por baixo.
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
            child: _buildSearchSortBar(context),
          ),
          barraOrdemEFiltros(),
          // nota-90 B18 (06/12/2026): Destaque Bora no topo da categoria,
          // com a etiqueta "Patrocinado". Some com o interruptor desligado.
          if (_categoriaDestaque != null)
            DestaqueBoraFaixa(
              lugar: DestaqueLugar.categoria,
              categoria: _categoriaDestaque,
            ),
          Expanded(
            child: aCarregar
                ? const ListaACarregar()
                : falhou
                    ? ListaComErro(
                        onRetry: () =>
                            restaurantStore.loadRestaurantsFromSupabase(),
                      )
                    : ListView(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
                        children: sections,
                      ),
          ),
        ],
      ),
    );
  }

  List<Widget> _buildSection({
    required BuildContext context,
    required String title,
    required List<_StoreEntry> entries,
  }) {
    if (entries.isEmpty) {
      if (widget.initialCategory != null) {
        return [
          Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 4),
            child: Text(
              title,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(filtrosEmUso
                ? 'Nenhuma loja com estes filtros. Tira um filtro para ver mais.'
                    .tr
                : 'Nenhuma loja disponível nesta categoria.'.tr),
          ),
        ];
      }
      return [];
    }

    return [
      Padding(
        padding: const EdgeInsets.only(top: 8, bottom: 12),
        child: Text(
          title,
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.bold,
            color: context.tema.tintaForte,
          ),
        ),
      ),
      ...entries.map(
        (entry) => Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: _StoreTile(
            entry: entry,
            onTap: () => openBusiness(
              context,
              context.read<RestaurantStore>(),
              entry.business,
            ),
          ),
        ),
      ),
      const SizedBox(height: 12),
    ];
  }

  List<_StoreEntry> _buildEntriesForCategory({
    required RestaurantStore restaurantStore,
    required List<RestaurantModel> businesses,
    required BusinessCategory category,
    required LatLng? cliente,
  }) {
    final entries = <_StoreEntry>[];
    for (final business in businesses) {
      if (!business.belongsTo(category)) continue;
      final retailStore = BusinessMapper.buildRetailStore(
        restaurantStore: restaurantStore,
        business: business,
        sectionCategory: category,
      );
      // null means the section itself is `restaurant` (never here) — skip it.
      // Empty-product stores still appear; StoreProductsScreen shows a message.
      if (retailStore == null) continue;
      final dados = dadosDeOrdenacao(
        business,
        cliente: cliente,
        nota: restaurantStore.avgRatingFor(business.id),
      );
      entries.add(_StoreEntry(
        business: business,
        store: retailStore,
        section: category,
        dados: dados,
      ));
    }

    // C2 — filtro de pesquisa por nome + ordenação (só sobre a lista já carregada).
    final q = _query.trim().toLowerCase();
    final filtered = q.isEmpty
        ? entries
        : entries.where((e) => e.store.name.toLowerCase().contains(q)).toList();
    // nota-90 B7: com o interruptor ligado vale a ordem escolhida em "Ordenar".
    if (ordenarLigado) {
      return ordenarLojas<_StoreEntry>(filtered, ordemAtual, (e) => e.dados);
    }
    filtered.sort((a, b) {
      switch (_sort) {
        case _StoreSort.rating:
          final ra = a.business.avgRating ?? -1;
          final rb = b.business.avgRating ?? -1;
          final byRating = rb.compareTo(ra); // maior avaliação primeiro
          return byRating != 0
              ? byRating
              : a.store.name
                  .toLowerCase()
                  .compareTo(b.store.name.toLowerCase());
        case _StoreSort.name:
          return a.store.name
              .toLowerCase()
              .compareTo(b.store.name.toLowerCase());
      }
    });
    return filtered;
  }
}

/// Abre o negócio com o layout de mercado/loja (categorias ou grelha de
/// produtos). Top-level para ser reutilizada pelo router `openBusiness`, que
/// atende também as secções onde a loja entra por `extra_categories`.
/// Abre a loja: prepara o carrinho ([prepararRetail]) e empurra o ecrã.
Future<void> openRetailBusiness(
  BuildContext context,
  RestaurantModel business,
  RetailStore store,
) async {
  final ecra = await prepararRetail(context, business, store);
  if (ecra == null || !context.mounted) return;
  Navigator.push(context, MaterialPageRoute(builder: (_) => ecra));
}

/// Adendo 2 (13/12/2026): a parte de abrir uma loja que não empurra ecrã —
/// diálogo "Carrinho activo", `configureSession` e o ecrã (categorias com capa,
/// logótipo e nome, ou grelha). A MESMA para a lista e para o link da loja.
Future<Widget?> prepararRetail(
  BuildContext context,
  RestaurantModel business,
  RetailStore store,
) async {
  // LOJA FECHADA E VISITAVEL (regra do Danilo, 27/08 e 10/09; PADRAO_BORA 1.27).
  //
  // Ate 13/09 havia aqui um portao de horario (2026-05-21) que fazia `return`
  // com um aviso quando `isOpenNow()` era falso — os restaurantes ja entravam
  // sempre desde 27/08, mas os mercados e as lojas continuavam a bloquear ao
  // toque. Apanhado pelo autoteste nocturno do CI (run #432, 23:25 UTC: nenhuma
  // das 5 lojas abria). Agora entra-se sempre: o cliente ve categorias, produtos
  // e precos; o travao fica onde deve — em `CartStore.lojaFechada` (aviso ao
  // meter no carrinho, ja configurado abaixo por `vendorFechada`) e no gatilho
  // `trg_store_closed_guard_orders` do servidor.
  //
  // BUG #6 (2026-05-13) — se há carrinho activo de OUTRA loja, pedir
  // confirmação antes de descartar.  configureSession() ainda tem o
  // silent-clear como defesa em profundidade.
  final cart = context.read<CartStore>();
  final differentVendor = cart.items.isNotEmpty &&
      cart.vendorName != null &&
      cart.vendorName != store.name;
  if (differentVendor) {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Carrinho activo'.tr),
        content: Text(
          'Tens itens no carrinho de {0}. Queres cancelar e começar novo pedido em {1}?'
              .trArgs([cart.vendorName, store.name]),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('Voltar'.tr),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('Sim, novo pedido'.tr),
          ),
        ],
      ),
    );
    if (confirm != true) return null;
    if (!context.mounted) return null;
    cart.clearCart();
  }

  // Prefer the store's real coordinates (now present in DB for non-partners
  // too) so distance_km reflects the actual pickup→dropoff route. Fallback
  // to the client's delivery location if missing.
  final pickupLocation = business.location ?? cart.deliveryLocation;

  cart.configureSession(
    // 11/11/2026 (farmácias da Sé e Teixeira): loja PARCEIRA de retalho segue
    // o fluxo do parceiro, igual à Boom e ao Sabores do Brasil — o pedido toca
    // no painel da loja, a loja aceita e prepara, o estafeta só levanta.
    // Com storeShopping o pedido ficava "compra em loja sem contrato" (aceite
    // sozinho, sem toque ao parceiro). Não-parceiras continuam storeShopping.
    serviceType: business.isPartner
        ? OrderServiceType.restaurant
        : OrderServiceType.storeShopping,
    isPartnerStore: business.isPartner,
    vendorComingSoon: business.comingSoon,
    vendorComingSoonText: business.comingSoonLabel,
    vendorName: store.name,
    vendorRestaurantId: business.id,
    // 26/10 (adendo A4): a mesma regra de toda a app (pausa, Festas, "Em breve").
    vendorFechada: business.fechadaParaCliente,
    vendorAvisoFechada: business.avisoLojaFechada,
    pickupLocation: pickupLocation,
    pickupStreet: business.address,
    pickupCity: null,
    pickupPostalCode: null,
  );

  final isLargeStore = business.category == BusinessCategory.supermarket ||
      business.category == BusinessCategory.store;

  return isLargeStore
      ? StoreCategoriesScreen(
          restaurantId: business.id,
          storeName: store.name,
          isPartnerStore: business.isPartner,
        )
      : StoreProductsScreen(
          restaurantId: business.id,
          storeName: store.name,
          isPartnerStore: business.isPartner,
        );
}

class _StoreTile extends StatelessWidget {
  const _StoreTile({required this.entry, required this.onTap});

  final _StoreEntry entry;
  final VoidCallback onTap;

  Color _bannerColor(BusinessCategory cat) {
    switch (cat) {
      case BusinessCategory.supermarket:
        return AppColors.primary;
      case BusinessCategory.pharmacy:
        return AppColors.primaryMid;
      case BusinessCategory.store:
        return AppColors.primaryDeep;
      default:
        return AppColors.textSecondary;
    }
  }

  IconData _categoryIcon(BusinessCategory cat) {
    switch (cat) {
      case BusinessCategory.supermarket:
        return Icons.local_grocery_store_rounded;
      case BusinessCategory.pharmacy:
        return Icons.local_pharmacy_rounded;
      case BusinessCategory.store:
        return Icons.storefront_rounded;
      default:
        return Icons.store_rounded;
    }
  }

  String _categoryLabel(BusinessCategory cat) {
    switch (cat) {
      case BusinessCategory.supermarket:
        return 'Supermercado'.tr;
      case BusinessCategory.pharmacy:
        return 'Farmácia'.tr;
      case BusinessCategory.store:
        return 'Loja'.tr;
      default:
        return 'Loja'.tr;
    }
  }

  @override
  Widget build(BuildContext context) {
    final cat = entry.section;
    final bannerColor = _bannerColor(cat);

    // `cartao_loja`: é por aqui que o arnês das capturas da App Store abre uma
    // loja (`integration_test/demo_real_test.dart`). Sem identificador o teste
    // teria de adivinhar pelo tipo do widget — e adivinhava mal, porque isto é
    // um `GestureDetector` e não um `InkWell`.
    return Semantics(
      identifier: 'cartao_loja',
      // `container: true` (2026-09-08): sem isto o identificador podia ser
      // fundido num no de semantica maior, e o centro desse no cai FORA do
      // `GestureDetector` — o toque do arnes acertava no vazio e a corrida
      // 34279643078 ficou parada na lista de supermercados, com
      // `03-video-loja.png` e `zz-falha-*.png` do mesmo tamanho ao byte.
      container: true,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          decoration: BoxDecoration(
            color: context.tema.superficie,
            borderRadius: BorderRadius.circular(context.tema.raioLg),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.07),
                blurRadius: 10,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // ── Banner ───────────────────────────────────────────────────
              Container(
                height: 80,
                decoration: BoxDecoration(
                  color: bannerColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.vertical(
                      top: Radius.circular(context.tema.raioLg)),
                ),
                child: Row(
                  children: [
                    const SizedBox(width: 16),
                    _StoreLogo(
                      // Interruptor 5.2.1 (ios-lancamento): logótipo de loja
                      // NÃO-parceira escondido no iOS quando ligado — ver
                      // config/ios_launch_flags.dart.
                      photoUrl: shouldHideStoreLogo(
                              isPartner: entry.business.isPartner)
                          ? ''
                          : entry.business.photoUrl,
                      name: entry.store.name,
                      bannerColor: bannerColor,
                      fallbackIcon: _categoryIcon(cat),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            entry.store.name,
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.bold,
                              color: context.tema.tintaForte,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _categoryLabel(cat),
                            style: TextStyle(
                              fontSize: 12,
                              color: context.tema.pedra600,
                            ),
                          ),
                          // Pausa do parceiro (04/10): "Fechada
                          // temporariamente — volta às HH:MM".
                          if (entry.business.emPausa()) ...[
                            const SizedBox(height: 4),
                            LojaFechadaChip(
                              texto: entry.business.statusLabel(),
                              dense: true,
                            ),
                          ],
                        ],
                      ),
                    ),
                    Icon(Icons.arrow_forward_ios,
                        size: 16, color: context.tema.pedra500),
                    const SizedBox(width: 16),
                  ],
                ),
              ),

              // ── Footer ───────────────────────────────────────────────────
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                child: Row(
                  children: [
                    Icon(
                      Icons.delivery_dining_rounded,
                      size: 15,
                      color: context.tema.pedra600,
                    ),
                    const SizedBox(width: 6),
                    // Expanded (era Text + Spacer): com a distância ao lado, o
                    // texto encolhe em vez de rebentar a linha em ecrãs estreitos.
                    Expanded(
                      // 13/12/2026: loja semanal/diária → "Entrega grátis ·
                      // Todos os dias 10–20h" / "Entrega 2,50 € · À terça".
                      child: ListenableBuilder(
                        listenable: EntregaSemanalEstado.instance,
                        builder: (context, _) => Text(
                          _rodapeEntrega(entry.business.id),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: context.tema.pedra700,
                          ),
                        ),
                      ),
                    ),
                    // nota-90 B7: a distância que serve à ordem "Mais perto".
                    if (entry.dados.distanciaKm != null) ...[
                      Icon(Icons.place_outlined,
                          size: 15, color: context.tema.pedra600),
                      const SizedBox(width: 2),
                      Text(
                        '${entry.dados.distanciaKm!.toStringAsFixed(1)} km',
                        key: const Key('loja_distancia'),
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: context.tema.pedra700,
                        ),
                      ),
                      if (entry.business.comingSoon) const SizedBox(width: 8),
                    ],
                    if (entry.business.comingSoon) const ComingSoonChip(),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StoreLogo extends StatelessWidget {
  const _StoreLogo({
    required this.photoUrl,
    required this.name,
    required this.bannerColor,
    required this.fallbackIcon,
  });

  final String photoUrl;
  final String name;
  final Color bannerColor;
  final IconData fallbackIcon;

  @override
  Widget build(BuildContext context) {
    final initial = name.isNotEmpty ? name[0].toUpperCase() : '?';

    if (photoUrl.isNotEmpty) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: SizedBox(
          width: 56,
          height: 56,
          child: CachedNetworkImage(
            imageUrl: photoUrl,
            fit: BoxFit.cover,
            fadeInDuration: const Duration(milliseconds: 120),
            placeholder: (_, __) =>
                _FallbackLogo(initial: initial, color: bannerColor),
            errorWidget: (_, __, ___) =>
                _FallbackLogo(initial: initial, color: bannerColor),
          ),
        ),
      );
    }

    return _FallbackLogo(initial: initial, color: bannerColor);
  }
}

class _FallbackLogo extends StatelessWidget {
  const _FallbackLogo({required this.initial, required this.color});

  final String initial;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 56,
      height: 56,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(14),
      ),
      alignment: Alignment.center,
      child: Text(
        initial,
        style: const TextStyle(
          fontSize: 24,
          fontWeight: FontWeight.bold,
          color: Colors.white,
        ),
      ),
    );
  }
}

class _StoreEntry {
  const _StoreEntry({
    required this.business,
    required this.store,
    required this.section,
    required this.dados,
  });

  final RestaurantModel business;
  final RetailStore store;

  /// Dados para ordenar a lista (nota-90 B7); a distância também se mostra
  /// no cartão.
  final DadosOrdenacao dados;

  /// Secção onde esta entrada está a ser mostrada (pode diferir da categoria
  /// principal do negócio quando vem de `extra_categories`).
  final BusinessCategory section;
}

/// O rodapé do cartão da loja: o de sempre, ou o resumo da entrega
/// semanal/diária quando a loja a tem (13/12/2026).
String _rodapeEntrega(String lojaId) {
  EntregaSemanalEstado.instance.carregarResumo();
  final r = EntregaSemanalEstado.instance.resumoDe(lojaId);
  return r?.textoRodape ?? 'Estafeta entrega rápida'.tr;
}
