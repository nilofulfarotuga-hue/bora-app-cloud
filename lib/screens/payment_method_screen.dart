import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../auth/auth_store.dart';
import '../config/app_spacing.dart';
import '../config/business_rules.dart' show BRTokens;
import '../models/order_model.dart';
import '../services/entrega_semanal.dart';
import '../services/pricing_service.dart';
import '../stores/cart_store.dart';
import '../stores/order_store.dart';
import '../stores/restaurant_store.dart';
import 'package:flutter_stripe/flutter_stripe.dart' show StripeException, FailureCode;

import '../models/saved_card.dart';
import '../services/agendar_pedido_service.dart';
import '../services/card_wallet_service.dart';
import '../services/complemento_morada.dart';
import '../services/fatura_nif_service.dart';
import '../services/substituicao_service.dart';
import '../services/presente_service.dart';
import '../widgets/aviso_cartao_reservado.dart';
import '../widgets/presente_pedido.dart';
import '../widgets/substituicao_seletor.dart';
import '../services/interruptores_app.dart';
import '../services/limite_dinheiro_service.dart';
import '../services/payment_service.dart';
import '../services/stripe_contas.dart';
import '../services/tip_service.dart';
import '../utils/hora_lisboa.dart';
import '../utils/mensagem_cartao.dart';
import '../utils/mensagem_mbway.dart';
import '../utils/nota_do_pedido.dart';
import '../widgets/bora/bora_screen_app_bar.dart';
import '../widgets/bora/maior_18.dart';
import '../widgets/card_mandate_notice.dart';
import '../widgets/checkout_legal_notice.dart';
import '../widgets/customer_note_field.dart';
import '../widgets/deposito_volta_nota.dart';
import '../widgets/falta_para_entrega_gratis.dart';
import '../widgets/fatura_nif_card.dart';
import '../widgets/talheres_troco_cards.dart';
import 'client_home_screen.dart' show abrirSeletorDeMorada;
import 'orders_screen.dart';
import '../widgets/unified_checkout_button.dart';
import '../widgets/valor_com_risco.dart';

import '../l10n/tr.dart';
import '../widgets/mbway_espera_pedido_dialog.dart';
import '../utils/euros.dart';
import '../widgets/promessa_entrega_widgets.dart';
import '../widgets/entrega_semanal_seletor.dart';
import 'complete_profile_screen.dart' show garantirContactoDoCliente;
import '../config/bora_tema.dart';

/// Mensagem única do bloqueio de "Em breve" no pagamento (PT-PT).
const String _kComingSoonPaymentMessage =
    'Esta loja ainda está a ser preparada. Em breve poderá finalizar o seu pedido.';

/// DL 24/2014 (ronda-fecho 2026-09-22): a frase de livre resolução depende do
/// que se compra — comida/bens perecíveis (restaurante, loja, mercado,
/// farmácia, takeaway) ou um serviço a pedido (favor, leva compras, envio).
CheckoutLegalKind _checkoutLegalKind(OrderServiceType st) => switch (st) {
  OrderServiceType.sendPackage ||
  OrderServiceType.carryGroceries ||
  OrderServiceType.errand => CheckoutLegalKind.servico,
  _ => CheckoutLegalKind.comida,
};

