import 'partner_product.dart' show unidadesDepositoDaLinha;
import 'product_option.dart';
import '../utils/euros.dart';

class CartItem {
  final String productId;
  final String name;

  /// Preço EXIBIDO e COBRADO por unidade. Para lojas não-parceiro já inclui
  /// o markup de 15% (PricingService.applyMarkup, sem arredondar); para
  /// parceiros é o preço do menu. Gravado em orders.items como `price` para
  /// o histórico do cliente bater com o Stripe (B1 2026-06-11).
  final double price;
  int quantity;
  String purchaseStatus; // 'pending', 'bought', 'unavailable'
  double? actualPrice; // real price if different from estimated (future use)

  /// Preço PURO de catálogo (products.price, sem markup de exibição).
  /// Enviado em product_lines.unit_price — o servidor usa-o como fallback
  /// quando o product_id não existe em `products` (ex. variantes) e aplica
  /// o ×1.15 por cima; enviar o preço com markup causaria duplo markup.
  /// null em dados legados → tratar [price] como já-final.
  final double? basePrice;

  /// Modifiers chosen for this line (e.g. açaí toppings). Empty for normal
  /// products. [price] already includes any paid extras. Persisted in
  /// orders.items JSONB as `selected_options`.
  final List<SelectedOption> selectedOptions;

  /// T1 (2026-06-11): versão com preço das opções, gravada pelo SERVIDOR
  /// (create_order) em orders.items como `selected_options_priced`
  /// ({group, items:[{name, price_add}]}). Itens chegam aqui já formatados
  /// "Nome (+€X,XX)" quando price_add > 0. Read-only do histórico — NUNCA
  /// serializada em toJson (reorder tem de voltar aos nomes puros para o
  /// match server-side por nome funcionar).
  final List<SelectedOption> selectedOptionsPriced;

  /// fechar-app-15-11 (Bloco 3a): `selected_options_priced` tal como o
  /// SERVIDOR o gravou ([{group, items:[{name, price_add}]}]), sem formatar.
  /// Volta no [toJson] sem alterações, para o estafeta não o apagar ao gravar
  /// o estado das compras (17 linhas perdidas em 60 dias: o preço de balcão
  /// ficava sem as opções). Só existe em itens lidos de um pedido; itens
  /// criados no carrinho não o têm. Ao criar um pedido o servidor recalcula-o
  /// sempre a partir de `selected_options`, por isso a app nunca decide preço.
  final List<dynamic>? selectedOptionsPricedRaw;

  /// 14/11/2026 (estafeta-lento B.6b): soma dos `price_add` das opções
  /// escolhidas, por UMA unidade, lida de `selected_options_priced`. O
  /// [basePrice] gravado é o do produto SEM as opções (pedido 7f527ceb:
  /// base 11 € + Média 2 € = 13 € no balcão). Só leitura, nunca no toJson.
  final double optionsPriceAdd;

  /// Preço de balcão de uma unidade com as opções pagas, ou null quando o
  /// [basePrice] não viajou (aí o [price] já traz as opções).
  double? get basePriceWithOptions =>
      basePrice == null ? null : basePrice! + optionsPriceAdd;

  /// 28/11/2026 (missão balcao-real, pedido KFC 14658088): preço de balcão
  /// REAL de uma unidade, SEM as opções, lido no último talão quando saiu
  /// mais barato que o catálogo. Carimbado pelo SERVIDOR no item ao criar o
  /// pedido (trigger `zzzzz_orders_carimba_balcao_real`, só não-parceiro).
  /// Só ecrã do estafeta ([precoBalcaoUnidade]): o preço do cliente, o
  /// reembolso e os ganhos não o leem. Volta no [toJson] para o estafeta não
  /// o apagar ao gravar o estado das compras.
  final double? balcaoReal;

