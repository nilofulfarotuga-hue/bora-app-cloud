import 'dart:async' show Timer, unawaited;
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/rendering.dart' show RenderProxyBox;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../config/app_spacing.dart';
import '../models/order_service_type.dart';
import '../models/restaurant_model.dart' show kFestasPrateleiraEncomenda;
import '../models/order_model.dart' show PaymentMethod;
import '../models/partner_product.dart';
import '../services/checkout_site.dart';
import '../services/entrega_semanal.dart';
import '../services/opcoes_obrigatorias.dart';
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
      // 14/12/2026 (Danilo, carrinho-cartao-arrastar): o cartão do pagamento
      // abre como antes (~62% do ecrã), mas arrasta-se para baixo até ficar
      // só a pega, o total e o "Finalizar pedido" — a lista de produtos fica
      // à vista para o cliente conferir o pedido — e volta a subir.
      body: _CarrinhoComCartao(
        corpo: (espacoEmBaixo, alturaDoCartao) => Column(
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
                  // Carrinho vazio: a frase fica por cima do cartão, como antes.
                  ? ValueListenableBuilder<double>(
                      valueListenable: alturaDoCartao,
                      builder: (_, altura, filho) => Padding(
                        padding: EdgeInsets.only(bottom: altura),
                        child: filho,
                      ),
                      child: const _EmptyCart(),
                    )
                  : ListView.separated(
                      key: const Key('carrinho_lista_produtos'),
                      // O último produto nunca fica escondido atrás do cartão
                      // em baixo: a lista ganha em baixo a altura dele.
                      padding: EdgeInsets.fromLTRB(
                        Spacing.lg,
                        Spacing.md,
                        Spacing.lg,
                        Spacing.lg + espacoEmBaixo,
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
          ],
        ),
        // Dentro do cartão o resumo de preços rola; a pega, o total e o botão
        // ficam sempre à vista (padrão Uber Eats / Glovo).
        cartao: (ligacao) => _CheckoutPanel(
          cartStore: cartStore,
          pricing: pricing,
          resumo: resumo,
          apartmentEnabled: apartmentEnabled,
          totalToPay: totalToPay,
          finalizarAoAbrir: finalizarAoAbrir,
          ligacao: ligacao,
        ),
      ),
    );
  }
}

/// Altura da pega do cartão (a barrinha cinzenta e o espaço à volta, onde se
/// toca e se arrasta).
const double _kPegaAltura = 28;

/// Quanto o cartão abre ao entrar no carrinho: ~62% do ecrã, como antes.
const double _kCartaoAberto = 0.62;

/// Até onde o cartão sobe quando há muitas opções: ~90% do espaço.
const double _kCartaoMaximo = 0.9;

/// 14/12/2026 (Danilo): o carrinho com o cartão do pagamento por cima, que se
/// arrasta (padrão do `order_tracking_screen.dart`: DraggableScrollableSheet
/// com encaixe). Três posições: em baixo (pega + total + botão), aberto
/// (~62% do ecrã) e cheio (~90%). [corpo] recebe o espaço que a lista tem de
/// deixar em baixo (a altura do cartão em baixo) e a altura viva do cartão.
class _CarrinhoComCartao extends StatefulWidget {
  const _CarrinhoComCartao({required this.corpo, required this.cartao});

  final Widget Function(double espacoEmBaixo, ValueListenable<double> alturaDoCartao)
      corpo;
  final Widget Function(_CarrinhoComCartaoState ligacao) cartao;

  @override
  State<_CarrinhoComCartao> createState() => _CarrinhoComCartaoState();
}

class _CarrinhoComCartaoState extends State<_CarrinhoComCartao> {
  final DraggableScrollableController controlador =
      DraggableScrollableController();

  /// Altura do cartão agora, em píxeis (para o carrinho vazio).
  final ValueNotifier<double> _alturaDoCartao = ValueNotifier<double>(0);

  /// Medidas do que está no cartão (chegam depois do 1.º desenho). Até lá,
  /// uma estimativa: total (≈32) + espaço + botão (≈56) + margens.
  double _rodape = 140;
  double? _conteudo;

