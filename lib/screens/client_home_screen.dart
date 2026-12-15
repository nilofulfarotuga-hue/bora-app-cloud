import 'dart:async';

import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../auth/auth_store.dart';
import '../services/interruptores_app.dart';
import '../config/app_colors.dart';
import '../config/bora_tema.dart';
import '../config/app_spacing.dart';
import '../config/maps_config.dart';
import '../models/client_address.dart';
import '../models/order_model.dart';
import '../models/rating_model.dart';
import '../models/restaurant_model.dart';
import '../models/ride_kind.dart';
import '../services/assistant_service.dart';
import '../services/client_address_service.dart';
import '../services/location_service.dart';
import '../stores/cart_store.dart';
import '../stores/carwash_store.dart';
import '../stores/casa_store.dart';
import '../stores/inicio_vivo_store.dart';
import '../stores/order_store.dart';
import '../stores/restaurant_store.dart';
import '../stores/session_store.dart';
import '../stores/tvde_store.dart';
import '../widgets/address_autocomplete_field.dart';
import '../widgets/web_push_card.dart';
import '../widgets/cara_nova/cara_nova.dart';
import '../widgets/bora/bora.dart';
import '../widgets/bora_assistant_fab.dart';
import 'client/assistant/amigo_bora_entrada.dart';
import '../widgets/home/checkin_diario_card.dart';
import '../widgets/home/convite_categorias.dart';
import '../widgets/home/respirar_categorias.dart';
import '../widgets/home/descobrir_secao.dart';
import '../widgets/home/lista_barata_entrada.dart';
import '../widgets/home/meus_habituais.dart';
import '../models/destaque_bora.dart';
import '../widgets/destaque_bora_faixa.dart';
import '../widgets/home/convite_amigos_faixa.dart';
import '../widgets/home/faixa_partilha_convite.dart';
import '../services/ferramentas_service.dart';
import 'ferramentas_screen.dart';
import '../widgets/home/receita_do_dia_card.dart';
import '../widgets/home/home_feed.dart';
import '../widgets/home/inicio_vivo_seccoes.dart';
import '../widgets/language_toggle.dart';
import '../widgets/notification_bell.dart';
import 'carry_groceries_screen.dart';
import 'client/carwash/carwash_service_screen.dart';
import 'client/loja_online/loja_online_screen.dart';
import '../services/loja_online_service.dart';
import '../services/link_carrinho.dart' show kLojaGuardaFc;
import '../utils/business_opener.dart';
import '../utils/inicio_vivo.dart';
import '../utils/selos_novo.dart';
import 'client/casa/casa_categoria_screen.dart';
import 'client/cleaning/cleaning_bookings_screen.dart';
import 'client/services/services_category_screen.dart';
import 'client_addresses_screen.dart';
import 'global_search_screen.dart';
import 'rating_screen.dart';
import 'restaurants_screen.dart';
import 'send_package_form_screen.dart';
import 'errand_form_screen.dart';
import 'stores_screen.dart';
import 'client/tvde/tvde_entrada_screen.dart';
import 'festas_screen.dart';
import 'sobremesas_screen.dart';

import '../l10n/tr.dart';
import '../widgets/pergunta_promocoes.dart';
import '../services/definicoes_cache.dart';

class ClientHomeScreen extends StatefulWidget {
  const ClientHomeScreen({super.key, this.inicioVivo});

  /// Página inicial viva (nota-90 B10). Só para testes: por omissão a página
  /// cria a sua, com o relógio de Lisboa e as leituras do servidor.
  final InicioVivoStore? inicioVivo;

  @override
  State<ClientHomeScreen> createState() => _ClientHomeScreenState();
}

