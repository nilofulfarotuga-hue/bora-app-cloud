import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/allergens.dart';
import '../widgets/camisola3d/camisola3d.dart';
import '../widgets/aviso_alergenios.dart';
import '../config/bora_tema.dart';
import '../models/cart_item.dart';
import '../models/partner_product.dart';
import '../models/product_option.dart';
import '../models/product_variant.dart';
import '../services/prato_visitas_service.dart';
import '../services/pricing_service.dart';
import '../services/promocoes_service.dart';
import '../stores/cart_store.dart';
import '../stores/restaurant_store.dart';
import '../utils/cart_feedback.dart';
import '../widgets/bora/bora_accent_button.dart';
import '../widgets/bora/bora_primary_button.dart';
import '../widgets/bora/coming_soon.dart';
import '../widgets/bora/maior_18.dart';
import '../widgets/bora/peso_variavel_nota.dart';
import '../widgets/bora/weight_price_text.dart';
import '../widgets/deposito_volta_nota.dart';
import '../widgets/etiquetas_dieta_chips.dart';
import '../widgets/preco_com_promocao.dart';
import 'cart_screen.dart';

import '../l10n/tr.dart';
import '../utils/euros.dart';
import '../widgets/bora/foto_rede.dart';

/// 26/10 (item 13): largura máxima da ficha do produto em ecrãs largos.
const double _larguraMaxFicha = 720;

class ProductDetailScreen extends StatefulWidget {
  const ProductDetailScreen({
    super.key,
    required this.product,
    required this.isPartnerStore,
  });

  final PartnerProduct product;

  /// B1 (2026-06-11): obrigatório para a regra de preço exibido = cobrado.
  /// Não-parceiro: markup 15% runtime via PricingService.applyMarkup.
  final bool isPartnerStore;

  @override
  State<ProductDetailScreen> createState() => _ProductDetailScreenState();
}

class _ProductDetailScreenState extends State<ProductDetailScreen> {
  ProductVariant? _selectedVariant;
  int _quantity = 1;

  // Option groups (modifiers) — fetched lazily for this product. Empty for
  // products without modifiers (the vast majority). Selections keyed by group id.
  List<ProductOptionGroup> _groups = const [];
  final Map<String, Set<String>> _sel = {};

  /// Opções com texto (13/12/2026, camisola): o que o cliente escreve por grupo.
  final Map<String, TextEditingController> _textos = {};
  TextEditingController _textoDe(ProductOptionGroup g) =>
      _textos.putIfAbsent(g.id, () => TextEditingController()..addListener(() {
            if (mounted) setState(() {});
          }));

  // Promoções com preço riscado (adendo 5 · item 4): o preço de catálogo que o
  // servidor cobra é o promocional quando há promoção ativa; senão product.price.
  final PromocoesLoja _promocoes = PromocoesLoja.instance;
  void _aoMudarPromocoes() {
    if (mounted) setState(() {});
  }

  double get _precoCatalogo => _promocoes.precoDeCatalogo(
      widget.product.restaurantId, widget.product.id, widget.product.price);

  @override
  void dispose() {
    _promocoes.removeListener(_aoMudarPromocoes);
    for (final c in _textos.values) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _promocoes.addListener(_aoMudarPromocoes);
    _promocoes.garantir(widget.product.restaurantId);
    _loadGroups();
    // Funil do parceiro (adendo 4 · item 8): conta quem abriu a ficha do prato.
    PratoVisitasService.registarAbertura(widget.product.id);
  }

  // Depósito Volta (09/11/2026): `product_option_items.deposit_units` só
  // existe depois da migração do servidor; pedir a coluna antes disso faz a
  // consulta inteira falhar (sem opções não se pode pedir o menu). Pede-se
  // com ela e, se não existir, repete-se sem ela e não se volta a pedir.
  static bool _pedirDepositoVolta = true;

  Future<dynamic> _lerGrupos(bool comDeposito) => Supabase.instance.client
      .from('product_option_groups')
      .select(
          'id,product_id,name,description,is_required,min_choices,max_choices,sort_order,input_tipo,input_max_len,input_min,input_max,product_option_items(id,name,price_add,is_available,sort_order${comDeposito ? ',deposit_units' : ''})')
      .eq('product_id', widget.product.id)
      .order('sort_order');

