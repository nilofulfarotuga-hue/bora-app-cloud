/// Ficha da camisola do Guarda FC — igual à loja do site do clube (adendo 2,
/// pontos 8 e 9, 13/12/2026; fonte: guarda-fc-site, loja.html + loja.js).
///
/// Camisola em 3D a rodar com os botões Frente / Costas / 3D, escolha do kit
/// (principal ou guarda-redes — cada um é um produto da loja), tamanho S a XXL
/// com M por defeito, interruptor "Personalização: nome +5 €, número +5 €",
/// nome nas costas (até 12 letras, maiúsculas) e número (0 a 99), um ou os
/// dois, preço ao vivo (20 → 25 → 30 €), quantidade e "Adicionar ao carrinho".
/// Os preços vêm dos grupos de opções do servidor (`product_option_groups`),
/// nunca escritos aqui; o servidor volta a somar tudo ao criar o pedido.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/bora_tema.dart';
import '../l10n/tr.dart';
import '../models/cart_item.dart';
import '../models/partner_product.dart';
import '../models/product_option.dart';
import '../services/link_carrinho.dart';
import '../services/pricing_service.dart';
import '../stores/cart_store.dart';
import '../stores/restaurant_store.dart';
import '../utils/cart_feedback.dart';
import '../utils/euros.dart';
import '../widgets/bora/bora_primary_button.dart';
import '../widgets/bora/coming_soon.dart';
import '../widgets/camisola3d/camisola3d_vista_io.dart'
    if (dart.library.js_interop) '../widgets/camisola3d/camisola3d_vista_web.dart';

/// Os dois kits da loja do clube (ids dos produtos no servidor).
const kGfcCamisolaPrincipal = kGfcKitPrincipal;
const kGfcCamisolaGr = kGfcKitGr;

/// Produto que abre esta ficha em vez da ficha normal.
bool eCamisolaGfc(String productId) =>
    productId == kGfcCamisolaPrincipal || productId == kGfcCamisolaGr;

/// O que o cliente escolheu na ficha, e o que isso dá em opções e preço.
/// Separado do ecrã para se poder testar sem o 3D.
class CamisolaGfcEscolha {
  CamisolaGfcEscolha({
    required this.grupos,
    this.tamanho = 'M',
    this.personalizar = false,
    this.nome = '',
    this.numero = '',
  });

  final List<ProductOptionGroup> grupos;
  String tamanho;
  bool personalizar;
  String nome;
  String numero;

  ProductOptionGroup? get grupoTamanho =>
      grupos.where((g) => g.inputTipo == null && g.isRequired).firstOrNull;
  ProductOptionGroup? get grupoNome =>
      grupos.where((g) => g.inputTipo == 'texto').firstOrNull;
  ProductOptionGroup? get grupoNumero =>
      grupos.where((g) => g.inputTipo == 'numero').firstOrNull;

  /// Há grupos no servidor para vender com tamanho (sem eles não se adiciona).
  bool get pronta => grupoTamanho != null;
  bool get temPersonalizacao => grupoNome != null || grupoNumero != null;

  double _extra(ProductOptionGroup? g) =>
      g == null || g.items.isEmpty ? 0 : g.items.first.priceAdd;
  double get extraNome => _extra(grupoNome);
  double get extraNumero => _extra(grupoNumero);

  String get nomeLimpo => personalizar ? nome.trim().toUpperCase() : '';
  String get numeroLimpo {
    if (!personalizar) return '';
    final n = int.tryParse(numero.trim());
    return n == null ? '' : '$n';
  }

  bool get comNome => nomeLimpo.isNotEmpty && grupoNome != null;
  bool get comNumero => numeroLimpo.isNotEmpty && grupoNumero != null;

  bool get nomeValido => !comNome || grupoNome!.textoValido(nomeLimpo);
  bool get numeroValido => !comNumero || grupoNumero!.textoValido(numeroLimpo);
  bool get valida => pronta && nomeValido && numeroValido;

  /// Preço de uma camisola com o que está escolhido.
  double precoUnidade(double base) =>
      base + (comNome ? extraNome : 0) + (comNumero ? extraNumero : 0);

  /// As opções que vão no carrinho e no pedido (tamanho, nome, número).
  List<SelectedOption> get opcoes {
    final r = <SelectedOption>[];
    final gT = grupoTamanho;
    if (gT != null) {
      final it = gT.items.where((i) => i.name.toUpperCase() == tamanho).firstOrNull;
      if (it != null) r.add(SelectedOption(group: gT.name, items: [it.name]));
    }
    if (comNome && grupoNome!.items.isNotEmpty) {
      r.add(SelectedOption(
          group: grupoNome!.name, items: [grupoNome!.items.first.name], texto: nomeLimpo));
    }
    if (comNumero && grupoNumero!.items.isNotEmpty) {
      r.add(SelectedOption(
          group: grupoNumero!.name, items: [grupoNumero!.items.first.name], texto: numeroLimpo));
    }
    return r;
  }
}

