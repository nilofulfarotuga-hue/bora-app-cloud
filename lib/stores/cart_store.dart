import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/cart_item.dart';
import '../models/order_model.dart';
import '../models/partner_product.dart' show kCentimosPorEmbalagemVolta;
import '../models/restaurant_model.dart' show kFestasPrateleiraEncomenda;
import '../config/business_rules.dart' show BRTokens;
import '../services/agendar_pedido.dart' show kLojaFavor;
import '../services/agendar_pedido_service.dart';
import '../services/assistant_service.dart';
import '../services/checkin_premios_service.dart';
import '../services/entrega_semanal.dart';
import '../services/maps_service.dart';
import '../services/opcoes_obrigatorias.dart';
import '../services/prato_do_dia.dart';
import '../services/pricing_service.dart';
import '../services/remote_fees_service.dart';
import '../services/small_order_fee.dart';
import '../utils/hora_lisboa.dart';
import 'order_store.dart';

/// O que se sabe do último pedido MB WAY que deixou o carrinho à espera
/// (revisão 15/11, achado 1). Ver [CartStore.verificarMbwayPendente].
enum PedidoMbwayAnterior {
  /// Não há pedido MB WAY à espera neste carrinho.
  nenhum,

  /// Não deu para ler o pedido no servidor (sem rede, sessão…).
  semResposta,

  /// Cancelado ou recusado e por pagar (ou já não existe): pode criar-se outro.
  morto,

  /// Ainda não está cancelado (à espera do pagamento ou reativado).
  ativo,

  /// O pagamento entrou.
  pago,
}

/// Decide pelo `status` e `payment_status` lidos de `orders` (null = a linha
/// não existe). Pago manda sempre: o webhook reativa um pedido cancelado se o
/// dinheiro entrar depois.
PedidoMbwayAnterior estadoDoPedidoMbway(Map<String, dynamic>? linha) {
  if (linha == null) return PedidoMbwayAnterior.morto;
  final pagamento = PaymentStatus.values.firstWhere(
    (e) => e.name == linha['payment_status'],
    orElse: () => PaymentStatus.pending,
  );
  if (pagamento == PaymentStatus.paid) return PedidoMbwayAnterior.pago;
  final estado = OrderStatus.values.firstWhere(
    (e) => e.name == linha['status'],
    orElse: () => OrderStatus.created,
  );
  if (estado == OrderStatus.cancelled || estado == OrderStatus.rejected) {
    return PedidoMbwayAnterior.morto;
  }
  return PedidoMbwayAnterior.ativo;
}

class CartStore extends ChangeNotifier {
  static const _kPrefsKey = 'bora_cart_v1';

  final List<CartItem> _items = [];

  /// Revisão 15/11 (achados 1 e 2): o pedido MB WAY criado com
  /// `manterCarrinho` cujo pagamento ainda não se viu confirmado. Guardado com
  /// o carrinho: se a app morrer enquanto o cliente aprova no banco, ao voltar
  /// lê-se o pedido e o carrinho limpa-se se o pagamento entrou. Some com o
  /// carrinho ([clearCart]).
  String? _mbwayPendenteId;
  String? get mbwayPendenteId => _mbwayPendenteId;

  /// Gancho de teste: devolve a linha `status, payment_status` do pedido.
  @visibleForTesting
  Future<Map<String, dynamic>?> Function(String orderId)? lerPedidoParaTeste;

  OrderServiceType _serviceType = OrderServiceType.restaurant;
  bool _isPartnerStore = true;
  String? _vendorName;

  /// A loja da sessão actual está em "Em breve" (`coming_soon = true`).
  ///
  /// Desde 2026-08-05 o cliente pode percorrer TUDO — abrir a loja, escolher
  /// produtos e opções, encher o carrinho e seguir para o checkout. A travagem
  /// acontece só no ecrã de pagamento (ver `vendorBlocksAddToCart`).
  /// Defesa em profundidade: o servidor rejeita na mesma com
  /// `STORE_COMING_SOON` e o trigger `trg_payment_draft_coming_soon` garante
  /// que ninguém é cobrado.
  bool _vendorComingSoon = false;

  /// Texto do banner "Em breve" da loja da sessão (já com fallback aplicado
  /// pelo chamador — ver `RestaurantModel.comingSoonLabel`).
  String _vendorComingSoonText = 'Em breve';

  /// Loja da sessão pertence à categoria Festas (2026-08-25). Liga o passo do
  /// calendário no checkout (quando o carrinho tem item de encomenda) e a
  /// isenção do saco (regra do Danilo: festas não cobra saco).
  bool _vendorIsFestas = false;

  /// Id da loja da sessao actual. So serve para ir buscar o override da
  /// TAXA DE PEDIDO PEQUENO (uma loja pode ter minimo/taxa proprios).
  String? _vendorRestaurantId;

  /// Loja da sessao fora de horario. A verdade vem de `is_partner_open` no
  /// servidor (que ja conhece feriados e override do admin); aqui e so o
  /// espelho para o cliente, gravado quando a loja e aberta.
  bool _vendorFechada = false;
  String _vendorAvisoFechada = '';

  /// 27/11/2026: a loja não serve pedidos PARA AGORA (fora de horas ou em
  /// pausa). Igual a [_vendorFechada] em todas as lojas menos nas Festas, que
  /// fora de horas deixam encher o carrinho (encomenda) mas os itens "Na
  /// hora" marcam-se para quando a loja abrir.
  bool _vendorForaDeHoras = false;

  /// 27/11/2026: a prateleira (`products.category`) de um produto do carrinho.
  /// Ligado no arranque à [RestaurantStore.productCategoryById]; serve para
  /// saber se o carrinho de Festas leva encomenda de festa.
  String? Function(String productId)? categoriaDoProduto;

  /// Data/hora escolhida para a encomenda de festa (mínimo: dia seguinte).
  /// NULL = pedido imediato ("Na hora"). Enviada ao servidor no checkout.
  DateTime? _festasQuando;
  String? _pickupStreet;
  String? _pickupCity;
  String? _pickupPostalCode;
  String _dropoffStreet = "";
  String _dropoffCity = "";
  String _dropoffPostalCode = "";
  double _distanceKm = PricingService.defaultDistanceKm;
  LatLng? _pickupLocation;
  LatLng? _deliveryLocation;
  bool _apartmentDelivery = false;
  bool _requiresCar = false;

  /// Wallet (saldo livre Bora) cents the user toggled to apply at checkout.
  /// Transient — never persisted. Cleared after [finishOrder] succeeds. Read by
  /// PaymentMethodScreen so Stripe is pre-auth at remaining (= total - wallet),
  /// and by [finishOrder] so OrderStore.createOrder triggers wallet_debit_for_order.
  int _walletAppliedCents = 0;
  int get walletAppliedCents => _walletAppliedCents;
  void setWalletApplied(int cents) {
    final clamped = cents < 0 ? 0 : cents;
    if (clamped == _walletAppliedCents) return;
    _walletAppliedCents = clamped;
    notifyListeners();
  }

  /// "Deixar à porta" (05/10/2026): o cliente pede ao estafeta que deixe o
  /// pedido à porta em vez de o entregar em mão. Vai para
  /// `orders.deixar_a_porta` e o estafeta fecha a entrega com uma foto.
  /// Transiente — morre com o carrinho e ao mudar de loja.
  bool _deixarAPorta = false;
  bool get deixarAPorta => _deixarAPorta;
  void setDeixarAPorta(bool value) {
    if (_deixarAPorta == value) return;
    _deixarAPorta = value;
    notifyListeners();
  }

  /// O que segue MESMO no pedido. Só em compras de loja com entrega e com o
  /// pedido já pago: em dinheiro alguém tem de receber a nota, e o servidor
  /// (`create_order`) grava o que lhe mandarem sem olhar ao método.
  @visibleForTesting
  bool deixarAPortaNoPedido(PaymentMethod metodo) =>
      _deixarAPorta &&
      metodo != PaymentMethod.cash &&
      (_serviceType == OrderServiceType.restaurant ||
          _serviceType == OrderServiceType.storeShopping);

  CartStore() {
    _loadCart();
    // Agendar pedidos (C5, 29/10/2026): se a configuração ou a escolha mudar, o
    // carrinho refaz-se (botões, aviso de "escolhe uma hora").
    AgendarPedidoEstado.instance.addListener(_aoMudarAgendamento);
    // Entrega semanal (13/12/2026): opções/escolha mudaram → o quote e o botão refazem-se.
    EntregaSemanalEstado.instance.addListener(_aoMudarSemanal);
  }

  void _aoMudarSemanal() {
    if (_libertado) return;
    notifyListeners();
  }

  void _aoMudarAgendamento() {
    if (_libertado) return;
    // A configuração chegou (ou mudou) e ainda não se sabe se esta loja tem
    // janelas: pergunta-se agora (30/10/2026).
    final e = AgendarPedidoEstado.instance;
    final id = _vendorRestaurantId;
    if (e.ligado && _lojaPodeAgendar && id != null && e.lojaTemJanelas(id) == null) {
      unawaited(e.verificarLoja(id));
    }
    notifyListeners();
  }

  /// 27/11/2026 (regra 6): o convidado entrou na conta a meio do pedido. A
  /// configuração e as janelas desta loja voltam a ser lidas (antes podiam ter
  /// falhado sem conta); o carrinho fica como estava.
  Future<void> relerAgendamento() async {
    final e = AgendarPedidoEstado.instance;
    await e.carregarConfig(forcar: true);
    final id = _vendorRestaurantId;
    if (_lojaPodeAgendar && id != null) {
      await e.verificarLoja(id, forcar: true);
    }
    if (!_libertado) notifyListeners();
  }

  /// Agendar pedidos (30/10/2026): pergunta ao servidor se a loja desta sessão
  /// tem janelas. Nunca trava nem lança; a resposta chega pelo
  /// [_aoMudarAgendamento].
  void _verificarAgendamento() {
    final e = AgendarPedidoEstado.instance;
    final id = _vendorRestaurantId;
    if (_lojaPodeAgendar && id != null) {
      unawaited(e.verificarLoja(id));
    } else if (!e.ligado) {
      unawaited(e.carregarConfig());
    }
  }

  // ── Persistence ──────────────────────────────────────────────────────────

  Future<void> _saveCart() async {
    _agendarRetrato();
    try {
      final prefs = await SharedPreferences.getInstance();
      final data = jsonEncode({
        'items': _items.map((i) => i.toJson()).toList(),
        'serviceType': _serviceType.name,
        'isPartnerStore': _isPartnerStore,
        'vendorName': _vendorName,
        'vendorRestaurantId': _vendorRestaurantId,
        'vendorComingSoon': _vendorComingSoon,
        'vendorComingSoonText': _vendorComingSoonText,
        'vendorIsFestas': _vendorIsFestas,
        'festasQuando': _festasQuando?.toIso8601String(),
        'pickupStreet': _pickupStreet,
        'pickupCity': _pickupCity,
        'pickupPostalCode': _pickupPostalCode,
        'dropoffStreet': _dropoffStreet,
        'dropoffCity': _dropoffCity,
        'dropoffPostalCode': _dropoffPostalCode,
        'pickupLat': _pickupLocation?.latitude,
        'pickupLng': _pickupLocation?.longitude,
        'deliveryLat': _deliveryLocation?.latitude,
        'deliveryLng': _deliveryLocation?.longitude,
        'distanceKm': _distanceKm,
        'apartmentDelivery': _apartmentDelivery,
        'mbwayPendenteId': _mbwayPendenteId,
      });
      await prefs.setString(_kPrefsKey, data);
    } catch (e) {
      debugPrint('CartStore._saveCart error: $e');
    }
  }