  Future<void> _loadGroups() async {
    try {
      dynamic res;
      if (_pedirDepositoVolta) {
        try {
          res = await _lerGrupos(true);
        } catch (e) {
          if (!faltaColunaDeposito(e)) rethrow;
          _pedirDepositoVolta = false;
        }
      }
      res ??= await _lerGrupos(false);
      final list = (res as List)
          .map((e) => ProductOptionGroup.fromMap(e as Map<String, dynamic>))
          .toList()
        ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
      if (mounted) setState(() => _groups = list);
    } catch (e) {
      debugPrint('ProductDetail._loadGroups error: $e');
    }
  }

  // ── Option-group helpers ───────────────────────────────────────────────────
  int _selCount(ProductOptionGroup g) => _sel[g.id]?.length ?? 0;
  bool get _requiredOk => _groups.every((g) =>
      _selCount(g) >= g.minChoices &&
      // Grupo com texto escolhido: o nome/número tem de estar bem escrito.
      (!g.pedeTexto || _selCount(g) == 0 || g.textoValido(_textos[g.id]?.text)));
  double get _optionsPrice {
    double sum = 0;
    for (final g in _groups) {
      final ids = _sel[g.id];
      if (ids == null) continue;
      for (final it in g.items) {
        if (ids.contains(it.id)) sum += it.priceAdd;
      }
    }
    return sum;
  }

  /// Embalagens com depósito Volta numa unidade: as do produto mais as das
  /// opções escolhidas (ex.: a lata do menu).
  int get _depositoUnidades {
    var soma = widget.product.depositUnits;
    for (final g in _groups) {
      final ids = _sel[g.id];
      if (ids == null) continue;
      for (final it in g.items) {
        if (ids.contains(it.id)) soma += it.depositUnits;
      }
    }
    return soma;
  }

  void _toggleOption(ProductOptionGroup g, ProductOptionItem it) {
    if (!it.isAvailable) return;
    final set = _sel.putIfAbsent(g.id, () => <String>{});
    setState(() {
      if (g.pedeTexto && !g.isRequired && set.contains(it.id)) {
        // Nome/número opcional: tocar outra vez tira a personalização.
        set.remove(it.id);
      } else if (g.maxChoices <= 1) {
        set
          ..clear()
          ..add(it.id);
      } else if (set.contains(it.id)) {
        set.remove(it.id);
      } else if (set.length < g.maxChoices) {
        set.add(it.id);
      }
    });
  }

  String _groupHint(ProductOptionGroup g) {
    if (g.minChoices > 0 && g.minChoices == g.maxChoices) {
      return 'Escolhe {0}'.trArgs([g.minChoices]);
    }
    if (g.minChoices > 0) return 'Escolhe {0} a {1}'.trArgs([g.minChoices, g.maxChoices]);
    return 'Escolhe até {0}'.trArgs([g.maxChoices]);
  }

  // Confirmação compacta e não-bloqueante (padrão Uber Eats / Glovo) — o
  // mesmo snack verde de uma linha usado no menu e nas lojas. Tocar só
  // adiciona; a acção "Ver" leva ao carrinho, sem navegar automaticamente.
  //
  // 2026-08-25 (defeito apanhado pelo Danilo no telemóvel): adicionar FECHA a
  // ficha e devolve o cliente ao menu da loja — o aviso fica por cima e a
  // barra "Ver carrinho" já mostra o total novo. O aviso é mostrado ANTES do
  // pop de propósito: o ScaffoldMessenger é global, portanto sobrevive à
  // navegação (e o "Ver" usa o NavigatorState capturado no helper).
  void _snackEFecha(String msg) {
    showAddedToCartSnack(context, msg);
    fecharFichaAposAdicionar(context);
  }

  // LOJA FECHADA (05/10/2026): o carrinho trava o artigo em silêncio
  // (`CartStore.addItem`), por isso a ficha tem de o dizer. Antes dizia
  // "adicionado ao carrinho" e fechava — sem ter adicionado nada. A ficha fica
  // aberta com o mesmo aviso dos cartões da loja ("… está fechada agora.
  // Abre às …").
  bool _lojaFechadaAvisa() {
    final cart = context.read<CartStore>();
    if (!cart.lojaFechada) return false;
    showLojaFechadaSnackBar(context, cart.avisoLojaFechada);
    return true;
  }