class CamisolaGfcFicha extends StatefulWidget {
  const CamisolaGfcFicha({super.key, required this.product, required this.isPartnerStore});

  final PartnerProduct product;
  final bool isPartnerStore;

  /// Os testes desligam o 3D (WebView / iframe não existem no `flutter test`).
  static bool palco3dLigado = true;

  @override
  State<CamisolaGfcFicha> createState() => _CamisolaGfcFichaState();
}

class _CamisolaGfcFichaState extends State<CamisolaGfcFicha> {
  static const _tamanhos = ['S', 'M', 'L', 'XL', 'XXL'];

  late String _kit = widget.product.id == kGfcCamisolaGr ? 'gr' : 'principal';
  final Map<String, List<ProductOptionGroup>> _grupos = {};
  bool _aCarregar = true;
  String _tamanho = 'M';
  bool _personalizar = false;
  int _qtd = 1;
  final _nome = TextEditingController();
  final _numero = TextEditingController();

  /// Endereço do palco fixo (só o kit inicial); o resto vai por mensagem.
  late final String _caminho3d =
      Uri(path: 'camisola3d/palco.html', queryParameters: {'kit': _kit}).toString();

  String get _idKit => _kit == 'gr' ? kGfcCamisolaGr : kGfcCamisolaPrincipal;

  /// O produto do kit escolhido (o outro kit vem da loja já carregada).
  PartnerProduct get _produto {
    if (widget.product.id == _idKit) return widget.product;
    final loja = context.read<RestaurantStore>()
        .partnerProductsForRestaurant(widget.product.restaurantId);
    return loja.where((p) => p.id == _idKit).firstOrNull ?? widget.product;
  }

  bool get _temOutroKit {
    final outro = _kit == 'gr' ? kGfcCamisolaPrincipal : kGfcCamisolaGr;
    if (widget.product.id == outro) return true;
    return context.read<RestaurantStore>()
        .partnerProductsForRestaurant(widget.product.restaurantId, onlyAvailable: true)
        .any((p) => p.id == outro);
  }

  CamisolaGfcEscolha get _escolha => CamisolaGfcEscolha(
        grupos: _grupos[_idKit] ?? const [],
        tamanho: _tamanho,
        personalizar: _personalizar,
        nome: _nome.text,
        numero: _numero.text,
      );

  @override
  void initState() {
    super.initState();
    for (final c in [_nome, _numero]) {
      c.addListener(() {
        // Quem escreve um nome ou número quer a personalização (como no site).
        if (c.text.trim().isNotEmpty && !_personalizar) _personalizar = true;
        if (mounted) setState(() {});
      });
    }
    _carregarGrupos();
  }

  @override
  void dispose() {
    _nome.dispose();
    _numero.dispose();
    super.dispose();
  }

  Future<void> _carregarGrupos() async {
    try {
      final res = await Supabase.instance.client
          .from('product_option_groups')
          .select(
              'id,product_id,name,description,is_required,min_choices,max_choices,sort_order,input_tipo,input_max_len,input_min,input_max,product_option_items(id,name,price_add,is_available,sort_order)')
          .inFilter('product_id', [kGfcCamisolaPrincipal, kGfcCamisolaGr])
          .order('sort_order');
      final porProduto = <String, List<ProductOptionGroup>>{};
      for (final e in res as List) {
        final g = ProductOptionGroup.fromMap(e as Map<String, dynamic>);
        porProduto.putIfAbsent(g.productId, () => []).add(g);
      }
      if (!mounted) return;
      setState(() {
        _grupos
          ..clear()
          ..addAll(porProduto);
        _aCarregar = false;
      });
    } catch (e) {
      debugPrint('CamisolaGfcFicha._carregarGrupos: $e');
      if (mounted) setState(() => _aCarregar = false);
    }
  }

  void _adicionar() {
    final cart = context.read<CartStore>();
    if (cart.lojaFechada) {
      showLojaFechadaSnackBar(context, cart.avisoLojaFechada);
      return;
    }
    final esc = _escolha;
    if (!esc.valida) return;
    final p = _produto;
    final base = p.price;
    cart.addItem(CartItem(
      productId: p.id,
      name: p.name,
      price: PricingService.applyMarkup(esc.precoUnidade(base), widget.isPartnerStore),
      basePrice: base,
      quantity: _qtd,
      selectedOptions: esc.opcoes,
    ));
    showAddedToCartSnack(context, '{0} × {1} adicionado ao carrinho'.trArgs([p.name, _qtd]));
    fecharFichaAposAdicionar(context);
  }