/// Substitui o botão de pagar quando a loja está em "Em breve".
///
/// O cliente já pôde escolher tudo; é aqui — e só aqui — que para.
class _ComingSoonPaymentNotice extends StatelessWidget {
  const _ComingSoonPaymentNotice({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: _kComingSoonPaymentMessage,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(context.tema.raioLg),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(
              horizontal: Spacing.lg, vertical: Spacing.lg),
          decoration: BoxDecoration(
            color: context.tema.notaSuave,
            borderRadius: BorderRadius.circular(context.tema.raioLg),
            border: Border.all(color: context.tema.nota),
          ),
          child: Row(
            children: [
              Icon(Icons.schedule, color: context.tema.nota),
              const SizedBox(width: Spacing.md),
              const Expanded(
                child: Text(
                  _kComingSoonPaymentMessage,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    height: 1.35,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class PaymentMethodScreen extends StatefulWidget {
  const PaymentMethodScreen({
    super.key,
    this.gorjetaJuntoCents = 0,
    this.notaNoCarrinho = false,
  });

  /// Gorjeta do carrinho que vai no MESMO pagamento da compra (30/10/2026):
  /// o carrinho marcou-a no servidor antes de abrir este ecrã, e o servidor
  /// soma-a ao pagamento. Aqui só se MOSTRA (linha "Gorjeta" e total com ela);
  /// 0 = como antes (gorjeta à parte, fora do total).
  final int gorjetaJuntoCents;

  /// 11/11/2026: o carrinho já tem o campo "Nota para a loja ou o estafeta"
  /// (é o mesmo valor, `CartStore.notaCliente`). Vindo dele, o campo não se
  /// repete aqui — a nota segue no pedido na mesma. Favores, encomendas e
  /// "levar compras" não passam pelo carrinho e continuam a mostrá-lo.
  final bool notaNoCarrinho;

  @override
  State<PaymentMethodScreen> createState() => _PaymentMethodScreenState();
}

class _PaymentMethodScreenState extends State<PaymentMethodScreen>
    with WidgetsBindingObserver {
  PaymentMethod _selectedMethod = PaymentMethod.card;
  bool _isProcessing = false;

  // MBWay phone input (Portuguese mobile, 9 digits — E.164 prefix added before send).
  final TextEditingController _mbwayPhoneController = TextEditingController();

  // C1 (2026-05-31) — nota opcional do cliente para o estafeta (customerNotes).
  final TextEditingController _notesController = TextEditingController();

  // Fatura com NIF (28/10/2026): SEMPRE opcional, nasce desligada. Só se chama
  // o servidor depois de o pedido ter id real, em segundo plano.
  final FaturaNifController _faturaNif = FaturaNifController();

  // Talheres, troco e complemento da morada (29/10/2026): três linhas
  // automáticas no princípio da nota do pedido (ver NotaDoPedido). Os dois
  // primeiros têm interruptor no painel admin (ask_cutlery, ask_cash_change).
  bool _perguntarTalheres = true;
  bool _perguntarTroco = true;
  bool _precisaTalheres = false;
  int? _trocoPara;
  // Total do pedido na última construção do ecrã: o troco só vale se a nota
  // for MAIOR que ele (muda quando o cliente usa tokens ou saldo).
  double _totalAtual = 0;
  String? _complementoMorada;

  // ── Token discount state ───────────────────────────────────────────────────
  int _availableTokens = 0;
  bool _tokensLoaded = false;

  /// Adendo2.3 (2026-08-16, pedido do Danilo): SLIDER — o cliente escolhe
  /// QUANTOS tokens usar (0..teto). O teto (token_payment_max_pct) é o fim
  /// físico do slider — intransponível por construção.
  int _tokensSelected = 0;

  /// Valor de 1 token em EUR — lido de token_value_cents_x100 (50 = €0,005).
  /// NUNCA cravado; fallback = constante das BR (espelho da DB).
  double _tokenValueEur = BRTokens.TOKEN_VALUE_EUR;

  // B3a (2026-06-12): pct máximo do pedido pagável em tokens — lido da DB
  // (platform_settings.token_payment_max_pct) com fallback 50 (BR §4.3).
  int _tokenMaxPct = 50;

  // 14/10/2026 (regra do Danilo): por pedido o cliente só usa METADE do saldo
  // de tokens — platform_settings.token_balance_max_use_pct (fallback 50).
  // O servidor (create_order / quote_order_pricing) corta igual.
  int _tokenBalanceMaxPct = 50;

  // BUG #1 frontend (§54 / 2026-05-12) — dívida wallet a cobrar neste checkout
  int _debtSettleCents = 0;

  // 2026-05-14 — cartoes guardados (Stripe Customer).
  List<SavedCard> _savedCards = const [];
  String? _selectedSavedPmId; // null = "pagar com novo cartao".
  bool _loadingCards = false;

  @override
  void initState() {
    super.initState();
    // M-E (2026-06-10): alinhar o "Total a pagar" com a cobrança real —
    // atualiza a distância para a ROTA Google (a mesma que o create_order
    // usa). O watch<CartStore> do build refaz o total quando chegar.
    context.read<CartStore>().refreshRouteDistance();
    // Limite do dinheiro: a mesma chave que o servidor usa.
    LimiteDinheiroService.carregar().then((_) {
      if (mounted) setState(() {});
    });
    _loadTokens();
    _loadDebt();
    _loadSavedCards();
    // Já tem NIF guardado? Então o interruptor vem ligado com ele.
    unawaited(_faturaNif.carregarPerfil(FaturaNifService.instance));
    unawaited(_carregarExtrasDaNota());
    // 26/10 (item 5): a nota escrita no carrinho aparece aqui outra vez, e o
    // que se escrever aqui volta ao carrinho (o mesmo texto do pedido).
    final cart = context.read<CartStore>();
    _notesController.text = cart.notaCliente;
    _notesController.addListener(
        () => cart.setNotaCliente(_notesController.text));
    // Pre-fill with profile phone (digits-only) if available — user can override.
    final profilePhone = context.read<AuthStore>().currentClient?.phone;
    if (profilePhone != null && profilePhone.isNotEmpty) {
      final digits = profilePhone.replaceAll(RegExp(r'\D'), '');
      _mbwayPhoneController.text =
          digits.startsWith('351') ? digits.substring(3) : digits;
    }
    // Revisão 15/11 (achado 1): um MB WAY anterior deste carrinho pode ter
    // sido pago na app do banco depois de a Bora o cancelar. Lê-se ao abrir o
    // ecrã e sempre que o cliente volta à app.
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_pedidoMbwayAnteriorTrava());
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Durante um pagamento o diálogo de espera já lê o pedido sozinho.
    if (state == AppLifecycleState.resumed && mounted && !_isProcessing) {
      unawaited(_pedidoMbwayAnteriorTrava());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _mbwayPhoneController.dispose();
    _notesController.dispose();
    _faturaNif.dispose();
    super.dispose();
  }

  /// Lê os interruptores do painel e o complemento da morada escolhida.
  Future<void> _carregarExtrasDaNota() async {
    final cfg = InterruptoresApp.instance;
    final talheres = await cfg.ligado(InterruptoresApp.talheres);
    final troco = await cfg.ligado(InterruptoresApp.troco);
    final compl = await _complementoDaMoradaAtual();
    if (!mounted) return;
    setState(() {
      _perguntarTalheres = talheres;
      _perguntarTroco = troco;
      _complementoMorada = compl;
    });
  }

  Future<String?> _complementoDaMoradaAtual() async {
    if (!await InterruptoresApp.instance.ligado(InterruptoresApp.detalhesMorada)) {
      return null;
    }
    if (!mounted) return null;
    final cart = context.read<CartStore>();
    if (cart.isTakeaway) return null;
    return ComplementoMorada.paraMorada(cart.dropoffStreet);
  }

  /// A pergunta dos talheres aparece neste pedido?
  /// 13/12/2026 (Danilo): lojas que não são de comida (ovos, camisolas,
  /// farmácias, lojas) não levam "SEM TALHERES" na nota.
  bool _mostraTalheres(CartStore cart) =>
      _perguntarTalheres &&
      NotaDoPedido.perguntaTalheresNaLoja(
        cart.serviceType,
        lojaNaoComida: context
                .read<RestaurantStore>()
                .restaurantById(cart.vendorRestaurantId)
                ?.lojaNaoComida ==
            true,
        lojaSemanal: cart.lojaSemanal,
      );

  /// A pergunta do troco aparece neste pedido (dinheiro, com estafeta)?
  bool _mostraTroco(CartStore cart) =>
      _perguntarTroco &&
      _selectedMethod == PaymentMethod.cash &&
      !cart.isTakeaway &&
      cart.serviceType != OrderServiceType.errand &&
      NotaDoPedido.notasParaTroco(_totalAtual).isNotEmpty;

  /// C1 — nota do pedido: linhas automáticas (talheres, troco, morada) e, a
  /// seguir, o texto opcional do cliente (null se não houver nada).
  /// Festas: a data agendada entra SEMPRE à cabeça das observações — assim a
  /// loja vê a data mesmo que a gravação de scheduled_for falhe (o cartão
  /// cria a ordem no webhook, sem o cliente presente).
  String? get _orderNote {
    final cart = context.read<CartStore>();
    final quando = cart.festasQuando;
    String? marca;
    if (quando != null) {
      final dia = '${quando.day.toString().padLeft(2, '0')}/'
          '${quando.month.toString().padLeft(2, '0')}';
      final hora = '${quando.hour.toString().padLeft(2, '0')}:00';
      marca = 'Encomenda para {0} às {1}'.trArgs([dia, hora]);
    }
    // Agendar pedidos (C5, 29/10/2026): a hora escolhida também segue na nota,
    // para o parceiro a ver mesmo que a gravação da hora falhe. Só com o
    // interruptor ligado e uma escolha para esta loja, e só em restaurante e
    // mercado (31/12/2026: um favor levava a hora do pedido anterior).
    marca ??= cart.notaDaHoraMarcada;
    final troco = _mostraTroco(cart) &&
            _trocoPara != null &&
            _trocoPara! > _totalAtual
        ? _trocoPara
        : null;
    return NotaDoPedido.compor(
      textoDoCliente: _notesController.text,
      marcaFestas: marca,
      precisaTalheres: _mostraTalheres(cart) ? _precisaTalheres : null,
      trocoPara: troco,
      detalhesMorada: cart.isTakeaway ? null : _complementoMorada,
    );
  }

  /// BUG #1 frontend (§54 / 2026-05-12) — busca debt_settle_cents do quote authoritative.
  /// Server-side: quote_order_pricing com include_debt:true lê client_wallets.free_balance_cents.
  Future<void> _loadDebt() async {
    try {
      final cartStore = context.read<CartStore>();
      final quote = await cartStore.quoteOrderPricing(
        walletAppliedCents: cartStore.walletAppliedCents,
      );
      if (mounted && quote != null) {
        final debt = (quote['debt_settle_cents'] as num?)?.toInt() ?? 0;
        setState(() => _debtSettleCents = debt);
      }
    } catch (e) {
      debugPrint('[PaymentMethodScreen] _loadDebt error: $e');
    }
  }

  /// 2026-05-14 — busca cartoes guardados via Edge Fn list-saved-cards.
  /// Pre-selecciona o cartao default (is_default=true) se existir.
  ///
  /// 2026-07-21 (Carteira Unica, Parte 2) — passa pela CardWalletService para
  /// respeitar o cartao que o cliente marcou como principal em "Meus Cartoes";
  /// so na ausencia dessa escolha e que vale o predefinido do Stripe.
  Future<void> _loadSavedCards() async {
    if (kIsWeb) return;
    setState(() => _loadingCards = true);
    try {
      final cards = await CardWalletService.instance.listCards();
      if (!mounted) return;
      setState(() {
        _savedCards = cards;
        _loadingCards = false;
        _selectedSavedPmId = cards
            .firstWhere(
              (c) => c.isDefault,
              orElse: () => cards.isNotEmpty
                  ? cards.first
                  : const SavedCard(id: '', brand: '', last4: ''),
            )
            .id;
        if (_selectedSavedPmId == '') _selectedSavedPmId = null;
      });
    } catch (e) {
      debugPrint('[PaymentMethodScreen] _loadSavedCards error: $e');
      if (mounted) setState(() => _loadingCards = false);
    }
  }

  Future<void> _loadTokens() async {
    final userId = Supabase.instance.client.auth.currentUser?.id;
    if (userId == null) {
      setState(() => _tokensLoaded = true);
      return;
    }
    try {
      final response = await Supabase.instance.client.rpc(
        'get_user_tokens',
        params: {'p_user_id': userId},
      );
      // B3a (2026-06-12): pct do cap de tokens vem da DB (não hardcode).
      // get_setting devolve o jsonb cru (num) — fallback 50 se falhar.
      int pct = _tokenMaxPct;
      try {
        final pctRes = await Supabase.instance.client.rpc(
          'get_setting',
          params: {'p_key': 'token_payment_max_pct'},
        );
        if (pctRes is num) {
          pct = pctRes.toInt();
        } else if (pctRes is String) {
          pct = int.tryParse(pctRes) ?? pct;
        }
      } catch (e) {
        debugPrint('[PaymentMethodScreen] token_payment_max_pct fallback: $e');
      }
      int balPct = _tokenBalanceMaxPct;
      try {
        final balRes = await Supabase.instance.client.rpc(
          'get_setting',
          params: {'p_key': 'token_balance_max_use_pct'},
        );
        if (balRes is num) {
          balPct = balRes.toInt();
        } else if (balRes is String) {
          balPct = int.tryParse(balRes.replaceAll('"', '')) ?? balPct;
        }
      } catch (e) {
        debugPrint('[PaymentMethodScreen] token_balance_max_use_pct fallback: $e');
      }
      // Adendo2.3: conversão lida das settings (token_value_cents_x100=50
      // ⇒ 1 token = €0,005), nunca cravada.
      double tokenValue = _tokenValueEur;
      try {
        final valRes = await Supabase.instance.client.rpc(
          'get_setting',
          params: {'p_key': 'token_value_cents_x100'},
        );
        final raw = valRes is num
            ? valRes.toDouble()
            : double.tryParse('${valRes ?? ''}'.replaceAll('"', ''));
        if (raw != null && raw > 0) tokenValue = raw / 100.0 / 100.0;
      } catch (e) {
        debugPrint('[PaymentMethodScreen] token_value fallback: $e');
      }
      if (mounted) {
        setState(() {
          _availableTokens = (response as num?)?.toInt() ?? 0;
          _tokenMaxPct = pct;
          _tokenBalanceMaxPct = balPct;
          _tokenValueEur = tokenValue;
          _tokensLoaded = true;
        });
      }
    } catch (e) {
      debugPrint('[PaymentMethodScreen] _loadTokens error: $e');
      if (mounted) setState(() => _tokensLoaded = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cartStore = context.watch<CartStore>();
    final pricing = cartStore.pricingBreakdown;
    // BUG 2 (Fase 4 / 2026-04-30): subtrair wallet ao totalToPay.
    // Antes: pricing.customerTotal era mostrado integralmente. Cliente via
    // €148.69 mesmo após aplicar saldo no cart_screen — desalinhado com
    // "Total a pagar (após saldo)" do cart bottom sheet. Stripe cobrava
    // o full total porque payment_method_screen não desconta wallet aqui.
    // Fix: descontar walletApplied a totalToPay para que tokens e Stripe
    // operem sobre o valor REAL após saldo.
    final double walletAppliedEur = cartStore.walletAppliedCents / 100.0;
    // FAVORES (errand) — total e breakdown vêm do quote do favor (base_fee/
    // home/km/compra), NÃO do pricingBreakdown genérico (entrega €2,50 + 15%).
    final bool isErrand = cartStore.serviceType == OrderServiceType.errand;
    final Map<String, dynamic>? errandQuote = cartStore.errandSession?.quote;
    double errVal(String k) => (errandQuote?[k] as num?)?.toDouble() ?? 0.0;
    final double errBase = errVal('base_fee');
    final double errHome = errVal('home_stop_fee');
    final double errKm = errVal('km_extra_fee');
    final double errPurchase = errVal('purchase_estimate');
    final double errandTotal =
        (errandQuote?['customer_total'] as num?)?.toDouble() ??
            pricing.customerTotal;
    // Taxa de pedido pequeno (2026-08-27): parcela propria somada ao total.
    // Nao se aplica a favores (errand), que tem quote proprio.
    final double smallOrderFee = isErrand ? 0.0 : cartStore.smallOrderFee;
    // UM SÓ TOTAL (04/10/2026): com o quote do servidor, mostra-se o que ele
    // cobra (`customer_total`, já com a taxa de pedido pequeno). O cálculo
    // local só fica enquanto o quote não chega. Desde 05/10 as parcelas e o
    // total são os do `CartStore.resumo` — a mesma fonte do carrinho.
    final resumo = cartStore.resumo;
    final double baseCustomerTotal = isErrand ? errandTotal : resumo.total;
    final double totalAfterWallet =
        (baseCustomerTotal - walletAppliedEur).clamp(0.0, double.infinity);
    final totalToPay = totalAfterWallet;
    final hasApartmentDelivery = cartStore.apartmentDelivery;
    final double apartmentSurcharge = resumo.apartamento;
    final double baseDeliveryFee = resumo.entrega;
    final double subtotalMostrado = resumo.subtotal;
    final double taxaServicoMostrada = resumo.taxaServico;
    final double sacoMostrado = resumo.saco;
    // "Deixar à porta" (05/10/2026): só em entregas de loja, e só com o
    // pedido já pago — em dinheiro alguém tem de receber a nota.
    final bool podeDeixarAPorta = !isErrand &&
        (cartStore.serviceType == OrderServiceType.restaurant ||
            cartStore.serviceType == OrderServiceType.storeShopping);
    final bool pagaEmDinheiro = _selectedMethod == PaymentMethod.cash;

    // ── Token discount calculation ─────────────────────────────────────────
    // B3a (2026-06-12): pct lido da DB (token_payment_max_pct, fallback 50)
    // em vez do hardcode BRTokens.TOKEN_MAX_DISCOUNT_RATIO.
    // TOKEN_VALUE_EUR = 0.005 (100 tokens = €0.50 → 1 token = €0.005)
    // BUG 2: maxDiscountEuro calculado sobre totalToPay já SEM wallet.
    final double maxDiscountEuro = totalToPay * (_tokenMaxPct / 100.0);
    final int maxTokensUsable = (maxDiscountEuro / _tokenValueEur).floor();
    // 14/10/2026 (regra do Danilo): só METADE dos tokens que o cliente tem.
    final int maxTokensDoSaldo =
        (_availableTokens * _tokenBalanceMaxPct / 100).floor();
    // FAVORES (§55.3) — cliente não usa/ganha tokens em favores → 0.
    final int tokensToUse = isErrand
        ? 0
        : min(maxTokensDoSaldo, maxTokensUsable).clamp(0, _availableTokens);
    // Adendo2.3: o slider decide QUANTOS (0..tokensToUse) — teto físico.
    final int tokensChosen = _tokensSelected.clamp(0, tokensToUse);
    // Cêntimos inteiros, arredondados para baixo — a mesma conta que o
    // servidor faz (nunca mostrar um desconto maior do que o que se aplica).
    final double tokenDiscount =
        (tokensChosen * _tokenValueEur * 100).floor() / 100;
    final double debtEur = _debtSettleCents / 100.0;
    // 05/12/2026 (B4): prémio do cartão da loja, depois do saldo e dos tokens
    // (a mesma ordem do servidor; nunca mais do que o que falta pagar).
    final double premioCartaoLoja =
        isErrand ? 0 : resumo.cartaoLojaQueCabe(totalToPay - tokenDiscount);
    final double finalPrice =
        (totalToPay - tokenDiscount - premioCartaoLoja + debtEur)
            .clamp(0.0, double.infinity);
    // Gorjeta junto da compra (30/10/2026): só para MOSTRAR — quem a soma ao
    // pagamento é o servidor. Limites de dinheiro, tokens e troco continuam a
    // contar só a compra. Pedido pago todo com saldo → a gorjeta segue à parte.
    final int gorjetaNoTotalCents =
        isErrand || finalPrice <= 0 ? 0 : widget.gorjetaJuntoCents;
    final double totalMostrado =
        TipService.totalComGorjeta(finalPrice, gorjetaNoTotalCents);

    // BUG #1 frontend (§54) — CASH disabled se total_pedido + dívida passa o
    // limite. 04/10/2026: o limite é platform_settings.max_cash_amount_cents
    // (a mesma chave do gatilho do servidor), e conta também o total do pedido
    // sem tokens — é esse que o gatilho `enforce_cash_payment_limit` compara.
    // Takeaway ("Pagar na loja") não tem limite, aqui e no servidor.
    _totalAtual = max(finalPrice, baseCustomerTotal);
    final double totalCashWithDebt = finalPrice; // já inclui dívida + após desconto tokens
    final bool cashBlockedByLimit = !cartStore.isTakeaway &&
        LimiteDinheiroService.passaLimite(
            max(totalCashWithDebt, baseCustomerTotal));
    // 16/11/2026 (Danilo, caso da Farmácia da Sé): a frase diz o limite REAL
    // (platform_settings) e o total deste pedido — nunca só "não deixa".
    final String avisoLimiteDinheiro =
        'Pagamento em dinheiro só até {0}. Este pedido fica em {1} €. Paga com MB Way ou cartão.'
            .trArgs([
      LimiteDinheiroService.maxTexto,
      max(totalCashWithDebt, baseCustomerTotal).toStringAsFixed(2).replaceAll('.', ',')]);

    // BUG fix pós-takeaway (2026-05-14): em takeaway, "Dinheiro" passa a
    // "Pagar na loja" (parceiro recebe directamente). Valor enviado ao
    // servidor mantém-se 'cash' — só muda label/subtitle na UI.
    final paymentOptions = <_PaymentOption>[
      _PaymentOption(
        method: PaymentMethod.card,
        // 11/11/2026: botão curto, lado a lado com MBWay e Dinheiro.
        title: 'Cartão'.tr,
        subtitle: 'Pague com cartão de crédito ou débito.'.tr,
        icon: Icons.credit_card,
      ),
      _PaymentOption(
        method: PaymentMethod.mbway,
        title: 'MBWay'.tr,
        subtitle: 'Receba uma notificação e confirme no MBWay.'.tr,
        icon: Icons.phone_iphone,
      ),
      _PaymentOption(
        method: PaymentMethod.cash,
        title: cartStore.isTakeaway ? 'Pagar na loja' : 'Dinheiro',
        subtitle: cartStore.isTakeaway
            ? 'Pague diretamente ao parceiro ao levantar.'.tr
            : 'Pague diretamente ao estafeta na entrega.',
        icon: Icons.payments,
      ),
    ];

    return Scaffold(
      backgroundColor: context.tema.fundo,
      appBar: BoraScreenAppBar(title: 'Pagamento'.tr),
      body: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                // Missão maiores-18: o cliente vê outra vez, antes de pagar,
                // que vai ter de mostrar documento ao estafeta.
                if (cartStore.hasAgeRestricted)
                  const Maior18Aviso(margin: EdgeInsets.only(bottom: 12)),
                // 26/10 (item 5): a morada à vista antes de pagar, com "Trocar".
                if (!cartStore.isTakeaway)
                  _EntregarEm(
                    morada: [cartStore.dropoffStreet, cartStore.dropoffCity]
                        .where((e) => e.trim().isNotEmpty)
                        .join(', '),
                    complemento: _complementoMorada,
                    onTrocar: () async {
                      cartStore.marcarTrocaDeMorada(
                          antes: cartStore.dropoffStreet);
                      await abrirSeletorDeMorada(context);
                      cartStore.confirmarTrocaDeMorada();
                      // Morada nova: distância pela ROTA (a mesma do
                      // servidor) e dívida relidas — nunca um total velho.
                      await cartStore.refreshRouteDistance();
                      unawaited(_loadDebt());
                      unawaited(_complementoDaMoradaAtual().then((c) {
                        if (mounted) setState(() => _complementoMorada = c);
                      }));
                      if (mounted) setState(() {});
                    },
                  ),
                // 11/11/2026 (Danilo: "o cliente tem de ver logo cartão e
                // dinheiro"): o meio de pagamento sobe para o topo, logo a
                // seguir à morada, em três botões lado a lado (padrão Glovo/
                // Uber Eats); o resumo vem depois.
                const SizedBox(height: Spacing.sm),
                Text(
                  'Escolha o método de pagamento'.tr,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                ),
                const SizedBox(height: Spacing.sm),
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = 0; i < paymentOptions.length; i++) ...[
                        if (i > 0) const SizedBox(width: Spacing.sm),
                        Expanded(
                          child: Builder(builder: (context) {
                            final option = paymentOptions[i];
                            final bool disabled =
                                option.method == PaymentMethod.cash &&
                                    cashBlockedByLimit;
                            return _PaymentOptionTile(
                              option: option,
                              groupValue: _selectedMethod,
                              disabled: disabled,
                              // 16/11: tocar no Dinheiro apagado mostra a
                              // razão bem visível (antes era uma dica
                              // pequena que quase ninguém via).
                              onDisabledTap: disabled
                                  ? () => _mostrarAvisoLimiteDinheiro(
                                      avisoLimiteDinheiro)
                                  : null,
                              onChanged: (value) {
                                if (value != null) {
                                  setState(() => _selectedMethod = value);
                                }
                              },
                            );
                          }),
                        ),
                      ],
                    ],
                  ),
                ),
                // A frase do meio escolhido (antes ia dentro de cada cartão).
                Padding(
                  padding: const EdgeInsets.only(top: Spacing.sm),
                  child: Text(
                    paymentOptions
                        .firstWhere((o) => o.method == _selectedMethod,
                            orElse: () => paymentOptions.first)
                        .subtitle,
                    key: const Key('metodo_escolhido_frase'),
                    style: TextStyle(
                        fontSize: 13, color: context.tema.textoSecundario),
                  ),
                ),
                // 04/10/2026: o bloqueio do dinheiro diz-se por escrito — nunca
                // só um botão cinzento. 16/11/2026: caixa de aviso bem visível
                // (a cliente de teste da Farmácia da Sé não viu a frase cinzenta).
                if (cashBlockedByLimit)
                  _AvisoLimiteDinheiro(texto: avisoLimiteDinheiro),
                // Troco (29/10/2026): só acrescenta uma linha à nota do pedido.
                if (_mostraTroco(cartStore))
                  TrocoCard(
                    notas: NotaDoPedido.notasParaTroco(_totalAtual),
                    escolhida: _trocoPara != null && _trocoPara! > _totalAtual
                        ? _trocoPara
                        : null,
                    onChanged: (n) => setState(() => _trocoPara = n),
                  ),
                // FAVORES (§55.4) — clareza cartão (garantia ×1,2) vs dinheiro.
                if (isErrand && errPurchase > 0) ...[
                  const SizedBox(height: 8),
                  _ErrandPaymentHint(
                    method: _selectedMethod,
                    estimate: errPurchase,
                  ),
                ],
                if (_selectedMethod == PaymentMethod.card &&
                    (_savedCards.isNotEmpty || _loadingCards)) ...[
                  const SizedBox(height: 12),
                  Container(
                    decoration: BoxDecoration(
                      color: context.tema.superficie,
                      borderRadius: BorderRadius.circular(context.tema.raioLg),
                      boxShadow: context.tema.sombraCartao,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
                            child: Text(
                              'Cartões guardados'.tr,
                              style: Theme.of(context)
                                  .textTheme
                                  .titleSmall
                                  ?.copyWith(fontWeight: FontWeight.w600),
                            ),
                          ),
                          if (_loadingCards)
                            const Padding(
                              padding: EdgeInsets.all(16),
                              child: Center(
                                child: SizedBox(
                                  height: 18,
                                  width: 18,
                                  child:
                                      CircularProgressIndicator(strokeWidth: 2),
                                ),
                              ),
                            )
                          else ...[
                            for (final card in _savedCards)
                              RadioListTile<String?>(
                                value: card.id,
                                groupValue: _selectedSavedPmId,
                                onChanged: (v) =>
                                    setState(() => _selectedSavedPmId = v),
                                title: Text(
                                  '${card.prettyBrand} •••• ${card.last4}',
                                ),
                                subtitle: Text(
                                  card.isDefault
                                      ? '{0}  ·  predefinido'.trArgs([card.prettyExpiry])
                                      : card.prettyExpiry,
                                ),
                                dense: true,
                              ),
                            RadioListTile<String?>(
                              value: null,
                              groupValue: _selectedSavedPmId,
                              onChanged: (v) =>
                                  setState(() => _selectedSavedPmId = v),
                              title: Text('+ Pagar com novo cartão'.tr),
                              dense: true,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
                // Mandato PSD2 — fora do bloco acima de proposito: esse so
                // aparece quando JA ha cartoes guardados, e a frase e para
                // quem ainda nao tem nenhum. O widget esconde-se sozinho.
                if (_selectedMethod == PaymentMethod.card)
                  const CardMandateNotice(),
                // 31/12/2026: o estafeta compra → o cartão só é cobrado depois.
                if (_selectedMethod == PaymentMethod.card &&
                    !cartStore.isTakeaway &&
                    estafetaCompra(
                        lojaParceira: cartStore.isPartnerStore,
                        servico: cartStore.serviceType))
                  const AvisoCobraDepoisDaCompra(),
                if (_selectedMethod == PaymentMethod.mbway) ...[
                  const SizedBox(height: 12),
                  Container(
                    decoration: BoxDecoration(
                      color: context.tema.superficie,
                      borderRadius: BorderRadius.circular(context.tema.raioLg),
                      boxShadow: context.tema.sombraCartao,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Número MBWay'.tr,
                            style: Theme.of(context)
                                .textTheme
                                .titleSmall
                                ?.copyWith(fontWeight: FontWeight.w600),
                          ),
                          const SizedBox(height: 8),
                          TextField(
                            controller: _mbwayPhoneController,
                            keyboardType: TextInputType.phone,
                            maxLength: 9,
                            decoration: const InputDecoration(
                              prefixText: '+351 ',
                              hintText: '912345678',
                              border: OutlineInputBorder(),
                              counterText: '',
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Telemóvel português associado à tua conta MBWay (9 dígitos).'.tr,
                            style: TextStyle(
                              fontSize: 12,
                              color: context.tema.textoSecundario,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
                if (podeDeixarAPorta)
                  SwitchListTile.adaptive(
                    value: cartStore.deixarAPorta && !pagaEmDinheiro,
                    onChanged:
                        pagaEmDinheiro ? null : cartStore.setDeixarAPorta,
                    contentPadding: EdgeInsets.zero,
                    activeColor: context.tema.marca,
                    title: Text(
                      'Deixar à porta'.tr,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(
                      pagaEmDinheiro
                          ? 'Com pagamento em dinheiro o estafeta entrega-te o pedido em mão.'
                              .tr
                          : 'O estafeta deixa o pedido à tua porta e tira uma foto.'
                              .tr,
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                const SizedBox(height: Spacing.lg),
                Container(
                  decoration: BoxDecoration(
                    color: context.tema.superficie,
                    borderRadius: BorderRadius.circular(context.tema.raioLg),
                    boxShadow: context.tema.sombraCartao,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Resumo do pedido'.tr,
                          style:
                              Theme.of(context).textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                        ),
                        const SizedBox(height: 12),
                        // nota-90 · B15: a promessa de entrega (a mesma da
                        // lista, da loja e do carrinho). Sem TEMPOS JUSTOS
                        // ligados não desenha nada.
                        if (!isErrand &&
                            !cartStore.isTakeaway &&
                            !AgendarPedidoEstado.instance
                                .escolhaPara(cartStore.vendorRestaurantId))
                          ChegadaEntregaSemanal(
                            lojaId: cartStore.vendorRestaurantId,
                            senao: LinhaPromessaEntrega(
                              restaurantId: cartStore.vendorRestaurantId,
                              cliente: cartStore.deliveryLocation,
                            ),
                          ),
                        // FAVORES (errand) — breakdown do favor: SEM subtotal €0,
                        // SEM entrega €2,50, SEM taxa de serviço/15%.
                        if (isErrand) ...[
                          _SummaryRow(label: 'Favor'.tr, value: errBase),
                          if (errHome > 0)
                            _SummaryRow(
                                label: 'Paragem em casa'.tr, value: errHome),
                          if (errKm > 0)
                            _SummaryRow(
                                label: 'Distância extra'.tr, value: errKm),
                          if (errPurchase > 0)
                            _SummaryRow(
                                label: 'Compra estimada na loja'.tr,
                                value: errPurchase),
                        ],
                        if (!isErrand)
                          _SummaryRow(
                              label: 'Subtotal'.tr, value: subtotalMostrado),
                        if (!isErrand && taxaServicoMostrada > 0)
                          _SummaryRow(
                            label: 'Taxas'.tr,
                            value: taxaServicoMostrada,
                            // Risco estilo Uber/Glovo: o 2,50 € antigo
                            // riscado ao lado do 0,99 € actual. Vem de
                            // platform_settings (ver RemoteFeesService).
                            riscado: cartStore.taxaServicoRiscada,
                          ),
                        // "Ir buscar" não tem entrega — nem linha a 0.
                        if (!isErrand && !cartStore.isTakeaway)
                          _SummaryRow(
                          label: resumo.rotuloEntrega != null
                              ? resumo.rotuloEntrega!.tr
                              : cartStore.entregaGratis &&
                                  baseDeliveryFee <= 0
                              ? 'Entrega grátis'.tr
                              : 'Entrega'.tr,
                          value: baseDeliveryFee,
                          // Entrega grátis (23/10/2026): preço normal riscado.
                          riscado: cartStore.entregaRiscada,
                          subtitle: () {
                            if (cartStore.entregaSemanal) return null;
                            if (cartStore.entregaGratis) {
                              // Loja parceira: só a taxa base sai (28/10/2026).
                              return baseDeliveryFee > 0
                                  ? 'Taxa base grátis; pagas só os km a mais'.tr
                                  : null;
                            }
                            // Taxa base e €/km derivadas do PricingService (fonte
                            // única de verdade) — não hardcodear 6/2.50/0.50.
                            final st = cartStore.serviceType;
                            final double baseFee =
                                PricingService.calculateBreakdown(
                              serviceType: st,
                              subtotal: 0,
                              distanceKm: 4,
                            ).deliveryFee;
                            final double perKm =
                                PricingService.calculateBreakdown(
                                      serviceType: st,
                                      subtotal: 0,
                                      distanceKm: 5,
                                    ).deliveryFee -
                                    baseFee;
                            final double d = pricing.distanceKm;
                            final double extra = d > 4.0 ? d - 4.0 : 0.0;
                            final bool isPackage =
                                st == OrderServiceType.sendPackage ||
                                    st == OrderServiceType.carryGroceries;
                            // Encomenda/Levar compras: mostra SEMPRE a composição
                            // para o cliente perceber o acréscimo acima de 4 km.
                            if (isPackage) {
                              final base =
                                  'Inclui {0} € de taxa base (até 4 km)'.trArgs([baseFee.toStringAsFixed(2).replaceAll('.', ',')]);
                              if (extra > 0) {
                                return '{0} + {1} €/km acima de 4 km ({2} € por {3} km extra).'.trArgs([base, perKm.toStringAsFixed(2).replaceAll('.', ','), (perKm * extra).toStringAsFixed(2).replaceAll('.', ','), extra.toStringAsFixed(1)]);
                              }
                              return '{0} + {1} €/km acima de 4 km.'.trArgs([base, perKm.toStringAsFixed(2).replaceAll('.', ',')]);
                            }
                            if (extra <= 0) return null;
                            // Se passa dos 7 km, o km é mais caro: o extra vem da
                            // conta inteira, não de €/km × km.
                            final double valorExtra =
                                PricingService.calculateBreakdown(
                                      serviceType: st,
                                      subtotal: 0,
                                      distanceKm: d,
                                    ).deliveryFee -
                                    baseFee;
                            return '{0} € base + {1} € por {2}km extra'.trArgs([baseFee.toStringAsFixed(2).replaceAll('.', ','), valorExtra.toStringAsFixed(2).replaceAll('.', ','), extra.toStringAsFixed(1)]);
                          }(),
                        ),
                        // Entrega grátis (28/10/2026): quanto falta, como no carrinho.
                        if (!isErrand &&
                            !cartStore.isTakeaway &&
                            cartStore.faltaParaEntregaGratis > 0)
                          FaltaParaEntregaGratis(
                              falta: cartStore.faltaParaEntregaGratis),
                        // B1 (2026-06-11): linha do saco visível também aqui
                        // (€0,30 restaurante / €0,10×saco mercado) — era
                        // cobrada pelo servidor mas ausente deste resumo.
                        if (sacoMostrado > 0)
                          _SummaryRow(
                              // 23/11/2026: nome e valor vêm da cotação.
                              label: resumo.embalagemDaLoja
                                  ? 'Embalagem'.tr
                                  : 'Saco para viagem'.tr,
                              value: sacoMostrado),
                        if (smallOrderFee > 0)
                          _SummaryRow(
                              label: 'Taxa de pedido pequeno'.tr,
                              value: smallOrderFee),
                        // Depósito Volta (09/11/2026): linha à parte por lei;
                        // o total do servidor já o inclui.
                        if (!isErrand && resumo.depositoCents > 0)
                          _SummaryRow(
                              label: DepositoVoltaNota.rotulo(
                                  resumo.depositoUnidades),
                              value: resumo.depositoCents / 100),
                        if (!isErrand && resumo.descontoPremio > 0)
                          _SummaryRow(
                              label: 'Prémio Bora Todo Dia'.tr,
                              value: -resumo.descontoPremio,
                              isDiscount: true),
                        if (apartmentSurcharge > 0)
                          _SummaryRow(
                            label: 'Entrega em apartamento'.tr,
                            value: apartmentSurcharge,
                          ),
                        if (hasApartmentDelivery)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Icon(Icons.apartment,
                                    color: context.tema.nota, size: 20),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'Entrega em apartamento solicitada — bónus +€1 para o estafeta.'.tr,
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodySmall
                                        ?.copyWith(
                                          fontWeight: FontWeight.w600,
                                          color: context.tema.notaForte,
                                        ),
                                  ),
                                ),
                              ],
                            ),
                          ),

                        if (premioCartaoLoja > 0)
                          _SummaryRow(
                              label: 'Prémio do cartão da loja'.tr,
                              value: -premioCartaoLoja,
                              isDiscount: true),
                        // BUG 2 fix: linha do saldo aplicado, alinhada com cart_screen.
                        if (walletAppliedEur > 0)
                          _SummaryRow(
                            label: 'Saldo Bora aplicado'.tr,
                            value: -walletAppliedEur,
                            isDiscount: true,
                          ),

                        // ── Token discount toggle ──────────────────────────
                        if (_tokensLoaded &&
                            _availableTokens > 0 &&
                            tokensToUse > 0) ...[
                          const SizedBox(height: 8),
                          Container(
                            key: const Key('tokens_faixa'),
                            decoration: BoxDecoration(
                              color: context.tema.ouroFundo,
                              borderRadius: BorderRadius.circular(context.tema.raioMd),
                              border: Border.all(color: context.tema.ouroTraco),
                            ),
                            // Adendo2.3 (2026-08-16): SLIDER — o cliente
                            // escolhe QUANTO usar; o teto ($_tokenMaxPct%) é o
                            // fim físico do trilho (intransponível) com marca
                            // escura no limite.
                            // 11/11/2026 (Danilo: "a parte do token estreita
                            // bastante"): uma faixa só — nome e valor à
                            // esquerda, régua à direita (de ~150 para ~48 px).
                            // O teto continua a ser metade dos tokens; o
                            // "até X €" é esse teto.
                            padding: const EdgeInsets.only(left: 10, right: 8),
                            child: Row(
                              children: [
                                Icon(Icons.monetization_on,
                                    color: context.tema.ouro, size: 20),
                                const SizedBox(width: 6),
                                Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Bora Tokens'.tr,
                                      style: const TextStyle(
                                          fontWeight: FontWeight.w600,
                                          fontSize: 14),
                                    ),
                                    Text(
                                      tokensChosen > 0
                                          ? '{0} tokens · -{1} €'.trArgs([
                                              tokensChosen,
                                              tokenDiscount
                                                  .toStringAsFixed(2)
                                                  .replaceAll('.', ',')
                                            ])
                                          : 'até {0} €'.trArgs([
                                              ((tokensToUse *
                                                              _tokenValueEur *
                                                              100)
                                                          .floor() /
                                                      100)
                                                  .toStringAsFixed(2)
                                                  .replaceAll('.', ',')
                                            ]),
                                      key: const Key('tokens_valor'),
                                      style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                          color: Colors.amber.shade900),
                                    ),
                                  ],
                                ),
                                Expanded(
                                  child: SliderTheme(
                                    data: SliderTheme.of(context).copyWith(
                                      activeTrackColor: context.tema.ouroTexto,
                                      thumbColor: Colors.amber.shade800,
                                      inactiveTrackColor: Colors.amber.shade100,
                                    ),
                                    child: Slider(
                                      value: tokensChosen.toDouble(),
                                      max: tokensToUse.toDouble(),
                                      divisions: tokensToUse > 0 ? 20 : null,
                                      onChanged: tokensToUse > 0
                                          ? (v) => setState(
                                              () => _tokensSelected = v.round())
                                          : null,
                                    ),
                                  ),
                                ),
                                // marca escura INTRANSPONÍVEL do teto
                                Container(
                                  width: 4,
                                  height: 22,
                                  decoration: BoxDecoration(
                                    color: Colors.brown.shade800,
                                    borderRadius: BorderRadius.circular(2),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ] else if (_tokensLoaded && _availableTokens == 0)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Row(
                              children: [
                                Icon(Icons.monetization_on,
                                    size: 14, color: context.tema.textoSuave),
                                const SizedBox(width: 6),
                                Text(
                                  'Sem tokens disponíveis'.tr,
                                  style: TextStyle(
                                      fontSize: 12,
                                      color: context.tema.textoSuave),
                                ),
                              ],
                            ),
                          ),

                        const Divider(height: 24),

                        // Discount row (only when tokens active)
                        if (tokenDiscount > 0)
                          _SummaryRow(
                            label: 'Desconto (tokens)'.tr,
                            value: -tokenDiscount,
                            isDiscount: true,
                          ),

                        // BUG #1 frontend (§54) — linha dívida anterior (vermelho)
                        if (_debtSettleCents > 0)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text('Dívida anterior'.tr,
                                    style: TextStyle(color: context.tema.erro)),
                                Text('+${eur(debtEur)}',
                                    style: TextStyle(
                                        color: context.tema.erro,
                                        fontWeight: FontWeight.w600)),
                              ],
                            ),
                          ),

                        if (gorjetaNoTotalCents > 0)
                          _SummaryRow(
                            label: 'Gorjeta'.tr,
                            value: gorjetaNoTotalCents / 100,
                          ),
                        _SummaryRow(
                          label: 'Total a pagar'.tr,
                          value: totalMostrado,
                          isStrong: true,
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                // Fatura com NIF (28/10/2026) — opcional, desligada por defeito.
                FaturaNifCard(
                  controller: _faturaNif,
                  serviceType: cartStore.serviceType,
                  lojaParceira: cartStore.isPartnerStore,
                ),
                const SizedBox(height: 24),
                // Talheres e guardanapos (29/10/2026): desligado por defeito.
                if (_mostraTalheres(cartStore)) ...[
                  TalheresCard(
                    precisa: _precisaTalheres,
                    onChanged: (v) => setState(() => _precisaTalheres = v),
                  ),
                  const SizedBox(height: 16),
                ],
                // C7 (29/10/2026): "Se faltar um produto" — mercados não
                // parceiros e Favores com compra; desligado por defeito.
                SubstituicaoSeletor(
                  serviceType: cartStore.serviceType,
                  lojaParceira: cartStore.isPartnerStore,
                  favorComLista: cartStore.errandSession?.hasPurchase ?? false,
                ),
                // nota-90 B14 (05/12/2026): "É um presente" — só restaurantes
                // e lojas, desligado por defeito. Não mexe no preço.
                PresenteCheckoutCartao(serviceType: cartStore.serviceType),
                // C1 — nota opcional para o estafeta (liga ao customerNotes).
                if (!widget.notaNoCarrinho)
                  CustomerNoteField(
                    controller: _notesController,
                    title: 'Nota para a loja ou o estafeta (opcional)',
                    hint: 'Ex.: sem cebola; tocar no 2.º esquerdo',
                  ),
              ],
            ),
          ),
          SafeArea(
            top: false,
            minimum: const EdgeInsets.all(16),
            // Carteira Unica, Parte 2 (2026-07-21): o botao passou a ser o
            // UnifiedCheckoutButton — pede digital/rosto antes de cobrar
            // quando o pagamento vai num cartao guardado (1 toque, sem
            // PaymentSheet pelo meio). showSavedCard=false porque este ecra ja
            // tem a lista de cartoes guardados acima; useOverride=true porque
            // a escolha feita nessa lista manda sobre o padrao da carteira.
            // Loja em "Em breve" (2026-08-05): o cliente percorre tudo — loja,
            // opcoes, carrinho, checkout — e so e travado AQUI. O servidor
            // rejeita na mesma (trigger `trg_payment_draft_coming_soon`), isto
            // e a camada de UI para ele perceber porque nao consegue avancar.
            child: context.watch<CartStore>().vendorComingSoon
                ? _ComingSoonPaymentNotice(
                    onTap: () => ScaffoldMessenger.of(context)
                      ..hideCurrentSnackBar()
                      ..showSnackBar(const SnackBar(
                        content: Text(_kComingSoonPaymentMessage),
                        duration: Duration(seconds: 4),
                      )),
                  )
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // DL 24/2014 (ronda-fecho 2026-09-22): aviso de livre
                      // resolução imediatamente acima do botão, e o botão diz
                      // "encomenda com obrigação de pagar" (art. 5.º, n.º 2).
                      CheckoutLegalNotice(
                        kind: _checkoutLegalKind(cartStore.serviceType),
                      ),
                      const SizedBox(height: Spacing.sm),
                      UnifiedCheckoutButton(
                        label: 'Encomenda com obrigação de pagar'.tr,
                        amount: totalMostrado,
                        busy: _isProcessing,
                        showSavedCard: false,
                        useOverride: true,
                        savedPmIdOverride: _selectedMethod == PaymentMethod.card
                            ? _selectedSavedPmId
                            : null,
                        // O valor só se MOSTRA (diálogo do MB WAY); o que se
                        // cobra decide-o o servidor.
                        onPay: (_) => _confirmPayment(
                          context,
                          totalMostrado,
                          tokensUsed: tokensChosen,
                        ),
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  /// B1 (2026-06-12): traduz códigos de erro conhecidos da RPC create_order
  /// para PT-PT. Fallback = mensagem genérica existente.
  /// 16/11/2026: o cliente tocou no Dinheiro apagado — diz-lhe porquê, bem
  /// visível (a mesma frase da caixa de aviso).
  void _mostrarAvisoLimiteDinheiro(String texto) {
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(
      key: const Key('snack_limite_dinheiro'),
      content: Text(texto,
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
      behavior: SnackBarBehavior.floating,
      duration: const Duration(seconds: 6),
    ));
  }

  String _createOrderErrorMessage(OrderStore orderStore) {
    // Agendar (30/10/2026): a hora marcada não ficou no servidor e o pedido
    // nem chegou a ser criado.
    final agendar = _mensagemErroAgendamento(context.read<CartStore>());
    if (agendar != null) return agendar;
    final err = orderStore.lastCreateOrderError ?? '';
    // 28/11/2026: o servidor recusa pedidos sem telemóvel ou sem morada exata
    // (gatilho _a0_pedido_exige_contacto). Nunca o genérico.
    if (err.contains('SEM_TELEFONE')) {
      return 'Falta o teu telemóvel: o estafeta precisa dele para te contactar. Põe-no e tenta de novo.'.tr;
    }
    if (err.contains('SEM_MORADA') || err.contains('MISSING_DROPOFF_COORDS')) {
      return 'Falta a morada exata da entrega (rua e número da porta). Põe-na e tenta de novo.'.tr;
    }
    if (err.contains('delivery_distance_exceeded')) {
      final m = RegExp(r'>\s*(\d+(?:[.,]\d+)?)\s*km').firstMatch(err);
      final max = m?.group(1) ?? '15';
      return 'Entrega não disponível. Máximo {0} km.'.trArgs([max]);
    }
    // B3a (2026-06-12): cap server-side de tokens excedido.
    if (err.contains('token_cap_exceeded')) {
      return 'O desconto em Bora Tokens excede o máximo de {0}% do pedido.'.trArgs([_tokenMaxPct]);
    }
    // 04/10/2026: nunca o genérico quando se sabe a razão.
    if (err.contains('CASH_LIMIT_EXCEEDED')) {
      return 'Pagamento em dinheiro só até {0}. Paga com MB Way ou cartão.'
          .trArgs([LimiteDinheiroService.maxTexto]);
    }
    if (err.contains('STORE_PAUSED')) {
      return 'A loja está em pausa e não está a aceitar pedidos agora. Tenta daqui a pouco.'.tr;
    }
    // 11/11/2026: loja parceira fora do horário (a app trava antes do servidor).
    if (err.contains('STORE_CLOSED')) {
      return _mensagemLojaFechada(context.read<CartStore>());
    }
    if (err.contains('TAKEAWAY_NOT_ENABLED') ||
        err.contains('TAKEAWAY_REQUIRES_PARTNER')) {
      return 'Esta loja não aceita "Ir buscar". Escolhe entrega.'.tr;
    }
    return 'Não foi possível criar o pedido. Tente novamente.'.tr;
  }

  /// 27/11/2026 (caso Sabores do Brasil): loja fechada e pedido "para agora".
  /// Diz quando abre (o aviso da loja) e o que fazer — voltar ao carrinho e
  /// marcar a hora, quando a loja aceita agendamento. Nunca o genérico.
  String _mensagemLojaFechada(CartStore cart) {
    final aviso = cart.avisoLojaFechada.trim().isNotEmpty
        ? cart.avisoLojaFechada.trim()
        : 'A loja está fechada agora.'.tr;
    // Só manda marcar quem ainda não marcou (com hora marcada ou encomenda de
    // festa, "volta e marca" seria uma frase errada).
    final jaMarcou =
        AgendarPedidoEstado.instance.escolhaPara(cart.vendorRestaurantId) ||
            cart.carrinhoEncomendaFesta;
    if (cart.agendamentoDisponivel && !jaMarcou) {
      return '{0} Volta ao carrinho e marca o pedido para quando a loja abrir.'
          .trArgs([aviso]);
    }
    return '{0} Tenta quando abrir.'.trArgs([aviso]);
  }

  /// A frase para o cliente quando a hora marcada foi recusada antes de criar
  /// o pedido (`CartStore.erroAgendamento`); `null` se não foi isso.
  String? _mensagemErroAgendamento(CartStore cart) {
    switch (cart.erroAgendamento) {
      case null:
        return null;
      case CartStore.kErroPratoForaDoDia:
        // Prato do dia (21/12/2026): frase já feita pelo carrinho, com o nome.
        return cart.avisoPratoForaDoDia;
      case 'schedule_window_invalid':
        return 'A hora escolhida já não está livre. Volta ao carrinho e escolhe outra.'.tr;
      case 'scheduled_orders_disabled':
        return 'Os pedidos agendados não estão disponíveis agora.'.tr;
      // Entrega semanal (13/12/2026).
      case 'entrega_semanal_sem_escolha':
      case 'data_fora_do_prazo':
      case 'janela_invalida':
      case 'janela_fechada':
      case 'rapida_desligada':
      case 'levantar_desligado':
        return EntregaSemanalEstado.mensagem(cart.erroAgendamento).tr;
      default:
        return 'Não foi possível marcar a hora do pedido. Verifica a ligação e tenta de novo.'.tr;
    }
  }

  /// Forces exit from payment screen to home root after a post-createOrder
  /// failure. If [orderId] is provided, also calls `client-cancel-order` Edge
  /// Function to mark the orphan order as cancelled in DB (avoids stuck
  /// status='preparing' / payment_status='pending' rows).
  ///
  /// [ficarNoPagamento] (Bloco 5, 14/11/2026): o cliente fica neste ecrã, com
  /// o carrinho, para tentar outra vez ou escolher outro meio. Sem isso volta
  /// ao início, como sempre.
  ///
  /// Devolve true quando o servidor recusou cancelar porque o pagamento JÁ
  /// entrou (`already_paid`, manha-15-11 bloco C2): o pedido segue pago e o
  /// ecrã abre os pedidos em vez de mostrar a falha.
  Future<bool> _bailOutAndCancel(String? orderId,
      {bool ficarNoPagamento = false}) async {
    var cancelFalhou = false;
    if (orderId != null) {
      try {
        await Supabase.instance.client.functions.invoke(
          'client-cancel-order',
          body: {'order_id': orderId, 'reason': 'payment_failed'},
        );
      } on FunctionException catch (e) {
        final d = e.details;
        final erro = d is Map ? d['error']?.toString() : d?.toString();
        // Quem chama trata o pedido como pago (limpa o carrinho e desconta
        // os tokens como no pagamento normal — bloco C3).
        if (cancelamentoRecusadoPorPagamento(e.status, erro)) return true;
        debugPrint('[Checkout] _bailOutAndCancel error (non-fatal): $e');
        cancelFalhou = true;
      } catch (e) {
        debugPrint('[Checkout] _bailOutAndCancel error (non-fatal): $e');
        cancelFalhou = true;
      }
    }
    if (!mounted) return false;
    // 2026-10-03: se não deu para cancelar, o cliente tem de saber — o pedido
    // pode continuar activo à espera de pagamento.
    final messenger = ScaffoldMessenger.of(context);
    if (!ficarNoPagamento) {
      Navigator.of(context).popUntil((route) => route.isFirst);
    }
    if (cancelFalhou) {
      messenger.showSnackBar(const SnackBar(
        duration: Duration(seconds: 6),
        content: Text(
            'Não conseguimos cancelar o pedido por falta de rede. Vê em "Pedidos" e cancela-o lá se ainda aparecer.'),
      ));
    }
    return false;
  }

  /// Revisão 15/11 (achado 1): o MB WAY anterior deste carrinho continua vivo?
  ///
  /// O cancelamento da Bora não tira o pedido de pagamento da app MB WAY, e o
  /// servidor reativa o pedido se o dinheiro entrar depois. Por isso, antes de
  /// criar outro pedido (e ao abrir o ecrã ou voltar à app) lê-se o anterior:
  /// pago ou ainda não cancelado → o carrinho já virou esse pedido (o
  /// [CartStore] limpa-o) e abrem-se os pedidos em vez de criar outro.
  ///
  /// Devolve true quando NÃO se deve criar outro pedido: o ecrã saiu para os
  /// pedidos, ou [aoPagar] e não deu para ler o anterior (sem rede — criar
  /// outro arriscava pagar duas vezes).
  Future<bool> _pedidoMbwayAnteriorTrava({bool aoPagar = false}) async {
    final cart = context.read<CartStore>();
    if (cart.mbwayPendenteId == null) return false;
    final r = await cart.verificarMbwayPendente();
    final vivo =
        r == PedidoMbwayAnterior.pago || r == PedidoMbwayAnterior.ativo;
    if (!mounted) return vivo;
    if (vivo) {
      _abrirPedidos(r == PedidoMbwayAnterior.pago
          ? 'O pagamento MB WAY do teu pedido anterior entrou. Abrimos os teus pedidos.'
              .tr
          : 'O teu pedido MB WAY anterior ainda está ativo. Abrimos os teus pedidos.'
              .tr);
      return true;
    }
    if (aoPagar && r == PedidoMbwayAnterior.semResposta) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(
            'Não conseguimos confirmar o teu pedido MB WAY anterior. Verifica a ligação e tenta de novo.'
                .tr),
        backgroundColor: context.tema.erroVivo,
      ));
      return true;
    }
    return false;
  }

  /// Sai deste ecrã para "Pedidos" (o mesmo destino de um pagamento feito),
  /// sem devolver `true` a quem abriu o ecrã: esse caminho é o do pagamento
  /// acabado de fazer (gorjeta, etc.), não o de um pedido anterior.
  void _abrirPedidos(String frase) {
    final messenger = ScaffoldMessenger.of(context);
    final nav = Navigator.of(context);
    nav.popUntil((route) => route.isFirst);
    nav.push(MaterialPageRoute(builder: (_) => const OrdersScreen()));
    messenger.showSnackBar(SnackBar(content: Text(frase)));
  }

  /// Revisão 15/11 (achado 4): o motivo da falha do MB WAY num diálogo, com
  /// "Tentar outra vez" e "Escolher outro meio" — antes era um aviso de 9 s
  /// por cima do botão de pagar. Com o MB WAY desligado só há "outro meio".
  Future<void> _mostrarFalhaMbway(
      String frase, double amount, int tokensUsed) async {
    final podeRepetir = !eMbwayDesligado(frase);
    final repetir = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        key: const Key('mbway_falhou'),
        title: Text('O pagamento MB WAY não avançou'.tr),
        content: Text(frase),
        actions: [
          TextButton(
            key: const Key('mbway_outro_meio'),
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text('Escolher outro meio'.tr),
          ),
          if (podeRepetir)
            FilledButton(
              key: const Key('mbway_tentar_outra_vez'),
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text('Tentar outra vez'.tr),
            ),
        ],
      ),
    );
    if (repetir != true || !mounted) return;
    unawaited(_confirmPayment(context, amount, tokensUsed: tokensUsed));
  }

  /// Parte 3 (rodada 2) — grava a paragem em casa do favor (morada + coords +
  /// dinheiro a pegar + perna de volta) via RPC NÃO-financeira, SEM tocar no
  /// create_order (checkout que cobra). Best-effort — falha não quebra o checkout.
  ///
  /// [es] é a sessão do favor tirada ANTES do `finishOrder`: o `finishOrder`
  /// limpa a sessão no fim, e em dinheiro e MB Way esta chamada vinha depois
  /// — saía sem fazer nada e o estafeta ficava sem o passo "casa da cliente"
  /// (pedido real 74dd4ecc, 08/10/2026: zero chamadas a esta RPC no servidor).
  Future<void> _persistErrandHomeStop(ErrandSession? es, String orderId) async {
    final home = es?.home;
    if (es == null || home == null) return;
    // Uma segunda tentativa se a rede falhar (a primeira corre logo a seguir
    // a criar o pedido). Se as duas falharem, o servidor já pôs a morada de
    // entrega como paragem (gatilho trg_orders_errand_home_stop_fallback).
    for (var tentativa = 1; tentativa <= 2; tentativa++) {
      try {
        await Supabase.instance.client.rpc('errand_set_home_stop', params: {
          'p_order_id': orderId,
          'p_address': es.homeStopAddress,
          'p_lat': home.latitude,
          'p_lng': home.longitude,
          'p_cash_cents': es.homeStopCashCents,
          'p_return_leg': es.returnLeg,
        }).timeout(const Duration(seconds: 8));
        return;
      } catch (e) {
        debugPrint(
            '[Checkout] errand_set_home_stop falhou (tentativa $tentativa): $e');
        if (tentativa == 1) {
          await Future<void>.delayed(const Duration(seconds: 2));
        }
      }
    }
  }

  Future<void> _confirmPayment(
    BuildContext context,
    double amount, {
    int tokensUsed = 0,
  }) async {
    if (_isProcessing) return;

    final messenger = ScaffoldMessenger.of(context);

    // Pre-flight: block payment if delivery address is not set.
    // This prevents charging the user and then failing at order creation.
    final cartStore = context.read<CartStore>();
    // 28/11/2026 (Danilo 09:38): "não tem como fazer pedido sem telefone e sem
    // morada". Também os Favores (que chegam aqui sem passar pelo carrinho):
    // falta o telemóvel ou a morada exata → passo "Falta só isto", e volta-se
    // aqui com tudo como estava. "Ir buscar" só precisa do telemóvel.
    final contactoOk = await garantirContactoDoCliente(
      context,
      precisaMorada: !cartStore.isTakeaway,
      exigirMoradaGuardada: false,
      categoria: cartStore.errandSession != null ? 'favor' : 'pagamento',
    );
    if (!contactoOk || !context.mounted) return;
    // "Ir buscar": o cliente vai à loja — não há morada de entrega a exigir.
    if (!cartStore.isTakeaway &&
        (cartStore.deliveryLocation == null ||
            cartStore.dropoffStreet.isEmpty)) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
              'Falta a morada de entrega. Volta atrás e escolhe uma morada.'.tr),
          backgroundColor: context.tema.erroVivo,
        ),
      );
      return;
    }

    // Pre-flight: MBWay requires a 9-digit Portuguese mobile number.
    if (_selectedMethod == PaymentMethod.mbway) {
      final digits =
          _mbwayPhoneController.text.replaceAll(RegExp(r'\D'), '');
      if (digits.length != 9 ||
          !(digits.startsWith('9') || digits.startsWith('2'))) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(
                'Introduz um número de telemóvel português válido (9 dígitos).'.tr),
            backgroundColor: context.tema.erroVivo,
          ),
        );
        return;
      }
    }

    if (kIsWeb && _selectedMethod == PaymentMethod.card) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
              'Pagamentos por cartão disponíveis apenas em dispositivos móveis.'.tr),
        ),
      );
      return;
    }

    // Fatura com NIF ligada com um NIF que não vale: avisa-se ANTES de cobrar
    // (o cliente corrige ou desliga). Nada disto toca no pedido em si.
    if (_faturaNif.nifPorCorrigir) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
              'O NIF não é válido. Confere os 9 dígitos ou desliga a fatura com NIF.'
                  .tr),
          backgroundColor: context.tema.erroVivo,
        ),
      );
      return;
    }
    // nota-90 B14: "É um presente" ligado mas com um dado em falta — avisa-se
    // ANTES de cobrar (o cliente corrige ou desliga). Não toca no pedido.
    final erroPresente = PresenteService.instance.erroPendente;
    if (erroPresente != null) {
      messenger.showSnackBar(
        SnackBar(content: Text(erroPresente), backgroundColor: context.tema.erroVivo),
      );
      return;
    }
    // Guardado já: o que o cliente escrever daqui para a frente não muda isto.
    final DadosFatura? faturaPedida = _faturaNif.pedido;

    setState(() => _isProcessing = true);

    final paymentService = PaymentService();
    final orderStore = context.read<OrderStore>();
    final authStore = context.read<AuthStore>();
    // Ensure valid Supabase session before inserting order (re-signs as guest if expired).
    // F4 (2026-08-16): era o ÚNICO await do funil do cartão fora de try/catch —
    // se lançasse (refresh de sessão falhado), o handler morria em silêncio com
    // _isProcessing preso e a Edge nunca era chamada (zero draft, zero PI).
    try {
      await authStore.ensureSessionForOrder();
    } catch (e) {
      debugPrint('[bora-pay] ensureSessionForOrder falhou: $e');
      if (!mounted) return;
      setState(() => _isProcessing = false);
      messenger.showSnackBar(SnackBar(
          content: Text(
              'Erro de sessão. Verifica a ligação à internet e tenta de novo.'.tr),
          backgroundColor: Colors.red));
      return;
    }

    // Revisão 15/11 (achado 1): antes de criar outro pedido, por qualquer
    // meio, o MB WAY anterior deste carrinho não pode estar vivo — senão o
    // cliente podia pagar duas vezes (o pedido antigo continua na app MB WAY).
    if (!mounted) return;
    if (await _pedidoMbwayAnteriorTrava(aoPagar: true)) {
      if (mounted) setState(() => _isProcessing = false);
      return;
    }
    if (!mounted) return;

    // ── Card: PAYMENT-FIRST flow (BUG 1 / Fase 2, 2026-04-30) ────────────────
    // Order is NOT created until Stripe charge confirms via webhook.
    // No more orphan orders if user closes Stripe sheet / kills app.
    //
    // Steps:
    //   1. cartStore.startCardPaymentDraft → create-payment-intent (NEW mode)
    //      → payment_drafts row + Stripe PI (no order yet).
    //   2. Stripe.presentPaymentSheet(clientSecret) → user pays.
    //   3. Webhook payment_intent.succeeded → finalize-order-from-intent
    //      → create_order(payment_already_confirmed=true) → dispatch.
    //   4. Flutter polls payment_drafts for used_at → fetches order_id.
    if (_selectedMethod == PaymentMethod.card) {
      // Wallet-only path: no Stripe charge needed — fall back to legacy flow.
      // A taxa de pedido pequeno conta para saber se o saldo cobre TUDO —
      // senao um carrinho com taxa cairia no caminho legacy sem cobrar nada.
      final cartTotalAfterWallet =
          ((cartStore.quoteDoCarrinho?['customer_total'] as num?)
                  ?.toDouble() ??
                  (cartStore.pricingBreakdown.customerTotal +
                      cartStore.smallOrderFee)) -
              (cartStore.walletAppliedCents / 100.0) -
              // 14/10/2026: os tokens também descontam — se saldo + tokens
              // cobrem tudo, não há nada a cobrar no cartão.
              CartStore.tokenDiscountEurDe(tokensUsed);
      if (cartTotalAfterWallet <= 0) {
        debugPrint('[Checkout] wallet covers full order — using legacy path');
        // Use old finishOrder flow (cash-like) since no card charge needed.
        final bool ordered;
        final favorSaldo = cartStore.errandSession; // antes do finishOrder
        try {
          ordered = await cartStore.finishOrder(
            orderStore,
            paymentMethod: PaymentMethod.card,
            paymentStatus: PaymentStatus.paid, // RPC will mark paid (charge_total<=0)
            clientPhone: authStore.currentClient?.phone,
            customerName: authStore.currentClient?.name,
            notes: _orderNote,
            tokensUsed: tokensUsed,
          );
        } catch (e) {
          debugPrint('[bora-pay] wallet-only finishOrder error: $e');
          if (!mounted) return;
          setState(() => _isProcessing = false);
          messenger.showSnackBar(SnackBar(
              content: Text('Erro ao criar o pedido. Verifica a ligação e tenta de novo.'.tr),
              backgroundColor: Colors.red));
          return;
        }
        if (!mounted) return;
        if (!ordered) {
          setState(() => _isProcessing = false);
          messenger.showSnackBar(SnackBar(
              content: Text(_createOrderErrorMessage(orderStore))));
          return;
        }
        final saldoOrderId = orderStore.lastCreatedOrderId;
        _pedirFaturaNif(saldoOrderId, faturaPedida);
        if (saldoOrderId != null) {
          await _persistErrandHomeStop(favorSaldo, saldoOrderId);
        }
        await _consumeTokensAndNavigate(tokensUsed);
        return;
      }

      // Step 1: create draft + Stripe PI (no order yet).
      // 2026-05-14 — passa _selectedSavedPmId; Edge Fn v28 cria PI com
      // confirm:true off_session quando saved_pm_id presente.
      // 2026-06-04 — wrapped em try/catch: se Edge Fn create-payment-intent
      // lançar (timeout/rede/JWT), _isProcessing ficava preso → spinner infinito.
      final Map<String, dynamic>? draft;
      try {
        draft = await cartStore.startCardPaymentDraft(
          orderStore,
          notes: _orderNote,
          clientPhone: authStore.currentClient?.phone,
          customerName: authStore.currentClient?.name,
          savedPmId: _selectedSavedPmId,
          tokensUsed: tokensUsed,
        );
      } catch (e) {
        // F4 (2026-08-16): log SEMPRE (era só kDebugMode — invisível no build
        // release do telemóvel) + erro real truncado no ecrã p/ diagnóstico.
        debugPrint('[bora-pay] startCardPaymentDraft error: $e');
        if (!mounted) return;
        setState(() => _isProcessing = false);
        final detail = e.toString();
        messenger.showSnackBar(SnackBar(
            content: Text(
                'Erro ao iniciar pagamento. Verifica a ligação e tenta de novo.\n({0})'.trArgs([detail.length > 120 ? detail.substring(0, 120) : detail])),
            backgroundColor: Colors.red));
        return;
      }
      if (!mounted) return;
      if (draft == null) {
        setState(() => _isProcessing = false);
        messenger.showSnackBar(SnackBar(
            content: Text(_mensagemErroAgendamento(cartStore) ??
                // 27/11/2026: loja fechada (o travão da app diz porquê).
                ((orderStore.lastCreateOrderError ?? '').contains('STORE_CLOSED')
                    ? _mensagemLojaFechada(cartStore)
                    : orderStore.lastCreateOrderError == kCartaoRecusado
                        ? mensagemCartaoRecusado
                        : 'Não foi possível iniciar o pagamento. Tente novamente.'.tr))));
        return;
      }

      final clientSecret = draft['clientSecret'] as String;
      final draftId = draft['draftId'] as String;
      final requiresAction = (draft['requiresAction'] as bool?) ?? false;

      // Step 2: confirm payment.
      // - Cartao guardado: PI ja foi confirm:true off_session server-side. So
      //   abrimos sheet se requiresAction=true (3DS challenge).
      // - Cartao novo: fluxo PaymentSheet normal (recolhe nome via
      //   billingDetailsCollectionConfiguration).
      try {
        if (_selectedSavedPmId != null) {
          final ok = await paymentService.confirmSavedCardPayment(
            clientSecret: clientSecret,
            requiresAction: requiresAction,
            publishableKey: StripeContas.chaveDaResposta(draft), // duas contas
          );
          if (!ok) {
            if (!mounted) return;
            setState(() => _isProcessing = false);
            messenger.showSnackBar(SnackBar(
                content: Text(
                    'Pagamento com cartão guardado não foi concluído. Tenta de novo ou usa um cartão diferente.'.tr)));
            return;
          }
        } else {
          await paymentService.processPayment(
            clientSecret,
            vertical: 'pedido',
            referenciaId: draftId,
            publishableKey: StripeContas.chaveDaResposta(draft), // duas contas
          );
        }
      } on StripeException catch (e) {
        if (!mounted) return;
        setState(() => _isProcessing = false);
        debugPrint(
            '[Checkout] card cancelled/declined: ${e.error.localizedMessage}');
        // BUG 1 fix: NO order to clean up — webhook deletes draft on
        // payment_intent.canceled / payment_failed. App-side: just dismiss.
        if (e.error.code == FailureCode.Canceled) {
          messenger.showSnackBar(
            SnackBar(content: Text('Pagamento cancelado. Sem cobrança.'.tr)),
          );
        } else {
          messenger.showSnackBar(
            SnackBar(
              content: Text(
                  e.error.localizedMessage ?? 'Pagamento recusado. Tenta de novo.'),
              backgroundColor: Colors.red,
            ),
          );
        }
        return;
      } catch (e) {
        if (!mounted) return;
        setState(() => _isProcessing = false);
        // F4 (2026-08-16): tag estável p/ `adb logcat | grep bora-pay` + erro
        // real truncado no ecrã — o screenshot fecha o diagnóstico.
        debugPrint('[bora-pay] card payment error: $e');
        final detail = e.toString();
        messenger.showSnackBar(
          SnackBar(
            content: Text(
                'Pagamento por cartão indisponível. Tente MBWay ou dinheiro.\n({0})'.trArgs([detail.length > 120 ? detail.substring(0, 120) : detail])),
            duration: const Duration(seconds: 6),
          ),
        );
        return;
      }

      // Step 3: wait for webhook to create order via finalize-order-from-intent
      messenger.showSnackBar(
        SnackBar(
          content: Text('Pagamento confirmado. A criar pedido...'.tr),
          duration: const Duration(seconds: 4),
        ),
      );
      // Capture navigator BEFORE await to avoid use_build_context_synchronously.
      final navigator = Navigator.of(context);
      final marcaPaga = cartStore.marcaDoCarrinho;
      final orderId = await orderStore.waitForOrderFromDraft(draftId);
      if (!mounted) {
        // Saiu do ecrã durante a espera, mas já pagou: o carrinho e a hora
        // marcada não podem ficar para a compra seguinte.
        await cartStore.fecharPedidoDoCartao(orderId: orderId, marca: marcaPaga);
        return;
      }
      if (orderId == null) {
        setState(() => _isProcessing = false);
        messenger.showSnackBar(SnackBar(
          content: Text(
              'Pagamento confirmado mas a criação do pedido demorou. Verifica o histórico em alguns segundos.'.tr),
          duration: const Duration(seconds: 6),
        ));
        // Adendo C (26/10): a marca de morada trocada segue pelo rascunho.
        // Sem esperar: numa rede lenta o cliente não fica preso depois de pagar.
        unawaited(cartStore.registarMoradaTrocadaRascunho(draftId));
        // Clear cart anyway — order will appear via realtime when webhook completes.
        // A hora marcada vai junto: já seguiu no rascunho (31/12/2026).
        unawaited(cartStore.fecharPedidoDoCartao());
        navigator.popUntil((route) => route.isFirst);
        return;
      }

      // Step 4: success — clear cart + consume tokens + navigate
      // O pedido já tem id: o NIF segue em segundo plano (nunca atrasa nada).
      _pedirFaturaNif(orderId, faturaPedida);
      // 8.1 — persistir a foto do favor (errand via cartão) antes de limpar.
      final reqPhoto = cartStore.errandRequestPhotoUrl;
      if (reqPhoto != null) {
        try {
          await Supabase.instance.client.rpc(
            'client_set_errand_request_photo',
            params: {'p_order_id': orderId, 'p_url': reqPhoto},
          );
        } catch (e) {
          debugPrint('[Checkout] set errand photo failed (non-fatal): $e');
        }
      }
      // Parte 3 (rodada 2) — persistir a paragem em casa (morada+coords+cash+volta)
      // ANTES de clearCart (que apaga a errandSession).
      await _persistErrandHomeStop(cartStore.errandSession, orderId);
      // Festas (2026-08-25) — a ordem do cartão nasce no webhook sem a data;
      // gravá-la agora pela RPC dedicada (valida dono/categoria/dia seguinte).
      // Se falhar, a data já segue nas observações do pedido.
      final quandoFesta = cartStore.festasQuando;
      if (cartStore.vendorIsFestas && quandoFesta != null) {
        try {
          await Supabase.instance.client.rpc(
            'festas_set_schedule',
            params: {
              'p_order_id': orderId,
              // A hora escolhida é a do relógio da loja (Lisboa).
              'p_scheduled_for': instanteDeLisboa(quandoFesta).toIso8601String(),
            },
          );
        } catch (e) {
          debugPrint('[Checkout] festas_set_schedule falhou (non-fatal): $e');
        }
      }
      // 26/10 (item 5): morada trocada no último ecrã → o painel vê.
      await cartStore.registarMoradaTrocada(orderId);
      // Agendar pedidos (C5, 29/10/2026): grava a hora escolhida (só com o
      // interruptor ligado e uma escolha para esta loja; não-fatal).
      await cartStore.fecharPedidoDoCartao(orderId: orderId);
      await _consumeTokensAndNavigate(tokensUsed);
      return;
    }

    // ── MBWay / Cash: payment first, then order ───────────────────────────────
    bool success = true;
    String? paymentIntentId;
    PaymentStatus paymentStatus = PaymentStatus.pending;

    switch (_selectedMethod) {
      case PaymentMethod.card:
        break; // handled above
      case PaymentMethod.mbway:
        // v21 (2026-05-15) — server-side confirmation flow:
        //   1. cartStore.finishOrder → pedido criado em DB (payment_status=pending)
        //   2. paymentService.initiateMbwayPayment → Edge Fn create-mbway-payment-intent
        //      confirma o PaymentIntent server-side com billing_details.phone.
        //      Stripe envia push à app MBWay IMEDIATAMENTE e devolve paymentIntentId.
        //   3. _showMBWayWaitingDialog → ecrã com countdown 120s + poll a cada 3s
        //      a orders.payment_status até detectar 'paid' (webhook resolveu).
        //   4. Se utilizador cancela ou expira → _bailOutAndCancel (reason=payment_failed
        //      → client-cancel-order v20 isenta de taxa de cancelamento).
        final favorMbway = cartStore.errandSession; // antes do finishOrder
        final mbwayOrdered = await cartStore.finishOrder(
          orderStore,
          paymentMethod: PaymentMethod.mbway,
          paymentStatus: PaymentStatus.pending,
          clientPhone: authStore.currentClient?.phone,
          customerName: authStore.currentClient?.name,
          notes: _orderNote,
          tokensUsed: tokensUsed,
          // fechar-app-15-11 (Bloco 5): o carrinho só se limpa depois de o
          // MB WAY ser confirmado. Se falhar, o cliente fica neste ecrã com
          // o carrinho inteiro e pode tentar outra vez ou escolher outro meio
          // (antes ficava sem carrinho e era mandado para o início).
          manterCarrinho: true,
        );
        if (!mounted) return;
        if (!mbwayOrdered) {
          setState(() => _isProcessing = false);
          messenger.showSnackBar(SnackBar(
            content: Text(_createOrderErrorMessage(orderStore)),
          ));
          return;
        }
        // FIX 4 (2026-05-15) — usa lastCreatedOrderId em vez de orders.first
        // (que pode ser reordenado por realtime entre createOrder e este acesso).
        final mbwayOrderId = orderStore.lastCreatedOrderId;
        if (mbwayOrderId == null) {
          setState(() => _isProcessing = false);
          messenger.showSnackBar(SnackBar(
            content: Text('Erro interno: pedido criado mas ID não disponível.'.tr),
          ));
          return;
        }
        _pedirFaturaNif(mbwayOrderId, faturaPedida);
        // Use the user-entered MBWay number (validated as 9 digits in pre-flight).
        // Edge Function handles E.164 conversion (prepends +351).
        final clientPhone =
            _mbwayPhoneController.text.replaceAll(RegExp(r'\D'), '');
        // 2026-10-03: o botão só volta a ficar activo DEPOIS de o servidor
        // responder. Antes era libertado aqui, com o pedido já criado e a
        // chamada ao MB Way ainda a decorrer — um segundo toque criava um
        // segundo pedido e um segundo pedido de pagamento.
        final piId = await paymentService.initiateMbwayPayment(
          orderId: mbwayOrderId,
          phone: clientPhone,
        );
        if (!mounted) return;
        // Revisão 15/11 (achado 5): o botão continua ocupado até o pedido
        // antigo estar cancelado — antes ficava ativo logo aqui e um toque
        // criava outro pedido com o primeiro ainda por cancelar.
        // manha-15-11 bloco C2: 409 "já foi tratado" = o pedido já não está à
        // espera e pode estar PAGO. Antes cancelava-se logo como falha; agora
        // espera-se pelo estado real (o mesmo diálogo do MB WAY) e só se
        // cancela se não entrar — e aí o servidor recusa se já estiver pago.
        var pagoTarde = false;
        _fimEsperaMbway = null;
        if (piId == null && paymentService.ultimoMbwayJaTratado) {
          pagoTarde = await _showMBWayWaitingDialog(mbwayOrderId, amount);
          if (!mounted) return;
          // achado-41: a janela viu o pedido já fechado no servidor — não se
          // manda cancelar outra vez; diz-se o que aconteceu.
          if (!pagoTarde && mbwayJaFechadoNoServidor(_fimEsperaMbway)) {
            setState(() => _isProcessing = false);
            await _mostrarFalhaMbway(_fraseFimMbway, amount, tokensUsed);
            return;
          }
        }
        if (piId == null && !pagoTarde) {
          // Diz PORQUE falhou (número sem MB WAY, sem rede, valor mínimo…)
          // e o que fazer; o pedido que ficou criado é cancelado sem custo.
          final frase = paymentService.ultimoErroMbway ?? mensagemErroMbway();
          pagoTarde =
              await _bailOutAndCancel(mbwayOrderId, ficarNoPagamento: true);
          if (!mounted) return;
          if (!pagoTarde) {
            setState(() => _isProcessing = false);
            await _mostrarFalhaMbway(frase, amount, tokensUsed);
            return;
          }
        }
        var mbwayPaid = pagoTarde ||
            await _showMBWayWaitingDialog(mbwayOrderId, amount);
        if (!mbwayPaid && mounted) {
          // achado-41: pedido que o servidor já cancelou ou devolveu não se
          // manda cancelar outra vez (respondia 409 → "falta de rede").
          if (mbwayJaFechadoNoServidor(_fimEsperaMbway)) {
            setState(() => _isProcessing = false);
            await _mostrarFalhaMbway(_fraseFimMbway, amount, tokensUsed);
            return;
          }
          // C3: o servidor recusa cancelar se o pagamento entrou entretanto;
          // aí o pedido segue como pago, com os tokens descontados.
          mbwayPaid =
              await _bailOutAndCancel(mbwayOrderId, ficarNoPagamento: true);
          if (!mbwayPaid) {
            if (!mounted) return;
            setState(() => _isProcessing = false);
            await _mostrarFalhaMbway(_fraseFimMbway, amount, tokensUsed);
            return;
          }
        }
        // Pago: o carrinho limpa-se JÁ, mesmo que o ecrã tenha saído
        // entretanto (revisão 15/11, achado 2). Antes só depois do `mounted`.
        if (mbwayPaid) cartStore.limparDepoisDoPedido();
        if (!mounted) return;
        await _persistErrandHomeStop(favorMbway, mbwayOrderId);
        await _consumeTokensAndNavigate(tokensUsed,
            mensagem:
                'Pagamento MB WAY confirmado. O teu pedido foi criado.'.tr);
        return;
      case PaymentMethod.cash:
        // 2026-06-04 — feedback visual imediato: cold-start RPC create_order +
        // dispatch leva 3-5s. Sem mensagem, utilizador só vê spinner vazio.
        messenger.showSnackBar(SnackBar(
          content: Text('A preparar o seu pedido…'.tr),
          duration: const Duration(seconds: 3),
        ));
        success = await paymentService.payWithCash(amount);
        break;
    }

    if (!mounted) return;

    if (!success) {
      setState(() => _isProcessing = false);
      messenger.showSnackBar(
        SnackBar(content: Text('Pagamento não pôde ser concluído.'.tr)),
      );
      return;
    }

    // Pagamento local confirmado (MBWay/Cash) — marcar como paid antes de criar order.
    paymentStatus = PaymentStatus.paid;

    final favorDinheiro = cartStore.errandSession; // antes do finishOrder
    final ordered = await cartStore.finishOrder(
      orderStore,
      paymentMethod: _selectedMethod,
      paymentStatus: paymentStatus,
      paymentIntentId: paymentIntentId,
      clientPhone: authStore.currentClient?.phone,
      customerName: authStore.currentClient?.name,
      notes: _orderNote,
      tokensUsed: tokensUsed,
    );

    if (!mounted) return;

    setState(() => _isProcessing = false);

    if (!ordered) {
      messenger.showSnackBar(
        SnackBar(content: Text(_createOrderErrorMessage(orderStore))),
      );
      return;
    }

    final cashOrderId = orderStore.lastCreatedOrderId;
    _pedirFaturaNif(cashOrderId, faturaPedida);
    if (cashOrderId != null) {
      await _persistErrandHomeStop(favorDinheiro, cashOrderId);
    }
    await _consumeTokensAndNavigate(tokensUsed);
  }

  /// Fatura com NIF (28/10/2026): depois de o pedido ter id real, regista o
  /// NIF em segundo plano (3 tentativas). Não espera, não bloqueia e não
  /// lança — se falhar, o acompanhamento mostra "tentar de novo".
  void _pedirFaturaNif(String? orderId, DadosFatura? fatura) {
    // C7 (29/10/2026): o mesmo gancho (corre nos 4 caminhos de pagamento, só
    // depois de o pedido ter id real) leva a escolha "se faltar um produto".
    // Sem escolha, ou com o interruptor desligado, não faz nada.
    SubstituicaoService.instance.gravarPendenteEmSegundoPlano(orderId);
    // nota-90 B14: o mesmo gancho leva os dados do presente (se o cliente
    // marcou "É um presente"). Falhar aqui nunca perde o pedido.
    PresenteService.instance.gravarPendenteEmSegundoPlano(orderId);
    if (orderId == null || fatura == null) return;
    FaturaNifService.instance
        .pedirEmSegundoPlano(orderId, nif: fatura.nif, nome: fatura.nome);
  }

  /// Consumes loyalty tokens (non-fatal) and navigates back on success.
  /// [mensagem] troca o aviso final (MB WAY já pago — revisão 15/11, nota 17).
  Future<void> _consumeTokensAndNavigate(int tokensUsed,
      {String? mensagem}) async {
    if (tokensUsed > 0) {
      final userId = Supabase.instance.client.auth.currentUser?.id;
      if (userId != null) {
        try {
          final consumed = await Supabase.instance.client.rpc(
                'consume_tokens',
                params: {
                  'p_user_id': userId,
                  'p_amount': tokensUsed,
                },
              ) as bool? ??
              false;
          debugPrint('[Checkout] consume_tokens($tokensUsed) → $consumed');
        } catch (e) {
          // Consumption failure is non-fatal — order already created.
          debugPrint('[Checkout] consume_tokens error (non-fatal): $e');
        }
      }
    }

    if (!mounted) return;
    setState(() => _isProcessing = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
          content: Text(mensagem ??
              'Pedido criado. A aguardar confirmação de pagamento.'.tr)),
    );
    Navigator.pop(context, true);
  }

  /// achado-41 (05/12/2026): como acabou a última espera do MB WAY. Sem isto, um
  /// pedido que o servidor já tinha cancelado (ou pago tarde e devolvido) era
  /// mandado cancelar outra vez, o servidor respondia 409 e o cliente lia
  /// "não conseguimos cancelar por falta de rede".
  MbwayFimEspera? _fimEsperaMbway;

  /// A frase da falha, pelo motivo que a janela deu; sem motivo certo, a geral.
  String get _fraseFimMbway {
    final motivo = mbwayMotivoDoFim(_fimEsperaMbway);
    return motivo == null ? mbwayNaoConfirmado : '$motivo $mbwayCarrinhoContinua';
  }

  Future<bool> _showMBWayWaitingDialog(String orderId, double amount) async {
    _fimEsperaMbway = null;
    return await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (_) => MbwayEsperaPedidoDialog(
            orderId: orderId,
            amount: amount,
            onFim: (fim) => _fimEsperaMbway = fim,
          ),
        ) ??
        false;
  }
}

