import '../utils/io_compat.dart';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../utils/safe_image_picker.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../auth/auth_store.dart';
import '../config/allergens.dart';
import '../config/app_colors.dart';
import '../config/bora_tema.dart';
import '../models/etiquetas_dieta.dart';
import '../models/partner_product.dart';
import '../models/restaurant_model.dart';
import '../services/partner_price_rules.dart';
import '../services/weight_portions.dart';
import '../stores/partner_product_store.dart';
import '../stores/restaurant_store.dart';
import '../widgets/descricao_ia_cartao.dart';
import '../widgets/dias_semana_seletor.dart';
import '../widgets/etiquetas_menu_editor.dart';
import '../widgets/promocao_parceiro_form.dart';

import '../l10n/tr.dart';
/// Sentinel do dropdown de categoria — seleciona-lo abre o campo livre para
/// criar uma categoria nova (BUG 1, 2026-07-17).
const String _kNewCategorySentinel = '__nova_categoria__';

/// Criar OU editar um produto do parceiro.
///
/// 2026-09-14 (missão parceiro-edita-preco): o dono da Sabores de Casa não
/// tinha onde mudar preço, nome ou descrição de um produto já criado. O mesmo
/// ecrã passa a abrir em modo de edição quando recebe [product] — reaproveita
/// a foto (câmara/galeria/URL), a categoria e os alergénios.
///
/// Regra de preço (lojas parceiras): o parceiro escreve o preço de balcão —
/// "Preço que recebes" — e a app soma a comissão por cima, sozinha, através de
/// [PartnerPriceRules]. Gravam-se as duas colunas: `partner_shelf_price` (o
/// que ele escreveu) e `price` (o que o cliente vê). Antes gravava-se o número
/// escrito directamente em `price`, e o parceiro recebia menos 14 % sem saber.
class AddProductScreen extends StatefulWidget {
  const AddProductScreen({super.key, required this.restaurant, this.product});

  final RestaurantModel restaurant;

  /// Produto a editar; null = criar novo.
  final PartnerProduct? product;

  bool get isEditing => product != null;

  @override
  State<AddProductScreen> createState() => _AddProductScreenState();
}

