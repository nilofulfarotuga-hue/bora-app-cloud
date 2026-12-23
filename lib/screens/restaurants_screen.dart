import 'dart:async' show unawaited;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';

import '../config/app_spacing.dart';
import '../config/ios_launch_flags.dart';
import '../models/order_service_type.dart';
import '../models/restaurant_model.dart';
import '../services/order_eta_service.dart';
import '../services/pricing_service.dart';
import '../services/registo_pesquisa.dart';
import '../stores/cart_store.dart';
import '../stores/favorite_store.dart';
import '../stores/restaurant_store.dart';
import '../utils/business_mapper.dart';
import '../utils/business_opener.dart';
import '../utils/cozinhas.dart';
import '../utils/ordenar_lojas.dart';
import '../widgets/bora/bora_screen_app_bar.dart';
import '../widgets/bora/bora_search_field.dart';
import '../widgets/bora/coming_soon.dart';
import '../widgets/bora/lista_estado.dart';
import '../models/destaque_bora.dart';
import '../widgets/bora_assistant_fab.dart';
import '../widgets/destaque_bora_faixa.dart';
import '../widgets/avaliacoes/nota_loja_avaliacoes.dart';
import '../widgets/modo_ocupado_ligado.dart';
import '../widgets/ordem_e_filtros_lojas.dart';
import 'client/reservation/reservation_availability_screen.dart';
import 'restaurant_menu_screen.dart';
import 'restaurant_options_screen.dart';

import '../l10n/tr.dart';
import '../services/entrega_semanal.dart';
import '../utils/euros.dart';
import '../config/bora_tema.dart';
import '../utils/promessa_entrega.dart';
import '../widgets/promessa_entrega_widgets.dart';

class RestaurantsScreen extends StatefulWidget {
  const RestaurantsScreen({
    super.key,
    this.reservationsOnly = false,
    this.cozinha,
  });

  final bool reservationsOnly;

  /// Filtro por tipo de comida (faixas da home, 05/10): chave canónica de
  /// `cozinhaChaves` — ex. 'sushi', 'pizza', 'hamburguer'. Null = todos.
  final String? cozinha;

  @override
  State<RestaurantsScreen> createState() => _RestaurantsScreenState();
}

