/// Product option groups (modifiers) — e.g. açaí cups: "Escolha os Acompanhamentos"
/// (pick N free) + "Deseja Extras?" (+€ each). Backed by DB tables
/// product_option_groups / product_option_items. Read-only on the client; the
/// partner manages them in the partner panel.
library;

import 'partner_product.dart' show unidadesDepositoDaLinha;

class ProductOptionItem {
  final String id;
  final String groupId;
  final String name;
  final double priceAdd; // € extra (0 = included)
  final bool isAvailable;
  final int sortOrder;

  /// `product_option_items.deposit_units` (09/11/2026): embalagens com
  /// depósito Volta que esta escolha junta (ex.: a lata do menu = 1). 0 = sem
  /// depósito; default 0 quando a coluna ainda não existe. Só para mostrar —
  /// o servidor é que calcula e cobra.
  final int depositUnits;

  const ProductOptionItem({
    required this.id,
    required this.groupId,
    required this.name,
    this.priceAdd = 0,
    this.isAvailable = true,
    this.sortOrder = 0,
    this.depositUnits = 0,
  });

  factory ProductOptionItem.fromMap(Map<String, dynamic> m, String groupId) =>
      ProductOptionItem(
        id: m['id'] as String,
        groupId: groupId,
        name: (m['name'] as String?) ?? '',
        priceAdd: (m['price_add'] as num?)?.toDouble() ?? 0,
        isAvailable: m['is_available'] as bool? ?? true,
        sortOrder: m['sort_order'] as int? ?? 0,
        depositUnits: unidadesDepositoDaLinha(m),
      );
}

class ProductOptionGroup {
  final String id;
  final String productId;
  final String name;
  final String? description;
  final bool isRequired;
  final int minChoices;
  final int maxChoices;
  final int sortOrder;
  final List<ProductOptionItem> items;

  /// Opções com texto (13/12/2026, camisola do Guarda FC): 'texto' (nome até
  /// [inputMaxLen] letras) ou 'numero' (entre [inputMin] e [inputMax]). Ao
  /// escolher o item do grupo, a ficha pede o texto ao cliente; vai em
  /// [SelectedOption.texto]. `null` = grupo normal.
  final String? inputTipo;
  final int? inputMaxLen;
  final int? inputMin;
  final int? inputMax;

  const ProductOptionGroup({
    required this.id,
    required this.productId,
    required this.name,
    this.description,
    this.isRequired = false,
    this.minChoices = 0,
    this.maxChoices = 1,
    this.sortOrder = 0,
    this.items = const [],
    this.inputTipo,
    this.inputMaxLen,
    this.inputMin,
    this.inputMax,
  });

  bool get isMulti => maxChoices > 1;

  bool get pedeTexto => inputTipo == 'texto' || inputTipo == 'numero';

  /// O texto escrito serve? (nome: só letras, até [inputMaxLen]; número: no intervalo).
  bool textoValido(String? t) {
    final v = (t ?? '').trim();
    if (inputTipo == 'numero') {
      final n = int.tryParse(v);
      return n != null && n >= (inputMin ?? 0) && n <= (inputMax ?? 999);
    }
    if (inputTipo == 'texto') {
      return v.isNotEmpty &&
          v.length <= (inputMaxLen ?? 12) &&
          RegExp(r"^[A-Za-zÀ-ÖØ-öø-ÿ .'-]+$").hasMatch(v);
    }
    return true;
  }

  factory ProductOptionGroup.fromMap(Map<String, dynamic> m) {
    final raw = (m['product_option_items'] as List?) ?? const [];
    final items = raw
        .map((e) =>
            ProductOptionItem.fromMap(e as Map<String, dynamic>, m['id'] as String))
        .toList()
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    return ProductOptionGroup(
      id: m['id'] as String,
      productId: (m['product_id'] as String?) ?? '',
      name: (m['name'] as String?) ?? '',
      description: m['description'] as String?,
      isRequired: m['is_required'] as bool? ?? false,
      minChoices: m['min_choices'] as int? ?? 0,
      maxChoices: m['max_choices'] as int? ?? 1,
      sortOrder: m['sort_order'] as int? ?? 0,
      items: items,
      inputTipo: m['input_tipo'] as String?,
      inputMaxLen: m['input_max_len'] as int?,
      inputMin: m['input_min'] as int?,
      inputMax: m['input_max'] as int?,
    );
  }
}

/// One group's chosen items — persisted inside CartItem and serialised into
/// orders.items JSONB as {"group": "...", "items": ["Granola", "Mel", ...]}.
class SelectedOption {
  final String group;
  final List<String> items;

  /// O que o cliente escreveu (nome/número da camisola), quando o grupo pede
  /// texto. `null` nos grupos normais.
  final String? texto;

  const SelectedOption({required this.group, required this.items, this.texto});

  Map<String, dynamic> toJson() => {
        'group': group,
        'items': items,
        if (texto != null && texto!.isNotEmpty) 'texto': texto,
      };

  /// "Tamanho: M" / "Nome: Com nome «SILVA»" — a linha que os ecrãs mostram.
  String get resumo =>
      '$group: ${items.join(', ')}${texto != null && texto!.isNotEmpty ? ' «$texto»' : ''}';

  factory SelectedOption.fromJson(Map<String, dynamic> m) => SelectedOption(
        group: (m['group'] as String?) ?? '',
        items: ((m['items'] as List?) ?? const [])
            .map((e) => e.toString())
            .toList(),
        texto: m['texto']?.toString(),
      );
}