class _ClientHomeScreenState extends State<ClientHomeScreen>
    with WidgetsBindingObserver {
  // BUG 3 (2026-05-17) — Realtime listener for the unrated rating dialog.
  // OrderStore exposes `lastDeliveredAt`, updated whenever an order
  // transitions to delivered via Realtime. When the timestamp moves into
  // the recent past (≤10s), we re-run _checkUnratedOrders after a small
  // UX delay so the dialog appears in foreground without an app reopen.
  OrderStore? _orderStore;
  // BUG 3 (2026-05-17) — guard against concurrent runs.
  // _checkUnratedOrders is now triggered from three places (initState,
  // didChangeAppLifecycleState.resumed, OrderStore listener) so a quick
  // resume + Realtime delivered could stack two RatingScreen pushes.
  bool _ratingCheckInFlight = false;

  // nota-90 B10 (05/12/2026): página inicial viva. Com `feature_inicio_vivo`
  // desligado o store devolve a ordem de sempre e a página fica como era.
  late final InicioVivoStore _inicioVivo =
      widget.inicioVivo ?? InicioVivoStore();
  String? _sessaoInicioVivo;

  void _onInicioVivo() {
    if (mounted) setState(() {});
  }

  void _carregarInicioVivo() {
    _sessaoInicioVivo = context.read<AuthStore>().userId;
    _inicioVivo.carregar(sessao: _sessaoInicioVivo);
  }

  @override
  void initState() {
    super.initState();
    _inicioVivo.addListener(_onInicioVivo);
    // Loja Online (15/11/2026, fechar-tudo-15-11 ponto E): o ladrilho só
    // aparece com loja_online_ativa ligada no painel.
    LojaOnlineService.instance.ativa.addListener(_onLojaOnline);
    LojaOnlineService.instance.atualizarInterruptor();
    // Ferramentas (09/12/2026): o ladrilho só aparece com alguma das três
    // ligada no painel (a mesma regra da antiga faixa).
    unawaited(_carregarFerramentas());
    // Partilha no início (15/12/2026): o convite no lugar da faixa
    // "Chega a horas". Primeiro desenho com o último valor conhecido, depois
    // confirma-se no servidor (sem piscar).
    unawaited(_carregarConviteNoTopo());
    // BUG #5 (2026-05-12) — observa lifecycle para re-checar pedidos avaliáveis
    // quando app volta ao foreground (não precisa reabrir manualmente).
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.read<RestaurantStore>().loadRestaurantsFromSupabase();
      // Lavagem Auto: saber se a categoria esta aberta antes de
      // desenhar o ladrilho (ver _buildCategoryGrid).
      context.read<CarwashStore>().refreshSettings();
      // Casa (31/10): o mesmo para a Casa e manutenção (casa_config().visivel).
      context.read<CasaStore>().refreshSettings();
      // 17/11/2026: selo "Novo" no canto dos atalhos (definição selos_novo).
      _carregarSelosNovo();
      _carregarInicioVivo();
      // Bora Motorista so para quem tem acesso (regra 30/09, caso Beatriz 06/10).
      context.read<TvdeStore>().refreshAccess();
      _detectLocation();
      // Sessão 6 §44 — abre RatingScreen se há pedido entregue ainda não avaliado.
      _checkUnratedOrders();
      // 03/11/2026 (bloco H): pergunta das promoções, UMA vez, a quem nunca
      // respondeu (inclui quem acabou de se registar). Espera uns segundos
      // para não aparecer por cima da avaliação de um pedido.
      _perguntaPromocoes = Timer(const Duration(seconds: 3), () {
        if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? false)) return;
        PerguntaPromocoes.mostrarSeFaltar(context);
      });
      // BUG 3 (2026-05-17) — attach Realtime listener on OrderStore.
      _orderStore = context.read<OrderStore>();
      _orderStore!.addListener(_onOrderStoreChanged);
    });
  }

  Timer? _perguntaPromocoes;

  /// Selo "Novo" por atalho (17/11/2026): chave do atalho → último dia.
  /// Vazio enquanto não chega ou se a leitura falhar (só o selo não aparece).
  Map<String, String> _selosNovo = const {};

  Future<void> _carregarSelosNovo() async {
    try {
      final v = await lerDefinicao(Supabase.instance.client, kSelosNovoChave)
          .timeout(const Duration(seconds: 10));
      if (!mounted) return;
      setState(() => _selosNovo = lerSelosNovo(v));
    } catch (e) {
      debugPrint('ClientHome._carregarSelosNovo => $e');
    }
  }

  @override
  void dispose() {
    _perguntaPromocoes?.cancel();
    _inicioVivo.removeListener(_onInicioVivo);
    if (widget.inicioVivo == null) _inicioVivo.dispose();
    WidgetsBinding.instance.removeObserver(this);
    _orderStore?.removeListener(_onOrderStoreChanged);
    LojaOnlineService.instance.ativa.removeListener(_onLojaOnline);
    super.dispose();
  }

  void _onLojaOnline() {
    if (mounted) setState(() {});
  }

  bool _ferramentasLigadas = false;

  /// `feature_convite_no_topo` (15/12/2026): com a cara nova, o convite
  /// "Partilha o teu link e ganha" fica no sítio da faixa "Chega a horas".
  bool _conviteNoTopo =
      InterruptoresApp.instance.ligadoAgora(InterruptoresApp.conviteNoTopo);

  Future<void> _carregarConviteNoTopo() async {
    final v =
        await InterruptoresApp.instance.ligado(InterruptoresApp.conviteNoTopo);
    if (mounted && v != _conviteNoTopo) setState(() => _conviteNoTopo = v);
  }

  Future<void> _carregarFerramentas() async {
    final e = await FerramentasService().estado();
    if (mounted && e.algumaLigada) setState(() => _ferramentasLigadas = true);
  }

  // BUG #5 (2026-05-12) — quando a app volta ao foreground (resumed),
  // re-verifica pedidos delivered não-avaliados. Resolve "modal só aparece
  // ao reabrir app" sem precisar de fechar/reabrir manualmente.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      _checkUnratedOrders();
      // Aprovado no painel enquanto a app estava em fundo → aparece ao voltar.
      context.read<TvdeStore>().refreshAccess();
      // A hora (e o tempo) podem ter mudado com a app em fundo.
      _carregarInicioVivo();
    }
  }

  void _onOrderStoreChanged() {
    if (!mounted) return;
    final stamp = _orderStore?.lastDeliveredAt;
    if (stamp == null) return;
    if (DateTime.now().difference(stamp).inSeconds > 10) return;
    // Small UX delay so the user sees the delivered status before the
    // rating prompt covers it.
    Future<void>.delayed(const Duration(seconds: 2), () {
      if (mounted) _checkUnratedOrders();
    });
  }

  /// BR §44.6 — pós-login/abertura, procura pedido `delivered` recente
  /// (≤ 48h) com avaliação pendente (driver e/ou partner). Abre
  /// RatingScreen sequencialmente para cada sujeito ainda não avaliado.
  ///
  /// Anti-spam (DEFAULT padrão Glovo, 2026-05-11): se o cliente saltar
  /// o mesmo pedido 2× consecutivas (counter em SharedPreferences), o
  /// pedido deixa de prompt. Total = 1 mostra automática + 2 skips.
  ///
  /// Aplica a TODOS service_type (restaurant, storeShopping,
  /// carryGroceries, sendPackage). Falhas silenciosas.
  Future<void> _checkUnratedOrders() async {
    if (_ratingCheckInFlight) return;
    _ratingCheckInFlight = true;
    try {
      final supabase = Supabase.instance.client;
      final user = supabase.auth.currentUser;
      if (user == null) return;

      // 1) Candidatos: pedidos delivered nas últimas 48h.
      final since = DateTime.now()
          .toUtc()
          .subtract(const Duration(hours: 48))
          .toIso8601String();
      final List<dynamic> candidateRows = await supabase
          .from('orders')
          .select()
          .eq('user_id', user.id)
          .eq('status', 'delivered')
          .gte('delivered_at', since)
          .order('delivered_at', ascending: false);
      if (!mounted) return;
      if (candidateRows.isEmpty) return;

      // 2) Subjects já avaliados por este utilizador para estes pedidos.
      final orderIds = candidateRows
          .map((r) => (r as Map)['id'] as String?)
          .whereType<String>()
          .toList();
      if (orderIds.isEmpty) return;
      final List<dynamic> ratedRows = await supabase
          .from('ratings')
          .select('order_id, subject_type')
          .eq('rater_user_id', user.id)
          .inFilter('order_id', orderIds);
      final ratedBySubject = <String, Set<String>>{};
      for (final r in ratedRows) {
        final m = (r as Map);
        final oid = m['order_id'] as String?;
        final st = m['subject_type'] as String?;
        if (oid == null || st == null) continue;
        ratedBySubject.putIfAbsent(oid, () => <String>{}).add(st);
      }

      // 3) Skip counters (anti-spam).
      final prefs = await SharedPreferences.getInstance();

      // 4) Procurar primeiro pedido com pelo menos um sujeito pendente.
      for (final raw in candidateRows) {
        final row = (raw as Map).cast<String, dynamic>();
        final orderId = row['id'] as String?;
        if (orderId == null) continue;

        final skipKey = 'rating_skipped_${orderId}_count';
        if ((prefs.getInt(skipKey) ?? 0) >= 2) continue;

        final order = OrderModel.fromSupabase(row);
        final rated = ratedBySubject[orderId] ?? const <String>{};
        final driverId = order.assignedDriverId;
        final restaurantId = row['restaurant_id'] as String?;
        final needsDriver = driverId != null &&
            driverId.isNotEmpty &&
            !rated.contains('driver');
        final needsPartner = order.isPartnerStore &&
            restaurantId != null &&
            restaurantId.isNotEmpty &&
            !rated.contains('partner');

        if (!needsDriver && !needsPartner) continue;

        await Future<void>.delayed(const Duration(milliseconds: 1200));
        if (!mounted) return;

        var anySkipped = false;
        if (needsDriver) {
          final result = await Navigator.of(context).push<bool>(
            MaterialPageRoute<bool>(
              builder: (_) => RatingScreen(
                order: order,
                subjectType: RatingSubjectType.driver,
                subjectId: driverId,
              ),
            ),
          );
          if (result != true) anySkipped = true;
        }
        if (!mounted) return;
        if (needsPartner) {
          final result = await Navigator.of(context).push<bool>(
            MaterialPageRoute<bool>(
              builder: (_) => RatingScreen(
                order: order,
                subjectType: RatingSubjectType.partner,
                subjectId: restaurantId,
              ),
            ),
          );
          if (result != true) anySkipped = true;
        }

        if (anySkipped) {
          await prefs.setInt(
              skipKey, (prefs.getInt(skipKey) ?? 0) + 1);
        }
        break; // only ever ask about one order per app open
      }
    } catch (e) {
      debugPrint('[unrated_orders] $e');
    } finally {
      _ratingCheckInFlight = false;
    }
  }

  /// Pre-fills the CartStore delivery address on startup.
  /// Priority: 1) cart já preenchido  2) client_addresses default
  ///           3) Casa (SessionStore legacy)  4) GPS
  Future<void> _detectLocation() async {
    if (!mounted) return;
    final cartStore = context.read<CartStore>();

    if (cartStore.dropoffStreet.isNotEmpty) return;

    // 2) endereço default em client_addresses (padrão Uber/Glovo).
    try {
      final list = await ClientAddressService.instance.list();
      if (!mounted) return;
      if (cartStore.dropoffStreet.isNotEmpty) return;
      final defaultAddr = list.where((a) => a.isDefault).cast<ClientAddress?>()
          .firstWhere((_) => true, orElse: () => null);
      if (defaultAddr != null) {
        cartStore.updateDeliveryAddress(
          street: defaultAddr.address,
          city: defaultAddr.city ?? '',
          postalCode: defaultAddr.postalCode ?? '',
          location: (defaultAddr.lat != null && defaultAddr.lng != null)
              ? LatLng(defaultAddr.lat!, defaultAddr.lng!)
              : null,
        );
        return;
      }
    } catch (_) {/* sem rede ou sem auth — cai para Casa/GPS */}

    final sessionStore = context.read<SessionStore>();
    if (sessionStore.hasHomeAddress) {
      cartStore.updateDeliveryAddress(
        street: sessionStore.homeStreet!,
        city: sessionStore.homeCity ?? '',
        postalCode: '',
        location: sessionStore.homeLocation,
      );
      return;
    }

    final location = await LocationService.getCurrentLocation();
    if (location == null || !mounted) return;

    final address =
        await LocationService.reverseGeocode(location, googleApiKey);
    if (!mounted) return;
    if (cartStore.dropoffStreet.isNotEmpty) return;

    cartStore.updateDeliveryAddress(
      street: address ??
          '${location.latitude.toStringAsFixed(4)}, ${location.longitude.toStringAsFixed(4)}',
      city: '',
      postalCode: '',
      location: location,
    );
  }

  Future<void> _handleTestMode() async {
    if (!mounted) return;
    final authStore = context.read<AuthStore>();
    final sessionStore = context.read<SessionStore>();
    // TROCA DE MODO NAO E SAIR (2026-08-29). Aqui fazia-se `logout()` antes
    // de ir ao ecra de escolha — e por isso a escolha seguinte pedia sempre a
    // palavra-passe outra vez, mesmo a quem so queria mudar de perfil na
    // mesma conta. A sessao FICA; e o ecra de escolha que decide: com sessao
    // aberta troca por dentro, sem sessao e que manda entrar.
    //
    // `authStore` continua a ser lido acima porque limpamos as contas locais
    // em memoria — o que sai e a conta ACTIVA, nao a sessao.
    authStore.clearActiveAccountsKeepingSession();
    await sessionStore.clearRole();
    if (!mounted) return;
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  void _openAddressPicker() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const _AddressPickerScreen()),
    );
  }

  // LOCALIZAÇÃO NUNCA TRAVA (2026-08-24): navegar não exige morada.
  // Sem endereço vê-se tudo na mesma (ordenação padrão, sem distâncias);
  // a morada só é pedida onde faz falta — no checkout de uma ENTREGA
  // (CartStore.finishOrder/startCardPaymentDraft; recolha nunca exige).
  // O nome mantém-se pelos 11 call sites — o "guard" hoje só navega.
  void _navigateWithAddressGuard(VoidCallback nav) => nav();

  // 07/12/2026 (fecho-tudo, bloco A): a cara nova do cliente pendura-se por
  // cima do ecrã de sempre (só com `feature_cara_nova_cliente` e o visual v2).
  @override
  Widget build(BuildContext context) =>
      CaraNovaCliente(builder: _construir);

  Widget _construir(BuildContext context) {
    final addressLine = context.select<CartStore, String>((store) {
      final street = store.dropoffStreet.trim();
      final city = store.dropoffCity.trim();
      if (street.isEmpty && city.isEmpty) return 'Seleccionar morada'.tr;
      if (street.isEmpty) return city;
      if (city.isEmpty) return street;
      return '$street, $city';
    });

    final authStore = context.watch<AuthStore>();
    final firstName = () {
      final name = authStore.displayName ?? '';
      // nota-90 B10: com a página viva, a saudação segue a hora de Lisboa
      // ("Bom dia, Ana"; sem nome para o visitante).
      if (_inicioVivo.ligado) return _inicioVivo.saudacao(nome: name);
      return name.isEmpty ? 'Olá!' : 'Olá, ${name.split(' ').first}!';
    }();
    // Entrou ou saiu uma conta: o "Para ti" é de quem tem a sessão.
    if (_inicioVivo.ligado && authStore.userId != _sessaoInicioVivo) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && authStore.userId != _sessaoInicioVivo) {
          _carregarInicioVivo();
        }
      });
    }
    // "Os meus habituais" só contam para a ordem com a página viva ligada.
    final temHabituais = _inicioVivo.ligado &&
        context.select<OrderStore, bool>((s) => escolherHabituais(
              s.ordersForCurrentClient(
                  phone: authStore.currentClient?.phone,
                  userId: authStore.userId),
            ).isNotEmpty);

    final caraNova = context.tema.ehCaraNova;
    void pesquisar() {
      _navigateWithAddressGuard(() {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => const GlobalSearchScreen(),
          ),
        );
      });
    }

    final acoes = <Widget>[
      // Alternador de idioma (2026-09-01) — primeiro dos actions para
      // ficar bem à vista de quem não lê português. Vale para a app
      // toda, não só para esta tela.
      const LanguageToggle(),
      // BUG 4 (Fase 6 / 2026-04-30): NotificationBell agora visível.
      const NotificationBell(),
      IconButton(
        icon: Icon(Icons.swap_horiz, color: context.tema.sobreBarraTopo),
        tooltip: 'Mudar modo'.tr,
        onPressed: _handleTestMode,
      ),
    ];
    // Cara nova: a linha do tempo na Guarda só com a página viva a tê-lo.
    final cartaoTempo = _inicioVivo.ligado ? _inicioVivo.cartaoDoTempo : null;

    return Scaffold(
      backgroundColor: context.tema.fundo,
      floatingActionButton: const BoraClientFabs(),
      body: Column(
        children: [
          if (caraNova)
            // Mesmo sítio e mesmos botões: morada, idioma, sino, mudar modo e
            // a pesquisa por cima das categorias — só mais bonito.
            CabecalhoInicioCaraNova(
              morada: addressLine,
              onMorada: _openAddressPicker,
              saudacao: firstName,
              linhaTempo: cartaoTempo?.titulo,
              subLinha: cartaoTempo?.subtitulo ?? 'O que precisas hoje?'.tr,
              dicaPesquisa: 'O que queres pedir hoje?'.tr,
              onPesquisar: pesquisar,
              acoes: acoes,
            )
          else
          BoraAppBar(
            title: firstName,
            // A saudação pela hora é mais comprida do que o "Olá, …".
            titleMaxLines: _inicioVivo.ligado ? 2 : null,
            subtitle: 'O que precisas hoje?'.tr,
            actions: acoes,
          ),
          Expanded(
            child: SingleChildScrollView(
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(
                Spacing.lg,
                Spacing.lg,
                Spacing.lg,
                Spacing.xxxl,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // [Web 07/10/2026] Só no navegador e só até a permissão
                  // estar dada: regista o token em client_push_tokens.
                  const WebPushCard(role: 'client'),
                  // Cara nova: a morada e a pesquisa estão no cabeçalho verde.
                  if (!caraNova) ...[
                  BoraAddressBar(
                    label: 'Entrega em'.tr,
                    address: addressLine,
                    onTap: _openAddressPicker,
                    onHeader: true,
                  ),
                  const SizedBox(height: Spacing.md),
                  BoraSearchField(
                    hint: 'O que queres pedir hoje?'.tr,
                    readOnly: true,
                    // A LUPA ACHA TUDO (05/10): lojas de todas as secções e
                    // produtos — antes abria a lista de restaurantes, que só
                    // filtrava restaurantes pelo nome.
                    onTap: pesquisar,
                  ),
                  ],
                  // Amigo Bora (08/11/2026): a entrada ÚNICA do assistente —
                  // "Ajuda-me a escolher" junto à pesquisa (o botão flutuante
                  // do assistente saiu). Some com o assistente desligado.
                  const AmigoBoraEntrada(),
                  // 11/11/2026 (Danilo: "para chegar às categorias tem de
                  // descer muito"): espaços mais curtos, habituais e check-in
                  // compactos e a receita do dia passou para BAIXO da grelha.
                  const SizedBox(height: Spacing.lg),
                  // nota-90 B10 (05/12/2026): as secções e a ordem vêm de
                  // [_seccao]. Com a página viva desligada é a ordem de
                  // sempre (habituais, check-in, categorias, receita, faixas,
                  // lojas); ligada, muda com a hora, o tempo e os eventos.
                  for (final s
                      in _inicioVivo.seccoes(temHabituais: temHabituais))
                    ..._seccao(context, s, authStore),
                  // Espaco para o botao redondo de ajuda (BoraSupportFab, canto
                  // inferior direito) nao ficar por cima do ultimo elemento —
                  // com a grelha a 4 colunas o ultimo ladrilho passou a chegar
                  // mais perto do fundo.
                  const SizedBox(height: 88),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Os widgets de uma secção da página (nota-90 B10). As quatro secções
  /// vivas vêm do [SeccaoVivaInicio]; as outras são as de sempre, com os
  /// mesmos espaços de antes.
  List<Widget> _seccao(
      BuildContext context, SeccaoInicio seccao, AuthStore authStore) {
    switch (seccao) {
      case SeccaoInicio.evento:
      case SeccaoInicio.tempo:
      case SeccaoInicio.destaqueDaHora:
      case SeccaoInicio.paraTi:
        return [SeccaoVivaInicio(seccao: seccao, store: _inicioVivo)];
      case SeccaoInicio.habituais:
        // Os meus habituais (adendo 4 · item 6, 29/10/2026): os
        // últimos pedidos, repetidos num toque. Some sozinho sem
        // pedidos entregues ou com o interruptor desligado.
        return const [MeusHabituais()];
      case SeccaoInicio.checkin:
        // Bora Todo Dia (13/10): check-in diário com sequência de 7
        // dias. Some sozinho se o servidor o tiver desligado.
        return [
          CheckinDiarioCard(
            key: ValueKey('checkin-${authStore.userId ?? ''}'),
          ),
        ];
      case SeccaoInicio.categorias:
        return [
          _buildCategoryGrid(context),
          const SizedBox(height: Spacing.lg),
          // Cara nova (07/12/2026): "Chega a horas ou ganhas 1 €" logo a
          // seguir às categorias. Só com os tempos justos e a garantia de
          // pontualidade ligados (B15); sem eles não ocupa espaço.
          // 15/12/2026 (partilha-no-inicio, pedido do Danilo): com
          // `feature_convite_no_topo` ligado, no mesmo sítio vai o convite
          // "Partilha o teu link e ganha 5 €". Sem conta ou com o convite
          // desligado fica vazio (não volta a garantia, para não piscar).
          if (context.tema.ehCaraNova)
            if (_conviteNoTopo)
              FaixaPartilhaConvite(
                key: ValueKey('convite-topo-${authStore.userId ?? ''}'
                    '-${_temContaParaConvite(authStore)}'),
                temConta: _temContaParaConvite(authStore),
              )
            else
              const FaixaGarantiaPontualidade(),
        ];
      case SeccaoInicio.receita:
        // Bora Todo Dia (15/10): receita do dia; some sozinha se o
        // servidor a tiver desligado. Desde 11/11 vem depois das
        // categorias (o cliente chega primeiro ao que quer pedir).
        return [
          ReceitaDoDiaCard(
            key: ValueKey('receita-${authStore.userId ?? ''}'),
          ),
          // Descobrir (nota-90 B9, 05/12/2026): coleções de lojas que
          // mudam sozinhas e listas prontas de mercado, logo a seguir à
          // receita. Some sozinha com `feature_descobrir` desligado ou sem
          // nada para mostrar.
          DescobrirSecao(
            key: ValueKey('descobrir-${authStore.userId ?? ''}'),
          ),
          // nota-90 B33 (06/12/2026): "Lista mais barata da Guarda". Some
          // sozinha com `feature_lista_mais_barata` desligado.
          ListaBarataEntrada(
            key: ValueKey('lista-barata-${authStore.userId ?? ''}'),
          ),
          // nota-90 A2 (05/12/2026): "Convida um amigo". Some sozinha
          // com o convite por link desligado no painel. Desde 15/12/2026
          // some também quando o convite já está no topo (cara nova com
          // `feature_convite_no_topo`), para não aparecer duas vezes.
          if (!(context.tema.ehCaraNova && _conviteNoTopo))
            ConviteAmigosFaixa(
              key: ValueKey('convite-${authStore.userId ?? ''}'),
            ),
          // Ferramentas: desde 09/12/2026 é um ladrilho 3D na grelha das
          // categorias (ver tileFerramentas), já não uma faixa aqui.
        ];
      case SeccaoInicio.faixas:
        // FAIXAS DA HOME (05/10): carrossel lido de `home_banners`
        // (gerido no painel admin). Vazio ou com erro, volta o banner
        // antigo — a home nunca fica vazia.
        return [
          HomeBannerCarousel(
            key: ValueKey('faixas-${authStore.userId ?? ''}'),
            fallback: BoraPromoBanner(
              title: 'Entregas rápidas\ne seguras'.tr,
              subtitle: 'Tudo o que precisas à distância de um toque'.tr,
              trailingIcon: Icons.delivery_dining,
              onTap: () => _navigateWithAddressGuard(() {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => const RestaurantsScreen(),
                  ),
                );
              }),
            ),
          ),
          // nota-90 B18 (06/12/2026): Destaque Bora — lojas patrocinadas
          // (etiqueta "Patrocinado") logo a seguir às faixas. Some com o
          // interruptor `feature_destaque_bora` desligado.
          DestaqueBoraFaixa(
            key: ValueKey('destaque-bora-${authStore.userId ?? ''}'),
            lugar: DestaqueLugar.inicio,
          ),
          const SizedBox(height: Spacing.xl),
        ];
      case SeccaoInicio.lojas:
        // Pede outra vez · Os mais pedidos · Novidades · cozinhas ·
        // Todas as lojas — cada secção carrega e falha sozinha.
        return [HomeFeedSections(sessaoId: authStore.userId)];
    }
  }

  /// Cliente com conta aberta: nem visitante nem a sessão de convidado
  /// (`guest@bora.com`), que não têm link de convite.
  static bool _temContaParaConvite(AuthStore a) =>
      a.userId != null && !a.isGuestSession && !a.isVisitante;

  Widget _buildCategoryGrid(BuildContext context) {
    // Guarda FC (13/12/2026, pedido do Danilo): quadrado próprio que abre a
    // loja do clube. Só aparece a quem o servidor deixa ver a loja (hoje está
    // escondida com so_lista_permissao: o catálogo não a traz a mais ninguém).
    final lojaGfc = context.select<RestaurantStore, RestaurantModel?>(
        (s) => s.restaurantById(kLojaGuardaFc));
    final tiles = <_TileData>[
      _TileData(
        label: 'Restaurantes',
        gradient: AppColors.tileRestaurants,
        imageAsset: 'assets/categories/cat_restaurantes.png',
        onTap: () => _navigateWithAddressGuard(() {
          Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const RestaurantsScreen()),
          );
        }),
      ),
      _TileData(
        label: 'Supermercados',
        gradient: AppColors.tileSupermarkets,
        imageAsset: 'assets/categories/cat_supermercados.png',
        onTap: () => _navigateWithAddressGuard(() {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => const StoresScreen(
                  initialCategory: BusinessCategory.supermarket),
            ),
          );
        }),
      ),
      _TileData(
        label: 'Farmácia',
        gradient: AppColors.tilePharmacy,
        imageAsset: 'assets/categories/cat_farmacia.png',
        onTap: () => _navigateWithAddressGuard(() {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => const StoresScreen(
                  initialCategory: BusinessCategory.pharmacy),
            ),
          );
        }),
      ),
      _TileData(
        label: 'Lojas',
        gradient: AppColors.tileStores,
        imageAsset: 'assets/categories/cat_lojas.png',
        onTap: () => _navigateWithAddressGuard(() {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => const StoresScreen(
                  initialCategory: BusinessCategory.store),
            ),
          );
        }),
      ),
      if (lojaGfc != null)
        _TileData(
          label: 'Guarda FC',
          gradient: AppColors.tileGuardaFc,
          imageAsset: 'assets/categories/cat_guarda_fc.png',
          onTap: () => _navigateWithAddressGuard(
              () => openBusiness(
                  context, context.read<RestaurantStore>(), lojaGfc)),
        ),
      _TileData(
        label: 'Enviar\nEncomenda',
        gradient: AppColors.tileSendPackage,
        imageAsset: 'assets/categories/cat_encomenda.png',
        onTap: () => _navigateWithAddressGuard(() {
          // 21/10/2026 (fechar-pendencias A1): com `tvde_encomendas_enabled`
          // ligado, as encomendas correm no motor do Bora Motorista (mesmo
          // preço, despacho e pagamentos; só mudam as palavras).
          // N2 (21/10): e com a MESMA regra de acesso — passam pela porta do
          // Bora Motorista (quem não tem acesso vê o "pedir acesso"; o servidor
          // recusa `no_tvde_access` nos dois tipos). Desligado: o fluxo antigo.
          final encomendasNovas = context.read<TvdeStore>().encomendasEnabled;
          Navigator.push(
            context,
            MaterialPageRoute(
                builder: (_) => encomendasNovas
                    ? const TvdeEntradaScreen(rideKind: RideKind.encomendas)
                    : const SendPackageFormScreen()),
          );
        }),
      ),
      _TileData(
        label: 'Levar\nCompras',
        gradient: AppColors.tileCarryGroceries,
        imageAsset: 'assets/categories/cat_compras.png',
        onTap: () => _navigateWithAddressGuard(() {
          Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const CarryGroceriesScreen()),
          );
        }),
      ),
      _TileData(
        label: 'Favores',
        gradient: AppColors.tileErrand,
        imageAsset: 'assets/categories/cat_favores.png',
        onTap: () => _navigateWithAddressGuard(() {
          Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const ErrandFormScreen()),
          );
        }),
      ),
      _TileData(
        label: 'Reservar\nMesa',
        gradient: AppColors.tileReserveTable,
        imageAsset: 'assets/categories/cat_reservar_mesa.png',
        onTap: () => _navigateWithAddressGuard(() {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                  'Escolhe um restaurante para reservar mesa.'.tr),
              duration: const Duration(seconds: 2),
            ),
          );
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) =>
                  const RestaurantsScreen(reservationsOnly: true),
            ),
          );
        }),
      ),
      _TileData(
        label: 'Beleza',
        gradient: AppColors.tileServices,
        imageAsset: 'assets/categories/cat_beleza.png',
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const ServicesCategoryScreen()),
        ),
      ),
      _TileData(
        label: 'Limpeza',
        gradient: AppColors.tileCleaning,
        imageAsset: 'assets/categories/cat_limpeza.png',
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const CleaningBookingsScreen()),
        ),
      ),
      // Casa e manutenção (2026-10-31) — faz-tudo: montagens, reparações,
      // jardim, pequenas mudanças. Logo a seguir à Limpeza (antes da Lavagem
      // Auto). Só aparece com a categoria aberta (casa_config().visivel, que
      // nasce desligada) — no molde da Lavagem: mostrar o ladrilho com o
      // serviço fechado só daria erro ao toque. Sem guarda de morada: a
      // morada pede-se dentro do próprio fluxo.
      // 09/11/2026 (lançamento): ícone 3D cartoon próprio (casinha com caixa
      // de ferramentas, chave inglesa e berbequim, gerado no Gemini; nome em
      // duas linhas "Casa e Manutenção", adendo 1 de 09/11) e o selo "Novo" enquanto durar a
      // definição `casa_novo_ate` (painel > Casa > Definições > Novidade).
      if (context.watch<CasaStore>().enabled)
        _TileData(
          label: 'Casa e\nManutenção',
          gradient: AppColors.tileCasa,
          imageAsset: 'assets/categories/cat_casa.png',
          selo: context.watch<CasaStore>().seloNovo() ? 'Novo'.tr : null,
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const CasaCategoriaScreen()),
          ),
        ),
    ];

    // TVDE — categoria por descobrir (regra do Danilo 30/09, caso Beatriz 06/10).
    // Quem tem users.tvde_access ve o Bora Motorista; os novos cadastros veem
    // "Nova categoria", pedem acesso com nome e telefone e o Danilo aprova no
    // painel (Pedidos de acesso TVDE). Enquanto o acesso nao foi lido nao se
    // desenha nenhum dos dois (evita mostrar a quem nao pode e o pisca-pisca).
    // 04/11/2026 (fechar-bora-motorista): com `tvde_app_visivel` fechado
    // NENHUM dos dois se desenha, nem a quem tem acesso.
    final tvde = context.watch<TvdeStore>();
    if (tvde.mostrarBoraMotorista) {
      tiles.add(
        _TileData(
          label: 'Bora\nMotorista',
          gradient: AppColors.tileServices,
          imageAsset: 'assets/categories/cat_motorista.png',
          onTap: () => _navigateWithAddressGuard(() {
            Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const TvdeEntradaScreen()),
            );
          }),
        ),
      );
    } else if (tvde.mostrarCategoriaPorDescobrir) {
      tiles.add(
        _TileData(
          label: 'Nova\ncategoria',
          gradient: AppColors.tileServices,
          iconData: Icons.auto_awesome,
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const TvdeEntradaScreen()),
          ),
        ),
      );
    }

    // Festas (2026-08-25) — salgados, doces e bolos por encomenda.
    tiles.add(
      _TileData(
        label: 'Festas',
        gradient: AppColors.tileFestas,
        imageAsset: 'assets/categories/cat_festas.png',
        onTap: () => _navigateWithAddressGuard(() {
          Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const FestasScreen()),
          );
        }),
      ),
    );

    // Sobremesas (2026-08-27) — acai, gelados e doces. Filtro visual apenas:
    // o fluxo de compra e o de entrega NORMAL. Uma loja pode estar aqui E em
    // Restaurantes ao mesmo tempo (extra_categories) — e o caso da Goola Acai.
    tiles.add(
      _TileData(
        label: 'Sobremesas',
        gradient: AppColors.tileSobremesas,
        imageAsset: 'assets/categories/cat_sobremesas.png',
        onTap: () => _navigateWithAddressGuard(() {
          Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const SobremesasScreen()),
          );
        }),
      ),
    );

    // Lavagem Auto (2026-08-27) — vamos buscar o carro e entregamos lavado.
    // Sem guarda de morada: a morada pede-se dentro do próprio fluxo e a
    // localização NUNCA trava o pedido (regra de 24/08).
    // TODO(catalogo-visual): trocar por assets/categories/cat_lavagem.png quando
    // o cartoon for gerado (mesmo estilo dos outros ladrilhos). Até lá usa o
    // fallback de ícone — um asset em falta rebentaria o ecrã em runtime.
    // Só aparece com a categoria aberta (carwash_enabled). Mostrar o ladrilho
    // com o serviço fechado só daria erro ao toque.
    if (context.watch<CarwashStore>().enabled) {
      tiles.add(
        _TileData(
          label: 'Lavagem Auto'.tr,
          gradient: AppColors.tileCarwash,
          imageAsset: 'assets/categories/cat_lavagem_auto.png',
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const CarwashServiceScreen()),
          ),
        ),
      );
    }

    // Loja Online (15/11/2026, ponto E): os produtos da loja Shopify da Bora
    // dentro do app, enviados pelo correio. Só com loja_online_ativa ligada no
    // painel; até lá nada muda para o cliente. Usa o desenho das Lojas até
    // haver um ladrilho próprio.
    if (LojaOnlineService.instance.ativa.value) {
      tiles.add(
        _TileData(
          label: 'Loja Online'.tr,
          gradient: AppColors.tileStores,
          imageAsset: 'assets/categories/cat_lojas.png',
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const LojaOnlineScreen()),
          ),
        ),
      );
    }

    // Ferramentas (09/12/2026, pedido do Danilo): ladrilho 3D como os outros
    // (caixa de ferramentas com balão de fala e globo de línguas, Gemini).
    // Abre o ecrã com a Professora, o Tradutor e o Em Dia.
    if (_ferramentasLigadas) {
      tiles.add(
        _TileData(
          label: 'Ferramentas'.tr,
          gradient: AppColors.tileFerramentas,
          imageAsset: 'assets/categories/cat_ferramentas.webp',
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const FerramentasScreen()),
          ),
        ),
      );
    }

    // 4 COLUNAS (2026-08-27, pedido do Danilo): com 3 por linha era preciso
    // rolar muito para ver as categorias todas. Mesmo desenho, so menor —
    // cores, cantos e sombra ficam como estavam.
    //
    // O espacamento encolhe com a coluna extra, senao a celula ficava estreita
    // demais para o rotulo. O racio sobe para 0.88 (celula mais alta que larga)
    // para o nome ter as suas duas linhas sem apertar a ilustracao.
    // O AMIGO (09/11/2026, m11-amigo-rosto): o mosaico "Amigo" com o rostinho
    // animado abre a grelha (amigo_mosaico_categorias no painel).
    //
    // O CONVITE (27/11/2026, home-categorias-convite): uma onda curta e rara
    // faz os mosaicos darem um pulinho para convidar ao toque. O Amigo ocupa
    // a primeira célula mas fica de fora (já tem o rostinho animado).
    // home_convite_categorias no painel; ver widgets/home/convite_categorias.
    return ListenableBuilder(
      listenable: Listenable.merge([
        AssistantFlags.enabled,
        AssistantFlags.rostoAtivo,
        AssistantFlags.mosaico,
      ]),
      builder: (context, _) {
      final comAmigo = amigoMosaicoVisivel();
      final inicio = comAmigo ? 1 : 0;
      // nota-90 B0.1 (05/12/2026): no visual v2 a onda rara dá lugar a um
      // respirar discreto e escalonado (widgets/home/respirar_categorias).
      // Com o visual de sempre fica a onda, tal como estava.
      final respira = context.tema.ehV2;
      final grelha = GridView.count(
      crossAxisCount: 4,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      // 11/11/2026: sem isto a grelha herdava a margem da barra de estado do
      // telemóvel (o Scaffold da home não tem appBar) e abria um buraco
      // vazio por cima das categorias — ~50 px no iPhone.
      padding: EdgeInsets.zero,
      crossAxisSpacing: Spacing.sm,
      mainAxisSpacing: Spacing.sm,
      childAspectRatio: 0.88,
      children: [
        if (comAmigo) const AmigoMosaico(),
        ...tiles.indexed.map((par) {
        final (i, t) = par;
        // Semantics identifiers para testes E2E (Maestro): label → resource-id.
        const semanticsIds = {
          'Restaurantes': 'tile_restaurantes',
          'Supermercados': 'tile_supermercados',
          'Favores': 'tile_favores',
          'Limpeza': 'tile_limpeza',
          'Casa e\nManutenção': 'tile_casa',
        };
        final Widget card;
        if (t.imageAsset != null) {
          card = BoraTileCard.image(
            label: t.label.tr,
            gradient: t.gradient,
            imageAsset: t.imageAsset!,
            onTap: t.onTap,
            compacto: true,
            // 17/11/2026: além do selo próprio (Casa), o selo "Novo" ligado no
            // painel para este atalho (selos_novo).
            selo: t.selo ??
                (seloNovoNoAtalho(_selosNovo, t.label, DateTime.now())
                    ? 'Novo'.tr
                    : null),
          );
        } else {
          // Fallback legacy (ainda sem PNG da categoria) — ver TODO no tile.
          // ignore: deprecated_member_use_from_same_package
          card = BoraTileCard(
            label: t.label.tr,
            gradient: t.gradient,
            iconData: t.iconData,
            onTap: t.onTap,
          );
        }
        final id = semanticsIds[t.label];
        final Widget mosaico = respira
            ? RespirarMosaico(indice: inicio + i, child: card)
            : ConviteMosaico(indice: inicio + i, child: card);
        if (id == null) return mosaico;
        return Semantics(identifier: id, child: mosaico);
      }),
      ],
      );
      if (respira) {
        return RespirarCategorias(
          colunas: 4,
          total: inicio + tiles.length,
          child: grelha,
        );
      }
      return ConviteCategorias(
        colunas: 4,
        total: inicio + tiles.length,
        child: grelha,
      );
      },
    );
  }

}