class _PaymentOption {
  const _PaymentOption({
    required this.method,
    required this.title,
    required this.subtitle,
    required this.icon,
  });

  final PaymentMethod method;
  final String title;
  final String subtitle;
  final IconData icon;
}

class _PaymentOptionTile extends StatelessWidget {
  const _PaymentOptionTile({
    required this.option,
    required this.groupValue,
    required this.onChanged,
    this.disabled = false,
    this.onDisabledTap,
  });

  final _PaymentOption option;
  final PaymentMethod groupValue;
  final ValueChanged<PaymentMethod?> onChanged;
  final bool disabled;

  /// Toque no botão apagado: mostra a razão (ex.: limite do dinheiro).
  final VoidCallback? onDisabledTap;

  @override
  Widget build(BuildContext context) {
    final isSelected = option.method == groupValue;
    final verde = Theme.of(context).colorScheme.primary;
    final raio = BorderRadius.circular(context.tema.raioMd);
    // 11/11/2026: botão compacto (ícone + nome), três lado a lado no topo do
    // ecrã. Antes era um cartão alto por método, abaixo do resumo — o cliente
    // tinha de descer para escolher. A frase de cada método vai por baixo.
    final card = Opacity(
      opacity: disabled ? 0.4 : 1.0,
      child: Semantics(
        button: true,
        selected: isSelected,
        enabled: !disabled,
        label: option.title,
        excludeSemantics: true,
        child: Material(
          color: isSelected ? verde.withValues(alpha: 0.08) : context.tema.superficie,
          borderRadius: raio,
          child: InkWell(
            key: Key('metodo_${option.method.name}'),
            borderRadius: raio,
            onTap: disabled ? onDisabledTap : () => onChanged(option.method),
            child: Container(
              constraints: const BoxConstraints(minHeight: 60),
              padding: const EdgeInsets.symmetric(
                  horizontal: Spacing.xs, vertical: Spacing.sm),
              decoration: BoxDecoration(
                borderRadius: raio,
                border: Border.all(
                  color: isSelected ? verde : context.tema.divisor,
                  width: isSelected ? 2 : 1.2,
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    option.icon,
                    size: 22,
                    color: isSelected ? verde : context.tema.textoSecundario,
                  ),
                  const SizedBox(height: Spacing.xs),
                  Text(
                    option.title,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight:
                          isSelected ? FontWeight.w700 : FontWeight.w600,
                      color: context.tema.texto,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    return card;
  }
}

/// Aviso do limite do dinheiro (16/11/2026): caixa amarela por baixo dos
/// botões, com o limite real e o total do pedido. O amarelo é o `warning` do
/// design (o laranja fica para o botão principal — regra de 1 laranja/ecrã).
class _AvisoLimiteDinheiro extends StatelessWidget {
  const _AvisoLimiteDinheiro({required this.texto, this.extra});

  final String texto;

  /// Linha e botão a mais (pagamento dividido, quando estiver ligado).
  final Widget? extra;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('aviso_limite_dinheiro'),
      margin: const EdgeInsets.only(top: Spacing.sm),
      padding: const EdgeInsets.all(Spacing.sm),
      decoration: BoxDecoration(
        color: context.tema.aviso.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(context.tema.raioMd),
        border: Border.all(color: context.tema.aviso, width: 1.2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.info_outline,
                  size: 20, color: context.tema.texto),
              const SizedBox(width: Spacing.xs),
              Expanded(
                child: Text(
                  texto,
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.3,
                    fontWeight: FontWeight.w600,
                    color: context.tema.texto,
                  ),
                ),
              ),
            ],
          ),
          if (extra != null) extra!,
        ],
      ),
    );
  }
}

class _SummaryRow extends StatelessWidget {
  const _SummaryRow({
    required this.label,
    required this.value,
    this.isStrong = false,
    this.isDiscount = false,
    this.subtitle,
    this.riscado,
  });