  /// Opções para exibição: com preço quando o servidor as gravou (histórico
  /// de pedidos), senão as escolhas locais (carrinho pré-checkout).
  List<SelectedOption> get displayOptions {
    if (selectedOptionsPriced.isEmpty) return selectedOptions;
    // 13/12/2026: o servidor grava os preços sem o texto escrito (nome/número
    // da camisola); junta-se o texto das escolhas, pelo nome do grupo.
    final textos = {
      for (final o in selectedOptions)
        if (o.texto != null && o.texto!.isNotEmpty) o.group: o.texto,
    };
    if (textos.isEmpty) return selectedOptionsPriced;
    return [
      for (final o in selectedOptionsPriced)
        SelectedOption(group: o.group, items: o.items, texto: textos[o.group] ?? o.texto),
    ];
  }

  /// Missão maiores-18 (07/10/2026): produto para maiores de 18 (tabaco ou
  /// álcool). Copiado de `PartnerProduct.ageRestricted` ao adicionar; serve
  /// só para o aviso no carrinho e no pagamento — a marca do PEDIDO é posta
  /// pelo servidor (trigger trg_orders_maior_18_criacao), nunca pela app.
  final bool ageRestricted;

  /// 31/10/2026: produto ao quilo de mercado não-parceiro
  /// (`products.variable_weight`). Copiado de `PartnerProduct.variableWeight`
  /// ao adicionar; serve só para a nota "Preço aproximado" no carrinho. O
  /// ajuste real é do servidor (`estafeta_ajustar_peso`). Gravado como chave
  /// opcional `variable_weight` (só quando true); sem a chave → false.
  final bool variableWeight;

  /// Depósito Volta (09/11/2026): embalagens com depósito (0,10 € cada) em
  /// UMA unidade desta linha — as do produto mais as das opções escolhidas.
  /// Serve só para a nota no carrinho e para o cálculo provisório antes do
  /// quote; quem calcula e cobra é o servidor. Vai SEMPRE no `toJson` como
  /// `deposit_units`: é o sinal ao `create_order` de que esta versão da app
  /// mostra a linha do depósito (sem a chave, o servidor não o cobra).
  final int depositUnits;

  // Sessão 4C (2026-05-04): defesa run-time em release.
  // Asserts (4B5) STRIP em release → asserts são detectores dev. Validação
  // crítica usa `if-throw` no body do constructor (executa também em release).
  // Callers DEVEM passar productId real (TEXT) da row em public.products.
  // fromJson usa _raw (sem validação) por tolerância a legacy data persistida
  // em orders.items pré-Bug-B fix.
  CartItem({
    required this.productId,
    required this.name,
    required this.price,
    this.quantity = 1,
    this.purchaseStatus = 'pending',
    this.actualPrice,
    this.basePrice,
    this.selectedOptions = const [],
    this.selectedOptionsPriced = const [],
    this.selectedOptionsPricedRaw,
    this.optionsPriceAdd = 0,
    this.ageRestricted = false,
    this.variableWeight = false,
    this.depositUnits = 0,
    this.balcaoReal,
  })  : assert(productId.isNotEmpty, 'CartItem.productId vazio'),
        assert(!productId.contains(' '),
            'CartItem.productId com espaço — parece nome ($productId)'),
        assert(productId.length < 200,
            'CartItem.productId muito longo — parece nome (len=${productId.length})') {
    if (productId.isEmpty) {
      throw ArgumentError.value(productId, 'productId',
          'CartItem.productId vazio');
    }
    if (productId.contains(' ')) {
      throw ArgumentError.value(productId, 'productId',
          'CartItem.productId contém espaço — parece nome');
    }
    if (productId.length > 200) {
      throw ArgumentError.value(productId, 'productId',
          'CartItem.productId muito longo (${productId.length} chars) — parece nome');
    }
  }

  // Construtor sem asserts para desserializar legacy data persistida em
  // orders.items (productId pode ser nome literal pré-Bug-B fix). Não usar
  // para criar novas instâncias — usar [CartItem.new] que valida via asserts.
  CartItem._raw({
    required this.productId,
    required this.name,
    required this.price,
    this.quantity = 1,
    this.purchaseStatus = 'pending',
    this.actualPrice,
    this.basePrice,
    this.selectedOptions = const [],
    this.selectedOptionsPriced = const [],
    this.selectedOptionsPricedRaw,
    this.optionsPriceAdd = 0,
    this.ageRestricted = false,
    this.variableWeight = false,
    this.depositUnits = 0,
    this.balcaoReal,
  });