// ─── Internal ──────────────────────────────────────────────────────────────

class _TileData {
  _TileData({
    required this.label,
    required this.gradient,
    required this.onTap,
    this.imageAsset,
    this.iconData,
    this.selo,
  }) : assert(imageAsset != null || iconData != null,
            'tile precisa de imageAsset ou iconData');

  final String label;
  final Gradient gradient;
  final VoidCallback onTap;

  /// Selo do canto (ex.: "Novo"), já traduzido. Só no ladrilho com PNG.
  final String? selo;

  /// Asset PNG 3D (preferido). Quando ausente, usa [iconData] no tile legacy.
  final String? imageAsset;

  /// Fallback enquanto o asset PNG da categoria não existir (ex.: Serviços).
  final IconData? iconData;
}

// ─── Address picker screen ─────────────────────────────────────────────────

/// 26/10 (melhorias-paridade, item 5): o MESMO seletor de morada da página
/// inicial, aberto pelo "Trocar" do ecrã de pagamento.
Future<void> abrirSeletorDeMorada(BuildContext context) => Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const _AddressPickerScreen()),
    );

class _AddressPickerScreen extends StatefulWidget {
  const _AddressPickerScreen();

  @override
  State<_AddressPickerScreen> createState() => _AddressPickerScreenState();
}