  // As posições de encaixe, em fração do espaço do ecrã (do último desenho).
  double _minimo = 0.2;
  double _aberto = _kCartaoAberto;
  double _maximo = _kCartaoMaximo;
  List<double>? _encaixes;

  @override
  void initState() {
    super.initState();
    controlador.addListener(_mudouAltura);
  }

  @override
  void dispose() {
    controlador.removeListener(_mudouAltura);
    controlador.dispose();
    _alturaDoCartao.dispose();
    super.dispose();
  }

  void _mudouAltura() {
    if (controlador.isAttached) _alturaDoCartao.value = controlador.pixels;
  }

  /// O cartão está (quase) todo em baixo?
  bool get emBaixo =>
      !controlador.isAttached || controlador.size <= _minimo + 0.01;

  void medirRodape(double altura) {
    if ((altura - _rodape).abs() < 0.5 || !mounted) return;
    setState(() => _rodape = altura);
  }

  void medirConteudo(double altura) {
    if (_conteudo != null && (altura - _conteudo!).abs() < 0.5) return;
    if (!mounted) return;
    setState(() => _conteudo = altura);
  }

  Future<void> _irPara(double alvo) async {
    if (!controlador.isAttached) return;
    final destino = alvo.clamp(_minimo, _maximo);
    if ((controlador.size - destino).abs() < 0.005) return;
    await controlador.animateTo(destino,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOutCubic);
  }

  /// Sobe o cartão (se estiver mais baixo) antes de levar o cliente a um
  /// campo lá dentro. [tudo] = até ao máximo (ex.: a nota, com o teclado).
  Future<void> abrir({bool tudo = false}) async {
    final alvo = tudo ? _maximo : _aberto;
    if (!controlador.isAttached || controlador.size >= alvo - 0.005) return;
    await _irPara(alvo);
  }

  /// Toque na pega: em baixo ↔ aberto (para quem não sabe arrastar).
  void alternar() => unawaited(_irPara(emBaixo ? _aberto : _minimo));

  /// Arrastar pela pega (dedo ou rato).
  void arrastar(DragUpdateDetails d) {
    if (!controlador.isAttached) return;
    final novo = controlador.size - controlador.pixelsToSize(d.primaryDelta ?? 0);
    controlador.jumpTo(novo.clamp(_minimo, _maximo));
  }

  /// Largou a pega: encaixa na posição mais perto (ou na seguinte, se
  /// largou com velocidade).
  void largar(DragEndDetails d) {
    if (!controlador.isAttached) return;
    final atual = controlador.size;
    final pontos = <double>[_minimo, ...?_encaixes, _maximo];
    final v = d.primaryVelocity ?? 0; // > 0 = para baixo
    double alvo;
    if (v > 400) {
      alvo = pontos.lastWhere((p) => p < atual - 0.001, orElse: () => _minimo);
    } else if (v < -400) {
      alvo = pontos.firstWhere((p) => p > atual + 0.001, orElse: () => _maximo);
    } else {
      alvo = pontos.reduce(
          (a, b) => (a - atual).abs() <= (b - atual).abs() ? a : b);
    }
    unawaited(_irPara(alvo));
  }