  /// Cart dedup key. Two lines with different option selections are distinct.
  /// Equals [name] when there are no options → products without modifiers keep
  /// the previous name-based merge behaviour unchanged.
  String get lineKey => selectedOptions.isEmpty
      ? name
      : '$name|${selectedOptions.map((o) => '${o.group}=${o.items.join(",")}${o.texto != null ? '[${o.texto}]' : ''}').join(';')}';

  Map<String, dynamic> toJson() => {
        'productId': productId,
        'name': name,
        'price': price,
        'quantity': quantity,
        'purchaseStatus': purchaseStatus,
        if (actualPrice != null) 'actualPrice': actualPrice,
        if (basePrice != null) 'basePrice': basePrice,
        if (balcaoReal != null) 'balcaoReal': balcaoReal,
        if (ageRestricted) 'age_restricted': true,
        if (variableWeight) 'variable_weight': true,
        // Sempre presente, mesmo a 0: é o sinal ao servidor (ver [depositUnits]).
        'deposit_units': depositUnits,
        if (selectedOptions.isNotEmpty)
          'selected_options':
              selectedOptions.map((o) => o.toJson()).toList(),
        // Bloco 3a: devolve ao servidor o que ele próprio gravou (nunca a
        // versão formatada para o ecrã). Ver [selectedOptionsPricedRaw].
        if (selectedOptions.isNotEmpty &&
            (selectedOptionsPricedRaw?.isNotEmpty ?? false))
          'selected_options_priced': selectedOptionsPricedRaw,
      };

  factory CartItem.fromJson(Map<String, dynamic> json) {
    final rawId = json['productId'] as String?;
    final name = json['name'] as String;
    final rawOpts = json['selected_options'] as List?;
    final rawPriced = json['selected_options_priced'] as List?;
    return CartItem._raw(
      productId: (rawId == null || rawId.isEmpty) ? name : rawId,
      name: name,
      price: (json['price'] as num).toDouble(),
      quantity: json['quantity'] as int? ?? 1,
      purchaseStatus: json['purchaseStatus'] as String? ?? 'pending',
      actualPrice: (json['actualPrice'] as num?)?.toDouble(),
      basePrice: (json['basePrice'] as num?)?.toDouble(),
      balcaoReal: (json['balcaoReal'] as num?)?.toDouble(),
      ageRestricted: json['age_restricted'] == true,
      variableWeight: json['variable_weight'] == true,
      depositUnits: unidadesDepositoDaLinha(json),
      selectedOptions: rawOpts == null
          ? const []
          : rawOpts
              .map((e) => SelectedOption.fromJson(e as Map<String, dynamic>))
              .toList(),
      selectedOptionsPriced:
          rawPriced == null ? const [] : _parsePricedOptions(rawPriced),
      selectedOptionsPricedRaw: rawPriced,
      optionsPriceAdd: rawPriced == null ? 0 : somaPriceAdd(rawPriced),
    );
  }

  /// Soma dos `price_add` de `selected_options_priced`
  /// ([{group, items:[{name, price_add}]}]) — por uma unidade.
  static double somaPriceAdd(List raw) {
    var soma = 0.0;
    for (final g in raw) {
      if (g is! Map) continue;
      for (final it in (g['items'] as List?) ?? const []) {
        if (it is Map) soma += (it['price_add'] as num?)?.toDouble() ?? 0;
      }
    }
    return soma;
  }

  // T1 (2026-06-11): selected_options_priced vem do servidor como
  // [{group, items:[{name, price_add}]}] — formata cada item como
  // "Nome (+€X,XX)" quando pago, só "Nome" quando grátis.
  static List<SelectedOption> _parsePricedOptions(List raw) {
    return raw.map((e) {
      final m = e as Map<String, dynamic>;
      final items = ((m['items'] as List?) ?? const []).map((it) {
        if (it is Map) {
          final name = (it['name'] ?? '').toString();
          final add = (it['price_add'] as num?)?.toDouble() ?? 0;
          return add > 0 ? '$name (+${eur(add)})' : name;
        }
        return it.toString();
      }).toList();
      return SelectedOption(
          group: (m['group'] as String?) ?? '', items: items);
    }).toList();
  }
}