class _RestaurantsScreenState extends State<RestaurantsScreen>
    with OrdemEFiltrosLojas<RestaurantsScreen> {
  /// Pesquisa local por nome. A barra de pesquisa da home encaminha para este
  /// ecrã — sem um campo aqui o cliente aterrava numa lista sem pesquisa.
  final TextEditingController _search = TextEditingController();
  String _query = '';
  // B2 (20/10): o que se procura aqui também conta no painel "KPIs de pesquisa".
  final RegistoPesquisa _registo = RegistoPesquisa();

  bool get reservationsOnly => widget.reservationsOnly;

  /// parceiros-primeiro (23/12/2026): a lista de Restaurantes abre em
  /// "Recomendadas" (parceiros à frente). "Reservar Mesa" fica como estava.
  @override
  bool get comRecomendadas => !reservationsOnly;

  // Filtros rápidos (29/10/2026): "Aberto agora", "Ir buscar", "Entrega grátis".
  // Só aparecem os que o admin ligou em "Filtros de Descoberta". Desde
  // 05/12/2026 (nota-90 B7) vivem em [OrdemEFiltrosLojas], com o botão
  // "Ordenar", para os mercados e as lojas terem a mesma fila.

  @override
  void initState() {
    super.initState();
    carregarOrdemEFiltros();
    // Se ninguém carregou ainda a lista (entrada directa), carrega aqui —
    // senão o ecrã ficava eternamente "a carregar".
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
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final restaurantStore = context.watch<RestaurantStore>();
    final restaurants = restaurantStore.restaurants
        .where((business) =>
            // Inclui também os negócios cuja `extra_categories` contém
            // `restaurant` (mesma loja listada em mais do que uma secção).
            business.belongsTo(BusinessCategory.restaurant) &&
            (widget.cozinha == null ||
                cozinhaChaves(business.cuisineType)
                    .contains(chaveCozinha(widget.cozinha!))) &&
            (!reservationsOnly ||
                (business.isPartner && business.reservationsEnabled)))
        .toList()
      ..sort((a, b) {
        // Open ones first, then alphabetical.
        final aOpen = a.isOpenNow();
        final bOpen = b.isOpenNow();
        if (aOpen != bOpen) return aOpen ? -1 : 1;
        return a.name.compareTo(b.name);
      });

    final query = _query.trim().toLowerCase();
    final porNome = query.isEmpty
        ? restaurants
        : restaurants
            .where((b) => b.name.toLowerCase().contains(query))
            .toList();
    final filtradas = filtrarLojas(porNome);
    // "Reservar Mesa" não ordena por entrega: fica como estava (abertas
    // primeiro, por nome).
    final comOrdenar = ordenarLigado && !reservationsOnly;
    final cliente = comOrdenar
        ? context.select<CartStore, LatLng?>((c) => c.deliveryLocation)
        : null;
    final visible = comOrdenar
        ? ordenarLojas<RestaurantModel>(
            filtradas,
            ordemAtual,
            (l) => dadosDeOrdenacao(
              l,
              cliente: cliente,
              nota: restaurantStore.avgRatingFor(l.id),
            ),
            emPrimeiro: restauranteEmPrimeiroAgora(),
            // A roda dos parceiros conta com todos, antes da pesquisa e dos
            // filtros: o lugar de cada um não salta quando o cliente filtra.
            roda: [
              for (final b in restaurantStore.restaurants)
                if (b.isPartner && b.belongsTo(BusinessCategory.restaurant))
                  b.id,
            ],
          )
        : filtradas;

    return Scaffold(
      backgroundColor: context.tema.fundo,
      floatingActionButton: const BoraClientFabs(),
      appBar: BoraScreenAppBar(
        title: reservationsOnly
            ? 'Reservar Mesa'.tr
            : widget.cozinha != null
                ? nomeCozinha(chaveCozinha(widget.cozinha!))
                : 'Restaurantes'.tr,
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
                Spacing.lg, Spacing.md, Spacing.lg, 0),
            child: BoraSearchField(
              controller: _search,
              hint: 'Pesquisar restaurantes'.tr,
              onChanged: (v) {
                setState(() => _query = v);
                _registo.aoEscrever(v);
              },
              onSubmitted: _registo.registarJa,
            ),
          ),
          barraOrdemEFiltros(comOrdenar: !reservationsOnly),
          // nota-90 B18 (06/12/2026): Destaque Bora no topo da categoria,
          // com a etiqueta "Patrocinado". Some com o interruptor desligado.
          if (!reservationsOnly && widget.cozinha == null)
            const DestaqueBoraFaixa(
              lugar: DestaqueLugar.categoria,
              categoria: 'restaurantes',
            ),
          Expanded(
            child: restaurants.isEmpty &&
                    (restaurantStore.restaurantsLoading ||
                        !restaurantStore.restaurantsLoadedOnce) &&
                    !restaurantStore.restaurantsLoadFailed
                ? const ListaACarregar()
                : restaurants.isEmpty && restaurantStore.restaurantsLoadFailed
                ? ListaComErro(
                    onRetry: () =>
                        restaurantStore.loadRestaurantsFromSupabase(),
                  )
                : restaurants.isEmpty
                ? const _EmptyState()
                : visible.isEmpty
                    ? (filtrosEmUso && porNome.isNotEmpty
                        ? const _SemLojasComFiltros()
                        : const _NoResults())
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(
                            Spacing.lg, Spacing.md, Spacing.lg, Spacing.xxl),
                        itemCount: visible.length,
                        itemBuilder: (context, index) {
                          final business = visible[index];
                          return RestaurantTile(
                            business: business,
                            onTap: () => openBusiness(
                              context,
                              restaurantStore,
                              business,
                              reservationsOnly: reservationsOnly,
                            ),
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }
}

/// Os filtros rápidos escondem tudo: diz-se o que fazer.
class _SemLojasComFiltros extends StatelessWidget {
  const _SemLojasComFiltros();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Spacing.xxxl),
        child: Text(
          'Nenhuma loja com estes filtros. Tira um filtro para ver mais.'.tr,
          key: const Key('sem_lojas_com_filtros'),
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 16, color: context.tema.textoSecundario),
        ),
      ),
    );
  }
}