  final String label;
  final double value;
  final bool isStrong;
  final bool isDiscount;
  final String? subtitle;

  /// Preço antigo a mostrar riscado ao lado (ver [ValorComRisco]).
  final double? riscado;

  @override
  Widget build(BuildContext context) {
    final color = isDiscount ? context.tema.sucesso : null;
    final textStyle = Theme.of(context).textTheme.bodyMedium?.copyWith(
          fontWeight: isStrong ? FontWeight.bold : FontWeight.normal,
          color: color,
        );

    // value is already negative for discounts — show it with explicit sign.
    final valueText = isDiscount
        ? '-${eur(value.abs())}'
        : eur(value);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: textStyle),
                if (subtitle != null)
                  Text(
                    subtitle!,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: context.tema.textoSecundario,
                        ),
                  ),
              ],
            ),
          ),
          if (riscado != null && !isDiscount)
            ValorComRisco(valor: value, riscado: riscado, style: textStyle)
          else
            Text(valueText, style: textStyle),
        ],
      ),
    );
  }
}

/// FAVORES (§55.4) — explica garantia (cartão ×1,2) ou dinheiro a levar.
class _ErrandPaymentHint extends StatelessWidget {
  const _ErrandPaymentHint({required this.method, required this.estimate});
  final PaymentMethod method;
  final double estimate;