  @override
  Widget build(BuildContext context) {
    final alturaDoEcra = MediaQuery.sizeOf(context).height;
    return LayoutBuilder(builder: (context, limites) {
      final espaco = limites.maxHeight;
      if (!espaco.isFinite || espaco <= 0) return const SizedBox.shrink();
      // Em baixo: pega + total + botão (com os 16 px além da barra do
      // sistema, contrato BoraBottomActionBar — vêm medidos no rodapé).
      final emBaixoPx = _kPegaAltura + _rodape;
      final cheioPx =
          _conteudo == null ? double.infinity : emBaixoPx + _conteudo!;
      final minimo = (emBaixoPx / espaco).clamp(0.0, 1.0);
      final maximo = (math.min(espaco * _kCartaoMaximo, cheioPx) / espaco)
          .clamp(minimo, 1.0);
      final aberto = (alturaDoEcra * _kCartaoAberto / espaco).clamp(minimo, maximo);
      final encaixes = (aberto - minimo > 0.01 && maximo - aberto > 0.01)
          ? <double>[aberto]
          : null;
      // A mesma lista enquanto não muda: uma lista nova a cada desenho
      // obrigava o cartão a voltar a encaixar a meio de um arrasto.
      if (encaixes == null) {
        _encaixes = null;
      } else if (_encaixes == null || (_encaixes!.first - aberto).abs() > 0.0001) {
        _encaixes = encaixes;
      }
      _minimo = minimo;
      _aberto = aberto;
      _maximo = maximo;
      return Stack(
        children: [
          Positioned.fill(child: widget.corpo(emBaixoPx, _alturaDoCartao)),
          DraggableScrollableSheet(
            key: const Key('carrinho_cartao_pagamento'),
            controller: controlador,
            initialChildSize: aberto,
            minChildSize: minimo,
            maxChildSize: maximo,
            snap: true,
            snapSizes: _encaixes,
            builder: (context, rolagem) {
              _rolagem = rolagem;
              if (!controlador.isAttached) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) _mudouAltura();
                });
              }
              return widget.cartao(this);
            },
          ),
        ],
      );
    });
  }

  /// O controlador de rolagem que o cartão dá ao conteúdo de dentro: rolar o
  /// conteúdo para baixo, já no início, também baixa o cartão.
  ScrollController? _rolagem;
  ScrollController get rolagem => _rolagem!;
}

/// Mede a altura do filho a cada desenho e avisa quando muda.
class _MedeAltura extends SingleChildRenderObjectWidget {
  const _MedeAltura({required this.aoMudar, required Widget super.child});

  final ValueChanged<double> aoMudar;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderMedeAltura(aoMudar);

  @override
  void updateRenderObject(BuildContext context, _RenderMedeAltura renderObject) {
    renderObject.aoMudar = aoMudar;
  }
}

class _RenderMedeAltura extends RenderProxyBox {
  _RenderMedeAltura(this.aoMudar);

  ValueChanged<double> aoMudar;
  double? _ultima;

  @override
  void performLayout() {
    super.performLayout();
    final altura = size.height;
    if (_ultima == altura) return;
    _ultima = altura;
    WidgetsBinding.instance.addPostFrameCallback((_) => aoMudar(altura));
  }
}

/// A pega do cartão: barrinha cinzenta 40×4 (cor neutra do tema, em claro e
/// escuro — nada de laranja). Toca para abrir/baixar; arrasta com o dedo ou
/// com o rato (o arrasto da pega não depende do ScrollBehavior).
class _PegaDoCartao extends StatelessWidget {
  const _PegaDoCartao({required this.ligacao});