  @override
  Widget build(BuildContext context) {
    final tema = context.tema;
    final esc = _escolha;
    final p = _produto;
    final unidade = PricingService.applyMarkup(esc.precoUnidade(p.price), widget.isPartnerStore);
    final total = unidade * _qtd;
    final largura = MediaQuery.sizeOf(context).width;

    return Scaffold(
      backgroundColor: tema.fundo,
      appBar: AppBar(
        backgroundColor: tema.superficie,
        foregroundColor: tema.texto,
        // 13/12/2026 (Danilo): o tema da app força o título branco
        // (sobreBarraTopo); com o fundo claro não se lia — cor explícita.
        iconTheme: IconThemeData(color: tema.texto),
        titleTextStyle: Theme.of(context).appBarTheme.titleTextStyle?.copyWith(color: tema.texto) ??
            TextStyle(color: tema.texto, fontSize: 20, fontWeight: FontWeight.w700),
        title: Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(
            padding: const EdgeInsets.only(bottom: 24),
            children: [
              SizedBox(
                key: const Key('gfc_palco3d'),
                height: (largura * 0.9).clamp(280.0, 460.0),
                child: CamisolaGfcFicha.palco3dLigado
                    ? Camisola3dVista(
                        caminho: _caminho3d,
                        estado: {'kit': _kit, 'nome': esc.nomeLimpo, 'numero': esc.numeroLimpo},
                        aoReceber: (_) {},
                      )
                    : Image.network(p.photoUrl, fit: BoxFit.contain,
                        errorBuilder: (_, __, ___) => const SizedBox.shrink()),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (_temOutroKit) ...[
                      _kits(context),
                      const SizedBox(height: 16),
                    ],
                    Text(eur(unidade),
                        key: const Key('gfc_preco'),
                        style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: tema.texto)),
                    if (esc.comNome || esc.comNumero)
                      Text(
                        [
                          '${'Camisola'.tr} ${eur(p.price)}',
                          if (esc.comNome) '${'nome'.tr} ${eur(esc.extraNome)}',
                          if (esc.comNumero) '${'número'.tr} ${eur(esc.extraNumero)}',
                        ].join(' + '),
                        style: TextStyle(fontSize: 13, color: tema.textoSecundario),
                      ),
                    const SizedBox(height: 18),
                    _titulo(context, 'Tamanho'.tr),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final t in _tamanhos)
                          ChoiceChip(
                            key: Key('gfc_tamanho_$t'),
                            label: Text(t),
                            selected: _tamanho == t,
                            selectedColor: tema.marcaSuave,
                            labelStyle: TextStyle(
                                fontWeight: FontWeight.w700,
                                color: _tamanho == t ? tema.marcaTexto : tema.texto),
                            onSelected: (_) => setState(() => _tamanho = t),
                          ),
                      ],
                    ),
                    if (esc.temPersonalizacao) ...[
                      const SizedBox(height: 18),
                      _personalizacao(context, esc),
                    ],
                    const SizedBox(height: 16),
                    Text('As camisolas personalizadas chegam em 2 a 4 semanas.'.tr,
                        style: TextStyle(fontSize: 12, color: tema.textoSecundario)),
                    const SizedBox(height: 4),
                    Text('Tens 14 dias para devolver, exceto camisolas personalizadas com nome ou número.'.tr,
                        style: TextStyle(fontSize: 12, color: tema.textoSecundario)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          decoration: BoxDecoration(
            color: tema.superficie,
            border: Border(top: BorderSide(color: tema.divisor)),
          ),
          child: Row(
            children: [
              _quantidade(context),
              const SizedBox(width: 12),
              Expanded(
                child: BoraPrimaryButton(
                  key: const Key('gfc_adicionar'),
                  label: _aCarregar
                      ? 'A carregar…'.tr
                      : !esc.pronta
                          ? 'Indisponível de momento'.tr
                          : 'Adicionar ao carrinho · {0} €'
                              .trArgs([total.toStringAsFixed(2).replaceAll('.', ',')]),
                  icon: Icons.add_shopping_cart,
                  onPressed: esc.valida ? _adicionar : null,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _titulo(BuildContext context, String t) => Text(t,
      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: context.tema.texto));

  Widget _kits(BuildContext context) {
    final tema = context.tema;
    final loja = context.read<RestaurantStore>()
        .partnerProductsForRestaurant(widget.product.restaurantId);
    String nomeDe(String id, String padrao) =>
        id == widget.product.id ? widget.product.name : (loja.where((p) => p.id == id).firstOrNull?.name ?? padrao);
    Widget opcao(String kit, String id, String padrao) {
      final sel = _kit == kit;
      return InkWell(
        key: Key('gfc_kit_$kit'),
        borderRadius: BorderRadius.circular(12),
        onTap: () => setState(() => _kit = kit),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: sel ? tema.marcaSuave : tema.superficie,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: sel ? tema.marca : tema.divisor, width: sel ? 1.6 : 1),
          ),
          child: Row(children: [
            Icon(sel ? Icons.radio_button_checked : Icons.radio_button_off,
                size: 20, color: sel ? tema.marca : tema.textoSuave),
            const SizedBox(width: 8),
            Expanded(
              child: Text(nomeDe(id, padrao),
                  style: TextStyle(fontWeight: FontWeight.w600, color: tema.texto)),
            ),
          ]),
        ),
      );
    }

    return Column(children: [
      opcao('principal', kGfcCamisolaPrincipal, 'Camisola principal'.tr),
      const SizedBox(height: 8),
      opcao('gr', kGfcCamisolaGr, 'Camisola de guarda-redes'.tr),
    ]);
  }

  Widget _personalizacao(BuildContext context, CamisolaGfcEscolha esc) {
    final tema = context.tema;
    final comTudo = esc.precoUnidade(_produto.price) +
        (esc.comNome ? 0 : esc.extraNome) +
        (esc.comNumero ? 0 : esc.extraNumero);
    InputDecoration deco(String rotulo, String? erro) => InputDecoration(
          labelText: rotulo,
          errorText: erro,
          filled: true,
          fillColor: tema.superficie,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SwitchListTile.adaptive(
          key: const Key('gfc_personalizar'),
          contentPadding: EdgeInsets.zero,
          value: _personalizar,
          activeTrackColor: tema.marca,
          title: Text(
            'Personalização: nome +{0}, número +{1}'.trArgs([eur(esc.extraNome), eur(esc.extraNumero)]),
            style: TextStyle(fontWeight: FontWeight.w700, color: tema.texto),
          ),
          onChanged: (v) => setState(() => _personalizar = v),
        ),
        if (_personalizar) ...[
          const SizedBox(height: 6),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (esc.grupoNome != null)
                Expanded(
                  flex: 3,
                  child: TextField(
                    key: const Key('gfc_nome'),
                    controller: _nome,
                    maxLength: esc.grupoNome!.inputMaxLen ?? 12,
                    textCapitalization: TextCapitalization.characters,
                    inputFormatters: [_Maiusculas()],
                    style: TextStyle(color: tema.texto, letterSpacing: 1),
                    decoration: deco('Nome nas costas'.tr,
                        esc.nomeValido ? null : 'Só letras, até 12.'.tr),
                  ),
                ),
              if (esc.grupoNome != null && esc.grupoNumero != null) const SizedBox(width: 10),
              if (esc.grupoNumero != null)
                Expanded(
                  flex: 2,
                  child: TextField(
                    key: const Key('gfc_numero'),
                    controller: _numero,
                    maxLength: 2,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    style: TextStyle(color: tema.texto),
                    decoration: deco('Número'.tr,
                        esc.numeroValido ? null : 'De 0 a 99.'.tr),
                  ),
                ),
            ],
          ),
        ],
        Text(
          'Nome até 12 letras (+{0}) e número de 0 a 99 (+{1}). Podes pôr só um dos dois. Camisola com nome e número: {2}.'
              .trArgs([eur(esc.extraNome), eur(esc.extraNumero), eur(comTudo)]),
          style: TextStyle(fontSize: 12, color: tema.textoSecundario),
        ),
      ],
    );
  }

  Widget _quantidade(BuildContext context) {
    final tema = context.tema;
    return Container(
      decoration: BoxDecoration(
        border: Border.all(color: tema.divisor),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        IconButton(
          key: const Key('gfc_menos'),
          tooltip: 'Menos'.tr,
          icon: Icon(Icons.remove, color: tema.texto),
          onPressed: _qtd > 1 ? () => setState(() => _qtd--) : null,
        ),
        Text('$_qtd',
            key: const Key('gfc_qtd'),
            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16, color: tema.texto)),
        IconButton(
          key: const Key('gfc_mais'),
          tooltip: 'Mais'.tr,
          icon: Icon(Icons.add, color: tema.texto),
          onPressed: _qtd < 20 ? () => setState(() => _qtd++) : null,
        ),
      ]),
    );
  }
}

class _Maiusculas extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) =>
      newValue.copyWith(text: newValue.text.toUpperCase());
}