/// Pesquisa sem resultados (diferente de "não há restaurantes").
class _NoResults extends StatelessWidget {
  const _NoResults();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.search_off,
              size: 56, color: context.tema.textoSecundario.withValues(alpha: 0.4)),
          const SizedBox(height: Spacing.md),
          Text(
            'Sem resultados para essa pesquisa.'.tr,
            style:
                TextStyle(fontSize: 14, color: context.tema.textoSecundario),
          ),
        ],
      ),
    );
  }
}

/// Abre o negócio com o layout de restaurante (cardápio / ecrã de opções).
/// Top-level para poder ser reutilizada pelo router `openBusiness`, que atende
/// também as secções onde a loja entra por `extra_categories`.
/// Abre o restaurante: prepara o carrinho ([prepararRestaurante]) e empurra o ecrã.
Future<void> openRestaurantBusiness(
  BuildContext context,
  RestaurantStore restaurantStore,
  RestaurantModel business, {
  bool reservationsOnly = false,
}) async {
  final ecra = await prepararRestaurante(context, restaurantStore, business,
      reservationsOnly: reservationsOnly);
  if (ecra == null || !context.mounted) return;
  Navigator.push(context, MaterialPageRoute(builder: (_) => ecra));
}

/// Adendo 2 (13/12/2026): a parte de abrir um restaurante que não empurra
/// ecrã — diálogo "Carrinho activo", `configureSession` e o ecrã certo. É a
/// MESMA função para a lista de lojas e para o link da loja (anúncios,
/// WhatsApp, QR). Devolve null se o cliente disse "Voltar" ou não dá para abrir.
Future<Widget?> prepararRestaurante(
  BuildContext context,
  RestaurantStore restaurantStore,
  RestaurantModel business, {
  bool reservationsOnly = false,
}) async {
  // LOJA FECHADA E VISITAVEL (2026-08-27, pedido do Danilo).
  //
  // Antes, fora de horas o toque no cartao so dava um aviso e nao entrava.
  // Agora entra-se sempre: o cliente ve capa, logo, categorias, produtos,
  // precos e opcoes — nada bloqueado, nada esbatido. O travao passou para o
  // momento de METER NO CARRINHO (ver `CartStore.lojaFechada`) e, do lado do
  // servidor, para o trigger `trg_store_closed_guard_orders` (STORE_CLOSED).
  //
  // Isto nao e agendamento: nao se promete "avisar quando abrir" em lado
  // nenhum, porque isso ainda nao existe.

  // Partner restaurants must have a registered location in the DB.
  if (business.isPartner && business.location == null) {
    debugPrint(
      'RestaurantsScreen: BLOCKED — "${business.name}" has no coordinates.',
    );
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Restaurante sem localização definida. Contacte o suporte.'.tr,
        ),
        duration: const Duration(seconds: 4),
      ),
    );
    return null;
  }

  // BUG #6 (2026-05-13) — se há carrinho activo de OUTRA loja, pedir
  // confirmação antes de descartar.  configureSession() ainda tem o
  // silent-clear como defesa em profundidade.
  final cart = context.read<CartStore>();
  final differentVendor = cart.items.isNotEmpty &&
      cart.vendorName != null &&
      cart.vendorName != business.name;
  if (differentVendor) {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Carrinho activo'.tr),
        content: Text(
          'Tens itens no carrinho de {0}. Queres cancelar e começar novo pedido em {1}?'
              .trArgs([cart.vendorName, business.name]),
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

  // Prefer the restaurant's real coordinates (now present in DB for
  // non-partners too) so distance_km reflects the actual pickup→dropoff
  // route. Fallback to the client's delivery location if missing.
  final pickupLocation = business.location ?? cart.deliveryLocation;

  cart.configureSession(
    serviceType: OrderServiceType.restaurant,
    isPartnerStore: business.isPartner,
    vendorComingSoon: business.comingSoon,
    vendorIsFestas: business.belongsTo(BusinessCategory.festas),
    vendorComingSoonText: business.comingSoonLabel,
    vendorName: business.name,
    vendorRestaurantId: business.id,
    // Fora de horario o cliente ve tudo, so nao mete no carrinho.
    // Festas ficam de fora: vendem por encomenda com aviso previo, o
    // horario delas e de levantamento (regra de 2026-08-25).
    // Pausa do parceiro (04/10) bloqueia também as Festas.
    vendorFechada: business.emPausa() ||
        (!business.isOpenNow() &&
            !business.belongsTo(BusinessCategory.festas)),
    // 27/11/2026 (Sabores do Brasil às 21:38): fora de horas também nas
    // Festas — deixa encher o carrinho, mas os itens "Na hora" marcam-se para
    // quando a loja abrir (a encomenda de festa segue com a data dela).
    vendorForaDeHoras: business.emPausa() || !business.isOpenNow(),
    vendorAvisoFechada: business.avisoLojaFechada,
    pickupLocation: pickupLocation,
    pickupStreet: business.address,
    pickupCity: null,
    pickupPostalCode: null,
  );

  final restaurant = BusinessMapper.buildRestaurantMenu(
    restaurantStore: restaurantStore,
    business: business,
  );

  // BUG 3 (2026-05-15) — se cliente veio do fluxo "Reservar Mesa", saltar
  // o ecrã de opções e ir directamente à reserva.
  // F5 (2026-08-16, decisão CEO): consolidado na implementação NOVA
  // (client/reservation/* — slots reais, estados completos). A legacy
  // ReservationFlowScreen fica ARQUIVADA (ficheiro preservado, sem rota).
  if (reservationsOnly && business.isPartner && business.reservationsEnabled) {
    // "Em breve": a reserva cobra — não deixar entrar no fluxo.
    if (business.comingSoon) {
      showComingSoonBlockedSnackBar(context, reserva: true);
      return null;
    }
    return ReservationAvailabilityScreen(
      restaurantId: business.id,
      restaurantName: business.name,
      restaurantPhotoUrl: business.photoUrl,
    );
  }

  // BUG #9+10 (2026-05-13) + D1/D2 (2026-05-14) — mostra ecrã de opções
  // se houver pelo menos uma opção além do menu directo. Cartões são
  // condicionais individualmente em RestaurantOptionsScreen.
  // PARTE C BUG 2 (2026-07-17): antes a condição saltava o ecrã de opções
  // para parceiros SEM reservas/takeaway → entrada inconsistente (uns viam
  // Entrega/Ir buscar/Reservar, outros iam direto ao cardápio). Agora TODO
  // parceiro entra pelo ecrã de opções, que mostra SEMPRE exatamente os
  // serviços activados (Entrega sempre + Ir buscar/Reservar se ligados).
  final showOptions = business.isPartner;

  return showOptions
      ? RestaurantOptionsScreen(
          business: business,
          restaurant: restaurant,
          restaurantId: business.id,
        )
      : RestaurantMenuScreen(
          restaurant: restaurant,
          restaurantId: business.id,
        );
}

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Spacing.xxxl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.restaurant_outlined,
              size: 72,
              color: context.tema.textoSecundario.withValues(alpha: 0.4),
            ),
            const SizedBox(height: Spacing.lg),
            Text(
              'Nenhum restaurante disponível'.tr,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: context.tema.texto,
              ),
            ),
            const SizedBox(height: Spacing.sm),
            Text(
              'Volta mais tarde para ver os restaurantes da tua área.'.tr,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                color: context.tema.textoSecundario,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class RestaurantTile extends StatelessWidget {
  const RestaurantTile({required this.business, required this.onTap});

  final RestaurantModel business;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isPartner = business.isPartner;
    final favorites = context.watch<FavoriteStore>();
    // Favorito pelo id da loja (04/10) — o nome muda, o id não.
    final isFav = favorites.isFavoriteStore(business.id);

    // `cartao_restaurante`: e' por aqui que o arnes das capturas da App Store
    // abre uma ficha de parceiro (`integration_test/demo_real_test.dart`).
    return Semantics(
      identifier: 'cartao_restaurante',
      child: Padding(
        padding: const EdgeInsets.only(bottom: Spacing.sm),
        child: Material(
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
              padding: const EdgeInsets.symmetric(
                  horizontal: Spacing.lg, vertical: Spacing.md),
              child: Row(
                children: [
                  _RestaurantLogo(
                    photoUrl: business.photoUrl,
                    name: business.name,
                    isPartner: isPartner,
                  ),
                  const SizedBox(width: Spacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          business.name,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: context.tema.texto,
                          ),
                        ),
                        const SizedBox(height: Spacing.xs),
                        Wrap(
                          spacing: Spacing.sm,
                          runSpacing: Spacing.xs,
                          children: [
                            _OpenStatusBadge(business: business),
                            if (business.comingSoon) const ComingSoonChip(),
                          ],
                        ),
                        const SizedBox(height: 6),
                        _MetaRow(business: business),
                      ],
                    ),
                  ),
                  GestureDetector(
                    onTap: () => favorites.toggleStore(business.id),
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 200),
                      transitionBuilder: (child, anim) =>
                          ScaleTransition(scale: anim, child: child),
                      child: Icon(
                        isFav ? Icons.favorite : Icons.favorite_border,
                        key: ValueKey(isFav),
                        size: 22,
                        color: isFav
                            ? Colors.redAccent
                            : context.tema.textoSecundario.withValues(alpha: 0.5),
                      ),
                    ),
                  ),
                  const SizedBox(width: Spacing.sm),
                  Icon(
                    Icons.arrow_forward_ios,
                    size: 14,
                    color: context.tema.textoSecundario.withValues(alpha: 0.5),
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

class _RestaurantLogo extends StatelessWidget {
  const _RestaurantLogo({
    required this.photoUrl,
    required this.name,
    required this.isPartner,
  });

  final String photoUrl;
  final String name;
  final bool isPartner;

  @override
  Widget build(BuildContext context) {
    final bgColor = isPartner
        ? context.tema.marca.withValues(alpha: 0.10)
        : context.tema.seloNeutroFundo;
    final textColor =
        isPartner ? context.tema.marcaTexto : context.tema.seloNeutroTexto;
    final initial = name.isNotEmpty ? name[0].toUpperCase() : '?';

    // Interruptor 5.2.1 (ios-lancamento): logótipo de loja NÃO-parceira
    // escondido no iOS quando ligado — ver config/ios_launch_flags.dart.
    final esconder = shouldHideStoreLogo(isPartner: isPartner);

    if (photoUrl.isNotEmpty && !esconder) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(context.tema.raioMd),
        child: SizedBox(
          width: 48,
          height: 48,
          child: CachedNetworkImage(
            imageUrl: photoUrl,
            fit: BoxFit.cover,
            fadeInDuration: const Duration(milliseconds: 120),
            placeholder: (_, __) => _InitialBox(
              initial: initial,
              bgColor: bgColor,
              textColor: textColor,
            ),
            errorWidget: (_, __, ___) => _InitialBox(
              initial: initial,
              bgColor: bgColor,
              textColor: textColor,
            ),
          ),
        ),
      );
    }

    return _InitialBox(
      initial: initial,
      bgColor: bgColor,
      textColor: textColor,
    );
  }
}