  final _CarrinhoComCartaoState ligacao;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Mostrar ou esconder os detalhes do pagamento'.tr,
      excludeSemantics: true,
      onTap: ligacao.alternar,
      child: GestureDetector(
        key: const Key('carrinho_pega_cartao'),
        behavior: HitTestBehavior.opaque,
        onTap: ligacao.alternar,
        onVerticalDragUpdate: ligacao.arrastar,
        onVerticalDragEnd: ligacao.largar,
        child: SizedBox(
          height: _kPegaAltura,
          width: double.infinity,
          child: Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: context.tema.divisorForte,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
        ),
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
    required this.ligacao,
  });

  final bool finalizarAoAbrir;

  /// O cartão arrastável onde este painel vive (14/12/2026): dá a rolagem do
  /// conteúdo, mede o rodapé e sobe o cartão antes de levar a um campo.
  final _CarrinhoComCartaoState ligacao;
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
    unawaited(_levarAte(_agendarKey));
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('Escolhe a hora da entrega'.tr)));
  }

  /// Entrega semanal (13/12/2026): o cartão "Quando quer receber?".
  final GlobalKey _semanalKey = GlobalKey();

  void _mostrarEntregaSemanalEmFalta() {
    unawaited(_levarAte(_semanalKey));
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('Escolha o dia e a hora da entrega.'.tr)));
  }

  /// 14/12/2026: leva o cliente a um campo dentro do cartão. Com o cartão em
  /// baixo, primeiro sobe-o e só depois rola até ao campo.
  Future<void> _levarAte(GlobalKey chave, {bool tudo = false}) async {
    await widget.ligacao.abrir(tudo: tudo);
    final alvo = chave.currentContext;
    if (!mounted || alvo == null || !alvo.mounted) return;
    await Scrollable.ensureVisible(
      alvo,
      duration: const Duration(milliseconds: 300),
      alignment: 0.1,
    );
  }

  /// A nota para a loja/estafeta: ao escrever, o cartão sobe e o campo fica
  /// à vista por cima do teclado.
  final GlobalKey _notaKey = GlobalKey();

  void _notaFocada(bool focada) {
    if (!focada) return;
    unawaited(_levarAte(_notaKey, tudo: true).then((_) {
      // O teclado acaba de abrir depois do cartão subir: confirma de novo.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final alvo = _notaKey.currentContext;
        if (mounted && alvo != null && alvo.mounted) {
          unawaited(Scrollable.ensureVisible(alvo,
              duration: const Duration(milliseconds: 200), alignment: 0.1));
        }
      });
    }));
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
    //
    // 14/12/2026 (cartão arrastável): a pega em cima, o resumo a rolar no
    // meio e, fixos em baixo, o total e o botão — à vista em qualquer posição
    // do cartão. Os 16 px além do `viewPadding` vão no rodapé (medido: é a
    // altura do cartão em baixo).
    final ligacao = widget.ligacao;
    return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: Spacing.xl),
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
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _PegaDoCartao(ligacao: ligacao),
            // Resumo/opções rolam; o total e o botão "Finalizar pedido" ficam
            // pinados abaixo (padrão Uber Eats / Glovo) — sempre visíveis.
            // Rolar para baixo já no início baixa o cartão (a rolagem é a do
            // cartão). No computador o rato também arrasta.
            Expanded(
              child: ScrollConfiguration(
                behavior: ScrollConfiguration.of(context).copyWith(
                  dragDevices: {
                    PointerDeviceKind.touch,
                    PointerDeviceKind.mouse,
                    PointerDeviceKind.stylus,
                    PointerDeviceKind.invertedStylus,
                    PointerDeviceKind.trackpad,
                  },
                ),
                child: SingleChildScrollView(
                key: const Key('carrinho_cartao_rolagem'),
                controller: ligacao.rolagem,
                physics: const ClampingScrollPhysics(),
                child: _MedeAltura(
                aoMudar: ligacao.medirConteudo,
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
                    Focus(
                      onFocusChange: _notaFocada,
                      child: KeyedSubtree(
                        key: _notaKey,
                        child: CustomerNoteField(
                          controller: _nota,
                          title: 'Nota para a loja ou o estafeta (opcional)',
                          hint: 'Ex.: sem cebola; tocar no 2.º esquerdo',
                        ),
                      ),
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
                    const SizedBox(height: Spacing.sm),
                  ],
                ),
                ),
              ),
              ),
            ),
            // Rodapé fixo: total + botão (a altura dele é a do cartão em baixo).
            _MedeAltura(
              aoMudar: ligacao.medirRodape,
              child: Padding(
              padding: EdgeInsets.only(
                top: Spacing.xs,
                bottom: Spacing.lg + MediaQuery.of(context).viewPadding.bottom,
              ),
              child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _SummaryRow(
                  label: taxaPorConfirmar
                      ? 'Total sem a taxa de serviço'.tr
                      : _useWalletBalance && walletAppliedCents > 0
                          ? 'Total a pagar (após saldo)'.tr
                          : 'Total a pagar'.tr,
                  value: totalAPagarMostrado,
                  isStrong: true,
                ),
            const SizedBox(height: Spacing.md),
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
                      // 20/12/2026 (escolhas obrigatórias): antes de pagar,
                      // cada linha volta a ser conferida contra os grupos
                      // obrigatórios do produto. Falta alguma → não segue
                      // e diz o que falta (caso do Menu McCrispy sem bebida).
                      final falta = await OpcoesObrigatorias.primeiraFalta(
                          cartStore.items);
                      if (!context.mounted) return;
                      if (falta != null) {
                        ScaffoldMessenger.of(context)
                          ..hideCurrentSnackBar()
                          ..showSnackBar(SnackBar(
                            key: const Key('snack-falta-escolher'),
                            content: Text('${falta.mensagem} (${falta.produto})'),
                            duration: const Duration(seconds: 5),
                          ));
                        return;
                      }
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