  Future<void> _loadCart() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_kPrefsKey);
      if (raw == null) return;
      final map = jsonDecode(raw) as Map<String, dynamic>;
      final itemsJson = map['items'] as List<dynamic>? ?? [];
      _items.clear();
      for (final j in itemsJson) {
        _items.add(CartItem.fromJson(j as Map<String, dynamic>));
      }
      _serviceType = OrderServiceType.values.firstWhere(
        (e) => e.name == map['serviceType'],
        orElse: () => OrderServiceType.restaurant,
      );
      // 26/10 (adendo B): nunca assumir parceira. Até à confirmação da loja,
      // vale o que ficou guardado (ou "não parceira"); depois manda a loja.
      // Só muda o que o cliente VÊ — o servidor calcula sempre pela loja.
      _isPartnerStore = map['isPartnerStore'] as bool? ?? false;
      _vendorName = map['vendorName'] as String?;
      _vendorRestaurantId = map['vendorRestaurantId'] as String?;
      _vendorComingSoon = map['vendorComingSoon'] as bool? ?? false;
      _vendorComingSoonText =
          map['vendorComingSoonText'] as String? ?? 'Em breve';
      _vendorIsFestas = map['vendorIsFestas'] as bool? ?? false;
      _festasQuando = map['festasQuando'] != null
          ? DateTime.tryParse(map['festasQuando'] as String)
          : null;
      _pickupStreet = map['pickupStreet'] as String?;
      _pickupCity = map['pickupCity'] as String?;
      _pickupPostalCode = map['pickupPostalCode'] as String?;
      _dropoffStreet = map['dropoffStreet'] as String? ?? '';
      _dropoffCity = map['dropoffCity'] as String? ?? '';
      _dropoffPostalCode = map['dropoffPostalCode'] as String? ?? '';
      final pickupLat = map['pickupLat'] as double?;
      final pickupLng = map['pickupLng'] as double?;
      if (pickupLat != null && pickupLng != null) {
        _pickupLocation = LatLng(pickupLat, pickupLng);
      }
      final deliveryLat = map['deliveryLat'] as double?;
      final deliveryLng = map['deliveryLng'] as double?;
      if (deliveryLat != null && deliveryLng != null) {
        _deliveryLocation = LatLng(deliveryLat, deliveryLng);
      }
      _distanceKm = (map['distanceKm'] as num?)?.toDouble() ??
          PricingService.defaultDistanceKm;
      _apartmentDelivery = map['apartmentDelivery'] as bool? ?? false;
      _mbwayPendenteId = map['mbwayPendenteId'] as String?;
      notifyListeners();
      // Revisão 15/11 (achado 2): a app pode ter morrido enquanto o cliente
      // aprovava o MB WAY no banco. Se o pagamento entrou, o carrinho limpa-se.
      if (_mbwayPendenteId != null) unawaited(verificarMbwayPendente());
      if (_items.isNotEmpty) unawaited(confirmarParceiraDaLoja());
      // Carrinho reposto: a loja pode aceitar pedidos agendados.
      if (_items.isNotEmpty) _verificarAgendamento();
      // 28/10/2026: o mínimo da entrega grátis (e o override do pedido pequeno)
      // vêm da loja — num carrinho reposto ninguém passou por configureSession.
      final lojaId = _vendorRestaurantId;
      if (_items.isNotEmpty && lojaId != null) {
        unawaited(SmallOrderFeeService.carregarLoja(lojaId).then((_) {
          if (!_libertado) notifyListeners();
        }));
      }
    } catch (e) {
      debugPrint('CartStore._loadCart error: $e');
    }
  }

  /// Gancho de teste: devolve `restaurants.is_partner` da loja (por id, ou
  /// pelo nome nas versões antigas que não guardavam o id).
  @visibleForTesting
  Future<bool?> Function(String? id, String? nome)? lerParceiraParaTeste;

  /// 26/10 (adendo B): ao repor um carrinho guardado, pergunta à loja se é
  /// parceira. Antes repunha-se `isPartnerStore ?? true` e um carrinho antigo
  /// de loja NÃO parceira mostrava a taxa de 5% de parceiro (0,48 € num
  /// cesto de 9,65 €). Nunca lança.
  Future<void> confirmarParceiraDaLoja() async {
    final id = _vendorRestaurantId;
    final nome = _vendorName;
    if (id == null && nome == null) return;
    bool? parceira;
    try {
      final teste = lerParceiraParaTeste;
      if (teste != null) {
        parceira = await teste(id, nome);
      } else {
        final q = Supabase.instance.client.from('restaurants').select('id, is_partner');
        final List<dynamic> linhas = id != null
            ? await q.eq('id', id).limit(1)
            : await q.eq('name', nome!).limit(2);
        // Pelo nome só se houver UMA loja com esse nome (nunca adivinhar).
        if (linhas.length == 1) {
          final linha = linhas.first as Map;
          parceira = linha['is_partner'] == true;
          if (id == null && _vendorName == nome) {
            _vendorRestaurantId ??= linha['id'] as String?;
          }
        }
      }
    } catch (e) {
      debugPrint('CartStore.confirmarParceiraDaLoja: $e');
    }
    // Entretanto o cliente pode ter aberto OUTRA loja: a resposta só vale se
    // o carrinho ainda for da mesma (senão trocava a marca da loja nova).
    if (_vendorName != nome || (id != null && _vendorRestaurantId != id)) return;
    if (parceira == null || parceira == _isPartnerStore) return;
    _isPartnerStore = parceira;
    notifyListeners();
    unawaited(_saveCart());
  }

  // ── Getters ───────────────────────────────────────────────────────────────

  List<CartItem> get items => List.unmodifiable(_items);

  /// Missão maiores-18 (07/10/2026): há pelo menos um artigo +18 (tabaco ou
  /// álcool) no carrinho — o carrinho e o pagamento mostram o aviso de que o
  /// estafeta vai pedir documento. Só informação: a marca do pedido é do
  /// servidor.
  bool get hasAgeRestricted => _items.any((i) => i.ageRestricted);

  int get totalItems => _items.fold(0, (sum, item) => sum + item.quantity);

  double get subtotal =>
      _items.fold(0, (sum, item) => sum + item.price * item.quantity);

  double get total => subtotal;

  OrderServiceType get serviceType => _serviceType;

  bool get isPartnerStore => _isPartnerStore;

  bool get apartmentDelivery => _apartmentDelivery;

  double get distanceKm => _distanceKm;

  LatLng? get pickupLocation => _pickupLocation;

  LatLng? get deliveryLocation => _deliveryLocation;

  String? get vendorName => _vendorName;

  /// Id da loja da sessão actual (o carrinho do prémio do check-in usa-o).
  String? get vendorRestaurantId => _vendorRestaurantId;

  /// O carrinho já tem um artigo-prémio do check-in.
  bool get temArtigoPremio => _items.any((i) => ehArtigoPremio(i.productId));

  // ── Prémio do check-in tipo DESCONTO (04/11/2026) ──
  // O vale vai no orçamento (`quote_order_pricing`) e no `create_order` como
  // `checkin_vale_id`. Quem decide se desconta é o servidor: só na loja do
  // vale e com o subtotal no mínimo. Abaixo do mínimo devolve quanto falta.
  //
  // LIGADO a 11/11/2026 (R7): o `OrderStore.createOrder` (dinheiro, MB Way) e o
  // `startCardPaymentDraft` (cartão) já mandam o `checkin_vale_id`, por isso o
  // desconto que o carrinho mostra é o que o pedido leva. Se voltar a false, o
  // carrinho deixa de mostrar o vale e nenhum pedido o usa.
  static bool descontoCheckinNoPedido = true;

  String? _checkinValeId;
  int _checkinValeValorCents = 0;

  String? get checkinValeId => _checkinValeId;
  int get checkinValeValorCents => _checkinValeValorCents;

  /// Escolhe (ou larga, com `null`) o vale de desconto deste carrinho.
  void definirValeDesconto(String? valeId, {int valorCents = 0}) {
    final id = (valeId == null || valeId.isEmpty || !descontoCheckinNoPedido)
        ? null
        : valeId;
    if (id == _checkinValeId &&
        (id == null || valorCents == _checkinValeValorCents)) {
      return;
    }
    _checkinValeId = id;
    _checkinValeValorCents = id == null ? 0 : valorCents;
    notifyListeners();
  }

  /// Desconto que o servidor aplicou (EUR). 0 sem quote ou abaixo do mínimo.
  double get checkinDesconto {
    if (_checkinValeId == null) return 0;
    return (quoteDoCarrinho?['checkin_desconto'] as num?)?.toDouble() ?? 0;
  }

  /// Prémio do cartão de fidelidade da loja que o servidor vai descontar
  /// neste pedido (EUR). Vem do `quote_order_pricing`
  /// (`cartao_fidelidade_desconto_cents`); sem quote = 0.
  double get cartaoFidelidadeDesconto {
    final v = quoteDoCarrinho?['cartao_fidelidade_desconto_cents'];
    return v is num && v > 0 ? v / 100.0 : 0;
  }

  /// Quanto falta (cêntimos) para o vale descontar. 0 quando já desconta.
  int get checkinDescontoFaltaCents {
    if (_checkinValeId == null) return 0;
    final v = quoteDoCarrinho?['checkin_desconto_falta_cents'];
    return v is num && v > 0 ? v.toInt() : 0;
  }

  /// True quando a loja da sessão actual está em "Em breve" — a UI mostra o
  /// botão de adicionar/finalizar desactivado e [addItem] é ignorado.
  bool get vendorComingSoon => _vendorComingSoon;

  /// Loja da sessão é da categoria Festas (encomendas com aviso prévio).
  bool get vendorIsFestas => _vendorIsFestas;

  /// Data/hora da encomenda de festa (NULL = imediato).
  DateTime? get festasQuando => _festasQuando;

  void definirFestasQuando(DateTime? quando) {
    _festasQuando = quando;
    _saveCart();
    notifyListeners();
  }

  /// Se o estado "Em breve" deve travar o cliente ANTES do pagamento.
  ///
  /// Passou a `false` em 2026-08-05: a loja em "Em breve" deixa o cliente
  /// escolher produtos, opções e chegar ao checkout. O único sítio onde ele é
  /// travado é o ecrã de pagamento — ver `payment_method_screen.dart`.
  /// Os selos e o banner "Em breve" continuam a usar `vendorComingSoon`.
  bool get vendorBlocksAddToCart => false;

  /// Texto do banner "Em breve" da loja da sessão actual.
  String get vendorComingSoonText => _vendorComingSoonText;

  String? get pickupStreet => _pickupStreet;
  String? get pickupCity => _pickupCity;
  String? get pickupPostalCode => _pickupPostalCode;
  String get dropoffStreet => _dropoffStreet;
  String get dropoffCity => _dropoffCity;
  String get dropoffPostalCode => _dropoffPostalCode;

  // ── FIX: Expose whether the cart has a valid pickup location so that
  // UI screens can disable checkout when coordinates are missing.
  bool get hasValidPickupLocation => _pickupLocation != null;

  // ── TAXA DE PEDIDO PEQUENO (2026-08-27) ──────────────────────────────────
  // Fica FORA do OrderPricingBreakdown de proposito: `pricing_service.dart` e
  // zona protegida e nenhuma formula dele foi tocada. Os ecras somam esta
  // parcela ao total, e o servidor cobra-a pela sua propria conta (funcao
  // `small_order_fee_calc`, a mesma regra) — nao vai no payload do pedido.

  /// Definicoes em vigor para a loja desta sessao (override dela ou o global).
  /// A loja desta sessao esta fora de horario?
  ///
  /// Ao contrario do "Em breve", isto BLOQUEIA mesmo o adicionar ao carrinho:
  /// a loja ja trabalha connosco, so nao esta a servir agora. Navegar,
  /// espreitar o menu e ver precos continua tudo livre.
  ///
  /// Agendar pedidos (C5, 29/10/2026; mercados e não parceiras a 30/10): com
  /// o interruptor LIGADO e uma loja com janelas no servidor, a loja fechada
  /// deixa de travar o carrinho — o cliente agenda para quando abrir (ver
  /// [agendamentoObrigatorio]). Sem janelas, ou desligado, isto é exatamente
  /// o `_vendorFechada` de sempre.
  bool get lojaFechada => _vendorFechada && !agendamentoDisponivel;

  /// A loja está fechada AGORA (sem contar com o agendamento). Nas Festas
  /// (27/11/2026) conta também fora de horas, para os itens "Na hora".
  bool get lojaFechadaAgora => _vendorForaDeHoras;

  /// 27/11/2026: o carrinho de Festas leva um item da prateleira de encomenda
  /// (`Para festa (encomenda)`)? Então segue o fluxo da data de festa (mínimo
  /// dia seguinte) e nunca é travado pela loja fechada; carrinho misto = festa
  /// (regra de 25/08). Sem a ligação às prateleiras, vale a data de festa já
  /// escolhida.
  bool get carrinhoEncomendaFesta {
    if (!_vendorIsFestas) return false;
    final cat = categoriaDoProduto;
    if (cat == null) return _festasQuando != null;
    return _items.any((i) => cat(i.productId) == kFestasPrateleiraEncomenda);
  }

  /// 27/11/2026: a loja está fechada, não é encomenda de festa e não há como
  /// marcar a hora (interruptor desligado ou loja sem janelas). O "Finalizar"
  /// mostra o aviso da loja em vez de ir para o pagamento.
  bool get fechadaSemHora =>
      _vendorForaDeHoras && !carrinhoEncomendaFesta && !agendamentoDisponivel;

  /// O tipo de compra que PODE ter agendamento: entrega de restaurante ou de
  /// loja/mercado (parceira ou não), nunca "em breve", favores, envios nem
  /// recolha. Quem decide se há mesmo é o servidor (janelas). Festas desde
  /// 27/11/2026 (os itens "Na hora"; a encomenda de festa tem a data dela).
  bool get _lojaPodeAgendar =>
      _tipoComHora &&
      _serviceType != OrderServiceType.errand &&
      !_vendorComingSoon &&
      _vendorRestaurantId != null;

  /// Só a entrega de restaurante, de loja/mercado e o Favor levam a hora
  /// marcada.
  bool get _tipoComHora =>
      _serviceType == OrderServiceType.restaurant ||
      _serviceType == OrderServiceType.storeShopping ||
      _serviceType == OrderServiceType.errand;

  /// A quem pertence a hora escolhida: a loja do carrinho ou, num Favor (que
  /// não tem loja), [kLojaFavor].
  String? get _lojaDaHora => _serviceType == OrderServiceType.errand
      ? kLojaFavor
      : _vendorRestaurantId;

  /// A frase "Pedido AGENDADO para…" que segue na nota deste pedido; `null`
  /// sem hora escolhida para esta loja (ou para este Favor) e num pedido que
  /// não a leva (envio, recolha).
  String? get notaDaHoraMarcada => _tipoComHora
      ? AgendarPedidoEstado.instance.notaParaLoja(_lojaDaHora)
      : null;

  /// Esta loja recebe pedidos agendados? Só quando o servidor deu janelas
  /// para ela nos próximos dias (`scheduled_windows_for_store`) — a regra não
  /// sai do `isPartner` (30/10/2026).
  bool get lojaAgendavel =>
      _lojaPodeAgendar &&
      !entregaSemanal &&
      AgendarPedidoEstado.instance.lojaTemJanelas(_vendorRestaurantId) == true;

  /// ENTREGA SEMANAL (missão loja-semanal-terca-2026-12-13): a loja junta as
  /// encomendas e entrega à terça numa janela (ou na rápida). Quem diz é o
  /// servidor (`entrega_semanal_opcoes`). O agendamento normal não se mostra.
  /// A loja é semanal/diária (seja qual for o modo do carrinho). Adendo 2: aqui
  /// não aparece o "Ir buscar" genérico — o levantamento, quando existe, é uma
  /// opção do próprio seletor da loja.
  bool get lojaSemanal => EntregaSemanalEstado.instance.eSemanal(_vendorRestaurantId);

  bool get entregaSemanal =>
      (_serviceType == OrderServiceType.restaurant ||
          _serviceType == OrderServiceType.storeShopping) &&
      EntregaSemanalEstado.instance.eSemanal(_vendorRestaurantId);

  /// Falta escolher a terça + janela (ou a rápida): o "Finalizar" espera.
  bool get entregaSemanalEmFalta =>
      entregaSemanal &&
      EntregaSemanalEstado.instance.escolhaDe(_vendorRestaurantId) == null;

  /// Interruptor ligado E loja que aceita agendamento (e não é encomenda de
  /// festa, que marca o dia no ecrã dela).
  bool get agendamentoDisponivel =>
      lojaAgendavel &&
      AgendarPedidoEstado.instance.ligado &&
      !carrinhoEncomendaFesta;

  /// Loja fechada agora + agendamento ligado: o cliente TEM de escolher uma hora.
  bool get agendamentoObrigatorio => _vendorForaDeHoras && agendamentoDisponivel;

  /// Falta escolher a janela (o "Finalizar pedido" espera).
  bool get agendamentoEmFalta =>
      agendamentoObrigatorio &&
      !AgendarPedidoEstado.instance.escolhaPara(_vendorRestaurantId);

  /// Mensagem unica do bloqueio (PT-PT), com a hora a que abre.
  String get avisoLojaFechada => _vendorAvisoFechada;

  SmallOrderFeeConfig get smallOrderFeeConfig =>
      SmallOrderFeeService.para(_vendorRestaurantId);

  /// Taxa a cobrar por este carrinho, em euros. 0 quando nao se aplica.
  ///
  /// **O SERVIDOR MANDA.** Quando ha um quote fresco (`quote_order_pricing`,
  /// cache de 30 s), devolve-se o `small_order_fee` que ele calculou — e o
  /// mesmo numero que entra no `customer_total`, no `charge_total` e no
  /// `payment_buffer_total`, ou seja, e exactamente o que vai ser cobrado.
  ///
  /// O calculo local so entra quando ainda NAO ha quote: no carrinho, antes
  /// de haver morada de recolha e de entrega, a RPC nem pode ser chamada.
  /// Nesse caso e um espelho da mesma regra (`small_order_fee_calc`), com os
  /// valores lidos de `platform_settings` — nunca do codigo.
  double get smallOrderFee {
    final doServidor = (_quoteCache?['small_order_fee'] as num?)?.toDouble();
    if (doServidor != null) return doServidor;
    // Espelho do servidor (small_order_fee_calc, regra de 22/09): loja
    // PARCEIRA nao leva taxa de pedido pequeno — menos as farmácias (14/11).
    if (_parceiraSemPedidoPequeno) return 0;
    return smallOrderFeeConfig.taxaPara(_serviceType, subtotal);
  }

  /// Loja parceira que não leva taxa de pedido pequeno: todas menos as
  /// farmácias parceiras (14/11/2026, espelho do `small_order_fee_calc`).
  bool get _parceiraSemPedidoPequeno =>
      _isPartnerStore && !SmallOrderFeeService.ehFarmacia(_vendorRestaurantId);

  /// `true` quando o valor acima veio do servidor, `false` quando e a
  /// estimativa local. So serve para diagnostico/testes.
  bool get smallOrderFeeVeioDoServidor =>
      _quoteCache?['small_order_fee'] != null;

  /// Quanto falta gastar para deixar de pagar a taxa. 0 quando ja nao paga.
  double get faltaParaMinimo => _parceiraSemPedidoPequeno
      ? 0
      : smallOrderFeeConfig.faltaPara(_serviceType, subtotal);

  // ── ENTREGA GRÁTIS POR LOJA (23/10/2026, ordem do Danilo) ────────────────
  // McDonald's a partir de 20 €, Continente e Burger King a partir de 30 €
  // (`restaurants.free_delivery_min_cents`). O servidor manda
  // (`pricing_calculate_loja` no quote e no create_order); isto é só o que o
  // ecrã mostra antes do quote chegar e o aviso "faltam X €".
  //
  // 28/10/2026: passou a valer também para lojas PARCEIRAS (Boom! Burger, 30 €).
  // Na parceira só sai a taxa base da entrega (`delivery_base_fee_cents`); os
  // km a mais continuam a pagar-se. Na não parceira sai a entrega toda. O quote
  // só devolve `free_delivery_min_cents` para não parceiras, por isso na
  // parceira o mínimo vem da coluna da loja (`SmallOrderFeeService`).

  /// Só as compras de loja com entrega têm entrega grátis (o servidor aplica
  /// `pricing_calculate_loja` só a `restaurant` e `storeShopping`).
  bool get _temEntregaDeLoja =>
      _serviceType == OrderServiceType.storeShopping ||
      _serviceType == OrderServiceType.restaurant;

  /// Mínimo em euros para a entrega ser grátis nesta loja; `null` = sem oferta.
  double? get entregaGratisMin {
    if (!_temEntregaDeLoja) return null;
    final doServidor = (_quoteCache?['free_delivery_min_cents'] as num?);
    final cents = doServidor?.toInt() ??
        SmallOrderFeeService.entregaGratisMinCents(_vendorRestaurantId);
    if (cents == null || cents <= 0) return null;
    return cents / 100;
  }

  /// `true` quando o carrinho já chegou ao mínimo da entrega grátis.
  bool get entregaGratis {
    final min = entregaGratisMin;
    return min != null && (subtotal * 100).round() >= (min * 100).round();
  }

  /// Quanto falta para a entrega ficar grátis. 0 quando já é ou não há oferta.
  double get faltaParaEntregaGratis {
    final min = entregaGratisMin;
    if (min == null || entregaGratis || subtotal <= 0) return 0;
    return ((min * 100).round() - (subtotal * 100).round()) / 100;
  }

  /// O que a entrega grátis tira ao cálculo LOCAL (sem quote), em euros.
  ///
  /// Não parceira: a entrega toda (sem o apartamento, que tem linha própria).
  /// Parceira: só a taxa base, e nunca mais do que a entrega que havia — o
  /// mesmo `LEAST(entrega, taxa base)` do `pricing_calculate_loja`.
  double get _entregaPoupadaLocal {
    if (!entregaGratis) return 0;
    final local = pricingBreakdown;
    final semApartamento = local.deliveryFee - local.apartmentSurcharge;
    if (semApartamento <= 0) return 0;
    if (!_isPartnerStore) return semApartamento;
    final lida = SmallOrderFeeService.deliveryBaseFeeCents;
    final taxaBase = lida != null
        ? lida / 100
        // Ainda sem a leitura do servidor: a taxa base do PricingService
        // (a entrega até 4 km), que é o mesmo número.
        : PricingService.calculateBreakdown(
            serviceType: OrderServiceType.restaurant,
            subtotal: 0,
            distanceKm: 4,
            isPartnerStore: true,
          ).deliveryFee;
    return semApartamento < taxaBase ? semApartamento : taxaBase;
  }

  /// O preço normal da entrega, para mostrar riscado quando é grátis (ou
  /// quando só a taxa base é grátis, na parceira).
  double? get entregaRiscada {
    if (_entregaPoupadaLocal <= 0) return null;
    final local = pricingBreakdown;
    return local.deliveryFee - local.apartmentSurcharge;
  }

  OrderPricingBreakdown get pricingBreakdown {
    final base = PricingService.calculateBreakdown(
      serviceType: _serviceType,
      subtotal: subtotal,
      distanceKm: _distanceKm,
      isPartnerStore: _isPartnerStore,
      apartmentDelivery: _apartmentDelivery,
    );
    // Entrega semanal (13/12/2026): espelho do bloco final do
    // `pricing_calculate_loja` — preço de balcão, entrega fixa (terça ou
    // rápida), taxa de serviço fixa, sem saco. Só a conta antes do quote.
    if (entregaSemanal) {
      final e = EntregaSemanalEstado.instance;
      return OrderPricingBreakdown(
        distanceKm: base.distanceKm,
        subtotal: base.subtotal,
        deliveryFee: e.taxaEntregaDe(_vendorRestaurantId),
        serviceFee: e.opcoesDe(_vendorRestaurantId)?.taxaServico ?? 0,
        platformCommission: 0,
        driverEarnings: 0,
      );
    }
    // IR BUSCAR (takeaway) — 04/10/2026. O `PricingService` (zona protegida)
    // não tem ramo para takeaway e cai no de recurso: 2,50 € de entrega que o
    // servidor NUNCA cobra. Espelho do ramo takeaway do `create_order` /
    // `quote_order_pricing`: o cliente paga só os produtos — sem entrega, sem
    // taxa de serviço, sem saco, sem estafeta.
    if (_serviceType == OrderServiceType.takeaway) {
      return OrderPricingBreakdown(
        distanceKm: base.distanceKm,
        subtotal: base.subtotal,
        deliveryFee: 0,
        serviceFee: 0,
        platformCommission: 0,
        driverEarnings: 0,
      );
    }
    // Festas (2026-08-25, regra do Danilo): a loja de festas não cobra saco.
    // Ajuste aqui, fora do PricingService (ficheiro protegido); o servidor
    // aplica a mesma isenção (migration festas_money_patch). customerTotal é
    // derivado do bagFee, por isso a cópia corrige o total sozinha.
    final semSaco = _vendorIsFestas && base.bagFee > 0;

    // Taxa de serviço do NÃO-PARCEIRO (2026-09-08): 2,50 € → 0,99 €.
    // Mesmo motivo e mesmo caminho do saco das festas: o número novo vive em
    // `platform_settings`, e `pricing_service.dart` é zona protegida. Ver
    // `lib/services/remote_fees_service.dart`.
    final taxaNova = taxaServicoNaoParceiro;
    final mudaTaxa = taxaNova != null && taxaNova != base.serviceFee;

    // Farmácia parceira (14/11/2026, AUTORIZO do Danilo): espelho do ramo
    // farmácia do `pricing_calculate_loja` — taxa de serviço fixo + % numa
    // linha só, sem saco e sem markup oculto. Só a conta antes do quote.
    final farmacia = _isPartnerStore &&
        _temEntregaDeLoja &&
        SmallOrderFeeService.ehFarmacia(_vendorRestaurantId);
    final taxaFarmacia =
        farmacia
            ? SmallOrderFeeService.taxaServicoFarmacia(base.subtotal, restaurantId: _vendorRestaurantId)
            : null;
    if (farmacia) {
      return OrderPricingBreakdown(
        distanceKm: base.distanceKm,
        subtotal: base.subtotal,
        deliveryFee: base.deliveryFee,
        serviceFee: taxaFarmacia ?? base.serviceFee,
        // O pedido da farmácia não tem comissão: a parte da Bora é a taxa de
        // serviço; os 10 % (depois dos 3 meses) vão no fecho semanal.
        platformCommission: 0,
        driverEarnings: base.driverEarnings,
        apartmentSurcharge: base.apartmentSurcharge,
        apartmentDelivery: base.apartmentDelivery,
        bagFee: 0,
        partnerMarkupHidden: 0,
        isPartnerSelfDispatch: base.isPartnerSelfDispatch,
      );
    }

    // Embalagem da loja (23/11/2026, AUTORIZO do Danilo 10:44): espelho do
    // `pricing_calculate_loja` — no pedido de restaurante de uma loja com
    // embalagem, o saco de 0,30 € dá lugar ao valor da loja (por escalão).
    // Mesmo caminho do saco das festas: fora do PricingService (protegido).
    final embalagem = embalagemLocal;
    final mudaSaco = semSaco || embalagem != null;
    final sacoFinal = embalagem ?? (semSaco ? 0.0 : base.bagFee);

    if (!mudaSaco && !mudaTaxa) return base;

    final serviceFee = mudaTaxa ? taxaNova : base.serviceFee;
    return OrderPricingBreakdown(
      distanceKm: base.distanceKm,
      subtotal: base.subtotal,
      deliveryFee: base.deliveryFee,
      serviceFee: serviceFee,
      // No não-parceiro a comissão da plataforma É a taxa de serviço (+ o
      // bónus de apartamento). Move-se a diferença para a comissão ficar
      // coerente; o que vale de verdade é sempre o que o servidor devolve.
      platformCommission:
          base.platformCommission - base.serviceFee + serviceFee,
      // driverEarnings NÃO se toca: quem paga o estafeta é o servidor
      // (`create_order`), e este número aqui nunca é mostrado ao cliente.
      driverEarnings: base.driverEarnings,
      apartmentSurcharge: base.apartmentSurcharge,
      apartmentDelivery: base.apartmentDelivery,
      bagFee: sacoFinal,
      partnerMarkupHidden: base.partnerMarkupHidden,
      isPartnerSelfDispatch: base.isPartnerSelfDispatch,
    );
  }

  /// A embalagem da loja para a conta LOCAL (antes do quote), em euros.
  /// `null` = esta loja não cobra embalagem e fica o saco normal. Só no
  /// pedido de restaurante, como o servidor.
  double? get embalagemLocal => _serviceType == OrderServiceType.restaurant
      ? SmallOrderFeeService.embalagemEur(_vendorRestaurantId, subtotal)
      : null;

  // ── TAXA DE SERVIÇO DO NÃO-PARCEIRO (2026-09-08) ─────────────────────────

  /// Só as categorias que o `PricingService` trata como pedido de
  /// não-parceiro. Espelho exacto do `isNonPartnerOrder` de lá — mudar uma
  /// obriga a mudar a outra.
  bool get _ehPedidoNaoParceiro =>
      !_isPartnerStore &&
      (_serviceType == OrderServiceType.storeShopping ||
          _serviceType == OrderServiceType.restaurant);

  /// A taxa de serviço a MOSTRAR, em euros. `null` quando não se aplica
  /// (parceiro, favores, encomendas) e o valor do `PricingService` fica.
  ///
  /// **O SERVIDOR MANDA.** Com um quote fresco (`quote_order_pricing`, cache
  /// de 30 s) devolve-se o `service_fee` que ele calculou — é exactamente o
  /// que vai ser cobrado. Sem quote (no carrinho, antes de haver moradas, a
  /// RPC nem pode ser chamada) usa-se o valor lido de `platform_settings`.
  double? get taxaServicoNaoParceiro {
    if (!_ehPedidoNaoParceiro) return null;
    final doServidor = (_quoteCache?['service_fee'] as num?)?.toDouble();
    if (doServidor != null) return doServidor;
    return RemoteFeesService.taxaEurDaLoja(_vendorRestaurantId);
  }

  /// O valor antigo a mostrar riscado ao lado da taxa. `null` = sem risco.
  ///
  /// Some sozinho quando a chave do risco for 0/nula no servidor, e também
  /// quando a taxa em vigor já não for menor que ele (uma subida não se
  /// anuncia como descida).
  double? get taxaServicoRiscada {
    final atual = taxaServicoNaoParceiro;
    if (atual == null) return null;
    final risco = RemoteFeesService.riscadaEurDaLoja(_vendorRestaurantId);
    if (risco == null || risco <= atual) return null;
    return risco;
  }

  /// 26/10 (melhorias-paridade, item 3): a taxa de serviço que o carrinho
  /// mostra é um número REAL? Real = veio do quote do servidor, ou (no
  /// não-parceiro) foi lida do servidor. Sem isso o ecrã escreve "calculada no
  /// fim" — nunca um valor de recurso (o visitante via 5% num não-parceiro).
  bool get taxaServicoConfirmada {
    if (quoteDoCarrinho != null) return true;
    if (_ehPedidoNaoParceiro) return RemoteFeesService.carregadoDoServidor;
    // Parceiro: os 5% são a regra do contrato, não recurso.
    return _isPartnerStore &&
        (_serviceType == OrderServiceType.restaurant ||
            _serviceType == OrderServiceType.storeShopping);
  }

  /// `true` quando a taxa acima veio do quote do servidor, `false` quando é a
  /// leitura de `platform_settings`. Só serve para diagnóstico/testes.
  bool get taxaServicoVeioDoServidor =>
      _ehPedidoNaoParceiro && _quoteCache?['service_fee'] != null;

  // BUG F (sessão exec 2026-05-12) — server-authoritative pricing quote.
  // Flutter pricingBreakdown usa distância local que pode diferir do server
  // (server recalcula com rota real). Esta função chama RPC quote_order_pricing
  // server-side para obter total authoritative ANTES do checkout final.
  //
  // Cache 30s para evitar quota spam. Returns null em erro (fallback caller
  // usa pricingBreakdown local + disclaimer "Total estimado").
  //
  // CACHE PRESA AO CARRINHO (05/10/2026): o quote guardado só vale para a
  // entrada com que foi pedido ([_quoteCacheChave]). Antes durava 30 s fosse
  // qual fosse o carrinho — mudar um item e voltar a olhar mostrava a taxa e
  // o total do carrinho ANTERIOR. Quem o larga é o [notifyListeners]: todas
  // as mudanças do carrinho passam por lá.
  Map<String, dynamic>? _quoteCache;
  DateTime? _quoteCacheTime;
  String? _quoteCacheChave;

  /// Pedido a caminho e a entrada a que responde: dois ecrãs a pedir o mesmo
  /// quote ao mesmo tempo fazem UMA chamada.
  Future<Map<String, dynamic>?>? _quoteEmCurso;
  String? _quoteEmCursoChave;

  /// Só para testes: faz de servidor no lugar da RPC `quote_order_pricing`.
  @visibleForTesting
  Future<Object?> Function(Map<String, dynamic> entrada)? chamarQuoteParaTeste;

  /// A entrada do quote em texto — é a chave da cache. `null` sem moradas.
  ///
  /// O saldo aplicado fica de fora: não muda as parcelas nem o
  /// `customer_total` (só o que sobra para cobrar), e com ele na chave ligar
  /// "Usar saldo Bora" largava o quote e o total piscava para o cálculo local.
  String? _chaveDoQuote() {
    try {
      final entrada = entradaDoQuote();
      if (entrada == null) return null;
      return jsonEncode(entrada..remove('wallet_applied_cents'));
    } catch (e) {
      // Nunca rebentar dentro do notifyListeners: sem chave não há quote.
      debugPrint('[CartStore] chave do quote falhou: $e');
      return null;
    }
  }

  bool get _eCompraDeLoja =>
      _serviceType == OrderServiceType.restaurant ||
      _serviceType == OrderServiceType.storeShopping ||
      _serviceType == OrderServiceType.takeaway;

  @override
  void notifyListeners() {
    if (_quoteCache != null && _quoteCacheChave != _chaveDoQuote()) {
      _quoteCache = null;
      _quoteCacheTime = null;
      _quoteCacheChave = null;
    }
    super.notifyListeners();
  }

  Future<Map<String, dynamic>?> quoteOrderPricing({
    int walletAppliedCents = 0,
  }) {
    final chave = _chaveDoQuote();
    final cartInput = chave == null ? null : entradaDoQuote();
    if (chave == null || cartInput == null) return Future.value(null);
    // Carrinho de loja vazio: não há nada para orçamentar.
    if (_items.isEmpty && _eCompraDeLoja) return Future.value(null);

    // Cache hit (30s freshness) — só o quote DESTE carrinho.
    if (_quoteCache != null &&
        _quoteCacheChave == chave &&
        _quoteCacheTime != null &&
        DateTime.now().difference(_quoteCacheTime!).inSeconds < 30) {
      return Future.value(_quoteCache);
    }
    if (_quoteEmCurso != null && _quoteEmCursoChave == chave) {
      return _quoteEmCurso!;
    }
    final pedido = _pedirQuote(cartInput, chave);
    _quoteEmCurso = pedido;
    _quoteEmCursoChave = chave;
    return pedido;
  }

  Future<Map<String, dynamic>?> _pedirQuote(
    Map<String, dynamic> cartInput,
    String chave,
  ) async {
    // Dá tempo a quem chamou de registar este pedido como "a caminho" antes
    // de alguma coisa aqui poder falhar — senão o `finally` corria primeiro e
    // a marca ficava presa a esta entrada para sempre.
    await null;
    try {
      final deTeste = chamarQuoteParaTeste;
      final Object? result;
      if (deTeste != null) {
        result = await deTeste(cartInput);
      } else if (!_temSessao()) {
        result = null; // sem sessão o servidor recusa: nem se pergunta
      } else {
        result = await Supabase.instance.client
            .rpc('quote_order_pricing', params: {'p_input': cartInput});
      }
      if (result is Map) {
        final quote = Map<String, dynamic>.from(result);
        // O carrinho pode ter mudado enquanto o servidor respondia: a
        // resposta só fica guardada se ainda for a deste carrinho.
        if (_chaveDoQuote() == chave) {
          _quoteCache = quote;
          _quoteCacheTime = DateTime.now();
          _quoteCacheChave = chave;
          // Os ecrãs passam do provisório local ao total do servidor.
          notifyListeners();
        }
        return quote;
      }
    } catch (e) {
      debugPrint('[CartStore] quote_order_pricing failed: $e');
    } finally {
      if (_quoteEmCursoChave == chave) {
        _quoteEmCurso = null;
        _quoteEmCursoChave = null;
      }
    }
    return null;
  }

  /// O quote do servidor PARA ESTE carrinho, ou `null` enquanto não chega.
  ///
  /// Além de ser da mesma entrada (a cache já o garante), a resposta tem de
  /// bater com o que o cliente vê: o tipo de pedido, o subtotal (o servidor
  /// soma os mesmos preços que o carrinho, ao cêntimo) e o apartamento. Se
  /// não bater fica o provisório local — nunca o total de outra conta.
  Map<String, dynamic>? get quoteDoCarrinho {
    final q = _quoteCache;
    if (q == null) return null;
    final tipo = q['service_type'] as String?;
    if (tipo != null && tipo != _serviceType.name) return null;
    final sub = (q['subtotal'] as num?)?.toDouble();
    if (sub == null || (sub - subtotal).abs() > 0.011) return null;
    final apt = ((q['apartment_surcharge'] as num?)?.toDouble() ?? 0) > 0;
    if (apt != (_apartmentDelivery && !isTakeaway)) return null;
    return q;
  }

  /// UM SÓ TOTAL (05/10/2026): as parcelas e o total que o carrinho E o ecrã
  /// de pagamento mostram. São os do servidor assim que o quote chega
  /// (`customer_total` — a mesma conta do `create_order`, já com a taxa de
  /// pedido pequeno) e o cálculo local até lá.
  ///
  /// A gorjeta NÃO entra (nunca entra na cotação nem nos preços). Com o
  /// interruptor `tips_checkout_junto_pagamento` (30/10/2026) os ecrãs somam-na
  /// só à linha "Total a pagar", porque o servidor a junta ao pagamento.
  ResumoDoCarrinho get resumo {
    final local = pricingBreakdown;
    // Favores têm quote próprio (`errandSession.quote`), não este.
    final eFavor = _serviceType == OrderServiceType.errand;
    final q = eFavor ? null : quoteDoCarrinho;
    double valor(String k, double l) => (q?[k] as num?)?.toDouble() ?? l;
    final apartamento = valor('apartment_surcharge', local.apartmentSurcharge);
    // Entrega grátis (23/10/2026): sem quote ainda, o cálculo local tira a
    // entrega quando o carrinho chega ao mínimo da loja — igual ao servidor.
    // Na parceira só sai a taxa base: os km a mais ficam na linha da entrega.
    final gratisLocal = q == null && !eFavor && entregaGratis;
    final entregaLocalPoupada = gratisLocal ? _entregaPoupadaLocal : 0.0;
    final entrega = gratisLocal
        ? local.deliveryFee - local.apartmentSurcharge - entregaLocalPoupada
        : valor('delivery_fee', local.deliveryFee) - apartamento;
    final taxaPedidoPequeno = eFavor ? 0.0 : smallOrderFee;
    // Depósito Volta (09/11/2026): com quote, o do servidor (o
    // `customer_total` já o inclui — não se soma outra vez); sem quote, a
    // conta provisória pelas embalagens do carrinho, somada ao total local.
    final depositoUnidades = q != null
        ? (q['deposit_units'] as num?)?.toInt() ?? 0
        : (eFavor ? 0 : depositoUnidadesLocal);
    final depositoCents = q != null
        ? (q['deposit_cents'] as num?)?.toInt() ?? 0
        : depositoUnidades * kCentimosPorEmbalagemVolta;
    return ResumoDoCarrinho(
      subtotal: valor('subtotal', local.subtotal),
      taxaServico: valor('service_fee', local.serviceFee),
      entrega: entrega < 0 ? 0 : entrega,
      apartamento: apartamento,
      saco: valor('bag_fee', local.bagFee),
      // Embalagem da loja (23/11/2026): o nome da linha vem do servidor
      // (`bag_label`); sem quote, da loja lida (`embalagem_cents`).
      embalagemDaLoja: q != null
          ? (q['embalagem_da_loja'] == true || q['bag_label'] == 'Embalagem')
          : (!eFavor && embalagemLocal != null),
      taxaPedidoPequeno: taxaPedidoPequeno,
      total: (q?['customer_total'] as num?)?.toDouble() ??
          // Só aqui (conta local, que nunca traz o depósito) se soma.
          (local.customerTotal +
              taxaPedidoPequeno -
              entregaLocalPoupada +
              depositoCents / 100),
      doServidor: q != null,
      depositoUnidades: depositoUnidades,
      depositoCents: depositoCents,
      // O total do servidor já vem com o desconto tirado; a linha é só para
      // o cliente ver de onde vem a diferença.
      descontoPremio: eFavor ? 0 : checkinDesconto,
      descontoCartaoLoja: eFavor ? 0 : cartaoFidelidadeDesconto,
      rotuloEntrega: entregaSemanal
          ? EntregaSemanalEstado.instance.rotuloEntrega(_vendorRestaurantId)
          : null,
    );
  }

  /// Embalagens com depósito Volta no carrinho (unidades de cada linha ×
  /// quantidade). Só para a conta provisória antes do quote do servidor.
  int get depositoUnidadesLocal => _items.fold<int>(
      0, (soma, i) => soma + i.depositUnits * i.quantity);

  /// O `p_input` que se manda ao `quote_order_pricing`. Fica à parte para se
  /// poder verificar em teste — o que o servidor recebe é o que decide o que
  /// o cliente vê no ecrã de pagamento. `null` sem moradas (a RPC não pode
  /// ser chamada).
  @visibleForTesting
  Map<String, dynamic>? entradaDoQuote() {
    if (_pickupLocation == null || _deliveryLocation == null) return null;
    return <String, dynamic>{
      'service_type': _serviceType.name,
      'is_partner_store': _isPartnerStore,
      // 14/10/2026: sem a loja o servidor nao sabia que era PARCEIRA e somava
      // a taxa de pedido pequeno (1,39 EUR) que o create_order nao cobra — o
      // ecra mostrava 16,68 EUR num pedido de 15,29 EUR (Goola, 14/10).
      if (_vendorRestaurantId != null) 'restaurant_id': _vendorRestaurantId,
      if (_vendorName != null) 'vendor_name': _vendorName,
      // Entrega semanal: o servidor lê o modo da marcação; isto só muda a
      // chave da cache para o total refazer-se ao trocar terça ↔ rápida.
      if (entregaSemanal)
        'entrega_semanal_modo':
            EntregaSemanalEstado.instance.escolhaDe(_vendorRestaurantId)?.modo ?? 'terca',
      'items': _items.map((i) => i.toJson()).toList(),
      // SEM ISTO O SERVIDOR CALCULA O SUBTOTAL A ZERO (2026-09-08).
      // `quote_order_pricing` só soma o carrinho a partir de `product_lines`;
      // `items` serve-lhe apenas para os extras das opções. Sem esta chave o
      // quote devolvia `subtotal: 0` e, por arrasto, `small_order_fee: 0` —
      // e como o `smallOrderFee` daqui prefere o número do servidor, o
      // cliente deixava de ver a taxa de pedido pequeno no ecrã de pagamento
      // enquanto o gatilho `orders_aa_small_order_fee` a cobrava na mesma.
      // Medido em produção: cesto de 2,89 € devolvia 0; com estas linhas
      // devolve os mesmos 1,39 € que a encomenda leva.
      //
      // Formato igual ao que o `order_store` já envia ao criar o pedido —
      // `unit_price` é o preço PURO de catálogo, porque o servidor aplica o
      // ×1.15 por cima e mandar `i.price` duplicaria o markup.
      if (_serviceType == OrderServiceType.restaurant ||
          _serviceType == OrderServiceType.storeShopping)
        'product_lines': _items
            .map((i) => {
                  'product_id': i.productId,
                  'quantity': i.quantity,
                  'unit_price': i.basePrice ?? i.price,
                  'name': i.name,
                })
            .toList(),
      'distance_km': _distanceKm,
      'apartment_delivery': _apartmentDelivery,
      'pickup_lat': _pickupLocation!.latitude,
      'pickup_lng': _pickupLocation!.longitude,
      'destination_lat': _deliveryLocation!.latitude,
      'destination_lng': _deliveryLocation!.longitude,
      'wallet_applied_cents': walletAppliedCents,
      if (_checkinValeId != null) 'checkin_vale_id': _checkinValeId,
      'include_debt': true, // BUG #1 frontend (2026-05-12): server inclui dívida wallet em charge_total + retorna debt_settle_cents
      'payment_method': 'card', // any non-cash, RPC ignora para quote
      // Embalagem da loja (23/11/2026): esta versão da app mostra a linha
      // "Embalagem". Sem esta chave o servidor devolve o saco normal (as
      // apps antigas continuam certas sem atualizar). Ver app_mostra_embalagem.
      // Só vai com o interruptor ligado: o create_order tem de a mandar também.
      if (SmallOrderFeeService.appMostraEmbalagem) kMostraEmbalagemChave: true,
    };
  }

  // BR §14.9 — Takeaway agora é derivado de _serviceType (single source of
  // truth). Coluna `is_takeaway` foi APAGADA no servidor. O getter público
  // mantém compatibilidade com call sites existentes que verificam
  // cartStore.isTakeaway (cart_screen.dart, order_store.dart).
  bool get isTakeaway => _serviceType == OrderServiceType.takeaway;

  /// R5 — true quando o cliente escolheu modalidade via RestaurantOptionsScreen.
  /// O switch "Entrega ⇄ Ir buscar" em cart_screen.dart fica escondido para
  /// evitar UX ambíguo. Cliente que quer trocar volta atrás ao ecrã de opções.
  /// Reset em clearCart().
  bool _serviceTypeLockedByOptions = false;
  bool get serviceTypeLockedByOptions => _serviceTypeLockedByOptions;

  /// Setter usado por RestaurantOptionsScreen ("Entrega" vs "Ir buscar").
  /// Alterna entre restaurant e takeaway sem mexer nos restantes campos do
  /// contexto. Caller deve garantir que o cart está vazio se a troca muda
  /// vendor/loja — isto apenas troca a modalidade. Activa o lock R5.
  void setServiceTypeFromOption(OrderServiceType type) {
    _serviceTypeLockedByOptions = true;
    if (_serviceType == type) {
      notifyListeners();
      return;
    }
    _serviceType = type;
    // Curbside só faz sentido em takeaway — limpar ao sair.
    if (type != OrderServiceType.takeaway) {
      _isCurbside = false;
      _curbsideInfo = null;
    } else {
      // E "deixar à porta" só em entrega — quem vai buscar não tem porta.
      _deixarAPorta = false;
    }
    notifyListeners();
  }

  // BR §14.9b/D6 — Curbside (cliente espera no carro). Imutável pós-paid
  // (UI-only guard em cart_screen e order_tracking_screen). Não usar para
  // takeaway-disabled restaurants.
  bool _isCurbside = false;
  bool get isCurbside => _isCurbside;
  void setCurbside(bool v) {
    _isCurbside = v;
    notifyListeners();
  }

  String? _curbsideInfo;
  String? get curbsideInfo => _curbsideInfo;
  void setCurbsideInfo(String? v) {
    final trimmed = v?.trim();
    _curbsideInfo = (trimmed == null || trimmed.isEmpty) ? null : trimmed;
    notifyListeners();
  }

  // Client gratuity at checkout (BR §4.5). Split 80/20 handled post-delivery.
  int _tipCents = 0;
  int get tipCents => _tipCents;
  double get tipEur => _tipCents / 100.0;
  void setTipCents(int v) {
    _tipCents = v < 0 ? 0 : v;
    notifyListeners();
  }

  // Optional photos for sendPackage / carryGroceries (BR §7.5/7.6).
  String? _packagePhotoUrl;
  String? _groceriesPhotoUrl;
  String? get packagePhotoUrl => _packagePhotoUrl;
  String? get groceriesPhotoUrl => _groceriesPhotoUrl;
  void setPackagePhotoUrl(String? url) {
    _packagePhotoUrl = url;
    notifyListeners();
  }

  void setGroceriesPhotoUrl(String? url) {
    _groceriesPhotoUrl = url;
    notifyListeners();
  }

  // FAVORES (errand) — foto opcional "do que comprar" (8.1). Reutiliza o bucket
  // privado de fotos de pedido. Limpa em finishOrder/clearCart.
  String? _errandRequestPhotoUrl;
  String? get errandRequestPhotoUrl => _errandRequestPhotoUrl;
  void setErrandRequestPhotoUrl(String? url) {
    _errandRequestPhotoUrl = url;
    notifyListeners();
  }

  /// FAVORES (errand) — configura a sessão do carrinho para um favor.
  /// Limpa items (favores não têm produtos, só descrição) e guarda os dados
  /// do wizard. O quote vem de quote_order_pricing — não recalcula aqui.
  void configureErrandSession({
    required String description,
    required String location,
    required LatLng locationCoords,
    required LatLng dropoff,
    LatLng? home,
    String? homeStopAddress,
    String? homeStopReason,
    int? homeStopCashCents,
    bool returnLeg = false,
    required String speed, // 'normal' | 'express'
    required bool hasPurchase,
    required int estimatedCents,
    required Map<String, dynamic> quote,
    required double distanceKm,
    String? dropoffStreet,
    String? dropoffCity,
    String? requestPhotoUrl,
  }) {
    if (_items.isNotEmpty) {
      _items.clear();
      _saveCart();
    }
    _serviceType = OrderServiceType.errand;
    _isPartnerStore = false;
    _requiresCar = false;
    _deixarAPorta = false;
    _vendorName = null;
    // 31/12/2026 (favor 7b0be608): o favor não tem loja nem hora marcada. Sem
    // isto herdava as do carrinho anterior e saía com "Pedido AGENDADO para…"
    // na nota, de um pedido que já tinha seguido.
    _vendorRestaurantId = null;
    _vendorComingSoon = false;
    _vendorIsFestas = false;
    _vendorFechada = false;
    _vendorForaDeHoras = false;
    _vendorAvisoFechada = '';
    _checkinValeId = null;
    _checkinValeValorCents = 0;
    _festasQuando = null;
    // Só fica a hora escolhida no próprio formulário do Favor.
    if (!AgendarPedidoEstado.instance.escolhaPara(kLojaFavor)) {
      AgendarPedidoEstado.instance.limpar();
    }
    _pickupLocation = home; // null se não houver paragem-casa
    // Favor (08/10/2026, pedido 74dd4ecc): o texto da recolha ficava com a
    // rua de um carrinho anterior ("Rua do Ferrinho") porque ninguém o
    // limpava. Passa a ser a morada da paragem em casa, ou o local do favor.
    // Só o TEXTO: as coordenadas (que o servidor usa para validar a
    // distância e o preço) continuam as mesmas.
    final casa = homeStopAddress?.trim() ?? '';
    _pickupStreet = home != null && casa.isNotEmpty ? casa : location.trim();
    _pickupCity = null;
    _pickupPostalCode = null;
    _deliveryLocation = dropoff;
    // O servidor (e o finishOrder) exigem uma morada de entrega — o wizard
    // captura-a via autocomplete de rua.
    if (dropoffStreet != null && dropoffStreet.trim().isNotEmpty) {
      _dropoffStreet = dropoffStreet.trim();
    }
    if (dropoffCity != null && dropoffCity.trim().isNotEmpty) {
      _dropoffCity = dropoffCity.trim();
    }
    _apartmentDelivery = false;
    _errandRequestPhotoUrl = requestPhotoUrl;
    _errandSession = ErrandSession(
      description: description,
      location: location,
      locationCoords: locationCoords,
      home: home,
      homeStopAddress: homeStopAddress,
      homeStopReason: homeStopReason,
      homeStopCashCents: homeStopCashCents,
      returnLeg: returnLeg,
      speed: speed,
      hasPurchase: hasPurchase,
      estimatedCents: estimatedCents,
      quote: quote,
    );
    // Distância real (multi-segmento casa→favor→entrega) calculada no wizard
    // — é a mesma que o servidor cobra; evita ERRAND_DISTANCE_TOO_LOW.
    _distanceKm =
        distanceKm > 0 ? distanceKm : PricingService.defaultDistanceKm;
    notifyListeners();
  }

  ErrandSession? _errandSession;
  ErrandSession? get errandSession => _errandSession;

  void configureSession({
    required OrderServiceType serviceType,
    bool isPartnerStore = true,
    bool requiresCar = false,
    bool vendorComingSoon = false,
    bool vendorIsFestas = false,
    String vendorComingSoonText = 'Em breve',
    String? vendorName,
    String? vendorRestaurantId,
    bool vendorFechada = false,
    // 27/11/2026: fora de horas para pedidos PARA AGORA. Por omissão igual a
    // [vendorFechada]; nas Festas a página da loja passa-o à parte.
    bool? vendorForaDeHoras,
    String vendorAvisoFechada = '',
    String? pickupStreet,
    String? pickupCity,
    String? pickupPostalCode,
    double? distanceKm,
    LatLng? pickupLocation,
    LatLng? deliveryLocation,
    String? dropoffStreet,
    String? dropoffCity,
    String? dropoffPostalCode,
  }) {
    final isSameContext = _serviceType == serviceType &&
        _vendorName == vendorName &&
        _isPartnerStore == isPartnerStore;

    if (_items.isNotEmpty && !isSameContext) {
      _items.clear();
      _saveCart();
    }

    _serviceType = serviceType;
    _isPartnerStore = isPartnerStore;
    _requiresCar = requiresCar;
    _vendorComingSoon = vendorComingSoon;
    _vendorComingSoonText = vendorComingSoonText;
    _vendorIsFestas = vendorIsFestas;
    if (_vendorRestaurantId != vendorRestaurantId) {
      _checkinValeId = null;
      _checkinValeValorCents = 0;
    }
    _vendorRestaurantId = vendorRestaurantId;
    _vendorFechada = vendorFechada;
    _vendorForaDeHoras = vendorForaDeHoras ?? vendorFechada;
    _vendorAvisoFechada = vendorAvisoFechada;
    // Agendar pedidos (C5 + 30/10): a configuração pode ainda não ter sido
    // lida, e quem diz se esta loja tem janelas é o servidor.
    _verificarAgendamento();
    // Entrega semanal (13/12/2026): pergunta ao servidor se a loja é semanal.
    if (vendorRestaurantId != null &&
        (serviceType == OrderServiceType.restaurant ||
            serviceType == OrderServiceType.storeShopping)) {
      unawaited(EntregaSemanalEstado.instance.verificarLoja(vendorRestaurantId));
    }
    // Minimo/taxa proprios desta loja, se os tiver. Falhar aqui nunca trava o
    // carrinho: sem leitura, fica o valor global (ou taxa nenhuma).
    if (vendorRestaurantId != null) {
      SmallOrderFeeService.carregarLoja(vendorRestaurantId)
          .then((_) => notifyListeners());
    }
    if (!isSameContext) {
      _festasQuando = null;
      _deixarAPorta = false;
    }
    _vendorName = vendorName;
    _pickupStreet = pickupStreet;
    _pickupCity = pickupCity;
    _pickupPostalCode = pickupPostalCode;
    if (dropoffStreet != null) _dropoffStreet = dropoffStreet;
    if (dropoffCity != null) _dropoffCity = dropoffCity;
    if (dropoffPostalCode != null) _dropoffPostalCode = dropoffPostalCode;
    _pickupLocation = pickupLocation;
    if (deliveryLocation != null) {
      _deliveryLocation = deliveryLocation;
    }

    _apartmentDelivery = false;

    // ── FIX: Log when pickup is null so developers can trace the issue
    // immediately in the console instead of discovering it at order time.
    if (_pickupLocation == null) {
      debugPrint(
        'CartStore.configureSession: WARNING — pickupLocation is null '
        'for vendor "$vendorName". Distance will use default fallback.',
      );
    }

    if (distanceKm != null) {
      _distanceKm = distanceKm;
    } else {
      _recalculateDistance();
    }

    notifyListeners();
  }

  // ── ANTES DE PAGAR (melhorias-paridade 26/10, item 5) ────────────────────

  String _notaCliente = '';

  /// Nota para a loja/estafeta, escrita no carrinho e mostrada outra vez no
  /// ecrã de pagamento (o mesmo texto vai para `customerNotes`).
  String get notaCliente => _notaCliente;
  void setNotaCliente(String v) => _notaCliente = v;

  String? _moradaAntesDaTroca;

  /// Morada que estava escolhida antes de o cliente carregar em "Trocar" no
  /// ecrã de pagamento. `null` = não trocou no fim.
  String? get moradaAntesDaTroca => _moradaAntesDaTroca;

  /// Chamado pelo "Trocar" do ecrã de pagamento ANTES de abrir o seletor.
  /// Guarda só a primeira (a de partida); se o cliente voltar à mesma, esquece.
  void marcarTrocaDeMorada({required String antes}) {
    _moradaAntesDaTroca ??= antes;
  }

  void confirmarTrocaDeMorada() {
    final antes = _moradaAntesDaTroca;
    if (antes != null && antes.trim() == _dropoffStreet.trim()) {
      _moradaAntesDaTroca = null;
    }
  }

  /// Avisa o servidor (para o painel) que a morada foi trocada no fim. Nunca
  /// trava nem lança — o pedido já nasceu.
  Future<void> registarMoradaTrocada(String? orderId) async {
    final antes = _moradaAntesDaTroca;
    if (orderId == null || antes == null || isTakeaway) return;
    try {
      await Supabase.instance.client.rpc('pedido_marcar_morada_trocada',
          params: {'p_order_id': orderId, 'p_morada_antes': antes});
    } catch (e) {
      debugPrint('CartStore: pedido_marcar_morada_trocada falhou (não-fatal): $e');
    }
  }

  /// Adendo C (26/10): no cartão, quando o pedido demora a nascer, a marca
  /// fica presa ao RASCUNHO do pagamento; o painel encontra-a depois.
  Future<void> registarMoradaTrocadaRascunho(String? draftId) async {
    final antes = _moradaAntesDaTroca;
    if (draftId == null || antes == null || isTakeaway) return;
    try {
      await Supabase.instance.client.rpc('pedido_marcar_morada_trocada_rascunho',
          params: {'p_draft_id': draftId, 'p_morada_antes': antes});
    } catch (e) {
      debugPrint('CartStore: marca por rascunho falhou (não-fatal): $e');
    }
  }

  void updateDeliveryAddress({
    required String street,
    required String city,
    required String postalCode,
    LatLng? location,
  }) {
    _dropoffStreet = street;
    _dropoffCity = city;
    _dropoffPostalCode = postalCode;
    if (location != null) {
      _deliveryLocation = location;
    }
    _recalculateDistance();
    notifyListeners();
  }

  /// 14/12/2026 (checkout do site): a morada que a pessoa escreveu no site
  /// do clube passa a ser a do pedido. O pino antigo (GPS ou morada guardada
  /// de outra rua) sai, para o "Falta só isto" abrir com a rua já escrita e
  /// a pessoa só confirmar onde é a porta.
  void usarMoradaDoSite({required String street, required String postalCode}) {
    _dropoffStreet = street;
    if (postalCode.isNotEmpty) _dropoffPostalCode = postalCode;
    _deliveryLocation = null;
    _recalculateDistance();
    notifyListeners();
  }

  void setApartmentDelivery(bool value) {
    if (_apartmentDelivery == value) return;
    _apartmentDelivery = value;
    notifyListeners();
  }

  void _recalculateDistance() {
    if (_pickupLocation != null && _deliveryLocation != null) {
      final distance = const Distance().as(
        LengthUnit.Kilometer,
        _pickupLocation!,
        _deliveryLocation!,
      );
      if (distance.isFinite && distance > 0) {
        _distanceKm = distance;
      } else {
        _distanceKm = PricingService.defaultDistanceKm;
      }
      return;
    }
    _distanceKm = PricingService.defaultDistanceKm;
  }

  /// M-E (2026-06-10) — o resumo TEM de mostrar a MESMA distância que o
  /// servidor cobra. createOrder/startCardPaymentDraft resolvem a distância
  /// com a rota Google (MapsService.getDistanceKm) antes do create_order;
  /// o fallback haversine de _recalculateDistance é linha reta e subestima
  /// sempre → "Total €6.00 no resumo, €6.79 no Stripe" (carry/send).
  /// Chamar ao entrar em qualquer ecrã de resumo (PaymentMethodScreen,
  /// painel do CartScreen). Sem rota (offline/erro) mantém o haversine.
  Future<void> refreshRouteDistance() async {
    final pickup = _pickupLocation;
    final destination = _deliveryLocation;
    if (pickup == null || destination == null) return;
    try {
      final routeKm = await MapsService.getDistanceKm(pickup, destination);
      if (routeKm != null &&
          routeKm.isFinite &&
          routeKm > 0 &&
          (routeKm - _distanceKm).abs() > 0.01) {
        // Havia total do servidor no ecrã (ou a caminho)? A distância entra
        // no quote, por isso o guardado cai no notifyListeners — pede-se já
        // o da distância certa, senão o ecrã ficava no provisório local.
        final haviaQuote = _quoteCache != null || _quoteEmCurso != null;
        _distanceKm = routeKm;
        notifyListeners();
        if (haviaQuote) unawaited(quoteOrderPricing());
      }
    } catch (e) {
      debugPrint('[CartStore] refreshRouteDistance error: $e');
    }
  }

  /// Nome da última linha que o [addItem] recusou por faltarem escolhas
  /// obrigatórias (null se a última foi aceite). Quem chama pode avisar.
  String? ultimaRecusaPorEscolha;

  /// Aviso da última linha que o [addItem] recusou por não ser prato de hoje
  /// (null se a última foi aceite). Ver `PratoDoDia`.
  String? ultimaRecusaPorDia;

  /// Devolve `true` se a linha entrou no carrinho. Recusa (e devolve `false`)
  /// quando a loja está fechada ou o produto tem grupo obrigatório e a linha
  /// vem sem nenhuma escolha (20/12/2026, caso do Menu McCrispy sem bebida).
  bool addItem(CartItem item) {
    ultimaRecusaPorEscolha = null;
    ultimaRecusaPorDia = null;
    // B1 (2026-06-11): a conclusão de 2026-05-21 ("preços na DB já incluem o
    // markup") estava ERRADA — provado pelo pedido real 80ba3a2e (Continente
    // cnt-4603911: DB €1,55 = preço BASE do site; backend cobrou 1,55×1,15).
    // O markup de exibição não-parceiro é aplicado nos CALL SITES que criam o
    // CartItem via PricingService.applyMarkup (price = exibido/cobrado;
    // basePrice = puro de catálogo). addItem usa o preço tal como vem — itens
    // de reorder/persistência já vêm finais e não podem ser re-marcados.
    // "EM BREVE" NAO TRAVA AQUI (corrigido 2026-08-27).
    //
    // Estava a devolver sem adicionar, o que contradizia o
    // `vendorBlocksAddToCart` (false = a UI deixa passar) e o comportamento
    // que se queria desde 2026-08-05: na loja em "Em breve" o cliente percorre
    // tudo — produtos, opcoes, carrinho — e so e travado no ecra de pagamento.
    // Com o travao aqui, o botao de adicionar nao fazia NADA e nao dizia
    // porque. O servidor continua a recusar (STORE_COMING_SOON), que e onde a
    // trava tem de estar.

    // LOJA FECHADA (2026-08-27): esta SIM trava o carrinho. A diferenca e que
    // a loja ja trabalha connosco, so nao esta a servir a esta hora — deixar
    // encher o carrinho para depois recusar seria pior. Navegar e ver precos
    // continua livre; e so o adicionar que para. Quem chama mostra
    // `avisoLojaFechada` (a UI usa showLojaFechadaSnackBar).
    if (lojaFechada) {
      debugPrint(
        'CartStore.addItem: BLOQUEADO — "$_vendorName" está fechada.',
      );
      return false;
    }

    // 20/12/2026 (escolhas obrigatórias): menu/produto com grupo obrigatório
    // nunca entra sem escolhas, venha o pedido de onde vier (lupa, favoritos,
    // pedir de novo, Amigo Bora, links). A ficha é que junta, com as escolhas.
    if (item.selectedOptions.isEmpty &&
        OpcoesObrigatorias.exigeEscolha(item.productId)) {
      debugPrint(
        'CartStore.addItem: RECUSADO — "${item.name}" tem escolhas obrigatórias.',
      );
      ultimaRecusaPorEscolha = item.name;
      return false;
    }

    // 21/12/2026 (prato do dia): produto com dias da semana só entra no dia
    // certo, pela hora de Lisboa. Quem chama pode mostrar
    // `PratoDoDia.mensagem(productId)` (ver [ultimaRecusaPorDia]).
    if (PratoDoDia.foraDoDia(item.productId, dia: diaDaEntrega)) {
      debugPrint(
        'CartStore.addItem: RECUSADO — "${item.name}" não é prato de hoje.',
      );
      ultimaRecusaPorDia = PratoDoDia.mensagem(item.productId);
      return false;
    }

    final cartItem = item;

    // Prémio do check-in (21/10/2026): uma linha só, com a quantidade do vale.
    // Escolher outros sabores troca a linha; nunca soma (o servidor recusa
    // um prémio a mais e o pedido não passava).
    if (ehArtigoPremio(cartItem.productId)) {
      _items.removeWhere((i) => i.productId == cartItem.productId);
      _items.add(cartItem);
      notifyListeners();
      _saveCart();
      return true;
    }

    final index = _items.indexWhere((i) => i.lineKey == cartItem.lineKey);

    if (index >= 0) {
      _items[index].quantity++;
    } else {
      _items.add(cartItem);
    }

    notifyListeners();
    _saveCart();
    return true;
  }

  /// Link do site / link que enche o carrinho (14/12/2026, Claude.ai: "quem
  /// vem do site tem de ficar com o carrinho EXATAMENTE como o deixou no
  /// site"): o que já lá estava desta loja sai e entram só as linhas do link.
  /// Sem linhas válidas não se mexe em nada (um link estragado não esvazia o
  /// carrinho de ninguém). Loja fechada: não troca (o addItem também trava).
  void trocarItensPelosDoLink(List<CartItem> itens) {
    if (itens.isEmpty || lojaFechada) return;
    for (final antigo in List<CartItem>.of(_items)) {
      _soltarPremio(antigo);
    }
    _items.clear();
    for (final item in itens) {
      addItem(item);
    }
  }

  void removeItem(CartItem item) {
    _items.removeWhere((i) => i.lineKey == item.lineKey);
    _soltarPremio(item);
    notifyListeners();
    _saveCart();
  }

  /// O prémio saiu do carrinho: o vale volta a "por usar" (não espera 60 min).
  void _soltarPremio(CartItem item) {
    if (!ehArtigoPremio(item.productId)) return;
    unawaited(CheckinPremiosService.instance.libertarArtigo(item.productId));
  }

  void increaseQuantity(CartItem item) {
    // O prémio vale a quantidade do vale — não se aumenta.
    if (ehArtigoPremio(item.productId)) return;
    final index = _items.indexWhere((i) => i.lineKey == item.lineKey);
    if (index >= 0) {
      _items[index].quantity++;
      notifyListeners();
      _saveCart();
    }
  }

  void decreaseQuantity(CartItem item) {
    final index = _items.indexWhere((i) => i.lineKey == item.lineKey);
    if (index >= 0) {
      if (_items[index].quantity <= 1) {
        _items.removeAt(index);
        _soltarPremio(item);
      } else {
        _items[index].quantity--;
      }
      notifyListeners();
      _saveCart();
    }
  }

  void clearCart() {
    // BUG #6 (2026-05-13) — reset completo. Antes só limpava _items e
    // _apartmentDelivery; tip/wallet/takeaway/photoUrls ficavam stale ao
    // trocar de loja e davam erro "não foi possível finalizar".
    _items.clear();
    // Revisão 15/11: a marca do MB WAY à espera vive e morre com o carrinho.
    _mbwayPendenteId = null;
    _notaCliente = '';
    _moradaAntesDaTroca = null;
    _apartmentDelivery = false;
    _deixarAPorta = false;
    _tipCents = 0;
    _walletAppliedCents = 0;
    _checkinValeId = null;
    _checkinValeValorCents = 0;
    // D4 — takeaway agora é derivado de _serviceType. Reset = default restaurant.
    _serviceType = OrderServiceType.restaurant;
    _isCurbside = false;
    _curbsideInfo = null;
    _serviceTypeLockedByOptions = false;
    _packagePhotoUrl = null;
    _groceriesPhotoUrl = null;
    _errandSession = null;
    _errandRequestPhotoUrl = null;
    // Festas — a data agendada morre com o carrinho (nunca vaza para a
    // compra seguinte).
    _festasQuando = null;
    notifyListeners();
    _saveCart();
  }

  /// Desconto (EUR) de [tokens] Bora Tokens, em cêntimos inteiros arredondados
  /// para baixo — a mesma conta do ecrã de pagamento e do servidor.
  static double tokenDiscountEurDe(int tokens) =>
      tokens <= 0 ? 0.0 : (tokens * BRTokens.TOKEN_VALUE_EUR * 100).floor() / 100;

  /// BUG 1 / Fase 2 (2026-04-30) — Card payment-first flow.
  ///
  /// Builds the cart payload from this store's current state and invokes
  /// the new `create-payment-intent` Edge Fn (mode B). Returns
  /// `{clientSecret, paymentIntentId, draftId, amountCents}` on success
  /// or `null` on validation/RPC error.
  ///
  /// **Does NOT clear the cart.** Caller must call [clearCart] only after
  /// the Stripe charge is confirmed AND the order appears via realtime
  /// (use [OrderStore.waitForOrderFromDraft]).
  Future<Map<String, dynamic>?> startCardPaymentDraft(
    OrderStore orderStore, {
    // 26/10 (item 5): a nota do cliente também segue no cartão — antes só
    // dinheiro e MB Way a levavam (e a data das Festas ia com ela).
    String? notes,
    String? clientPhone,
    String? customerName,
    String? savedPmId,
    // 14/10/2026: tokens escolhidos no ecrã — sem isto o cartão cobrava o
    // total cheio e a app gastava os tokens na mesma.
    int tokensUsed = 0,
  }) async {
    _erroAgendamento = null;
    final isShoppingOrder = _serviceType == OrderServiceType.restaurant ||
        _serviceType == OrderServiceType.storeShopping;
    if (isShoppingOrder && _items.isEmpty) return null;
    final isErrand = _serviceType == OrderServiceType.errand;
    // FAVORES — paragem em casa é opcional → pickup pode ser null; a morada de
    // entrega é capturada via autocomplete (coords obrigatórias, street opcional).
    if (!isErrand && _pickupLocation == null) {
      debugPrint('CartStore.startCardPaymentDraft: BLOCKED — pickupLocation null');
      return null;
    }
    // Recolha (takeaway): o cliente vai buscar à loja — nunca se lhe exige
    // morada. O destino do pedido passa a ser a própria loja (pickup).
    if (!isTakeaway &&
        (_deliveryLocation == null || (!isErrand && _dropoffStreet.isEmpty))) {
      debugPrint('CartStore.startCardPaymentDraft: BLOCKED — delivery missing');
      return null;
    }

    final breakdown = pricingBreakdown;

    // Agendar (30/10/2026): a hora marcada vai para o servidor ANTES do
    // rascunho; o pedido nasce no webhook e o servidor aplica-a sozinho.
    if (!await _prepararAgendamento()) return null;

    return orderStore.startCardPaymentDraft(
      customerNotes: notes,
      serviceType: _serviceType,
      itemsSubtotal: breakdown.subtotal,
      // Em recolha o destino é a própria loja (pickup validado acima).
      destination: isTakeaway ? _pickupLocation! : _deliveryLocation!,
      items: _items
          .map(
            (item) => CartItem(
              productId: item.productId,
              name: item.name,
              price: item.price,
              quantity: item.quantity,
              basePrice: item.basePrice,
              selectedOptions: item.selectedOptions,
            ),
          )
          .toList(),
      pickupLocation: _pickupLocation,
      distanceKm: breakdown.distanceKm,
      isPartnerStore: _isPartnerStore,
      requiresCar: _requiresCar,
      vendorName: _vendorName,
      pickupAddress: _pickupStreet ?? _vendorName,
      pickupStreet: _pickupStreet,
      pickupCity: _pickupCity,
      pickupPostalCode: _pickupPostalCode,
      dropoffAddress:
          [_dropoffStreet, _dropoffCity].where((s) => s.isNotEmpty).join(', '),
      dropoffStreet: _dropoffStreet,
      dropoffCity: _dropoffCity,
      dropoffPostalCode: _dropoffPostalCode,
      clientPhone: clientPhone,
      customerName: customerName,
      apartmentDelivery: _apartmentDelivery,
      deixarAPorta: deixarAPortaNoPedido(PaymentMethod.card),
      walletAppliedCents: _walletAppliedCents,
      // FAVORES (errand)
      errandDescription: _errandSession?.description,
      errandLocation: _errandSession?.location,
      errandLocationLat: _errandSession?.locationCoords.latitude,
      errandLocationLng: _errandSession?.locationCoords.longitude,
      errandHomeStop: _errandSession?.hasHomeStop ?? false,
      errandHomeStopReason: _errandSession?.homeStopReason,
      errandSpeed: _errandSession?.speed,
      errandHasPurchase: _errandSession?.hasPurchase ?? false,
      errandEstimatedPurchaseCents: _errandSession?.estimatedCents ?? 0,
      errandRequestPhotoUrl: _errandRequestPhotoUrl,
      savedPmId: savedPmId,
      tokenDiscountEur: tokenDiscountEurDe(tokensUsed),
      // 11/11/2026 (R7): o vale de desconto do check-in segue no rascunho.
      checkinValeId: _checkinValeId,
    );
  }

  String? _erroAgendamento;

  /// Porque é que o último [finishOrder]/[startCardPaymentDraft] não criou o
  /// pedido do lado do agendamento: `schedule_window_invalid`,
  /// `scheduled_orders_disabled`, `auth_required`, `rede`… `null` = não foi
  /// por isso. O ecrã de pagamento mostra a frase certa.
  String? get erroAgendamento => _erroAgendamento;

  /// Código do [erroAgendamento] quando um prato não é do dia da entrega.
  static const String kErroPratoForaDoDia = 'prato_fora_do_dia';
  String? _avisoPratoForaDoDia;

  /// A frase do último bloqueio por prato do dia ("Rancho · Este prato só se
  /// pede à segunda.").
  String? get avisoPratoForaDoDia => _avisoPratoForaDoDia;

  /// O dia (1..7, Lisboa) em que o pedido vai ser entregue: o da janela
  /// agendada para esta loja, se houver, senão hoje.
  int get diaDaEntrega {
    final e = AgendarPedidoEstado.instance;
    if (agendamentoDisponivel && e.escolhaPara(_vendorRestaurantId)) {
      return e.escolha!.inicio.weekday;
    }
    return paredeLisboa(DateTime.now()).weekday;
  }

  /// Primeira linha do carrinho que não se pede no [diaDaEntrega], já como
  /// frase para o cliente; `null` se está tudo certo.
  String? get pratoForaDoDiaDaEntrega {
    final dia = diaDaEntrega;
    for (final i in _items) {
      if (PratoDoDia.foraDoDia(i.productId, dia: dia)) {
        return '${i.name} · ${PratoDoDia.mensagem(i.productId)}';
      }
    }
    return null;
  }

  /// Marca a hora no servidor antes de criar o pedido. false = não criar (a
  /// hora escolhida não ficou marcada; o pedido nasceria "para agora").
  Future<bool> _prepararAgendamento() async {
    // Prato do dia (21/12/2026): conta o dia da ENTREGA — o da janela
    // agendada, se o cliente escolheu uma, senão hoje (Lisboa). Um carrinho
    // cheio ontem com o prato de ontem não passa.
    final foraDoDia = pratoForaDoDiaDaEntrega;
    if (foraDoDia != null) {
      _erroAgendamento = kErroPratoForaDoDia;
      _avisoPratoForaDoDia = foraDoDia;
      debugPrint('CartStore: $foraDoDia — pedido NÃO criado');
      return false;
    }
    // Entrega semanal (13/12/2026): a terça/janela (ou rápida) volta a ficar
    // marcada no servidor antes de o pedido nascer; sem ela não há pedido.
    if (entregaSemanal) {
      _erroAgendamento = await EntregaSemanalEstado.instance
          .prepararAntesDeCriar(_vendorRestaurantId);
      return _erroAgendamento == null;
    }
    // 27/11/2026: a encomenda de festa marca o dia no ecrã dela
    // (festas_set_schedule); uma janela escolhida antes não segue com ela.
    if (carrinhoEncomendaFesta) AgendarPedidoEstado.instance.limpar();
    _erroAgendamento = await AgendarPedidoEstado.instance.prepararAntesDeCriar(
      restaurantId: _lojaDaHora,
      tipo: _serviceType,
    );
    if (_erroAgendamento != null) {
      debugPrint('CartStore: hora marcada recusada ($_erroAgendamento) — pedido NÃO criado');
      return false;
    }
    return true;
  }

  Future<bool> finishOrder(
    OrderStore orderStore, {
    required PaymentMethod paymentMethod,
    PaymentStatus paymentStatus = PaymentStatus.pending,
    String? paymentIntentId,
    String? notes,
    String? clientPhone,
    String? customerName,
    // Tokens applied as a discount at checkout. Stored for future consumption
    // phase (FIFO) — not yet deducted from bora_tokens table.
    int tokensUsed = 0,
    // fechar-app-15-11 (Bloco 5): no MB WAY o pedido nasce ANTES de o
    // cliente confirmar o pagamento na app do banco. Com `true`, o carrinho
    // fica como está até quem chamou dizer que o pagamento entrou
    // ([limparDepoisDoPedido]); se o pagamento falhar, o cliente continua
    // com o carrinho e escolhe outro meio. Por omissão nada muda.
    bool manterCarrinho = false,
  }) async {
    _erroAgendamento = null;
    // Items are required for shopping-type orders; logistics orders (carry
    // groceries, send package) have no cart items by design.
    final isShoppingOrder = _serviceType == OrderServiceType.restaurant ||
        _serviceType == OrderServiceType.storeShopping;
    if (isShoppingOrder && _items.isEmpty) return false;
    // FAVORES — paragem em casa opcional (pickup pode ser null); a entrega é
    // capturada via autocomplete (não exige _dropoffStreet pré-preenchido).
    final isErrand = _serviceType == OrderServiceType.errand;

    // ── FIX: Block order creation when pickup coordinates are missing.
    // Previously, null pickupLocation silently passed through, causing:
    //   - MapsService skipped (no origin to calculate from)
    //   - distance stuck at default ~1.0 km
    //   - driver map showing two pins at the same location
    //   - incorrect pricing
    // Now we fail explicitly so the UI can show a clear error.
    if (!isErrand && _pickupLocation == null) {
      debugPrint(
        'CartStore.finishOrder: BLOCKED — pickupLocation is null for '
        'vendor "$_vendorName". Cannot create order without pickup coords.',
      );
      return false;
    }

    if (!isTakeaway && _deliveryLocation == null) {
      debugPrint(
        'CartStore.finishOrder: BLOCKED — deliveryLocation is null. '
        'User must define a delivery address before placing an order.',
      );
      return false;
    }

    if (!isErrand && !isTakeaway && _dropoffStreet.isEmpty) {
      debugPrint('CartStore.finishOrder: BLOCKED — dropoffStreet is empty.');
      return false;
    }

    final breakdown = pricingBreakdown;
    // O total que o ecrã mostrou (o do servidor, quando chegou) é o que a
    // pré-verificação do limite do dinheiro tem de comparar — o cálculo local
    // do `createOrder` não conhece a taxa de pedido pequeno.
    final resumoMostrado = resumo;

    // Agendar (30/10/2026): a hora marcada (ou "Entregar agora") vai para o
    // servidor ANTES de criar o pedido; o `create_order` de sempre aplica-a.
    if (!await _prepararAgendamento()) return false;

    final success = await orderStore.createOrder(
      serviceType: _serviceType,
      itemsSubtotal: breakdown.subtotal,
      // Em recolha o destino é a própria loja (pickup validado acima).
      destination: isTakeaway ? _pickupLocation! : _deliveryLocation!,
      paymentMethod: paymentMethod,
      paymentStatus: paymentStatus,
      paymentIntentId: paymentIntentId,
      items: _items
          .map(
            (item) => CartItem(
              productId: item.productId,
              name: item.name,
              price: item.price,
              quantity: item.quantity,
              basePrice: item.basePrice,
              selectedOptions: item.selectedOptions,
            ),
          )
          .toList(),
      pickupLocation: _pickupLocation,
      distanceKm: breakdown.distanceKm,
      isPartnerStore: _isPartnerStore,
      requiresCar: _requiresCar,
      vendorName: _vendorName,
      pickupAddress: _pickupStreet ?? _vendorName,
      pickupStreet: _pickupStreet,
      pickupCity: _pickupCity,
      pickupPostalCode: _pickupPostalCode,
      dropoffAddress:
          [_dropoffStreet, _dropoffCity].where((s) => s.isNotEmpty).join(', '),
      dropoffStreet: _dropoffStreet,
      dropoffCity: _dropoffCity,
      dropoffPostalCode: _dropoffPostalCode,
      customerNotes: notes,
      clientPhone: clientPhone,
      customerName: customerName,
      apartmentDelivery: _apartmentDelivery,
      deixarAPorta: deixarAPortaNoPedido(paymentMethod),
      // 11/11/2026 (R7): o vale de desconto do check-in segue no pedido.
      checkinValeId: _checkinValeId,
      totalServidor: resumoMostrado.doServidor ? resumoMostrado.total : null,
      tokenDiscountEur: tokenDiscountEurDe(tokensUsed),
      packagePhotoUrl: _packagePhotoUrl,
      groceriesPhotoUrl: _groceriesPhotoUrl,
      // D4 — takeaway propaga via serviceType: OrderServiceType.takeaway.
      // Curbside vai como params separados (cliente input pré-paid).
      takeawayIsCurbside: _isCurbside,
      takeawayCurbsideInfo: _curbsideInfo,
      tipCents: _tipCents,
      walletAppliedCents: _walletAppliedCents,
      // FAVORES (errand)
      errandDescription: _errandSession?.description,
      errandLocation: _errandSession?.location,
      errandLocationLat: _errandSession?.locationCoords.latitude,
      errandLocationLng: _errandSession?.locationCoords.longitude,
      errandHomeStop: _errandSession?.hasHomeStop ?? false,
      errandHomeStopReason: _errandSession?.homeStopReason,
      errandSpeed: _errandSession?.speed,
      errandHasPurchase: _errandSession?.hasPurchase ?? false,
      errandEstimatedPurchaseCents: _errandSession?.estimatedCents ?? 0,
      errandRequestPhotoUrl: _errandRequestPhotoUrl,
    );

    if (!success) return false;
    // 8.1 — persistir a foto do favor SEM tocar create_order (RPC dedicada).
    final reqPhoto = _errandRequestPhotoUrl;
    final newOrderId = orderStore.lastCreatedOrderId;
    // Revisão 15/11 (achados 1 e 2): o carrinho fica à espera do pagamento
    // deste pedido. Grava-se já, antes de mais nada, para sobreviver a a app
    // morrer enquanto o cliente aprova no banco.
    if (manterCarrinho && newOrderId != null) {
      _mbwayPendenteId = newOrderId;
      await _saveCart();
    }
    // Bora Assistente (07/10/2026): se este carrinho veio de uma proposta do
    // assistente, marca-a como encomendada. Fire-and-forget: nunca trava o
    // checkout nem lança.
    unawaited(AssistantService.pedidoCriado(newOrderId));
    // 26/10 (item 5): morada trocada no último ecrã → o painel vê.
    await registarMoradaTrocada(newOrderId);
    if (reqPhoto != null && newOrderId != null) {
      try {
        await Supabase.instance.client.rpc(
          'client_set_errand_request_photo',
          params: {'p_order_id': newOrderId, 'p_url': reqPhoto},
        );
      } catch (e) {
        debugPrint('CartStore.finishOrder: set errand photo failed (non-fatal): $e');
      }
    }
    // Festas (2026-08-25) — gravar a data da encomenda SEM tocar create_order
    // (RPC dedicada, mesmo desenho da foto do favor). O servidor valida:
    // dono do pedido, loja categoria festas, status created, mínimo dia
    // seguinte, e só uma vez.
    final quandoFesta = _festasQuando;
    if (_vendorIsFestas && quandoFesta != null && newOrderId != null) {
      try {
        await Supabase.instance.client.rpc(
          'festas_set_schedule',
          params: {
            'p_order_id': newOrderId,
            // A hora escolhida é a do relógio da loja (Lisboa).
            'p_scheduled_for': instanteDeLisboa(quandoFesta).toIso8601String(),
          },
        );
      } catch (e) {
        // Não-fatal: a data segue também nas observações do pedido.
        debugPrint('CartStore.finishOrder: festas_set_schedule falhou: $e');
      }
    }
    // Agendar pedidos (C5, 29/10/2026): grava a hora escolhida no pedido já
    // criado (RPC dedicada, sem tocar create_order). Atrás do interruptor,
    // não-fatal: se falhar, a hora segue na nota do pedido para o parceiro ver.
    if (newOrderId != null && _tipoComHora) {
      // Revisão 15/11 (achado 3): com o carrinho mantido (MB WAY à espera), a
      // hora escolhida também fica — senão a 2.ª tentativa saía "para agora".
      // Apaga-se em [limparDepoisDoPedido].
      await AgendarPedidoEstado.instance.gravarEscolha(newOrderId,
          restaurantId: _lojaDaHora, manterEscolha: manterCarrinho);
    }
    if (!manterCarrinho) limparDepoisDoPedido();
    return true;
  }

  /// Limpa tudo o que o pedido acabado de criar já levou (carrinho, favor,
  /// fotos, gorjeta, saldo aplicado). O [finishOrder] chama-o sozinho, menos
  /// quando lhe pedem `manterCarrinho` — aí chama-o quem pediu, DEPOIS de o
  /// pagamento estar confirmado.
  void limparDepoisDoPedido() {
    // Revisão 15/11 (achado 3): a hora marcada já seguiu no pedido.
    AgendarPedidoEstado.instance.limpar();
    EntregaSemanalEstado.instance.limpar(_vendorRestaurantId);
    _festasQuando = null;
    _packagePhotoUrl = null;
    _groceriesPhotoUrl = null;
    _errandSession = null;
    _errandRequestPhotoUrl = null;
    // serviceType + curbside resetados em clearCart() abaixo.
    _tipCents = 0;
    _walletAppliedCents = 0;
    clearCart();
  }

  /// O que está no carrinho, para reconhecer mais tarde se ainda é o mesmo.
  String get marcaDoCarrinho => [
        _serviceType.name,
        _vendorRestaurantId ?? _vendorName ?? '',
        identityHashCode(_errandSession),
        for (final i in _items) '${identityHashCode(i)}x${i.quantity}',
      ].join('|');

  /// Cartão: o pagamento entrou e o carrinho já virou pedido, mesmo quando o
  /// pedido demora a nascer ([orderId] `null`, 31/12/2026): grava a hora no
  /// pedido, se já existe, e limpa tudo, a hora marcada incluída. Só com
  /// `clearCart` a hora ficava e passava para a compra seguinte.
  ///
  /// [marca] é a [marcaDoCarrinho] de quando se pagou: quem saiu do ecrã
  /// durante a espera pode já ter outro carrinho, e nesse não se mexe.
  Future<void> fecharPedidoDoCartao({String? orderId, String? marca}) async {
    bool outroCarrinho() => marca != null && marca != marcaDoCarrinho;
    if (outroCarrinho()) return;
    if (orderId != null && _tipoComHora) {
      await AgendarPedidoEstado.instance
          .gravarEscolha(orderId, restaurantId: _lojaDaHora);
      if (outroCarrinho()) return;
    }
    limparDepoisDoPedido();
  }

  /// Revisão 15/11 (achados 1 e 2): lê no servidor o pedido MB WAY que deixou
  /// este carrinho à espera ([mbwayPendenteId]). Se o pagamento entrou, ou o
  /// pedido já não está cancelado, o carrinho já virou pedido: limpa-se aqui
  /// ([limparDepoisDoPedido]) e quem chamou abre os pedidos em vez de criar
  /// outro. Cancelado e por pagar, ou sem resposta, não mexe em nada. Nunca
  /// lança.
  Future<PedidoMbwayAnterior> verificarMbwayPendente() async {
    final id = _mbwayPendenteId;
    if (id == null) return PedidoMbwayAnterior.nenhum;
    final Map<String, dynamic>? linha;
    try {
      final teste = lerPedidoParaTeste;
      linha = teste != null
          ? await teste(id)
          // A mesma leitura que o diálogo de espera do MB WAY já faz.
          : await Supabase.instance.client
              .from('orders')
              .select('status, payment_status')
              .eq('id', id)
              .maybeSingle();
    } catch (e) {
      debugPrint('CartStore.verificarMbwayPendente: $e');
      return PedidoMbwayAnterior.semResposta;
    }
    final estado = estadoDoPedidoMbway(linha);
    // Entretanto o carrinho pode ter sido limpo (outra leitura igual a correr
    // ao mesmo tempo): diz-se o estado na mesma, para quem chamou não criar
    // outro pedido, mas não se limpa outra vez.
    if (_mbwayPendenteId != id) return estado;
    if (estado == PedidoMbwayAnterior.pago ||
        estado == PedidoMbwayAnterior.ativo) {
      limparDepoisDoPedido();
    }
    return estado;
  }

  // ── CARRINHO ABANDONADO (05/10/2026) ─────────────────────────────────────
  // O servidor guarda um retrato do carrinho de quem tem sessão
  // (`carrinho_guardar`, um por pessoa) para o aviso "ficou alguma coisa no
  // teu carrinho" — que nasce DESLIGADO e se liga no painel admin. Vai 8 s
  // depois da última mexida, para não sair uma chamada por cada toque no "+".
  // Carrinho vazio (virou pedido ou foi esvaziado) = `carrinho_convertido`.
  // Falhar aqui nunca toca no carrinho.
  static const _kPausaDoRetrato = Duration(seconds: 8);
  Timer? _retratoTimer;

  void _agendarRetrato() {
    _retratoTimer?.cancel();
    if (!_temContaPropria()) return;
    _retratoTimer = Timer(_kPausaDoRetrato, _mandarRetrato);
  }

  bool _temSessao() {
    try {
      return Supabase.instance.client.auth.currentUser != null;
    } catch (_) {
      return false; // Supabase por iniciar (testes)
    }
  }

  /// Sessão de uma conta PRÓPRIA. A conta partilhada do modo convidado não
  /// conta: o retrato é um por conta, e todos os convidados escreveriam (e
  /// apagariam) o mesmo.
  bool _temContaPropria() {
    try {
      final user = Supabase.instance.client.auth.currentUser;
      return user != null && user.email != 'guest@bora.com';
    } catch (_) {
      return false;
    }
  }

  Future<void> _mandarRetrato() async {
    if (!_temContaPropria()) return;
    try {
      final supabase = Supabase.instance.client;
      if (_items.isEmpty || !_eCompraDeLoja) {
        await supabase.rpc('carrinho_convertido');
        return;
      }
      await supabase.rpc('carrinho_guardar', params: {
        'p_loja': _vendorName,
        'p_loja_id': _vendorRestaurantId,
        'p_resumo': _items.map((i) => '${i.quantity}× ${i.name}').join(', '),
        'p_total': double.parse(resumo.total.toStringAsFixed(2)),
        'p_n_itens': totalItems,
      });
    } catch (e) {
      debugPrint('[CartStore] retrato do carrinho falhou: $e');
    }
  }

  /// Já foi libertado (dispose): leituras que acabam depois não avisam ninguém.
  bool _libertado = false;

  @override
  void dispose() {
    _libertado = true;
    _retratoTimer?.cancel();
    AgendarPedidoEstado.instance.removeListener(_aoMudarAgendamento);
    EntregaSemanalEstado.instance.removeListener(_aoMudarSemanal);
    super.dispose();
  }
}

