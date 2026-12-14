import 'dart:async' show Timer, unawaited;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../config/app_spacing.dart';
import '../models/order_service_type.dart';
import '../models/restaurant_model.dart' show kFestasPrateleiraEncomenda;
import '../models/order_model.dart' show PaymentMethod;
import '../models/partner_product.dart';
import '../services/checkout_site.dart';
import '../services/entrega_semanal.dart';
import '../services/tip_service.dart';
import '../services/wallet_service.dart';
import '../services/weight_portions.dart';
import '../auth/auth_store.dart';
import '../stores/cart_store.dart';
import '../stores/order_store.dart';
import '../stores/restaurant_store.dart';
import '../widgets/checkin/premio_carrinho_banner.dart';
import '../widgets/bora/bora.dart';
import '../widgets/bora/maior_18.dart';
import '../widgets/bora/peso_variavel_nota.dart';
import '../widgets/agendar_pedido_seletor.dart';
import '../widgets/entrega_semanal_seletor.dart';
import '../widgets/aviso_alergenios.dart';
import '../widgets/takeaway/curbside_inputs.dart';
import '../widgets/tip_selector.dart';
import '../widgets/valor_com_risco.dart';
import '../widgets/customer_note_field.dart';
import '../widgets/deposito_volta_nota.dart';
import '../widgets/juntar_mais_tira.dart';
import '../widgets/pedido_grupo_faixa.dart';
import 'complete_profile_screen.dart' show garantirContactoDoCliente;
import 'festas_quando_screen.dart';
import 'orders_screen.dart';
import 'payment_method_screen.dart';

import '../l10n/tr.dart';
import '../utils/euros.dart';
import '../config/bora_tema.dart';
import '../widgets/promessa_entrega_widgets.dart';
import '../widgets/cara_nova/cara_nova.dart';
import '../services/agendar_pedido_service.dart';

class CartScreen extends StatelessWidget {
  const CartScreen({super.key, this.finalizarAoAbrir = false});

  /// 14/12/2026 (pedido feito no site do clube): o carrinho abre e carrega
  /// logo no "Finalizar pedido" uma vez — contacto, morada e janela já vêm
  /// preenchidos, a pessoa só confirma e chega ao pagamento.
  final bool finalizarAoAbrir;

  // 07/12/2026 (fecho-tudo, bloco A): a cara nova do cliente pendura-se por
  // cima do ecrã de sempre (só com `feature_cara_nova_cliente` e o visual v2).
  @override
  Widget build(BuildContext context) =>
      CaraNovaCliente(builder: _construir);

  Widget _construir(BuildContext context) {
    final cartStore = context.watch<CartStore>();
    final pricing = cartStore.pricingBreakdown;
    // UM SÓ TOTAL (05/10/2026): as parcelas e o total são os do
    // `CartStore.resumo` — os do servidor assim que o quote chega, o cálculo
    // local até lá. É a mesma fonte do ecrã de pagamento.
    final resumo = cartStore.resumo;

    final apartmentEnabled = cartStore.apartmentDelivery;
    // A gorjeta fica FORA deste total (o da compra): o saldo Bora e os tokens
    // nunca se calculam sobre um valor com gorjeta. Com o interruptor
    // `tips_checkout_junto_pagamento` (30/10/2026) o painel soma-a só à linha
    // "Total a pagar", porque vai no mesmo pagamento da compra.
    final totalToPay = resumo.total;

    // E6 (10/11/2026): carrinho de loja parceira (comida) com algum prato sem
    // os 14 alergénios preenchidos → "contacta a loja antes de pagar".
    final lojaId = cartStore.vendorRestaurantId;
    final caraNova = context.tema.ehCaraNova;
    // 14/12/2026: quem chega pelo link do site vê o carrinho antes de os
    // produtos da loja carregarem; sem isto o aviso nunca se recalculava e
    // as camisolas apareciam como pratos sem alergénios (visitante).
    context.select<RestaurantStore, (int, int)>((s) => (
          lojaId == null ? 0 : s.partnerProductsForRestaurant(lojaId).length,
          s.produtosRespondidos,
        ));
    final lojasStore = Provider.of<RestaurantStore>(context, listen: false);
    final produtosDaLoja = lojaId == null
        ? const <PartnerProduct>[]
        : lojasStore.partnerProductsForRestaurant(lojaId);
    // O aviso só decide depois de saber o que é cada artigo: os que ainda
    // não estão na loja pedem-se ao servidor (loja escondida da demonstração,
    // carrinho aberto antes de a loja carregar) — 14/12/2026.
    final idsPorDecidir = lojaId == null || !cartStore.isPartnerStore
        ? const <String>[]
        : [
            for (final i in cartStore.items)
              if (lojasStore.produtoPorDecidir(lojaId, i.productId))
                i.productId,
          ];
    if (idsPorDecidir.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(
          lojasStore.garantirProdutosDoCarrinho(lojaId!, idsPorDecidir)));
    }
    final avisoAlergenios = cartStore.isPartnerStore &&
        cartStore.items.isNotEmpty &&
        idsPorDecidir.isEmpty &&
        carrinhoComAlergeniosEmFalta(
          cartStore.items.map((i) => i.productId),
          {for (final p in produtosDaLoja) p.id: p.allergens},
          // 13/12/2026 (Danilo): camisolas não são comida — sem aviso.
          semComida: {
            for (final p in produtosDaLoja)
              if (categoriaSemAlergenios(p.category)) p.id,
          },
        );


