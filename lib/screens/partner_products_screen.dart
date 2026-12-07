import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../auth/auth_store.dart';
import '../config/bora_tema.dart';
import '../models/partner_product.dart';
import '../models/restaurant_model.dart';
import '../services/destaque_loja_service.dart';
import '../services/partner_price_rules.dart';
import '../stores/partner_product_store.dart';
import '../utils/search_text.dart';
import '../widgets/bora/bora_screen_app_bar.dart';
import '../widgets/bora_support_fab.dart';
import '../widgets/editor_destaque_loja.dart';
import 'add_product_screen.dart';
import 'product_options_manage_screen.dart';

import '../l10n/tr.dart';
class PartnerProductsScreen extends StatefulWidget {
  const PartnerProductsScreen({super.key, required this.restaurant});

  final RestaurantModel restaurant;

  @override
  State<PartnerProductsScreen> createState() => _PartnerProductsScreenState();
}

class _PartnerProductsScreenState extends State<PartnerProductsScreen> {
  /// Pesquisa por nome/categoria, sem acentos, a filtrar enquanto escreve
  /// (lojas como a Sabores de Casa passam dos 100 produtos).
  final _pesquisa = TextEditingController();

  @override
  void dispose() {
    _pesquisa.dispose();
    super.dispose();
  }