  // Sessão 4C: ProductVariant.id é UUID válido — usar directamente.
  // Embeber o nome do produto criava productId que falhava lookup na RPC.
  String _variantKey(ProductVariant v) => v.id;

  // B1 (2026-06-11): price = exibido/cobrado (markup não-parceiro runtime);
  // basePrice = puro de catálogo (product_lines.unit_price — fallback server).
  void _addToCart(BuildContext context, ProductVariant v) {
    if (_lojaFechadaAvisa()) return;
    context.read<CartStore>().addItem(CartItem(
          productId: _variantKey(v),
          name: '${widget.product.name} (${v.brandName})',
          price: PricingService.applyMarkup(v.price, widget.isPartnerStore),
          basePrice: v.price,
          quantity: _quantity,
          ageRestricted: widget.product.ageRestricted,
          variableWeight: widget.product.variableWeight,
          depositUnits: widget.product.depositUnits,
        ));
    _snackEFecha('{0} × {1} adicionado ao carrinho'.trArgs([v.brandName, _quantity]));
  }

  void _addNoVariantToCart(BuildContext context) {
    if (_lojaFechadaAvisa()) return;
    context.read<CartStore>().addItem(CartItem(
          productId: widget.product.id,
          name: widget.product.name,
          price: PricingService.applyMarkup(
              _precoCatalogo, widget.isPartnerStore),
          basePrice: _precoCatalogo,
          quantity: _quantity,
          ageRestricted: widget.product.ageRestricted,
          variableWeight: widget.product.variableWeight,
          depositUnits: widget.product.depositUnits,
        ));
    _snackEFecha('{0} × {1} adicionado ao carrinho'.trArgs([widget.product.name, _quantity]));
  }

  // ── Camisola 3D (13/12/2026, adendo 1 A6) ───────────────────────────────────
  ProductOptionGroup? _grupo3d(String? tipo) {
    for (final g in _groups) {
      if (tipo == null ? (g.inputTipo == null && g.isRequired) : g.inputTipo == tipo) return g;
    }
    return null;
  }

  bool get _temCamisola3d =>
      widget.product.id.startsWith('gfc-camisola') && _grupo3d(null) != null;

  Future<void> _personalizar3d() async {
    final gT = _grupo3d(null), gN = _grupo3d('texto'), gNum = _grupo3d('numero');
    String? atual(ProductOptionGroup? g) {
      final ids = g == null ? null : _sel[g.id];
      if (g == null || ids == null || ids.isEmpty) return null;
      return g.items.where((i) => ids.contains(i.id)).map((i) => i.name).firstOrNull;
    }

    final escolha = await abrirCamisola3d(context,
        caminho: caminhoCamisola3d(
          tamanho: atual(gT),
          nome: gN != null && _selCount(gN) > 0 ? _textos[gN.id]?.text.trim() : null,
          numero: gNum != null && _selCount(gNum) > 0 ? int.tryParse(_textos[gNum.id]?.text.trim() ?? '') : null,
          preco: _precoCatalogo,
          extraNome: gN == null || gN.items.isEmpty ? 5 : gN.items.first.priceAdd,
          extraNumero: gNum == null || gNum.items.isEmpty ? 5 : gNum.items.first.priceAdd,
        ));
    if (escolha == null || !mounted) return;
    setState(() {
      if (gT != null) {
        final it = gT.items.where((i) => i.name.toUpperCase() == escolha.tamanho).firstOrNull;
        if (it != null) _sel[gT.id] = {it.id};
      }
      void texto(ProductOptionGroup? g, String? v) {
        if (g == null || g.items.isEmpty) return;
        if (v == null) {
          _sel.remove(g.id);
        } else {
          _sel[g.id] = {g.items.first.id};
          _textoDe(g).text = v;
        }
      }

      texto(gN, escolha.nome);
      texto(gNum, escolha.numero?.toString());
    });
    if (_requiredOk) {
      _addWithOptions(context);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Confirma as opções antes de adicionar.'.tr)));
    }
  }