    return Scaffold(
      backgroundColor: context.tema.fundo,
      appBar: BoraScreenAppBar(title: 'Carrinho'.tr),
      body: Column(
        children: [
          // nota-90 B13: pedido em grupo (não ocupa espaço com o interruptor desligado).
          const PedidoGrupoFaixa(),

          // Prémio do check-in (21/10/2026): aparece para aplicar na loja certa.
          if (cartStore.items.isNotEmpty)
            const Padding(
              padding: EdgeInsets.fromLTRB(Spacing.lg, Spacing.md, Spacing.lg, 0),
              child: PremioCarrinhoBanner(),
            ),
          if (avisoAlergenios)
            Padding(
              padding: const EdgeInsets.fromLTRB(Spacing.lg, Spacing.md, Spacing.lg, 0),
              // Ovos (loja semanal): "produtos", não "pratos" (13/12/2026).
              child: cartStore.lojaSemanal
                  ? const AvisoAlergenios(noCarrinho: true, produtos: true)
                  : const AvisoAlergenios(noCarrinho: true),
            ),
          Expanded(
            child: cartStore.items.isEmpty
                ? const _EmptyCart()
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(
                      Spacing.lg,
                      Spacing.md,
                      Spacing.lg,
                      Spacing.lg,
                    ),
                    // Missão maiores-18: aviso persistente no topo da lista
                    // quando há tabaco/álcool — o estafeta pede documento.
                    itemCount: cartStore.items.length +
                        (cartStore.hasAgeRestricted ? 1 : 0) +
                        (caraNova ? 1 : 0),
                    separatorBuilder: (_, __) =>
                        const SizedBox(height: Spacing.sm),
                    itemBuilder: (context, index) {
                      // Cara nova (07/12/2026): "Chega entre as 12:35 e as
                      // 12:45" — a promessa da loja (tempos justos, B15) —
                      // no topo da lista, a rolar com os pratos. Sem
                      // promessa não ocupa espaço.
                      if (caraNova) {
                        if (index == 0) {
                          // Loja semanal/diária: a janela escolhida em
                          // vez dos minutos (Danilo, 13/12/2026).
                          return ChegadaEntregaSemanal(
                            lojaId: cartStore.vendorRestaurantId,
                            cartao: true,
                            senao: ChegadaPrometidaCarrinho(
                              restaurantId: cartStore.vendorRestaurantId,
                              cliente: cartStore.deliveryLocation,
                            ),
                          );
                        }
                        index -= 1;
                      }
                      if (cartStore.hasAgeRestricted) {
                        if (index == 0) return const Maior18Aviso();
                        index -= 1;
                      }
                      final item = cartStore.items[index];
                      return _CartItemTile(
                        // Ao peso: "Abóbora Cabotiá — 500 g (meio quilo)".
                        name: WeightPortions.displayName(item),
                        price: item.price,
                        quantity: item.quantity,
                        // T1 (2026-06-11): cliente vê as opções escolhidas
                        // (toppings) — o preço da linha já as inclui.
                        options: WeightPortions.optionsWithoutWeight(item)
                            .map((o) => o.resumo)
                            .toList(),
                        onDecrease: () => cartStore.decreaseQuantity(item),
                        onIncrease: () => cartStore.increaseQuantity(item),
                        onRemove: () => cartStore.removeItem(item),
                        variableWeight: item.variableWeight,
                        depositUnits: item.depositUnits,
                      );
                    },
                  ),
          ),
          // Painel de checkout limitado a ~62% do ecrã: a lista de itens
          // (Expanded, acima) mantém sempre espaço para rolar, e dentro do
          // painel o resumo de preços rola enquanto o botão fica pinado.
          ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(context).size.height * 0.62,
            ),
            child: _CheckoutPanel(
              cartStore: cartStore,
              pricing: pricing,
              resumo: resumo,
              apartmentEnabled: apartmentEnabled,
              totalToPay: totalToPay,
              finalizarAoAbrir: finalizarAoAbrir,
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyCart extends StatelessWidget {
  const _EmptyCart();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.shopping_cart_outlined,
            size: 64,
            color: context.tema.textoSecundario.withValues(alpha: 0.5),
          ),
          const SizedBox(height: Spacing.md),
          Text(
            'O carrinho está vazio.'.tr,
            style: TextStyle(
              fontSize: 16,
              color: context.tema.textoSecundario,
            ),
          ),
        ],
      ),
    );
  }
}

class _CartItemTile extends StatelessWidget {
  const _CartItemTile({
    required this.name,
    required this.price,
    required this.quantity,
    this.options = const [],
    required this.onDecrease,
    required this.onIncrease,
    required this.onRemove,
    this.variableWeight = false,
    this.depositUnits = 0,
  });

  final String name;
  final double price;
  final int quantity;
  final List<String> options;
  final VoidCallback onDecrease;
  final VoidCallback onIncrease;
  final VoidCallback onRemove;

  /// 31/10/2026: produto ao quilo — nota "Preço aproximado · …".
  final bool variableWeight;

  /// 09/11/2026: embalagens com depósito Volta por unidade — nota à parte.
  final int depositUnits;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(
          Spacing.md, Spacing.sm, Spacing.xs, Spacing.sm),
      decoration: BoxDecoration(
        color: context.tema.superficie,
        borderRadius: BorderRadius.circular(context.tema.raioLg),
        boxShadow: context.tema.sombraSm,
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: context.tema.texto,
                  ),
                ),
                if (options.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    options.join('\n'),
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.3,
                      color: context.tema.textoSecundario,
                    ),
                  ),
                ],
                const SizedBox(height: 2),
                Text(
                  eur(price),
                  style: TextStyle(
                    fontSize: 14,
                    color: context.tema.textoSecundario,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                PesoVariavelNota(
                  variableWeight: variableWeight,
                  margem: const EdgeInsets.only(top: 2),
                ),
                DepositoVoltaNota(
                  unidades: depositUnits,
                  margem: const EdgeInsets.only(top: 2),
                ),
              ],
            ),
          ),
          // nota-90 B0.1: rótulos para o leitor de ecrã (TalkBack/VoiceOver).
          IconButton(
            tooltip: 'Menos um'.tr,
            icon: const Icon(Icons.remove_circle_outline),
            color: context.tema.textoSecundario,
            onPressed: onDecrease,
          ),
          Text(
            '$quantity',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: context.tema.texto,
            ),
          ),
          IconButton(
            tooltip: 'Mais um'.tr,
            icon: const Icon(Icons.add_circle_outline),
            color: context.tema.acao,
            onPressed: onIncrease,
          ),
          IconButton(
            tooltip: 'Tirar do carrinho'.tr,
            icon: const Icon(Icons.delete_outline),
            color: context.tema.erro,
            onPressed: onRemove,
          ),
        ],
      ),
    );
  }
}