/// As parcelas e o total de um carrinho — ver [CartStore.resumo].
class ResumoDoCarrinho {
  const ResumoDoCarrinho({
    required this.subtotal,
    required this.taxaServico,
    required this.entrega,
    required this.apartamento,
    required this.saco,
    required this.taxaPedidoPequeno,
    required this.total,
    required this.doServidor,
    this.descontoPremio = 0,
    this.descontoCartaoLoja = 0,
    this.depositoUnidades = 0,
    this.depositoCents = 0,
    this.embalagemDaLoja = false,
    this.rotuloEntrega,
  });

  /// Entrega semanal (13/12/2026): nome da linha da entrega ("Entrega terça"
  /// ou "Entrega rápida"). `null` = o nome de sempre.
  final String? rotuloEntrega;

  /// Embalagem da loja (23/11/2026): `true` = o [saco] é a "Embalagem" da
  /// loja (100 % da loja, valor por escalão), não o saco normal.
  final bool embalagemDaLoja;

  /// O nome da linha do [saco], já traduzido pelo ecrã: "Embalagem" ou "Saco".
  String get sacoRotulo => embalagemDaLoja ? 'Embalagem' : 'Saco';

  /// Depósito Volta (09/11/2026): embalagens e valor em cêntimos. Linha À
  /// PARTE (fora do [subtotal], sem markup, taxas nem tokens); já está
  /// dentro do [total]. Com quote vem do servidor (`deposit_units`,
  /// `deposit_cents`); sem quote é a conta provisória do carrinho.
  final int depositoUnidades;
  final int depositoCents;