  @override
  Widget build(BuildContext context) {
    final isCash = method == PaymentMethod.cash;
    final guarantee = estimate * 1.2;
    final text = isCash
        ? 'Leva ~{0} € em dinheiro para a compra. O estafeta confirma o valor exato no talão.'.trArgs([estimate.toStringAsFixed(2).replaceAll('.', ',')])
        : 'Para a compra, o cartão pode segurar ~{0} € como garantia (estimativa ×1,2). Pagas só o valor do talão — o resto é libertado.'.trArgs([guarantee.toStringAsFixed(2).replaceAll('.', ',')]);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: context.tema.marcaLavada,
        borderRadius: BorderRadius.circular(context.tema.raioMd),
        border: Border.all(color: context.tema.divisor),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(isCash ? Icons.payments_outlined : Icons.credit_card,
              size: 18, color: context.tema.marcaTexto),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: const TextStyle(fontSize: 12.5))),
        ],
      ),
    );
  }
}

// A janela de espera do MB WAY do pedido passou para
// lib/widgets/mbway_espera_pedido_dialog.dart (noite-farmacia-17-11, 3.1):
// 4 minutos em vez de 2 e o botão voltar já não a fecha sem perguntar.

/// "Entregar em: <morada> · Trocar" (melhorias-paridade 26/10, item 5).
/// A Glovo e a Uber mostram a morada no último ecrã; o Bora não mostrava.
class _EntregarEm extends StatelessWidget {
  const _EntregarEm({
    required this.morada,
    required this.onTrocar,
    this.complemento,
  });

  final String morada;
  final VoidCallback onTrocar;

  /// Andar, porta ou código da morada guardada (a cinzento, por baixo).
  final String? complemento;

  @override
  Widget build(BuildContext context) {
    final semMorada = morada.trim().isEmpty;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: context.tema.superficie,
        borderRadius: BorderRadius.circular(context.tema.raioLg),
        boxShadow: context.tema.sombraCartao,
      ),
      child: ListTile(
        leading: Icon(Icons.location_on, color: context.tema.marcaTexto),
        title: Text(
          'Entregar em'.tr,
          style: TextStyle(fontSize: 12, color: context.tema.textoSecundario),
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              semMorada ? 'Escolhe a morada de entrega'.tr : morada,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: context.tema.texto,
              ),
            ),
            if ((complemento ?? '').trim().isNotEmpty && !semMorada)
              Text(
                complemento!.trim(),
                key: const Key('entregar_em_complemento'),
                style: TextStyle(
                    fontSize: 14, color: context.tema.textoSecundario),
              ),
          ],
        ),
        trailing: TextButton(onPressed: onTrocar, child: Text('Trocar'.tr)),
        onTap: onTrocar,
      ),
    );
  }
}