  void _addWithOptions(BuildContext context) {
    if (_lojaFechadaAvisa()) return;
    final selected = <SelectedOption>[];
    for (final g in _groups) {
      final ids = _sel[g.id];
      if (ids == null || ids.isEmpty) continue;
      final names =
          g.items.where((it) => ids.contains(it.id)).map((it) => it.name).toList();
      if (names.isNotEmpty) {
        final t = g.pedeTexto ? _textos[g.id]?.text.trim() : null;
        selected.add(SelectedOption(
          group: g.name,
          items: names,
          texto: t == null || t.isEmpty
              ? null
              : (g.inputTipo == 'texto' ? t.toUpperCase() : t),
        ));
      }
    }
    // T1 (2026-06-11): exibido = cobrado. O create_order soma o price_add das
    // opções ao preço base ANTES do ×1.15 não-parceiro — (base + extras) ×1.15.
    // O display aplica o mesmo markup a base + extras (parceiro: identidade).
    final unit = PricingService.applyMarkup(
        _precoCatalogo + _optionsPrice, widget.isPartnerStore);
    context.read<CartStore>().addItem(CartItem(
          productId: widget.product.id,
          name: widget.product.name,
          price: unit,
          basePrice: _precoCatalogo,
          quantity: _quantity,
          selectedOptions: selected,
          ageRestricted: widget.product.ageRestricted,
          variableWeight: widget.product.variableWeight,
          depositUnits: _depositoUnidades,
        ));
    _snackEFecha('{0} × {1} adicionado ao carrinho'.trArgs([widget.product.name, _quantity]));
  }