class _AddProductScreenState extends State<AddProductScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _descriptionController;
  late final TextEditingController _priceController;
  late final TextEditingController _newCategoryController;
  bool _isAvailable = true;
  bool _isSaving = false;

  // Venda ao peso (2026-09-18): ligado, o campo do preço passa a ser o preço
  // por quilo que o parceiro recebe; a app monta as porções sozinha
  // (WeightPortions + set_product_weight_pricing no servidor).
  bool _soldByWeight = false;

  // BUG 1 (2026-07-17): categoria do produto — dropdown com as categorias já
  // usadas por esta loja + opção de criar uma nova.
  String? _selectedCategoryOption;

  // B6 (2026-06-12): alergénios UE 1169/2011 selecionados pelo parceiro.
  final Set<String> _selectedAllergens = {};
  // Adendo 4 · item 5 (29/10/2026): etiquetas do menu (vegetariano, picante,
  // sem glúten). `_dietTagsInicial` serve para só gravar se o parceiro mexeu.
  List<String> _dietTags = const [];
  List<String> _dietTagsInicial = const [];
  // nota-90 B17: muda quando a IA de menu aprova etiquetas, para o editor
  // voltar a ler as etiquetas novas.
  int _versaoEtiquetas = 0;
  // Parte 5 (rodada 2) — farmácia: produto exige receita médica.
  bool _requiresPrescription = false;
  // Prato do dia (21/12/2026): dias em que o prato se pede (vazio = todos).
  // `_diasSemanaInicial` serve para só gravar se o dono mexeu.
  List<int> _diasSemana = const [];
  List<int> _diasSemanaInicial = const [];

  File? _selectedImage;
  String? _existingImageUrl;
  bool _uploading = false;

  // Regra de preço da plataforma (lida do servidor ao abrir o ecrã, para
  // acompanhar sempre a percentagem em vigor). Só interessa a lojas parceiras.
  PartnerPriceRules? _rules;
  bool _rulesLoading = false;

  bool get _isPartnerStore => widget.restaurant.isPartner;

  /// 14/11/2026 (farmácias, bloco 2.2): na farmácia o preço do cliente é o preço
  /// do catálogo e a farmácia recebe o valor inteiro — o número escrito grava-se
  /// igual em `price` e em `partner_shelf_price`, sem a regra de balcão.
  bool get _isFarmacia =>
      widget.restaurant.category == BusinessCategory.pharmacy;

  /// Lojas parceiras que usam a regra de balcão ([PartnerPriceRules]).
  bool get _usaRegraDeBalcao => _isPartnerStore && !_isFarmacia;

  @override
  void initState() {
    super.initState();
    final product = widget.product;
    _nameController = TextEditingController(text: product?.name ?? '');
    _descriptionController =
        TextEditingController(text: product?.description ?? '');
    _priceController = TextEditingController(
      text: product == null ? '' : _initialPriceText(product),
    );
    _newCategoryController = TextEditingController();
    if (product != null) {
      _isAvailable = product.isAvailable;
      _soldByWeight = product.soldByWeight;
      _selectedAllergens.addAll(product.allergens);
      _dietTags = List<String>.of(product.dietTags);
      _dietTagsInicial = List<String>.of(product.dietTags);
      _diasSemana = List<int>.of(product.diasSemana);
      _diasSemanaInicial = List<int>.of(product.diasSemana);
      if (product.photoUrl.trim().isNotEmpty) {
        _existingImageUrl = product.photoUrl;
      }
      _preselectCategory(product.category.trim());
    }
    if (_usaRegraDeBalcao) _loadRules();
  }

  /// Campo do preço pré-preenchido com o balcão; se o produto antigo ainda não
  /// tiver balcão gravado, cai para o preço actual (numa loja parceira isso
  /// é o preço que o cliente vê — o parceiro confirma-o ao guardar).
  String _initialPriceText(PartnerProduct product) {
    // Ao peso, o campo é o preço por quilo (o que o parceiro recebe).
    if (product.soldByWeight && product.shelfPricePerKg != null) {
      return product.shelfPricePerKg!.toStringAsFixed(2).replaceAll('.', ',');
    }
    final value = _usaRegraDeBalcao
        ? (product.partnerShelfPrice ?? product.price)
        : product.price;
    return value.toStringAsFixed(2).replaceAll('.', ',');
  }

  /// Em edição, a categoria actual do produto aparece já escolhida no
  /// dropdown; se por acaso não estiver entre as da loja, vai para o campo livre.
  void _preselectCategory(String category) {
    if (category.isEmpty) return;
    final existing = _existingCategories;
    if (existing.contains(category)) {
      _selectedCategoryOption = category;
    } else {
      _selectedCategoryOption = _kNewCategorySentinel;
      _newCategoryController.text = category;
    }
  }

  Future<void> _loadRules() async {
    setState(() => _rulesLoading = true);
    final rules = await PartnerPriceRules.load(
      appMarkupPct: widget.restaurant.appMarkupPct,
    );
    if (!mounted) return;
    // 15/10/2026: sem sessão a leitura vem vazia — não é falta de rede nem
    // de percentagens, é preciso entrar outra vez.
    if (rules == null && AuthStore.falhaPorSessao()) {
      context.read<AuthStore>().terminarSessaoCaida();
      return;
    }
    setState(() {
      _rules = rules;
      _rulesLoading = false;
    });
  }

  /// Categorias distintas já usadas pelos produtos desta loja (ordem alfabética).
  List<String> get _existingCategories {
    final products = context
        .read<PartnerProductStore>()
        .productsForRestaurant(widget.restaurant.id);
    final set = <String>{};
    for (final product in products) {
      final category = product.category.trim();
      if (category.isNotEmpty) set.add(category);
    }
    final list = set.toList()..sort();
    return list;
  }

  /// Categoria final a gravar: a selecionada no dropdown, ou o texto livre
  /// quando a loja não tem categorias ainda / o parceiro escolheu criar nova.
  String _resolveCategory(List<String> existingCategories) {
    if (existingCategories.isEmpty ||
        _selectedCategoryOption == _kNewCategorySentinel) {
      return _newCategoryController.text.trim();
    }
    return _selectedCategoryOption?.trim() ?? '';
  }

  @override
  void dispose() {
    _nameController.dispose();
    _descriptionController.dispose();
    _priceController.dispose();
    _newCategoryController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_isSaving) return;
    final form = _formKey.currentState;
    if (form == null || !form.validate()) {
      return;
    }

    final parsedPrice = _parsePrice(_priceController.text);
    if (parsedPrice == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Introduza um preço válido.'.tr)),
      );
      return;
    }

    // Loja parceira: o número escrito é o balcão; o preço do cliente vem da
    // regra da plataforma. Sem a regra lida do servidor não se grava — antes
    // recusar do que gravar um preço que engana o parceiro.
    double priceToSave = parsedPrice;
    double? shelfToSave;
    if (_isFarmacia) {
      // Farmácia: o cliente paga este preço e a farmácia recebe-o inteiro.
      shelfToSave = parsedPrice;
    } else if (_isPartnerStore) {
      final rules = _rules;
      if (rules == null) {
        if (AuthStore.falhaPorSessao()) {
          context.read<AuthStore>().terminarSessaoCaida();
          return;
        }
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Não foi possível ler as percentagens da plataforma. Verifica a ligação e tenta outra vez.'.tr),
          ),
        );
        if (!_rulesLoading) _loadRules();
        return;
      }
      shelfToSave = parsedPrice;
      priceToSave = rules.appPriceFromShelf(parsedPrice);
    }

    // Ao peso: o número escrito é o preço por quilo. O produto grava-se com a
    // porção base (200 g) e logo a seguir o servidor monta as porções e fixa
    // o preço final — set_product_weight_pricing é a única verdade.
    if (_soldByWeight) {
      if (parsedPrice <= 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Indica o preço por quilo.'.tr)),
        );
        return;
      }
      final rules = _usaRegraDeBalcao ? _rules : null;
      priceToSave = WeightPortions.clientPriceFor(
          parsedPrice, WeightPortions.kBaseGrams, rules);
      shelfToSave = _isPartnerStore
          ? ((parsedPrice * WeightPortions.kBaseGrams / 1000 * 100).round() /
              100)
          : null;
    }

    final category = _resolveCategory(_existingCategories);
    if (category.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Indica a categoria do produto.'.tr)),
      );
      return;
    }

    setState(() => _isSaving = true);

    final imageUrl = await _uploadImage();
    if (_selectedImage != null && imageUrl == null) {
      if (mounted) setState(() => _isSaving = false);
      return;
    }
    if (!mounted) return;

    final store = context.read<PartnerProductStore>();
    final restaurantStore = context.read<RestaurantStore>();
    final editing = widget.product;
    try {
      String savedProductId;
      if (editing != null) {
        final ok = await store.updateProduct(
          restaurantId: widget.restaurant.id,
          productId: editing.id,
          name: _nameController.text,
          description: _descriptionController.text,
          price: priceToSave,
          partnerShelfPrice: shelfToSave,
          // Vazio = mantém a foto actual (o store trata assim).
          photoUrl: imageUrl,
          isAvailable: _isAvailable,
          category: category,
          allergens: _selectedAllergens.toList(),
        );
        if (!ok) {
          throw StateError('o servidor não aceitou a alteração');
        }
        savedProductId = editing.id;
      } else {
        final created = await store.addProduct(
          restaurantId: widget.restaurant.id,
          name: _nameController.text,
          description: _descriptionController.text,
          price: priceToSave,
          partnerShelfPrice: shelfToSave,
          photoUrl: imageUrl ?? '',
          isAvailable: _isAvailable,
          category: category,
          allergens: _selectedAllergens.toList(),
          requiresPrescription: _requiresPrescription,
        );
        savedProductId = created.id;
      }

      // Venda ao peso: liga/desliga no servidor (colunas + grupo das porções).
      // Só se chama quando há algo a mudar: ligado agora, ou estava ligado e
      // desligou-se — um produto normal a ser editado não passa por aqui.
      final wasByWeight = editing?.soldByWeight ?? false;
      if (_soldByWeight || wasByWeight) {
        final res = await WeightPortions.apply(
          productId: savedProductId,
          soldByWeight: _soldByWeight,
          shelfPricePerKg: _soldByWeight ? parsedPrice : null,
        );
        if (res['success'] != true) {
          throw StateError('o servidor não montou as porções');
        }
        restaurantStore.applyWeightPricingLocally(
          restaurantId: widget.restaurant.id,
          productId: savedProductId,
          soldByWeight: _soldByWeight,
          shelfPricePerKg: _soldByWeight ? parsedPrice : null,
          price: (res['price'] as num?)?.toDouble(),
          partnerShelfPrice: (res['partner_shelf_price'] as num?)?.toDouble(),
        );
      }
      // Etiquetas do menu: só grava se o parceiro mexeu nelas. Uma falha aqui
      // não desfaz o produto (preço e nome já ficaram guardados): avisa-se.
      if (widget.restaurant.category == BusinessCategory.restaurant &&
          !listEquals(normalizarEtiquetas(_dietTags),
              normalizarEtiquetas(_dietTagsInicial))) {
        final ok = await restaurantStore.guardarEtiquetasDoProduto(
          restaurantId: widget.restaurant.id,
          productId: savedProductId,
          etiquetas: _dietTags,
        );
        if (!ok && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
              content: Text(
                  'O produto ficou guardado, mas não foi possível guardar as etiquetas.'.tr)));
        }
      }
      // Prato do dia (21/12/2026): só grava se o dono mexeu nos dias. Uma
      // falha aqui não desfaz o produto: avisa-se.
      if (widget.restaurant.category == BusinessCategory.restaurant &&
          !listEquals(_diasSemana, _diasSemanaInicial)) {
        final ok = await restaurantStore.guardarDiasDoProduto(
          restaurantId: widget.restaurant.id,
          productId: savedProductId,
          dias: _diasSemana,
        );
        if (!ok && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
              content: Text(
                  'O produto ficou guardado, mas não foi possível guardar os dias da semana.')));
        }
      }
    } catch (error) {
      if (mounted && await AuthStore.sessaoCaiu(error)) {
        if (mounted) context.read<AuthStore>().terminarSessaoCaida();
        return;
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Não foi possível guardar o produto: {0}'.trArgs([error]))),
        );
      }
      if (mounted) {
        setState(() => _isSaving = false);
      }
      return;
    }

    if (!mounted) return;

    setState(() => _isSaving = false);
    Navigator.of(context).pop(true);
  }

  Future<void> _takePhoto() async {
    try {
      final photo = await SafeImagePicker.pickImage(
        source: ImageSource.camera,
        maxWidth: 1200,
        imageQuality: 85,
      );
      if (photo == null) return;
      if (!mounted) return;
      setState(() {
        _selectedImage = File(photo.path);
        _existingImageUrl = null;
      });
    } catch (e) {
      debugPrint('[AddProduct] takePhoto: $e');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Não foi possível abrir a câmara.'.tr),
          backgroundColor: context.tema.erroVivo,
        ),
      );
    }
  }

  Future<void> _pickFromGallery() async {
    try {
      final photo = await SafeImagePicker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 1200,
        imageQuality: 85,
      );
      if (photo == null) return;
      if (!mounted) return;
      setState(() {
        _selectedImage = File(photo.path);
        _existingImageUrl = null;
      });
    } catch (e) {
      debugPrint('[AddProduct] pickFromGallery: $e');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Não foi possível abrir a galeria.'.tr),
          backgroundColor: context.tema.erroVivo,
        ),
      );
    }
  }

  Future<void> _showUrlDialog() async {
    final ctrl = TextEditingController(text: _existingImageUrl ?? '');
    final url = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Colar URL da imagem'.tr),
        content: TextField(
          controller: ctrl,
          keyboardType: TextInputType.url,
          decoration: const InputDecoration(
            hintText: 'https://...',
            isDense: true,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('Cancelar'.tr),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: Text('Usar URL'.tr),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (url != null && url.isNotEmpty) {
      setState(() {
        _existingImageUrl = url;
        _selectedImage = null;
      });
    }
  }

  Future<String?> _uploadImage() async {
    if (_selectedImage == null) return _existingImageUrl;
    if (mounted) setState(() => _uploading = true);
    try {
      final ts = DateTime.now().millisecondsSinceEpoch;
      final ext = _selectedImage!.path.split('.').last.toLowerCase();
      final fileName = 'products/$ts.$ext';
      final bytes = await _selectedImage!.readAsBytes();

      await Supabase.instance.client.storage
          .from('product-images')
          .uploadBinary(
            fileName,
            bytes,
            fileOptions: FileOptions(
              contentType: 'image/$ext',
              upsert: false,
            ),
          );

      return Supabase.instance.client.storage
          .from('product-images')
          .getPublicUrl(fileName);
    } catch (e) {
      debugPrint('[AddProduct] upload error: $e');
      if (!mounted) return null;
      if (await AuthStore.sessaoCaiu(e)) {
        if (mounted) context.read<AuthStore>().terminarSessaoCaida();
        return null;
      }
      if (!mounted) return null;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Erro a enviar foto: {0}'.trArgs([e])),
          backgroundColor: context.tema.erroVivo,
        ),
      );
      return null;
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  /// Duas linhas por baixo do preço, actualizadas a cada tecla:
  ///   Recebes: 8,00 €   O cliente vê: 9,33 €
  /// Sem jargão — o parceiro nunca faz contas nem vê percentagens.
  Widget _buildPricePreview(ThemeData theme) {
    final subtle = theme.textTheme.bodySmall?.color;
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: _priceController,
      builder: (context, value, _) {
        final rules = _rules;
        if (rules == null) {
          if (_rulesLoading) {
            return Text('A preparar o preço para o cliente…'.tr,
                style: theme.textTheme.bodySmall?.copyWith(color: subtle));
          }
          return Row(
            children: [
              Expanded(
                child: Text(
                  'Não foi possível ler as percentagens da plataforma.'.tr,
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: context.tema.erro),
                ),
              ),
              TextButton(
                onPressed: _rulesLoading ? null : _loadRules,
                child: Text('Tentar outra vez'.tr),
              ),
            ],
          );
        }
        final shelf = _parsePrice(value.text);
        if (shelf == null || shelf < 0) {
          return Text('Escreve o preço de balcão para veres o que o cliente paga.'.tr,
              style: theme.textTheme.bodySmall?.copyWith(color: subtle));
        }
        final clientPrice = rules.appPriceFromShelf(shelf);
        final strong = theme.textTheme.bodyMedium
            ?.copyWith(fontWeight: FontWeight.w600);
        return Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: context.tema.marca.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Recebes: {0}'.trArgs([formatEurPt(shelf)]), style: strong),
              const SizedBox(height: 2),
              Text('O cliente vê: {0}'.trArgs([formatEurPt(clientPrice)]),
                  style: strong),
            ],
          ),
        );
      },
    );
  }

  /// Venda ao peso: "Recebes X por kg / o cliente vê Y por kg" e as cinco
  /// porções com o preço que o cliente paga em cada uma. Loja parceira usa
  /// as percentagens da plataforma ([_rules]); loja não parceira mostra o
  /// preço puro (o markup de mercado é aplicado em runtime, como sempre).
  Widget _buildWeightPreview(ThemeData theme) {
    final subtle = theme.textTheme.bodySmall?.color;
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: _priceController,
      builder: (context, value, _) {
        if (_usaRegraDeBalcao && _rules == null) {
          if (_rulesLoading) {
            return Text('A preparar o preço para o cliente…'.tr,
                style: theme.textTheme.bodySmall?.copyWith(color: subtle));
          }
          return Row(
            children: [
              Expanded(
                child: Text(
                  'Não foi possível ler as percentagens da plataforma.'.tr,
                  style: theme.textTheme.bodySmall?.copyWith(color: subtle),
                ),
              ),
              TextButton(
                onPressed: _rulesLoading ? null : _loadRules,
                child: Text('Tentar outra vez'.tr),
              ),
            ],
          );
        }
        final perKg = _parsePrice(value.text);
        if (perKg == null || perKg <= 0) {
          return Text('Escreve o preço do quilo para veres as porções.'.tr,
              style: theme.textTheme.bodySmall?.copyWith(color: subtle));
        }
        final rules = _usaRegraDeBalcao ? _rules : null;
        final clientPerKg = WeightPortions.clientPriceFor(perKg, 1000, rules);
        final portions = WeightPortions.preview(perKg, rules);
        final strong = theme.textTheme.bodyMedium
            ?.copyWith(fontWeight: FontWeight.w600);
        return Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: context.tema.marca.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Recebes: {0} por kg'.trArgs([formatEurPt(perKg)]), style: strong),
              const SizedBox(height: 2),
              Text('O cliente vê: {0} por kg'.trArgs([formatEurPt(clientPerKg)]),
                  style: strong),
              const SizedBox(height: 6),
              for (final p in portions)
                Text('${p.label} — ${formatEurPt(p.price)}',
                    style: theme.textTheme.bodySmall?.copyWith(color: subtle)),
            ],
          ),
        );
      },
    );
  }

  /// BUG 1 (2026-07-17): campo de categoria — dropdown com as categorias já
  /// usadas por esta loja + "Criar nova categoria"; se a loja ainda não tiver
  /// nenhuma, mostra logo o campo livre. Obrigatório.
  Widget _buildCategorySection() {
    final existingCategories = _existingCategories;
    final showFreeText = existingCategories.isEmpty ||
        _selectedCategoryOption == _kNewCategorySentinel;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Categoria'.tr,
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
        ),
        const SizedBox(height: 8),
        if (existingCategories.isNotEmpty)
          DropdownButtonFormField<String>(
            value: _selectedCategoryOption,
            decoration: InputDecoration(
              labelText: 'Categoria do produto'.tr,
              prefixIcon: Icon(Icons.category_outlined),
            ),
            hint: Text('Escolhe a categoria'.tr),
            items: [
              for (final category in existingCategories)
                DropdownMenuItem(value: category, child: Text(category)),
              DropdownMenuItem(
                value: _kNewCategorySentinel,
                child: Text('+ Criar nova categoria'.tr),
              ),
            ],
            onChanged: (value) =>
                setState(() => _selectedCategoryOption = value),
          ),
        if (showFreeText) ...[
          if (existingCategories.isNotEmpty) const SizedBox(height: 12),
          TextFormField(
            controller: _newCategoryController,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              labelText: 'Nome da categoria'.tr,
              hintText: 'Ex.: Pizzas, Sobremesas, Bebidas...'.tr,
              prefixIcon: Icon(Icons.new_label_outlined),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildPhotoSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Foto do produto'.tr,
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
        ),
        const SizedBox(height: 8),
        if (_selectedImage != null)
          Stack(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(context.tema.raioSm),
                child: Image(
                  image: boraLocalImage(_selectedImage!.path),
                  height: 180,
                  width: double.infinity,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => Container(
                    height: 180,
                    color: context.tema.pedra200,
                    child: Icon(
                      Icons.broken_image,
                      size: 60,
                      color: context.tema.pedra500,
                    ),
                  ),
                ),
              ),
              Positioned(
                top: 8,
                right: 8,
                child: IconButton(
                  tooltip: 'Remover foto'.tr,
                  icon: CircleAvatar(
                    backgroundColor: context.tema.pelicula,
                    child: const Icon(Icons.close, color: Colors.white, size: 20),
                  ),
                  onPressed: () {
                    if (mounted) setState(() => _selectedImage = null);
                  },
                ),
              ),
            ],
          )
        else if (_existingImageUrl != null && _existingImageUrl!.isNotEmpty)
          Stack(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(context.tema.raioSm),
                child: Image.network(
                  _existingImageUrl!,
                  height: 180,
                  width: double.infinity,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => Container(
                    height: 180,
                    color: context.tema.pedra200,
                    child: Icon(
                      Icons.broken_image,
                      size: 60,
                      color: context.tema.pedra500,
                    ),
                  ),
                ),
              ),
              Positioned(
                top: 8,
                right: 8,
                child: IconButton(
                  tooltip: 'Remover foto'.tr,
                  icon: CircleAvatar(
                    backgroundColor: context.tema.pelicula,
                    child: const Icon(Icons.close, color: Colors.white, size: 20),
                  ),
                  onPressed: () {
                    if (mounted) setState(() => _existingImageUrl = null);
                  },
                ),
              ),
            ],
          )
        else
          Container(
            height: 180,
            decoration: BoxDecoration(
              color: context.tema.pedra200,
              borderRadius: BorderRadius.circular(context.tema.raioSm),
            ),
            child: Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.image_outlined, size: 60, color: context.tema.pedra500),
                  SizedBox(height: 8),
                  Text('Sem foto'.tr, style: TextStyle(color: context.tema.pedra500)),
                ],
              ),
            ),
          ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: ElevatedButton.icon(
                onPressed: _uploading ? null : _takePhoto,
                icon: const Icon(Icons.camera_alt),
                label: Text('Tirar foto'.tr),
                style: ElevatedButton.styleFrom(
                  backgroundColor: context.tema.acao,
                  foregroundColor: context.tema.sobreAcao,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: ElevatedButton.icon(
                onPressed: _uploading ? null : _pickFromGallery,
                icon: const Icon(Icons.photo_library),
                label: Text('Galeria'.tr),
                style: ElevatedButton.styleFrom(
                  backgroundColor: context.tema.acao,
                  foregroundColor: context.tema.sobreAcao,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Center(
          child: TextButton.icon(
            onPressed: _uploading ? null : _showUrlDialog,
            icon: const Icon(Icons.link, size: 18),
            label: Text('Ou colar URL'.tr),
          ),
        ),
        if (_uploading) ...[
          const SizedBox(height: 8),
          const LinearProgressIndicator(),
          Center(
            child: Padding(
              padding: EdgeInsets.only(top: 4),
              child: Text(
                'A enviar imagem...'.tr,
                style: TextStyle(fontSize: 12, color: context.tema.pedra500),
              ),
            ),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      backgroundColor: context.tema.superficie,
      appBar: AppBar(
        title: Text(
          widget.isEditing ? 'Editar produto'.tr : 'Adicionar produto'.tr,
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        backgroundColor: context.tema.barraTopo,
        foregroundColor: context.tema.sobreBarraTopo,
        elevation: 0,
        flexibleSpace: const DecoratedBox(
          decoration: BoxDecoration(gradient: AppColors.headerGradient),
        ),
      ),
      body: SafeArea(
        child: GestureDetector(
          onTap: () => FocusScope.of(context).unfocus(),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.isEditing
                        ? 'Editar {0}'.trArgs([widget.product!.name])
                        : 'Novo produto para {0}'.trArgs([widget.restaurant.name]),
                    style: theme.textTheme.titleMedium,
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _nameController,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: InputDecoration(
                      labelText: 'Nome do produto'.tr,
                      prefixIcon: Icon(Icons.short_text),
                    ),
                    validator: (value) {
                      if (value == null || value.trim().isEmpty) {
                        return 'Escreve o nome do produto'.tr;
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _descriptionController,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: InputDecoration(
                      labelText: 'Descrição'.tr,
                      prefixIcon: Icon(Icons.notes_outlined),
                    ),
                    minLines: 2,
                    maxLines: 4,
                    validator: (value) {
                      if (value == null || value.trim().isEmpty) {
                        return 'Descreva o produto'.tr;
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 16),
                  // Venda ao peso: fruta, legumes, carne, queijo… O parceiro
                  // escreve o preço do quilo e a app faz as porções sozinha.
                  // 14/11/2026: a farmácia não vende ao peso (as porções do
                  // servidor usam a regra de balcão das outras lojas).
                  if (!_isFarmacia || _soldByWeight)
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: Text('Vendido ao peso'.tr),
                    subtitle: Text(
                        'Escreves o preço do quilo; o cliente escolhe 200 g, 300 g, 400 g, meio quilo ou 1 kg.'.tr),
                    value: _soldByWeight,
                    onChanged: (v) => setState(() => _soldByWeight = v),
                  ),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: _priceController,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                      labelText: _soldByWeight
                          ? (_isPartnerStore
                              ? 'Preço por kg que recebes'.tr
                              : 'Preço por kg'.tr)
                          : (_usaRegraDeBalcao ? 'Preço que recebes'.tr : 'Preço'.tr),
                      helperText: _soldByWeight
                          ? 'O preço do quilo. As porções e o preço para o cliente são calculados sozinhos.'.tr
                          : (_isFarmacia
                              ? 'O cliente paga este preço e a farmácia recebe o valor inteiro.'.tr
                              : (_isPartnerStore
                                  ? 'O preço de balcão da tua loja. A app soma a comissão por cima, sozinha.'.tr
                                  : null)),
                      helperMaxLines: 2,
                      prefixIcon: const Icon(Icons.euro),
                    ),
                    validator: (value) {
                      if (value == null || value.trim().isEmpty) {
                        return 'Indica o preço'.tr;
                      }
                      final parsed = _parsePrice(value);
                      if (parsed == null || parsed < 0) {
                        return 'Preço inválido'.tr;
                      }
                      if (_soldByWeight && parsed <= 0) {
                        return 'Indica o preço por quilo'.tr;
                      }
                      return null;
                    },
                  ),
                  if (_soldByWeight) ...[
                    const SizedBox(height: 8),
                    _buildWeightPreview(theme),
                  ] else if (_usaRegraDeBalcao) ...[
                    const SizedBox(height: 8),
                    _buildPricePreview(theme),
                  ],
                  const SizedBox(height: 16),
                  _buildCategorySection(),
                  const SizedBox(height: 16),
                  // Parte 5 (rodada 2) — alergénios (comida) SÓ para restaurante.
                  // Uma farmácia/loja não vê declaração de alergénios de comida.
                  if (widget.restaurant.category ==
                      BusinessCategory.restaurant) ...[
                    Text(
                      'Alergénios'.tr,
                      style: theme.textTheme.bodyMedium
                          ?.copyWith(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Seleciona os alergénios presentes neste produto (Reg. UE 1169/2011).'.tr,
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: context.tema.textoSuave),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final entry in kAllergenLabels.entries)
                          FilterChip(
                            label: Text(entry.value.tr,
                                style: const TextStyle(fontSize: 12)),
                            selected: _selectedAllergens.contains(entry.key),
                            onSelected: (sel) => setState(() {
                              if (sel) {
                                _selectedAllergens.add(entry.key);
                              } else {
                                _selectedAllergens.remove(entry.key);
                              }
                            }),
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                  ],
                  // Etiquetas do menu (adendo 4 · item 5): só restaurantes.
                  if (widget.restaurant.category ==
                      BusinessCategory.restaurant) ...[
                    // nota-90 B17 (06/12/2026): descrição e etiquetas
                    // sugeridas pela IA, que o parceiro aprova.
                    if (widget.product != null) ...[
                      DescricaoIaCartao(
                        productId: widget.product!.id,
                        restaurantId: widget.restaurant.id,
                        aoAprovar: (descricao, etiquetas) => setState(() {
                          _descriptionController.text = descricao;
                          _dietTags = List<String>.of(etiquetas);
                          _dietTagsInicial = List<String>.of(etiquetas);
                          _versaoEtiquetas++;
                        }),
                      ),
                      const SizedBox(height: 12),
                    ],
                    EtiquetasMenuEditor(
                      key: ValueKey('etiquetas_$_versaoEtiquetas'),
                      inicial: _dietTags,
                      productId: widget.product?.id,
                      aoMudar: (v) => _dietTags = v,
                    ),
                    const SizedBox(height: 16),
                  ],
                  // Parte 5 (rodada 2) — farmácia: marca produtos que exigem
                  // receita médica (badge no cliente; só OTC devem ser vendidos).
                  // Só ao criar: o modelo em memória não carrega esta coluna,
                  // por isso em edição não se mostra um interruptor a mentir.
                  if (!widget.isEditing &&
                      widget.restaurant.category ==
                          BusinessCategory.pharmacy) ...[
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      title: Text('Requer receita médica'.tr),
                      subtitle: Text(
                          'Só medicamentos não sujeitos a receita (OTC) devem ser vendidos aqui.'.tr),
                      value: _requiresPrescription,
                      onChanged: (v) =>
                          setState(() => _requiresPrescription = v),
                    ),
                    const SizedBox(height: 16),
                  ],
                  _buildPhotoSection(),
                  const SizedBox(height: 16),
                  SwitchListTile.adaptive(
                    title: Text('Disponível para venda'.tr),
                    value: _isAvailable,
                    onChanged: (value) => setState(() => _isAvailable = value),
                  ),
                  // Prato do dia (21/12/2026): o dono troca a ementa sozinho —
                  // marca os dias e a app mostra o prato só nesses dias.
                  if (widget.restaurant.category ==
                      BusinessCategory.restaurant) ...[
                    const SizedBox(height: 8),
                    DiasSemanaSeletor(
                      dias: _diasSemana,
                      aoMudar: (v) => setState(() => _diasSemana = v),
                    ),
                  ],
                  // Promoção com preço riscado (adendo 5 · item 4): só com o
                  // interruptor ligado no painel, num produto já criado e que
                  // não seja vendido ao peso. Tem os seus próprios botões.
                  if (widget.isEditing && !_soldByWeight)
                    PromocaoParceiroForm(
                      product: widget.product!,
                      // Farmácia: preço direto (sem regra de balcão).
                      lojaParceira: _usaRegraDeBalcao,
                      regras: _rules,
                    ),
                  const SizedBox(height: 24),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: _isSaving ? null : _save,
                      icon: _isSaving
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.save_outlined),
                      label: Text(_isSaving
                          ? 'A guardar...'.tr
                          : widget.isEditing
                              ? 'Guardar alterações'.tr
                              : 'Guardar produto'.tr),
                    ),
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

double? _parsePrice(String input) {
  final normalized = input.trim().replaceAll(',', '.');
  if (normalized.isEmpty) {
    return null;
  }
  return double.tryParse(normalized);
}