class _CheckoutPanel extends StatefulWidget {
  const _CheckoutPanel({
    required this.cartStore,
    required this.pricing,
    required this.resumo,
    required this.apartmentEnabled,
    required this.totalToPay,
    this.finalizarAoAbrir = false,
  });

  final bool finalizarAoAbrir;
  final CartStore cartStore;
  final dynamic pricing;
  final ResumoDoCarrinho resumo;
  final bool apartmentEnabled;
  final double totalToPay;

  @override
  State<_CheckoutPanel> createState() => _CheckoutPanelState();
}

class _CheckoutPanelState extends State<_CheckoutPanel> {
  WalletBalance? _wallet;
  bool _useWalletBalance = false;

  /// [Pedido duplicado · 04/10] Trava PRÓPRIA do "Finalizar pedido": do 1.º
  /// toque até o ecrã de pagamento fechar. Antes, dois toques rápidos abriam
  /// dois ecrãs de pagamento (há um await de contacto antes do push).
  bool _aAbrirPagamento = false;

  /// O "Finalizar pedido" tal como está agora (guardado em cada build) — o
  /// pedido do site carrega nele sozinho uma vez, ao abrir.
  VoidCallback? _acaoFinalizar;

  VoidCallback? _guardarAcaoFinalizar(VoidCallback? acao) =>
      _acaoFinalizar = acao;

  /// [G4 · 01/11/2026] O cartão "Agendar" — o "Finalizar" rola até ele quando
  /// falta escolher a hora (antes ficava cinzento sem dizer porquê).
  final GlobalKey _agendarKey = GlobalKey();