class _InitialBox extends StatelessWidget {
  const _InitialBox({
    required this.initial,
    required this.bgColor,
    required this.textColor,
  });

  final String initial;
  final Color bgColor;
  final Color textColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 48,
      height: 48,
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(context.tema.raioMd),
      ),
      alignment: Alignment.center,
      child: Text(
        initial,
        style: TextStyle(
          fontSize: 22,
          fontWeight: FontWeight.w800,
          color: textColor,
        ),
      ),
    );
  }
}

class _OpenStatusBadge extends StatelessWidget {
  const _OpenStatusBadge({required this.business});

  final RestaurantModel business;

  @override
  Widget build(BuildContext context) {
    final open = business.isOpenNow();
    final color = open ? context.tema.sucessoTexto : Colors.red.shade600;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(context.tema.raioMd),
        border: Border.all(color: color.withValues(alpha: 0.4), width: 1),
      ),
      child: Text(
        business.statusLabel(),
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}

class _MetaRow extends StatelessWidget {
  const _MetaRow({required this.business});

  final RestaurantModel business;

  @override
  Widget build(BuildContext context) {
    // C6 (29/10/2026): o modo ocupado do parceiro só soma tempo com o interruptor
    // ligado; desligado (de fábrica) o corpo é exatamente o de sempre.
    // nota-90 · B15: com os TEMPOS JUSTOS ligados o tempo do cartão é a promessa
    // do servidor (a mesma da página da loja, do carrinho e do checkout);
    // desligados (de fábrica) `promessa` vem a null e o tempo é o de sempre.
    // 13/12/2026: lojas semanais/diárias (ovos, Guarda FC) mostram as
    // janelas e a taxa da configuração delas — uma chamada para a lista toda.
    unawaited(EntregaSemanalEstado.instance.carregarResumo());
    return ListenableBuilder(
      listenable: EntregaSemanalEstado.instance,
      builder: (context, _) => ModoOcupadoLigado(
        builder: (context, ocupadoLigado) => PromessaEntregaDaLoja(
          restaurantId: business.id,
          cliente: context.watch<CartStore>().deliveryLocation,
          builder: (context, promessa) =>
              _corpo(context, ocupadoLigado, promessa),
        ),
      ),
    );
  }