  @override
  Widget build(BuildContext context) {
    final cartStore = context.watch<CartStore>();
    final rawVariants =
        context.watch<RestaurantStore>().variantsForProduct(widget.product.id);
    final variants = [...rawVariants]
      ..sort((a, b) => a.price.compareTo(b.price));

    // Auto-select first variant if none selected yet
    if (_selectedVariant == null && variants.isNotEmpty) {
      _selectedVariant = variants.first;
    }

    final primaryColor = Theme.of(context).colorScheme.primary;
    final total = variants.length;
    final hasGroups = variants.isEmpty && _groups.isNotEmpty;

    return Scaffold(
      backgroundColor: context.tema.fundo,
      body: // 26/10 (item 13): no computador (1440 px) a foto tapava tudo — a ficha
      // fica com largura máxima, centrada, como a Glovo e a Uber.
      Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: _larguraMaxFicha),
          child: Column(
        children: [
          Expanded(
            child: CustomScrollView(
              physics: const BouncingScrollPhysics(),
              slivers: [
                // ── Hero image SliverAppBar ──────────────────────────────────
                SliverAppBar(
                  expandedHeight: math.min(
                      MediaQuery.of(context).size.width, _larguraMaxFicha),
                  pinned: true,
                  backgroundColor: context.tema.superficie,
                  foregroundColor: context.tema.tintaForte,
                  leading: Padding(
                    padding: const EdgeInsets.all(8.0),
                    child: CircleAvatar(
                      backgroundColor: context.tema.pelicula,
                      child: IconButton(
                        tooltip: 'Voltar'.tr,
                        icon: const Icon(Icons.arrow_back, color: Colors.white),
                        onPressed: () => Navigator.of(context).pop(),
                        padding: EdgeInsets.zero,
                      ),
                    ),
                  ),
                  actions: [
                    _CartBadge(cartStore: cartStore),
                  ],
                  flexibleSpace: FlexibleSpaceBar(
                    background: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 300),
                      child: _selectedVariant != null
                          ? _ProductHeroImage(
                              key: ValueKey(_selectedVariant!.id),
                              photoUrl: widget.product.photoUrl,
                            )
                          : _ProductHeroImage(
                              key: const ValueKey('base'),
                              photoUrl: widget.product.photoUrl,
                            ),
                    ),
                  ),
                ),

                // ── Product name + description ───────────────────────────────
                SliverToBoxAdapter(
                  child: Container(
                    color: context.tema.superficie,
                    padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.product.name,
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                            color: context.tema.tintaForte,
                          ),
                        ),
                        // Venda ao peso: "desde €1,14" e o preço ao cliente
                        // por quilo; a porção escolhe-se no grupo abaixo.
                        if (widget.product.soldByWeight &&
                            widget.product.price > 0) ...[
                          const SizedBox(height: 6),
                          WeightPriceText(
                            displayPrice: PricingService.applyMarkup(
                                widget.product.price, widget.isPartnerStore),
                            soldByWeight: true,
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: context.tema.marcaTexto,
                            ),
                          ),
                        ],
                        // Promoção ativa (adendo 5 · item 4): preço riscado + preço
                        // novo + a linha dos 30 dias. Sem promoção não desenha nada.
                        if (!widget.product.soldByWeight && variants.isEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: PrecoComPromocao(
                              restaurantId: widget.product.restaurantId,
                              productId: widget.product.id,
                              isPartnerStore: widget.isPartnerStore,
                              compacto: false,
                              estiloPreco: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                                color: context.tema.marcaTexto,
                              ),
                              semPromocao: const SizedBox.shrink(),
                            ),
                          ),
                        // 31/10/2026: produto ao quilo de mercado não-parceiro
                        // — o estafeta pesa e o valor final segue a balança.
                        PesoVariavelNota(
                          variableWeight: widget.product.variableWeight,
                          margem: const EdgeInsets.only(top: 8),
                        ),
                        // Depósito Volta (09/11/2026): à parte do preço, por lei.
                        DepositoVoltaNota(
                          unidades: _depositoUnidades,
                          margem: const EdgeInsets.only(top: 4),
                        ),
                        if (widget.product.description.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Text(
                            widget.product.description,
                            style: TextStyle(
                              fontSize: 14,
                              color: context.tema.pedra600,
                              height: 1.4,
                            ),
                          ),
                        ],
                        // Camisola do Guarda FC (13/12/2026, adendo 1 A6): personalizar em 3D.
                        if (_temCamisola3d) ...[
                          const SizedBox(height: 12),
                          OutlinedButton.icon(
                            key: const Key('personalizar_3d'),
                            icon: const Icon(Icons.threed_rotation),
                            label: Text('Personalizar em 3D'.tr),
                            onPressed: _personalizar3d,
                          ),
                        ],
                        // Etiquetas do menu (adendo 4 · item 5).
                        EtiquetasDietaChips(
                            etiquetas: widget.product.dietTags,
                            margem: const EdgeInsets.only(top: 8)),
                        // Missão maiores-18 (07/10/2026): tabaco/álcool —
                        // o estafeta pede documento na entrega.
                        if (widget.product.ageRestricted) ...[
                          const SizedBox(height: 12),
                          const Maior18Linha(),
                        ],
                        // B6 (2026-06-12): alergénios (Reg. UE 1169/2011) —
                        // chips quando declarados; disclaimer quando vazio.
                        const SizedBox(height: 12),
                        if (widget.product.allergens.isNotEmpty) ...[
                          Text(
                            'Alergénios'.tr,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: context.tema.tintaForte,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (final slug in widget.product.allergens)
                                Chip(
                                  label: Text(
                                    kAllergenLabels[slug] ?? slug,
                                    style: const TextStyle(fontSize: 11),
                                  ),
                                  visualDensity: VisualDensity.compact,
                                  materialTapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                  backgroundColor: context.tema.ouroFundo,
                                  side: BorderSide(
                                      color: context.tema.ouroTraco),
                                ),
                            ],
                          ),
                        ] else
                          // E6 (10/11/2026): sem os 14 alergénios preenchidos,
                          // contactar a loja antes de pagar (Reg. UE 1169/2011).
                          const AvisoAlergenios(),
                      ],
                    ),
                  ),
                ),

                const SliverToBoxAdapter(child: SizedBox(height: 8)),

                // ── Option groups (modifiers) ────────────────────────────────
                if (hasGroups)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                      child: Column(
                        children:
                            _groups.map((g) => _buildGroupCard(g)).toList(),
                      ),
                    ),
                  ),

                // ── Variants section header ──────────────────────────────────
                if (variants.isNotEmpty)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                      child: Text(
                        total == 1
                            ? '1 marca disponível'.tr
                            : '$total marcas disponíveis',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: context.tema.pedra500,
                          letterSpacing: 0.3,
                        ),
                      ),
                    ),
                  ),

                // ── Variant cards (selection only) ───────────────────────────
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  sliver: SliverList(
                    delegate: SliverChildBuilderDelegate(
                      (context, i) {
                        final v = variants[i];
                        final isCheapest = i == 0 && total > 1;
                        final isPremium = i == total - 1 && total > 1;
                        final isSelected = _selectedVariant?.id == v.id;

                        return Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: _VariantCard(
                            variant: v,
                            displayPrice: PricingService.applyMarkup(
                                v.price, widget.isPartnerStore),
                            isSelected: isSelected,
                            isCheapest: isCheapest,
                            isPremium: isPremium,
                            primaryColor: primaryColor,
                            productPhotoUrl: widget.product.photoUrl,
                            onSelect: () =>
                                setState(() => _selectedVariant = v),
                          ),
                        );
                      },
                      childCount: variants.length,
                    ),
                  ),
                ),

                // ── Global quantity selector ─────────────────────────────────
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        _StepButton(
                          icon: Icons.remove,
                          color: primaryColor,
                          onTap: _quantity > 1
                              ? () => setState(() => _quantity--)
                              : null,
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 24),
                          child: Text(
                            '$_quantity',
                            style: const TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        _StepButton(
                          icon: Icons.add,
                          color: primaryColor,
                          onTap: () => setState(() => _quantity++),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),

          // ── Fixed bottom button ──────────────────────────────────────────
          _buildBottomBar(context, variants, hasGroups),
        ],
      ),
        ),
      ),
    );
  }

  Widget _buildBottomBar(
      BuildContext context, List<ProductVariant> variants, bool hasGroups) {
    // "Em breve": o produto continua visível e navegável, mas o botão de
    // adicionar fica cinzento (não invisível) e explica porquê ao toque.
    final comingSoon = context.watch<CartStore>().vendorBlocksAddToCart;

    Widget wrap(Widget child) => SafeArea(
          top: false,
          minimum: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          child: comingSoon
              ? Tooltip(
                  message: kComingSoonBlockedMessage,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => showComingSoonBlockedSnackBar(context),
                    child: AbsorbPointer(child: child),
                  ),
                )
              : child,
        );

    if (comingSoon) {
      // Botão desactivado (onPressed: null → cinzento pelo tema).
      return wrap(BoraPrimaryButton(
        label: 'Adicionar ao carrinho'.tr,
        icon: Icons.add_shopping_cart,
        onPressed: null,
      ));
    }

    // B1 (2026-06-11): botões exibem o preço COBRADO (markup runtime
    // não-parceiro via applyMarkup; parceiro = preço puro do menu).
    if (variants.isNotEmpty) {
      if (_selectedVariant == null) return const SizedBox.shrink();
      return wrap(BoraAccentButton(
        label:
            'Adicionar ao carrinho · {0} €'.trArgs([PricingService.applyMarkup(_selectedVariant!.price, widget.isPartnerStore).toStringAsFixed(2).replaceAll('.', ',')]),
        icon: Icons.add_shopping_cart,
        onPressed: () => _addToCart(context, _selectedVariant!),
      ));
    }

    if (hasGroups) {
      // T1: mesmo cálculo do _addWithOptions — (base + extras) com markup.
      // Antes as opções ficavam de fora do markup e o rótulo divergia do
      // cobrado em não-parceiro com opções.
      final unit = PricingService.applyMarkup(
          _precoCatalogo + _optionsPrice, widget.isPartnerStore);
      final ok = widget.product.price > 0 && _requiredOk;
      // Green primary button keeps the single orange element = the required
      // badge ("1 laranja por ecrã" — badge tem prioridade).
      return wrap(BoraPrimaryButton(
        label: ok
            ? 'Adicionar ao carrinho · {0} €'.trArgs([unit.toStringAsFixed(2).replaceAll('.', ',')])
            : 'Completa as escolhas obrigatórias'.tr,
        icon: Icons.add_shopping_cart,
        onPressed: ok ? () => _addWithOptions(context) : null,
      ));
    }

    return wrap(BoraAccentButton(
      label: widget.product.price > 0
          ? 'Adicionar ao carrinho · {0} €'.trArgs([PricingService.applyMarkup(_precoCatalogo, widget.isPartnerStore).toStringAsFixed(2).replaceAll('.', ',')])
          : 'Preço indisponível'.tr,
      icon: Icons.add_shopping_cart,
      onPressed:
          widget.product.price > 0 ? () => _addNoVariantToCart(context) : null,
    ));
  }

  // ── Option-group card ──────────────────────────────────────────────────────
  Widget _buildGroupCard(ProductOptionGroup g) {
    final count = _selCount(g);
    final satisfied = count >= g.minChoices;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: context.tema.superficie,
        borderRadius: BorderRadius.circular(context.tema.raioLg),
        boxShadow: context.tema.sombraCartao,
      ),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  g.name,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: context.tema.texto,
                  ),
                ),
              ),
              if (g.isRequired)
                _Badge(label: 'Obrigatório'.tr, color: context.tema.nota)
              else
                _Badge(
                    label: 'Opcional'.tr, color: context.tema.textoSecundario),
            ],
          ),
          const SizedBox(height: 2),
          Row(
            children: [
              Text(
                _groupHint(g),
                style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: context.tema.textoSecundario),
              ),
              const Spacer(),
              Text(
                'Escolheste {0} de {1}'.trArgs([count, g.maxChoices]),
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: satisfied ? context.tema.marcaTexto : context.tema.textoSuave,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          ...g.items.map((it) => _buildOptionRow(g, it)),
          if (g.pedeTexto && count > 0) _campoTexto(g),
        ],
      ),
    );
  }

  /// Campo do nome (até N letras, maiúsculas) ou do número (ex.: 1 a 99).
  Widget _campoTexto(ProductOptionGroup g) {
    final numero = g.inputTipo == 'numero';
    final ctrl = _textoDe(g);
    final escrito = ctrl.text.trim();
    final erro = escrito.isNotEmpty && !g.textoValido(escrito);
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 8),
      child: TextField(
        key: Key('opcao_texto_${g.id}'),
        controller: ctrl,
        keyboardType: numero ? TextInputType.number : TextInputType.name,
        textCapitalization: TextCapitalization.characters,
        maxLength: numero ? '${g.inputMax ?? 99}'.length : (g.inputMaxLen ?? 12),
        inputFormatters: [
          if (numero) FilteringTextInputFormatter.digitsOnly,
          if (!numero) _MaiusculasFormatter(),
        ],
        decoration: InputDecoration(
          labelText: numero
              ? 'Número ({0} a {1})'.trArgs([g.inputMin ?? 0, g.inputMax ?? 99])
              : 'Nome (até {0} letras)'.trArgs([g.inputMaxLen ?? 12]),
          errorText: erro
              ? (numero
                  ? 'Escolhe um número de {0} a {1}'.trArgs([g.inputMin ?? 0, g.inputMax ?? 99])
                  : 'Só letras, até {0}'.trArgs([g.inputMaxLen ?? 12]))
              : null,
          border: const OutlineInputBorder(),
          isDense: true,
        ),
      ),
    );
  }

  Widget _buildOptionRow(ProductOptionGroup g, ProductOptionItem it) {
    final selected = _sel[g.id]?.contains(it.id) ?? false;
    final atMax = g.maxChoices > 1 && _selCount(g) >= g.maxChoices;
    final disabled = !it.isAvailable || (!selected && atMax);
    final single = g.maxChoices <= 1;
    final IconData icon = single
        ? (selected
            ? Icons.radio_button_checked
            : Icons.radio_button_unchecked)
        : (selected ? Icons.check_box : Icons.check_box_outline_blank);
    return InkWell(
      onTap: disabled ? null : () => _toggleOption(g, it),
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            Icon(icon,
                size: 22,
                color: selected
                    ? context.tema.marcaTexto
                    : (disabled
                        ? context.tema.textoSuave
                        : context.tema.textoSecundario)),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                it.name,
                style: TextStyle(
                  fontSize: 14.5,
                  color: it.isAvailable
                      ? context.tema.texto
                      : context.tema.textoSuave,
                  decoration: it.isAvailable
                      ? TextDecoration.none
                      : TextDecoration.lineThrough,
                ),
              ),
            ),
            if (it.priceAdd > 0)
              Text(
                '+${eur(it.priceAdd)}',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: context.tema.marcaTexto,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ─── Hero image widget ─────────────────────────────────────────────────────────

class _ProductHeroImage extends StatelessWidget {
  const _ProductHeroImage({super.key, required this.photoUrl});

  final String photoUrl;

  @override
  Widget build(BuildContext context) {
    if (photoUrl.isNotEmpty) {
      return FotoRede(photoUrl, erro: _HeroPlaceholder());
    }
    return _HeroPlaceholder();
  }
}

class _HeroPlaceholder extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      color: context.tema.pedra200,
      child: Center(
        child: Icon(Icons.fastfood_rounded,
            size: 80, color: context.tema.pedra500),
      ),
    );
  }
}