  /// 02/11/2026 (boom-hamburguer-mes, bloco C): o produto em destaque da loja.
  DestaqueLoja? _destaque;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.read<PartnerProductStore>().selectRestaurant(widget.restaurant);
    });
    _lerDestaque();
  }

  Future<void> _lerDestaque() async {
    final d = await DestaqueLojaService.instance.daLoja(widget.restaurant.id);
    if (mounted) setState(() => _destaque = d);
  }

  Future<void> _guardarDestaque(String? produtoId, String? rotulo) async {
    await DestaqueLojaService.instance
        .definirComoParceiro(widget.restaurant.id, produtoId, rotulo);
    await _lerDestaque();
  }

  Future<void> _openAddProduct() async {
    final created = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => AddProductScreen(restaurant: widget.restaurant),
      ),
    );
    if (!mounted) return;
    if (created == true) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Produto adicionado com sucesso.'.tr)),
      );
    }
  }

  Future<void> _toggleAvailability(
      PartnerProduct product, bool isAvailable) async {
    final store = context.read<PartnerProductStore>();
    // 04/10/2026: esgotado rápido com volta automática (como a Glovo):
    // ao desligar pergunta "até amanhã" (volta sozinho à meia-noite) ou
    // "sem data". O servidor (partner_produto_esgotado) guarda esgotado_ate;
    // o cron produtos-esgotados-voltam liga-o outra vez.
    String modo = 'disponivel';
    if (!isAvailable) {
      final escolhido = await showModalBottomSheet<String>(
        context: context,
        builder: (sheetCtx) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                title: Text('{0} esgotado'.trArgs([product.name]),
                    style: const TextStyle(fontWeight: FontWeight.w700)),
              ),
              ListTile(
                leading: const Icon(Icons.schedule),
                title: Text('Esgotado só hoje'.tr),
                subtitle: Text('Volta a aparecer sozinho amanhã.'.tr),
                onTap: () => Navigator.of(sheetCtx).pop('ate_amanha'),
              ),
              ListTile(
                leading: const Icon(Icons.block),
                title: Text('Esgotado até eu voltar a ligar'.tr),
                onTap: () => Navigator.of(sheetCtx).pop('sem_data'),
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      );
      if (escolhido == null || !mounted) return;
      modo = escolhido;
    }
    try {
      final r = await Supabase.instance.client.rpc(
        'partner_produto_esgotado',
        params: {'p_product_id': product.id, 'p_modo': modo},
      );
      if (r is! Map || r['ok'] != true) throw Exception('$r');
    } catch (e) {
      debugPrint('[PartnerProducts] partner_produto_esgotado: $e');
      // 15/10/2026: sessão caída → entrar outra vez, não "falhou".
      if (mounted && await AuthStore.sessaoCaiu(e)) {
        if (mounted) context.read<AuthStore>().terminarSessaoCaida();
        return;
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Não foi possível atualizar a disponibilidade.'.tr),
          ),
        );
      }
      return;
    }
    if (!mounted) return;
    // Store handles optimistic UI update + rollback on failure — no local
    // loading state needed here. Just await and show error if DB rejects.
    final success = await store.toggleAvailability(
      restaurantId: widget.restaurant.id,
      productId: product.id,
      isAvailable: isAvailable,
    );
    if (!success && mounted) {
      if (AuthStore.falhaPorSessao()) {
        context.read<AuthStore>().terminarSessaoCaida();
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Não foi possível atualizar a disponibilidade.'.tr),
        ),
      );
    }
  }

  /// 2026-09-14 (missão parceiro-edita-preco): edição completa — nome,
  /// descrição, preço que recebes, categoria e foto — no mesmo ecrã de criar.
  /// Substitui o diálogo solto de categoria (BUG 1, 2026-07-17), que era o
  /// único "Editar" que existia e não deixava mudar o preço.
  Future<void> _openEditProduct(PartnerProduct product) async {
    final updated = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => AddProductScreen(
          restaurant: widget.restaurant,
          product: product,
        ),
      ),
    );
    if (!mounted) return;
    if (updated == true) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Produto atualizado.'.tr)),
      );
    }
  }

  /// Apagar com confirmação. O Danilo já disse ao dono da Sabores de Casa que
  /// ia poder limpar o que não vende — tem de haver botão.
  Future<void> _deleteProduct(PartnerProduct product) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Apagar {0}?'.trArgs([product.name])),
        content: Text('Esta ação não pode ser desfeita.'.tr),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('Cancelar'.tr),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: ctx.tema.erro),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('Apagar'.tr),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final store = context.read<PartnerProductStore>();
    final success = await store.deleteProduct(
      restaurantId: widget.restaurant.id,
      productId: product.id,
    );
    if (!mounted) return;
    if (!success && AuthStore.falhaPorSessao()) {
      context.read<AuthStore>().terminarSessaoCaida();
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(success
            ? 'Produto apagado.'.tr
            : 'Não foi possível apagar o produto.'.tr),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final productStore = context.watch<PartnerProductStore>();
    final todos = productStore.productsForRestaurant(widget.restaurant.id);
    final products = todos
        .where((p) => correspondePesquisa(
            '${p.name} ${p.category} ${p.description}', _pesquisa.text))
        .toList();

    return Scaffold(
      backgroundColor: context.tema.fundo,
      appBar: BoraScreenAppBar(
          title: 'Produtos de {0}'.trArgs([widget.restaurant.name])),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openAddProduct(),
        icon: const Icon(Icons.add),
        label: Text('Adicionar produto'.tr),
      ),
      body: Stack(
        children: [
          SafeArea(
            child: todos.isEmpty
                ? _EmptyProducts(restaurantName: widget.restaurant.name)
                : Column(
                    children: [
                      Padding(
                        // à direita fica o botão de ajuda (topRight)
                        padding: const EdgeInsets.fromLTRB(16, 16, 72, 0),
                        child: EditorDestaqueLoja(
                          key: ValueKey(
                              '${_destaque?.produtoId}|${_destaque?.rotulo}'),
                          produtos: [
                            for (final p in todos) ProdutoEscolhivel(p.id, p.name),
                          ],
                          inicial: _destaque,
                          onGuardar: _guardarDestaque,
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 72, 0),
                        child: TextField(
                          key: const Key('pesquisa_catalogo_parceiro'),
                          controller: _pesquisa,
                          onChanged: (_) => setState(() {}),
                          decoration: InputDecoration(
                            hintText: 'Pesquisar produto…'.tr,
                            prefixIcon: const Icon(Icons.search),
                            suffixIcon: _pesquisa.text.isEmpty
                                ? null
                                : IconButton(
                                    tooltip: 'Limpar pesquisa'.tr,
                                    icon: const Icon(Icons.clear),
                                    onPressed: () =>
                                        setState(_pesquisa.clear),
                                  ),
                            filled: true,
                            fillColor: context.tema.superficie,
                            isDense: true,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(context.tema.raioCampo),
                            ),
                          ),
                        ),
                      ),
                      Expanded(
                        child: products.isEmpty
                            ? Center(
                                child: Text('Nenhum produto encontrado.'.tr))
                            : ListView.separated(
                                padding: const EdgeInsets.all(16),
                                itemCount: products.length,
                                separatorBuilder: (_, __) =>
                                    const SizedBox(height: 12),
                                itemBuilder: (context, index) {
                                  final product = products[index];
                                  return _ProductTile(
                                    product: product,
                                    isPartnerStore: widget.restaurant.isPartner,
                                    isFarmacia: widget.restaurant.category ==
                                        BusinessCategory.pharmacy,
                                    onToggleAvailability: (value) =>
                                        _toggleAvailability(product, value),
                                    onEdit: () => _openEditProduct(product),
                                    onDelete: () => _deleteProduct(product),
                                  );
                                },
                              ),
                      ),
                    ],
                  ),
          ),
          const Positioned(
            top: 16,
            right: 16,
            child: SafeArea(
              child: BoraSupportFab(
                position: FabPosition.topRight,
                heroTag: 'bora_support_fab_partner_products',
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ProductTile extends StatelessWidget {
  const _ProductTile({
    required this.product,
    required this.isPartnerStore,
    this.isFarmacia = false,
    required this.onToggleAvailability,
    required this.onEdit,
    required this.onDelete,
  });

  final PartnerProduct product;
  final bool isPartnerStore;

  /// 14/11/2026: na farmácia o cliente paga o preço e a farmácia recebe-o inteiro.
  final bool isFarmacia;
  final ValueChanged<bool> onToggleAvailability;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final shelf = product.partnerShelfPrice;
    // Loja parceira com balcão gravado: mostra o que ele recebe e o que o
    // cliente vê. Sem balcão (produto antigo) mostra só o preço do cliente —
    // o balcão fica gravado na primeira edição.
    // Farmácia com o balcão igual ao preço (ou sem balcão): um só preço.
    final precoUnico = isFarmacia &&
        (shelf == null || (shelf - product.price).abs() < 0.005);
    final showBothPrices = isPartnerStore && shelf != null && !precoUnico;
    return Card(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _ProductPhoto(photoUrl: product.photoUrl, name: product.name),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        product.name,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        product.description,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.textTheme.bodySmall?.color,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: showBothPrices
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Recebes {0}'.trArgs([formatEurPt(shelf)]),
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            Text(
                              'O cliente vê {0}'.trArgs([formatEurPt(product.price)]),
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.textTheme.bodySmall?.color,
                              ),
                            ),
                          ],
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              formatEurPt(product.price),
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            if (precoUnico)
                              Text(
                                'O cliente paga e recebes este valor'.tr,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.textTheme.bodySmall?.color,
                                ),
                              ),
                          ],
                        ),
                ),
                Row(
                  children: [
                    Text(
                      product.isAvailable ? 'Disponível'.tr : 'Esgotado'.tr,
                      style: theme.textTheme.bodyMedium,
                    ),
                    const SizedBox(width: 8),
                    Switch(
                      value: product.isAvailable,
                      onChanged: onToggleAvailability,
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              product.category.trim().isEmpty
                  ? 'Sem categoria'.tr
                  : 'Categoria: {0}'.trArgs([product.category]),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.textTheme.bodySmall?.color,
                fontStyle: product.category.trim().isEmpty
                    ? FontStyle.italic
                    : FontStyle.normal,
              ),
            ),
            const SizedBox(height: 4),
            Wrap(
              spacing: 4,
              children: [
                TextButton.icon(
                  onPressed: onEdit,
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  label: Text('Editar produto'.tr),
                ),
                TextButton.icon(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) =>
                          ProductOptionsManageScreen(product: product),
                    ),
                  ),
                  icon: const Icon(Icons.tune, size: 18),
                  label: Text('Gerir opções'.tr),
                ),
                TextButton.icon(
                  onPressed: onDelete,
                  style: TextButton.styleFrom(foregroundColor: context.tema.erro),
                  icon: const Icon(Icons.delete_outline, size: 18),
                  label: Text('Apagar'.tr),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ProductPhoto extends StatelessWidget {
  const _ProductPhoto({required this.photoUrl, required this.name});

  final String photoUrl;
  final String name;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(context.tema.raioMd),
      child: Image.network(
        photoUrl,
        width: 72,
        height: 72,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) {
          return Container(
            width: 72,
            height: 72,
            color: context.tema.pedra200,
            alignment: Alignment.center,
            child: Text(
              _fallbackInitial(name),
              style: Theme.of(context).textTheme.titleLarge,
            ),
          );
        },
      ),
    );
  }
}

String _fallbackInitial(String name) {
  final trimmed = name.trim();
  if (trimmed.isEmpty) {
    return '?';
  }
  final codePoint = trimmed.runes.isNotEmpty ? trimmed.runes.first : null;
  if (codePoint == null) {
    return '?';
  }
  return String.fromCharCode(codePoint).toUpperCase();
}

class _EmptyProducts extends StatelessWidget {
  const _EmptyProducts({required this.restaurantName});

  final String restaurantName;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.inventory_2_outlined,
              size: 64,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(height: 16),
            Text(
              'Ainda não existem produtos registados'.tr,
              style: theme.textTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              'Comece por adicionar o primeiro produto para {0}.'.trArgs([restaurantName]),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.textTheme.bodySmall?.color,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}