class _AddressPickerScreenState extends State<_AddressPickerScreen> {
  final _ctrl = TextEditingController();
  bool _loadingGps = false;
  List<ClientAddress> _savedAddresses = const [];
  bool _loadingSaved = true;

  @override
  void initState() {
    super.initState();
    _loadSavedAddresses();
  }

  Future<void> _loadSavedAddresses() async {
    try {
      final list = await ClientAddressService.instance.list();
      if (mounted) {
        setState(() {
          _savedAddresses = list;
          _loadingSaved = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loadingSaved = false);
    }
  }

  void _useSaved(ClientAddress a) {
    final LatLng? loc = (a.lat != null && a.lng != null)
        ? LatLng(a.lat!, a.lng!)
        : null;
    context.read<CartStore>().updateDeliveryAddress(
          street: a.address,
          city: a.city ?? '',
          postalCode: a.postalCode ?? '',
          location: loc,
        );
    Navigator.of(context).pop();
  }

  Future<void> _openManageAddresses() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const ClientAddressesScreen()),
    );
    // Reload after returning — utilizador pode ter adicionado/editado.
    await _loadSavedAddresses();
  }

  Widget _savedAddressTile(ThemeData theme, ClientAddress a) {
    final icon = switch (a.label.toLowerCase()) {
      'casa' || 'home' => Icons.home_rounded,
      'trabalho' || 'work' => Icons.work_rounded,
      _ => Icons.place_rounded,
    };
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: ListTile(
        leading: Icon(icon, color: theme.colorScheme.primary),
        title: Row(
          children: [
            Flexible(
              child: Text(a.label,
                  style: const TextStyle(fontWeight: FontWeight.w700)),
            ),
            if (a.isDefault) ...[
              const SizedBox(width: 6),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: Colors.green.shade100,
                  borderRadius: BorderRadius.circular(context.tema.raioSm),
                ),
                child: Text('Predefinido'.tr,
                    style: TextStyle(fontSize: 10, color: context.tema.sucessoVivo)),
              ),
            ],
          ],
        ),
        subtitle: Text(
          a.address,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => _useSaved(a),
      ),
    );
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _useGps() async {
    setState(() => _loadingGps = true);
    final location = await LocationService.getCurrentLocation();
    if (!mounted) return;
    setState(() => _loadingGps = false);

    if (location == null) {
      final msg = LocationService.isConsentBlocked
          ? 'Activa a localização nas definições para fazer pedidos'.tr
          : 'Não foi possível obter a localização GPS.';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(msg)),
      );
      return;
    }

    final address =
        await LocationService.reverseGeocode(location, googleApiKey);
    if (!mounted) return;

    context.read<CartStore>().updateDeliveryAddress(
          street: address ??
              '${location.latitude.toStringAsFixed(4)}, ${location.longitude.toStringAsFixed(4)}',
          city: '',
          postalCode: '',
          location: location,
        );
    Navigator.of(context).pop();
  }

  void _useHome() {
    final session = context.read<SessionStore>();
    if (!session.hasHomeAddress) return;
    context.read<CartStore>().updateDeliveryAddress(
          street: session.homeStreet!,
          city: session.homeCity ?? '',
          postalCode: '',
          location: session.homeLocation,
        );
    Navigator.of(context).pop();
  }

  void _onAddressSelected(String address, dynamic coords) {
    context.read<CartStore>().updateDeliveryAddress(
          street: address,
          city: '',
          postalCode: '',
          location: coords,
        );
    _showSaveAsHomeDialog(address, coords);
  }

  void _showSaveAsHomeDialog(String address, dynamic coords) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Guardar como Casa?'.tr),
        content: Text(address),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.of(ctx).pop();
              Navigator.of(context).pop();
            },
            child: Text('Não'.tr),
          ),
          TextButton(
            onPressed: () {
              context.read<SessionStore>().setHomeAddress(
                    street: address,
                    city: '',
                    location: coords,
                  );
              Navigator.of(ctx).pop();
              Navigator.of(context).pop();
            },
            child: Text('Guardar'.tr),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final session = context.watch<SessionStore>();

    return Scaffold(
      backgroundColor: context.tema.superficie,
      appBar: AppBar(
        title: Text(
          'Morada de entrega'.tr,
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        backgroundColor: context.tema.barraTopo,
        foregroundColor: context.tema.sobreBarraTopo,
        elevation: 0,
        flexibleSpace: const DecoratedBox(
          decoration: BoxDecoration(gradient: AppColors.headerGradient),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(Spacing.lg),
        children: [
          // LOCALIZAÇÃO NUNCA TRAVA: a pesquisa vem PRIMEIRO — escrever a
          // morada é o caminho principal; o GPS é um atalho mais abaixo.
          AddressAutocompleteField(
            controller: _ctrl,
            labelText: 'Pesquisar morada'.tr,
            // Escolher aqui abre o "Guardar como Casa?": só por toque numa
            // sugestão (ou nas guardadas abaixo), nunca ao sair do campo.
            confirmarAoSair: false,
            onSelected: _onAddressSelected,
          ),
          const SizedBox(height: Spacing.sm),
          Text(
            'Escreve a tua morada para veres as lojas e entregas perto de ti.'.tr,
            style: theme.textTheme.bodySmall,
          ),
          const Divider(height: Spacing.xl),
          // ── Endereços guardados (client_addresses) ─────────────────────
          if (_loadingSaved)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Center(
                child: SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            )
          else if (_savedAddresses.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.only(left: 4, bottom: 4),
              child: Text(
                'As minhas moradas'.tr,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            for (final a in _savedAddresses) _savedAddressTile(theme, a),
            const SizedBox(height: 8),
          ],
          ListTile(
            leading: const Icon(Icons.edit_location_alt_outlined),
            title: Text('Gerir moradas'.tr),
            subtitle: Text('Adicionar, editar ou eliminar'.tr),
            trailing: const Icon(Icons.chevron_right),
            onTap: _openManageAddresses,
          ),
          const Divider(height: Spacing.xl),
          ListTile(
            leading: const Icon(Icons.my_location_rounded),
            title: Text('Localização actual'.tr),
            subtitle: Text('Usar GPS do dispositivo'.tr),
            trailing: _loadingGps
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.chevron_right),
            onTap: _loadingGps ? null : _useGps,
          ),
          // "Casa" legacy (SessionStore) — escondido se já há endereços
          // guardados em client_addresses (cliente migrou para o novo).
          if (_savedAddresses.isEmpty)
            ListTile(
              leading: Icon(
                Icons.home_rounded,
                color: session.hasHomeAddress ? theme.colorScheme.primary : null,
              ),
              title: Text(
                session.hasHomeAddress ? session.homeStreet! : 'Casa'.tr,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                session.hasHomeAddress
                    ? 'Morada guardada'.tr
                    : 'Nenhuma morada guardada'.tr,
              ),
              trailing: session.hasHomeAddress
                  ? const Icon(Icons.chevron_right)
                  : null,
              onTap: session.hasHomeAddress ? _useHome : null,
            ),
        ],
      ),
    );
  }
}