// ─── Variant card (large) ──────────────────────────────────────────────────────

class _VariantCard extends StatelessWidget {
  const _VariantCard({
    required this.variant,
    required this.displayPrice,
    required this.isSelected,
    required this.isCheapest,
    required this.isPremium,
    required this.primaryColor,
    required this.productPhotoUrl,
    required this.onSelect,
  });

  final ProductVariant variant;

  /// B1: preço exibido = cobrado (markup não-parceiro aplicado pelo caller).
  final double displayPrice;
  final bool isSelected;
  final bool isCheapest;
  final bool isPremium;
  final Color primaryColor;
  final String productPhotoUrl;
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onSelect,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
        decoration: BoxDecoration(
          color: context.tema.superficie,
          borderRadius: BorderRadius.circular(context.tema.raioLg),
          border: Border.all(
            color: isSelected ? primaryColor : Colors.transparent,
            width: 2,
          ),
          boxShadow: [
            BoxShadow(
              color: isSelected
                  ? primaryColor.withValues(alpha: 0.15)
                  : Colors.black.withValues(alpha: 0.06),
              blurRadius: isSelected ? 12 : 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            // ── Variant image ──────────────────────────────────────────────
            ClipRRect(
              borderRadius: BorderRadius.circular(context.tema.raioMd),
              child: SizedBox(
                width: 72,
                height: 72,
                child: productPhotoUrl.isNotEmpty
                    ? FotoRede(
                        productPhotoUrl,
                        largura: 72,
                        altura: 72,
                        erro: _SmallPlaceholder(),
                      )
                    : _SmallPlaceholder(),
              ),
            ),
            const SizedBox(width: 14),

            // ── Brand name + badge ─────────────────────────────────────────
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    variant.brandName,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: context.tema.tintaForte,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 6),
                  if (isCheapest)
                    _Badge(label: 'Mais barato'.tr, color: Colors.green.shade600)
                  else if (isPremium)
                    _Badge(label: 'Premium'.tr, color: context.tema.info),
                  const SizedBox(height: 6),
                  Text(
                    eur(displayPrice),
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      color: primaryColor,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),

            // ── Selection indicator ────────────────────────────────────────
            AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: isSelected ? primaryColor : Colors.transparent,
                shape: BoxShape.circle,
                border: Border.all(
                  color: isSelected ? primaryColor : context.tema.pedra300,
                  width: 2,
                ),
              ),
              child: isSelected
                  ? Icon(Icons.check, size: 16, color: context.tema.sobreMarca)
                  : null,
            ),
          ],
        ),
      ),
    );
  }
}