  /// "Finalizar" com o agendamento por escolher: leva o cliente ao cartão e
  /// diz-lhe o que falta (PADRAO 1.2 — botão nunca mudo).
  void _mostrarAgendamentoEmFalta() {
    final alvo = _agendarKey.currentContext;
    if (alvo != null) {
      unawaited(Scrollable.ensureVisible(
        alvo,
        duration: const Duration(milliseconds: 300),
        alignment: 0.1,
      ));
    }
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('Escolhe a hora da entrega'.tr)));
  }

  /// Entrega semanal (13/12/2026): o cartão "Quando quer receber?".
  final GlobalKey _semanalKey = GlobalKey();

  void _mostrarEntregaSemanalEmFalta() {
    final alvo = _semanalKey.currentContext;
    if (alvo != null) {
      unawaited(Scrollable.ensureVisible(
        alvo,
        duration: const Duration(milliseconds: 300),
        alignment: 0.1,
      ));
    }
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('Escolha o dia e a hora da entrega.'.tr)));
  }

  /// 27/11/2026: loja fechada sem como marcar a hora (agendamento desligado
  /// ou loja sem janelas). Diz quando abre — nunca um botão mudo.
  void _mostrarLojaFechadaSemHora() {
    final aviso = context.read<CartStore>().avisoLojaFechada.trim();
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        key: const Key('snack-loja-fechada-sem-hora'),
        content: Text(aviso.isNotEmpty ? aviso : 'A loja está fechada agora.'.tr),
      ));
  }

  Future<void> _comTravaPagamento(Future<void> Function() accao) async {
    if (_aAbrirPagamento) return;
    setState(() => _aAbrirPagamento = true);
    try {
      await accao();
    } finally {
      if (mounted) setState(() => _aAbrirPagamento = false);
    }
  }

  /// UM SÓ TOTAL (05/10/2026): o painel pede ao servidor o quote DESTE
  /// carrinho ao abrir e sempre que ele muda — com uma pausa, para não sair
  /// uma chamada por cada toque no "+". O [CartStore] avisa quando chega.
  late final CartStore _cart = context.read<CartStore>();
  Timer? _quoteTimer;

  void _pedirQuoteComPausa() {
    _quoteTimer?.cancel();
    _quoteTimer = Timer(const Duration(milliseconds: 600), () {
      if (mounted) unawaited(_cart.quoteOrderPricing());
    });
  }

  /// 26/10 (item 5): nota para a loja/estafeta à vista no carrinho. Fica no
  /// CartStore e o ecrã de pagamento mostra a mesma.
  late final TextEditingController _nota =
      TextEditingController(text: _cart.notaCliente)
        ..addListener(() => _cart.setNotaCliente(_nota.text));

  @override
  void dispose() {
    _nota.dispose();
    _cart.removeListener(_pedirQuoteComPausa);
    _quoteTimer?.cancel();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    // M-E (2026-06-10): total do painel com distância de ROTA (= cobrança).
    _cart.refreshRouteDistance();
    _cart.addListener(_pedirQuoteComPausa);
    unawaited(_cart.quoteOrderPricing());
    _loadWallet();
    if (widget.finalizarAoAbrir) {
      // Pedido do site: um só toque automático, depois do 1.º desenho (com
      // a janela por escolher, o mesmo botão leva ao cartão e diz o que falta).
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _acaoFinalizar?.call();
      });
    }
    TipService.ligada().then((v) {
      if (!mounted) return;
      // Desligada: nenhuma gorjeta escondida fica a somar no total.
      if (!v) context.read<CartStore>().setTipCents(0);
      setState(() => _gorjetaLigada = v);
    });
    TipService.juntoDoPagamento().then((v) {
      if (mounted) setState(() => _gorjetaJunto = v);
    });
  }

  /// Gorjeta ligada no servidor (`tips_enabled`)? Até sabermos, não se mostra.
  bool _gorjetaLigada = false;

  /// Gorjeta no mesmo pagamento da compra (`tips_checkout_junto_pagamento`,
  /// 30/10/2026)? Até sabermos (ou em erro), fica como antes: à parte.
  bool _gorjetaJunto = false;

  /// Gorjeta do checkout (missão 03/10 · bloco 3): até 04/10 só existia no
  /// ecrã — a `create_order` nunca a recebia e nunca foi cobrada. Agora, com o
  /// pedido já criado: dinheiro → fica registada para entregar em mão;
  /// cartão/MB Way → `charge-tip` (o servidor responde `already_exists` sem
  /// cobrar quando já foi junto da compra, e cobra à parte quando não foi —
  /// ex.: pedido pago só com saldo). Regra de 30/10: a do carrinho chega
  /// inteira ao estafeta (sem taxa à parte, porque vai junto da compra).
  Future<void> _tratarGorjetaDoCheckout(int tipCents) async {
    if (tipCents <= 0 || !_gorjetaLigada) return;
    final orderStore = context.read<OrderStore>();
    final messenger = ScaffoldMessenger.of(context);
    final orderId = orderStore.lastCreatedOrderId;
    if (orderId == null) return;
    final order = orderStore.orders.where((o) => o.id == orderId).firstOrNull;
    final r = order?.paymentMethod == PaymentMethod.cash
        ? await TipService.registarDinheiro(orderId, tipCents)
        : await TipService.cobrar(
            target: 'order', id: orderId, cents: tipCents, moment: 'checkout');
    messenger.showSnackBar(SnackBar(content: Text(r.mensagem)));
  }

  Future<void> _loadWallet() async {
    try {
      final b = await WalletService.instance.getBalance();
      if (mounted) setState(() => _wallet = b);
    } catch (_) {/* offline / no balance */}
  }

  /// Cents do saldo livre que cobrem o pedido (até ao máximo do total).
  int _walletAppliedCents() {
    if (!_useWalletBalance || _wallet == null) return 0;
    if (_wallet!.freeCents <= 0) return 0;
    final totalCents = (widget.totalToPay * 100).round();
    return _wallet!.freeCents < totalCents ? _wallet!.freeCents : totalCents;
  }

  /// Sessão 3B: cents devidos do saldo negativo anterior (sempre positivo).
  /// Vai ser liquidado server-side em create_order; UI só mostra a linha.
  int _settlementCents() => _wallet?.debtCents ?? 0;

  @override
  Widget build(BuildContext context) {
    final cartStore = widget.cartStore;
    final pricing = widget.pricing;
    final resumo = widget.resumo;
    final apartmentEnabled = widget.apartmentEnabled;
    final baseDeliveryFee = resumo.entrega;
    final totalToPay = widget.totalToPay;
    final walletAppliedCents = _walletAppliedCents();
    final walletAppliedEur = walletAppliedCents / 100;
    // Sessão 3B: settlement de saldo devedor anterior (server-side em create_order)
    final settlementCents = _settlementCents();
    final settlementEur = settlementCents / 100.0;
    final isWalletBlocked = _wallet?.isBlocked ?? false;
    // 26/10 (item 3): taxa que a app não conseguiu ler do servidor → mostra
    // "calculada no fim" e o total sai SEM ela. Nunca um valor de recurso.
    final taxaPorConfirmar =
        resumo.taxaServico > 0 && !cartStore.taxaServicoConfirmada;
    // 05/12/2026 (B4): o prémio do cartão da loja sai do que falta pagar,
    // depois do saldo — a mesma ordem do servidor.
    final premioCartaoLoja = resumo.cartaoLojaQueCabe(totalToPay -
        (taxaPorConfirmar ? resumo.taxaServico : 0) -
        walletAppliedEur);
    final remainingToPay = (totalToPay -
            (taxaPorConfirmar ? resumo.taxaServico : 0) -
            walletAppliedEur -
            premioCartaoLoja +
            settlementEur)
        .clamp(0.0, double.infinity);
    // Gorjeta junto da compra (30/10/2026): com o interruptor ligado e algo a
    // pagar por cartão/MB Way, a gorjeta vai no mesmo pagamento e o "Total a
    // pagar" já a mostra. Pago todo com saldo → continua à parte, como antes.
    final restoSemGorjeta =
        totalToPay - walletAppliedEur - premioCartaoLoja + settlementEur;
    // Com "Levantar na loja" não há estafeta: sem gorjeta (13/12/2026).
    final semEstafeta = EntregaSemanalEstado.instance
            .escolhaDe(cartStore.vendorRestaurantId)
            ?.levantar ==
        true;
    final gorjetaJunto = _gorjetaLigada && _gorjetaJunto;
    final gorjetaVaiJunto = TipService.vaiJuntoDaCompra(
        junto: gorjetaJunto, restoAPagarEur: restoSemGorjeta);
    final totalAPagarMostrado = gorjetaVaiJunto
        ? TipService.totalComGorjeta(remainingToPay, cartStore.tipCents)
        : remainingToPay;

    // [botoes-navbar-eta 31/08] SafeArea(minimum:16) dava max(sistema, 16) e,
    // com o padding do MediaQuery consumido por um SafeArea acima, o
    // "Finalizar pedido" podia colar na navbar de 3 botões. Regra nova: 16 px
    // ALÉM do `viewPadding` do sistema, sempre (contrato BoraBottomActionBar).
    return Container(
        width: double.infinity,
        padding: EdgeInsets.fromLTRB(
          Spacing.xl,
          Spacing.xl,
          Spacing.xl,
          Spacing.lg + MediaQuery.of(context).viewPadding.bottom,
        ),
        decoration: BoxDecoration(
          color: context.tema.superficie,
          borderRadius: BorderRadius.vertical(top: Radius.circular(context.tema.raioXl)),
          boxShadow: context.tema.sombraNav,
        ),
        child: Material(
          // 03/11/2026: o ListTile pinta o toque nesta camada (o Flutter 3.47 avisa
          // quando uma caixa com cor o tapa).
          type: MaterialType.transparency,
          child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Resumo/opções rolam; o botão "Finalizar pedido" fica pinado
            // abaixo (padrão Uber Eats / Glovo) — sempre visível.
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // R5 — switch só aparece quando o cliente NÃO chegou via
                    // RestaurantOptionsScreen. Vindo dessa tela, a modalidade está
                    // bloqueada (cliente volta atrás para trocar). Evita UX ambíguo.
                    // Adendo 2 (13/12/2026): nas lojas semanais/diárias não há
                    // "Ir buscar" genérico (o levantamento é do seletor da loja).
                    if (cartStore.isPartnerStore &&
                        !cartStore.serviceTypeLockedByOptions &&
                        !cartStore.lojaSemanal)
                      SwitchListTile.adaptive(
                        value: cartStore.isTakeaway,
                        onChanged: cartStore.items.isEmpty
                            ? null
                            : (value) => cartStore.setServiceTypeFromOption(
                                  value
                                      ? OrderServiceType.takeaway
                                      : OrderServiceType.restaurant,
                                ),
                        contentPadding: EdgeInsets.zero,
                        activeColor: context.tema.marca,
                        title: Text(
                          'Ir buscar (takeaway, sem entrega)'.tr,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text(
                          'Sem taxa de entrega. Recebes aviso quando estiver pronto.'.tr,
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                    // D6 — curbside inputs (visível apenas em takeaway, se o
                    // restaurante actual tem curbside habilitado). Pré-paid no
                    // cart_screen → sempre editável (isLocked=false).
                    if (cartStore.isTakeaway)
                      _CurbsideForCart(cartStore: cartStore),
                    // Entrega semanal: taxa fixa, sem suplemento de apartamento.
                    if (!cartStore.entregaSemanal)
                    SwitchListTile.adaptive(
                      value: apartmentEnabled,
                      onChanged: cartStore.items.isEmpty || cartStore.isTakeaway
                          ? null
                          : (value) => cartStore.setApartmentDelivery(value),
                      contentPadding: EdgeInsets.zero,
                      activeColor: context.tema.marca,
                      title: Text(
                        'Entregar no apartamento (+1,50 €)'.tr,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                    // Agendar pedidos (C5, 29/10/2026): só aparece com o interruptor ligado.
                    KeyedSubtree(
                      key: _agendarKey,
                      child: const AgendarPedidoNoCarrinho(),
                    ),
                    // Entrega semanal (13/12/2026): terça + janela ou rápida.
                    KeyedSubtree(
                      key: _semanalKey,
                      child: const EntregaSemanalNoCarrinho(),
                    ),
                    const SizedBox(height: Spacing.sm),
                    CustomerNoteField(
                      controller: _nota,
                      title: 'Nota para a loja ou o estafeta (opcional)',
                      hint: 'Ex.: sem cebola; tocar no 2.º esquerdo',
                    ),
                    const SizedBox(height: Spacing.md),
                    _SummaryRow(label: 'Subtotal'.tr, value: resumo.subtotal),
                    if (taxaPorConfirmar)
                      _SummaryRow(
                        label: 'Taxa de serviço'.tr,
                        value: 0,
                        valorTexto: 'calculada no fim'.tr,
                      )
                    else if (resumo.taxaServico > 0)
                      _SummaryRow(
                        label: 'Taxa de serviço'.tr,
                        value: resumo.taxaServico,
                        // Risco estilo Uber/Glovo: 2,50 € riscado ao lado do
                        // 0,99 €. Vem de platform_settings — pôr 0 na chave
                        // do risco faz desaparecer sem tocar em código.
                        riscado: cartStore.taxaServicoRiscada,
                      ),
                    _SummaryRow(
                      label: resumo.rotuloEntrega != null
                          ? resumo.rotuloEntrega!.tr
                          : cartStore.isTakeaway
                          ? 'Entrega (takeaway)'.tr
                          : cartStore.entregaGratis && baseDeliveryFee <= 0
                              ? 'Entrega grátis'.tr
                              : 'Entrega'.tr,
                      value: cartStore.isTakeaway ? 0.0 : baseDeliveryFee,
                      // Entrega grátis (23/10/2026): o preço normal riscado,
                      // como a Glovo mostra.
                      riscado: cartStore.isTakeaway
                          ? null
                          : cartStore.entregaRiscada,
                      subtitle: () {
                        if (cartStore.isTakeaway || cartStore.entregaSemanal) return null;
                        if (cartStore.entregaGratis) {
                          // Loja parceira: só a taxa base sai (28/10/2026).
                          return baseDeliveryFee > 0
                              ? 'Taxa base grátis; pagas só os km a mais'.tr
                              : null;
                        }
                        final d = pricing.distanceKm;
                        if (d <= 4.0) return null;
                        final extra = d - 4.0;
                        final extraCharge = baseDeliveryFee - 2.50;
                        return '2,50 € base + {0} € por {1} km extra'.trArgs([extraCharge.toStringAsFixed(2).replaceAll('.', ','), extra.toStringAsFixed(1)]);
                      }(),
                    ),
                    if (resumo.apartamento > 0)
                      _SummaryRow(
                        label: 'Entrega em apartamento'.tr,
                        value: resumo.apartamento,
                      ),
                    if (resumo.saco > 0)
                      _SummaryRow(
                          // 23/11/2026: "Embalagem" quando a loja a cobra.
                          label: resumo.embalagemDaLoja
                              ? 'Embalagem'.tr
                              : 'Saco para viagem'.tr,
                          value: resumo.saco),
                    if (cartStore.smallOrderFee > 0)
                      _SummaryRow(
                        label: 'Taxa de pedido pequeno'.tr,
                        value: cartStore.smallOrderFee,
                      ),
                    // Depósito Volta (09/11/2026): linha à parte por lei, fora
                    // do subtotal. O total do servidor já o traz incluído.
                    if (resumo.depositoCents > 0)
                      _SummaryRow(
                        key: const Key('linha_deposito_volta'),
                        label:
                            DepositoVoltaNota.rotulo(resumo.depositoUnidades),
                        value: resumo.depositoCents / 100,
                      ),
                    // 04/11/2026: prémio do check-in tipo desconto — o total
                    // do servidor já vem sem ele; a linha mostra de onde vem.
                    if (resumo.descontoPremio > 0)
                      _SummaryRow(
                        key: const Key('linha_desconto_premio'),
                        label: 'Prémio Bora Todo Dia'.tr,
                        value: -resumo.descontoPremio,
                        valorTexto: '-${eur(resumo.descontoPremio)}',
                      ),
                    // 05/12/2026 (B4): prémio do cartão de fidelidade da loja.
                    if (premioCartaoLoja > 0)
                      _SummaryRow(
                        key: const Key('linha_premio_cartao_loja'),
                        label: 'Prémio do cartão da loja'.tr,
                        value: -premioCartaoLoja,
                        valorTexto: '-${eur(premioCartaoLoja)}',
                      ),
                    if (cartStore.checkinDescontoFaltaCents > 0)
                      Padding(
                        key: const Key('falta_desconto_premio'),
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          'Faltam {0} € para usares o teu prémio de {1} €'
                              .trArgs([
                            (cartStore.checkinDescontoFaltaCents / 100)
                                .toStringAsFixed(2)
                                .replaceAll('.', ','),
                            (cartStore.checkinValeValorCents / 100)
                                .toStringAsFixed(2)
                                .replaceAll('.', ','),
                          ]),
                          style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: context.tema.nota),
                        ),
                      ),
                    if (cartStore.faltaParaMinimo > 0)
                      _FaltaParaOMinimo(falta: cartStore.faltaParaMinimo),
                    if (!cartStore.isTakeaway &&
                        cartStore.faltaParaEntregaGratis > 0)
                      _FaltaParaOMinimo(
                        falta: cartStore.faltaParaEntregaGratis,
                        texto: 'Faltam {0} € para a entrega grátis',
                      ),
                    // "Juntar mais" (29/10/2026): 3 produtos baratos da mesma
                    // loja para chegar à entrega grátis. Interruptor
                    // `cart_add_more_strip` no painel admin.
                    const JuntarMaisTira(),
                    const SizedBox(height: Spacing.md),
                    if (_gorjetaLigada && !semEstafeta) ...[
                      TipSelector(
                        initialCents: cartStore.tipCents,
                        enabled: cartStore.items.isNotEmpty,
                        onChanged: (cents) => cartStore.setTipCents(cents),
                      ),
                      Text(
                        TipService.textoDoCarrinho(vaiJunto: gorjetaVaiJunto),
                        style: TextStyle(
                            fontSize: 12, color: context.tema.textoSecundario),
                      ),
                    ],
                    if (_gorjetaLigada && !semEstafeta && cartStore.tipCents > 0)
                      _SummaryRow(
                          label: 'Gorjeta'.tr,
                          value: cartStore.tipEur,
                          accent: true),
                    // ── Wallet — saldo livre (Feature 1) ─────────────────────────────
                    if (_wallet != null && _wallet!.freeCents > 0) ...[
                      const Divider(height: Spacing.lg),
                      SwitchListTile.adaptive(
                        value: _useWalletBalance,
                        onChanged: cartStore.items.isEmpty
                            ? null
                            : (v) {
                                setState(() => _useWalletBalance = v);
                                cartStore.setWalletApplied(
                                    v ? _walletAppliedCents() : 0);
                              },
                        contentPadding: EdgeInsets.zero,
                        activeColor: context.tema.marca,
                        secondary: Icon(Icons.account_balance_wallet,
                            color: context.tema.marcaTexto),
                        title: Text(
                          'Usar saldo Bora'.tr,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text(
                          'Disponível: {0} €'.trArgs([(_wallet!.freeCents / 100).toStringAsFixed(2).replaceAll('.', ',')]),
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                      if (_useWalletBalance && walletAppliedCents > 0)
                        _SummaryRow(
                          label: 'Saldo Bora aplicado'.tr,
                          value: -walletAppliedEur,
                          accent: true,
                        ),
                    ],
                    // ── Sessão 3B: saldo devedor anterior ──────────────────────────
                    if (settlementCents > 0) ...[
                      const Divider(height: Spacing.lg),
                      _SummaryRow(
                        label: 'Saldo devedor anterior'.tr,
                        value: settlementEur,
                        accent: true,
                      ),
                      Padding(
                        padding: const EdgeInsets.only(top: 4, bottom: 4),
                        child: Text(
                          'Liquidação automática da dívida em carteira.'.tr,
                          style: TextStyle(
                              fontSize: 11, color: context.tema.erroTexto),
                        ),
                      ),
                    ],
                    const Divider(height: Spacing.xxl),
                    // nota-90 · B15: a promessa de entrega (a mesma da lista e
                    // da loja). Sem TEMPOS JUSTOS ligados não desenha nada.
                    if (!cartStore.isTakeaway &&
                        !AgendarPedidoEstado.instance
                            .escolhaPara(cartStore.vendorRestaurantId))
                      ChegadaEntregaSemanal(
                        lojaId: cartStore.vendorRestaurantId,
                        senao: LinhaPromessaEntrega(
                          restaurantId: cartStore.vendorRestaurantId,
                          cliente: cartStore.deliveryLocation,
                        ),
                      ),
                    _SummaryRow(
                      label: taxaPorConfirmar
                          ? 'Total sem a taxa de serviço'.tr
                          : _useWalletBalance && walletAppliedCents > 0
                              ? 'Total a pagar (após saldo)'.tr
                              : 'Total a pagar'.tr,
                      value: totalAPagarMostrado,
                      isStrong: true,
                    ),
                    if (isWalletBlocked) ...[
                      const SizedBox(height: Spacing.md),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: context.tema.erroFundo,
                          border: Border.all(color: context.tema.erroTraco),
                          borderRadius: BorderRadius.circular(context.tema.raioSm),
                        ),
                        child: Row(
                          children: [
                            Icon(Icons.block,
                                color: context.tema.erroTexto, size: 18),
                            const SizedBox(width: 8),
                            Expanded(
                              // BUG #1 (2026-05-13) — banner informativo, não bloqueia
                              // o avanço para PaymentMethodScreen. Cartão e MBWay
                              // liquidam dívida automaticamente; só CASH é gated em
                              // payment_method_screen.dart (BUG #1 §54).
                              child: Text(
                                'Carteira em dívida (saldo {0}). Paga com Cartão ou MBWay para liquidar automaticamente.'.trArgs([_wallet!.freeFormatted]),
                                style: TextStyle(
                                  fontSize: 12,
                                  color: context.tema.erroForte,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: Spacing.lg),
            // "Em breve": se por alguma via o item chegou ao carrinho, o
            // Finalizar fica bloqueado com a mesma mensagem. O servidor
            // rejeita na mesma (STORE_COMING_SOON).
            if (cartStore.vendorBlocksAddToCart) ...[
              Tooltip(
                message: kComingSoonBlockedMessage,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => showComingSoonBlockedSnackBar(context),
                  child: AbsorbPointer(
                    child: BoraAccentButton(
                      label: 'Finalizar pedido'.tr,
                      icon: Icons.shopping_bag_outlined,
                      onPressed: null,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: Spacing.sm),
              Text(
                kComingSoonBlockedMessage,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: context.tema.pedra700,
                ),
              ),
            ] else
            BoraAccentButton(
              // BUG #1 (2026-05-13) — `isWalletBlocked` deixa de bloquear o
              // botão e o label. Cartão/MBWay liquidam a dívida no checkout;
              // só CASH é disabled em payment_method_screen.dart (BUG #1 §54).
              // 4.1.D — CTA único laranja do ecrã (regra "1 elemento laranja
              // por ecrã"): é o botão de destaque, não o verde.
              // Rótulo pelo total COM a taxa (mesmo por confirmar): o saldo
              // não paga uma taxa que o ecrã de pagamento ainda vai mostrar.
              label: (totalToPay - walletAppliedEur + settlementEur) <= 0
                  ? 'Pagar com saldo Bora'.tr
                  : 'Finalizar pedido'.tr,
              icon: Icons.shopping_bag_outlined,
              // [G4 · 01/11/2026] Agendamento por escolher já não deixa o
              // botão cinzento e mudo: fica ativo, rola até ao cartão
              // "Agendar" e diz "Escolhe a hora da entrega".
              onPressed: _guardarAcaoFinalizar(cartStore.items.isEmpty || _aAbrirPagamento
                  ? null
                  : cartStore.entregaSemanalEmFalta
                  ? _mostrarEntregaSemanalEmFalta
                  : cartStore.agendamentoEmFalta
                  ? _mostrarAgendamentoEmFalta
                  : cartStore.fechadaSemHora
                  ? _mostrarLojaFechadaSemHora
                  : () => _comTravaPagamento(() async {
                      // 27/11/2026 (regra 6): o convidado que entra na conta
                      // a meio do pedido volta a ler o agendamento e as
                      // janelas desta loja; o carrinho mantém-se.
                      final eraConvidado =
                          context.read<AuthStore>().currentClient == null;
                      // BLOCO C.3 (2026-09-05) — porta única de contacto: sem
                      // nome/telemóvel válidos, o cliente é bloqueado aqui
                      // antes de seguir para pagamento (ver
                      // garantirContactoDoCliente em complete_profile_screen.dart).
                      // 28/11/2026 (Danilo): sem telemóvel e sem morada
                      // exata não há pedido — o passo "Falta só isto".
                      final contactoOk = await garantirContactoDoCliente(
                          context,
                          precisaMorada: !cartStore.isTakeaway,
                          categoria: 'carrinho');
                      if (!contactoOk || !context.mounted) return;
                      if (eraConvidado) {
                        await cartStore.relerAgendamento();
                        if (!context.mounted) return;
                        if (cartStore.agendamentoEmFalta) {
                          _mostrarAgendamentoEmFalta();
                          return;
                        }
                        // 14/12/2026 (link do Guarda FC sem conta): a janela
                        // que o visitante escolheu ficou só no carrinho; já
                        // com a conta marca-se no servidor e segue direto
                        // para o pagamento.
                        if (cartStore.lojaSemanal) {
                          final erro = await EntregaSemanalEstado.instance
                              .prepararAntesDeCriar(cartStore.vendorRestaurantId);
                          if (!context.mounted) return;
                          if (erro != null) {
                            ScaffoldMessenger.of(context)
                              ..hideCurrentSnackBar()
                              ..showSnackBar(SnackBar(
                                  content: Text(
                                      EntregaSemanalEstado.mensagem(erro).tr)));
                            if (cartStore.entregaSemanalEmFalta) {
                              _mostrarEntregaSemanalEmFalta();
                            }
                            return;
                          }
                        }
                      }

                      cartStore.setWalletApplied(
                          _useWalletBalance ? walletAppliedCents : 0);

                      // BUG #2 (sessão post-test 2026-05-12) — REMOVIDO
                      // AlertDialog 'Total ajustado'. Cliente já vê total no
                      // carrinho + PaymentMethodScreen. Server quote continua
                      // a correr (best-effort silencioso) — RPC create_order
                      // server-side recalcula authoritative total final.
                      // Cliente paga o que vê. Sem surpresa, sem dialog.
                      unawaited(cartStore.quoteOrderPricing(
                        walletAppliedCents:
                            _useWalletBalance ? walletAppliedCents : 0,
                      ));

                      // Festas: item de encomenda no carrinho → o cliente
                      // escolhe o dia e a hora (mínimo: dia seguinte).
                      // Carrinho misto agenda TUDO junto; só "Na hora" segue
                      // como delivery normal.
                      if (cartStore.vendorIsFestas) {
                        final restStore = context.read<RestaurantStore>();
                        final temEncomenda = cartStore.items.any((i) =>
                            restStore.productCategoryById(i.productId) ==
                            kFestasPrateleiraEncomenda);
                        if (temEncomenda) {
                          final quando = await Navigator.push<DateTime>(
                            context,
                            MaterialPageRoute(
                              builder: (_) => FestasQuandoScreen(
                                inicial: cartStore.festasQuando,
                              ),
                            ),
                          );
                          if (quando == null) return; // voltou atrás
                          cartStore.definirFestasQuando(quando);
                        } else {
                          cartStore.definirFestasQuando(null);
                        }
                        if (!context.mounted) return;
                      }

                      // O carrinho limpa-se ao criar o pedido: guarda-se já.
                      final tipCents = cartStore.tipCents;
                      // Gorjeta junto da compra (30/10/2026): com o
                      // interruptor ligado, o servidor fica a saber a gorjeta
                      // ANTES do pagamento e soma-a ao mesmo pagamento.
                      // Desligado → nenhuma chamada, como antes.
                      final gorjetaMarcada =
                          await TipService.marcarAntesDoPagamento(
                        junto: gorjetaJunto,
                        tipCents: tipCents,
                        restoAPagarEur: restoSemGorjeta,
                      );
                      if (!context.mounted) return;
                      final confirmed = await Navigator.push<bool>(
                        context,
                        MaterialPageRoute(
                          builder: (_) => PaymentMethodScreen(
                              gorjetaJuntoCents: gorjetaMarcada,
                              // A nota já se escreve aqui no carrinho.
                              notaNoCarrinho: true),
                        ),
                      );
                      // 26/10 (item 5): o que se escreveu na nota no ecrã de
                      // pagamento volta ao campo do carrinho.
                      if (mounted) _nota.text = cartStore.notaCliente;
                      if (confirmed == true) CheckoutSite.instance.limpar();
                      if (confirmed == true && context.mounted) {
                        await _tratarGorjetaDoCheckout(tipCents);
                      }
                      // A marcação já serviu (ou não houve pagamento): limpa-se
                      // para não ir parar a um pagamento seguinte.
                      if (gorjetaJunto) {
                        unawaited(TipService.prepararCheckout(0));
                      }
                      if (confirmed == true && context.mounted) {
                        Navigator.of(context)
                            .popUntil((route) => route.isFirst);
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => const OrdersScreen(),
                          ),
                        );
                      }
                    })),
            ),
          ],
        ),
        ),
    );
  }
}

/// D6 — Wrapper que faz lookup do RestaurantModel pelo vendorName e mostra
/// [CurbsideInputs] apenas se o restaurante tem `curbsideEnabled=true`.
/// Extraído como widget separado para evitar Builder inline complexo dentro
/// do checkout panel.
class _CurbsideForCart extends StatelessWidget {
  const _CurbsideForCart({required this.cartStore});

  final CartStore cartStore;

  @override
  Widget build(BuildContext context) {
    final restaurantStore = context.watch<RestaurantStore>();
    final vendor = cartStore.vendorName;
    if (vendor == null) return const SizedBox.shrink();

    final matches = restaurantStore.restaurants.where((r) => r.name == vendor);
    if (matches.isEmpty) return const SizedBox.shrink();
    final restaurant = matches.first;
    if (!restaurant.curbsideEnabled) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(top: Spacing.sm),
      child: CurbsideInputs(
        isCurbside: cartStore.isCurbside,
        curbsideInfo: cartStore.curbsideInfo,
        isLocked: false,
        onCurbsideChanged: cartStore.setCurbside,
        onInfoChanged: cartStore.setCurbsideInfo,
      ),
    );
  }
}

class _SummaryRow extends StatelessWidget {
  const _SummaryRow({
    super.key,
    required this.label,
    required this.value,
    this.isStrong = false,
    this.accent = false,
    this.subtitle,
    this.riscado,
    this.valorTexto,
  });

  final String label;
  final double value;

  /// Texto no lugar do valor (ex.: "calculada no fim"), quando o número não
  /// é conhecido. Com ele, [value] e [riscado] são ignorados.
  final String? valorTexto;
  final bool isStrong;
  final bool accent;
  final String? subtitle;

  /// Preço antigo a mostrar riscado ao lado (ver [ValorComRisco]).
  final double? riscado;

  @override
  Widget build(BuildContext context) {
    final color = accent
        ? context.tema.nota
        : (isStrong ? context.tema.texto : context.tema.textoSecundario);
    final style = TextStyle(
      fontSize: isStrong ? 16 : 14,
      fontWeight: isStrong ? FontWeight.w800 : FontWeight.w500,
      color: color,
    );

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Spacing.xs),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: style),
                if (subtitle != null)
                  Text(
                    subtitle!,
                    style: TextStyle(
                      fontSize: 11,
                      color: context.tema.textoSecundario,
                    ),
                  ),
              ],
            ),
          ),
          if (valorTexto != null)
            Text(valorTexto!, style: style.copyWith(fontStyle: FontStyle.italic))
          else
            ValorComRisco(valor: value, riscado: riscado, style: style),
        ],
      ),
    );
  }
}

/// Aviso do carrinho: quanto falta para deixar de pagar a taxa de pedido
/// pequeno. E o que a Uber e a Glovo fazem — e o que faz o cliente juntar mais
/// um item em vez de desistir do pedido.
class _FaltaParaOMinimo extends StatelessWidget {
  const _FaltaParaOMinimo({
    required this.falta,
    this.texto = 'Faltam {0} € para evitar a taxa de pedido pequeno',
  });

  final double falta;

  /// Frase com {0} no lugar do valor (23/10/2026: também serve para a
  /// entrega grátis).
  final String texto;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: Spacing.xs),
      child: Row(
        children: [
          Icon(Icons.add_shopping_cart,
              size: 16, color: context.tema.marcaTexto),
          const SizedBox(width: Spacing.xs),
          Expanded(
            child: Text(
              texto.trArgs([falta.toStringAsFixed(2).replaceAll('.', ',')]),
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: context.tema.marcaTexto,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