  /// Prémio Bora Todo Dia (desconto do check-in) já tirado ao [total], EUR.
  final double descontoPremio;

  /// Prémio do cartão de fidelidade da loja (05/12/2026, B4), EUR. NÃO está
  /// tirado ao [total]: como o saldo e os tokens, sai do valor a pagar
  /// (`charge_total` do servidor). A loja paga-o no acerto.
  final double descontoCartaoLoja;

  /// O prémio do cartão que cabe no que falta pagar (o servidor faz o mesmo
  /// corte: nunca desconta mais do que o que há para pagar).
  double cartaoLojaQueCabe(double restoAPagar) {
    if (descontoCartaoLoja <= 0 || restoAPagar <= 0) return 0;
    return descontoCartaoLoja < restoAPagar ? descontoCartaoLoja : restoAPagar;
  }

  final double subtotal;
  final double taxaServico;

  /// Entrega SEM o acréscimo de apartamento (esse tem linha própria).
  final double entrega;
  final double apartamento;
  final double saco;
  final double taxaPedidoPequeno;

  /// O que o cliente paga pelo pedido, antes de saldo, tokens e dívida.
  final double total;

  /// `true` = números do `quote_order_pricing`; `false` = cálculo local.
  final bool doServidor;
}

/// FAVORES (errand) — payload persistido entre o wizard cliente e o
/// `OrderStore.createOrder`. Não atravessa serialização Supabase directamente
/// (os campos vão um a um no toSupabase do OrderModel).
class ErrandSession {
  ErrandSession({
    required this.description,
    required this.location,
    required this.locationCoords,
    this.home,
    this.homeStopAddress,
    this.homeStopReason,
    this.homeStopCashCents,
    this.returnLeg = false,
    required this.speed,
    required this.hasPurchase,
    required this.estimatedCents,
    required this.quote,
  });

  final String description;
  final String location;
  final LatLng locationCoords;
  final LatLng? home;
  // Parte 3 (rodada 2) — morada textual da paragem em casa (antes descartada),
  // dinheiro a pegar em casa (motivo dinheiro) e se há perna de volta no fim.
  final String? homeStopAddress;
  final String? homeStopReason;
  final int? homeStopCashCents;
  final bool returnLeg;
  final String speed; // 'normal' | 'express'
  final bool hasPurchase;
  final int estimatedCents;
  final Map<String, dynamic> quote;

  bool get hasHomeStop => home != null;
}