  Widget _corpo(
      BuildContext context, bool ocupadoLigado, PromessaEntrega? promessa) {
    final cart = context.watch<CartStore>();
    final store = context.watch<RestaurantStore>();
    final client = cart.deliveryLocation;
    final pickup = business.location;
    final distanceKm = OrderEtaService.distanceKmBetween(client, pickup);
    final window = promessa != null
        ? (promessa.deMin, promessa.ateMin)
        : OrderEtaService.deliveryWindowMinutes(
            clientLocation: client,
            restaurantLocation: pickup,
            extraMinutes:
                ocupadoLigado ? business.extraOcupadoEm(DateTime.now()) : 0,
          );
    final fee = distanceKm == null
        ? null
        : PricingService.estimatedDeliveryFee(
            distanceKm: distanceKm,
            isPartner: business.isPartner,
          );
    // nota-90 · B6: a média que o servidor mantém na loja (avg_rating) quando
    // a cache da store não a tem.
    final rating = store.avgRatingFor(business.id) ?? business.avgRating;

    final semanal = EntregaSemanalEstado.instance.resumoDe(business.id);
    final chips = <Widget>[];
    // 26/10 (item 4): loja fechada nunca mostra tempo de entrega.
    if (business.fechadaParaCliente) {
      chips.add(_metaChip(
        context: context,
        icon: Icons.schedule,
        label: business.faixaFechada,
      ));
    } else if (semanal != null) {
      chips.add(_metaChip(
        context: context,
        icon: Icons.schedule,
        label: semanal.textoHorario,
      ));
    } else if (window != null) {
      chips.add(_metaChip(
        context: context,
        icon: Icons.schedule,
        label: '{0}-{1} min'.trArgs([window.$1, window.$2]),
      ));
    }
    if (distanceKm != null) {
      chips.add(_metaChip(
        context: context,
        icon: Icons.place_outlined,
        label: '${distanceKm.toStringAsFixed(1)} km',
      ));
    }
    if (semanal != null) {
      chips.add(_metaChip(
        context: context,
        icon: Icons.delivery_dining,
        label: semanal.textoTaxa,
      ));
    } else if (fee != null) {
      chips.add(_metaChip(
        context: context,
        icon: Icons.delivery_dining,
        label: eur(fee),
      ));
    }
    if (rating != null) {
      // nota-90 · B6: tocar na nota abre as avaliações da loja.
      chips.add(NotaLojaAvaliacoes(
        restaurantId: business.id,
        restaurantName: business.name,
        media: rating,
        total: business.ratingsCount,
      ));
    }

    if (chips.isEmpty) return const SizedBox.shrink();

    return Wrap(
      spacing: 10,
      runSpacing: 4,
      // A nota tocável é mais alta do que os outros dados: alinham ao centro.
      crossAxisAlignment: WrapCrossAlignment.center,
      children: chips,
    );
  }

  Widget _metaChip({
    required BuildContext context,
    required IconData icon,
    required String label,
    Color? iconColor,
  }) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 13, color: iconColor ?? context.tema.textoSecundario),
        const SizedBox(width: 3),
        Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: context.tema.texto,
          ),
        ),
      ],
    );
  }
}