// ─── Helpers ───────────────────────────────────────────────────────────────────

class _Badge extends StatelessWidget {
  const _Badge({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(context.tema.raioSm),
        border: Border.all(color: color.withValues(alpha: 0.3), width: 0.8),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: color,
          letterSpacing: 0.2,
        ),
      ),
    );
  }
}

class _StepButton extends StatelessWidget {
  const _StepButton(
      {required this.icon, required this.color, required this.onTap});

  final IconData icon;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final disabled = onTap == null;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: disabled
              ? context.tema.pedra500.withValues(alpha: 0.08)
              : color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(icon,
            size: 20, color: disabled ? context.tema.pedra500 : color),
      ),
    );
  }
}

class _SmallPlaceholder extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      color: context.tema.pedra200,
      child: Center(
          child: Icon(Icons.image_outlined, color: context.tema.pedra500)),
    );
  }
}

class _CartBadge extends StatelessWidget {
  const _CartBadge({required this.cartStore});

  final CartStore cartStore;

  @override
  Widget build(BuildContext context) {
    return Stack(
      alignment: Alignment.center,
      children: [
        IconButton(
          tooltip: 'Carrinho'.tr,
          icon: const Icon(Icons.shopping_cart_outlined),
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
                backgroundColor: context.tema.erroVivo,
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

/// Põe o nome em maiúsculas enquanto se escreve (como fica na camisola).
class _MaiusculasFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) =>
      newValue.copyWith(text: newValue.text.toUpperCase());
}
