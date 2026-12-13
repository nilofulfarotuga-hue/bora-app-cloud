import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/app_colors.dart';
import '../../models/partner_product.dart';
import '../../screens/store_products_screen.dart';
import '../../stores/restaurant_store.dart';

import '../../l10n/tr.dart';
import '../bora/foto_rede.dart';
import '../../config/bora_tema.dart';

/// Tab "Categorias" do interior do mercado — lista vertical estilo Glovo.
/// Thumbnail + nome + sub-categorias resumo + chevron.
/// Toque → StoreProductsScreen(initialCategory: cat).
class MarketCategoriesTab extends StatelessWidget {
  const MarketCategoriesTab({
    super.key,
    required this.restaurantId,
    required this.storeName,
    required this.isPartnerStore,
  });

  final String restaurantId;
  final String storeName;
  final bool isPartnerStore;

  String _categoryOf(PartnerProduct p) {
    if (p.categoryRoot.isNotEmpty) return _cap(p.categoryRoot);
    if (p.category.isNotEmpty) return _cap(p.category);
    return _cap(p.name.split(' ').first);
  }

  String _cap(String s) =>
      s.isEmpty ? s : s[0].toUpperCase() + s.substring(1).toLowerCase();

  /// Foto do 1º produto popular da categoria, ou 1º produto com foto.
  String? _photoFor(List<PartnerProduct> products) {
    final popular =
        products.where((p) => p.isPopular && p.photoUrl.isNotEmpty);
    if (popular.isNotEmpty) return popular.first.photoUrl;
    final withPhoto = products.where((p) => p.photoUrl.isNotEmpty);
    return withPhoto.isNotEmpty ? withPhoto.first.photoUrl : null;
  }

  /// Primeiras 3 sub-categorias distintas (p.category) dentro da cat-root.
  String _subCatsLabel(List<PartnerProduct> products, String catRoot) {
    final subs = products
        .where((p) => _categoryOf(p) == catRoot)
        .map((p) => p.category.isNotEmpty ? _cap(p.category) : '')
        .where((s) => s.isNotEmpty && s != catRoot)
        .toSet()
        .take(3)
        .toList();

    if (subs.isEmpty) {
      // Fallback: primeiros 3 nomes de produtos
      final names = products
          .where((p) => _categoryOf(p) == catRoot)
          .map((p) => p.name.split(' ').first)
          .take(3)
          .toList();
      return names.join(', ');
    }
    return subs.join(', ');
  }

  @override
  Widget build(BuildContext context) {
    final restaurantStore = context.watch<RestaurantStore>();
    final products = restaurantStore.partnerProductsForRestaurant(
      restaurantId,
      onlyAvailable: true,
    );

    // Agrupa por categoria, ordena por contagem desc.
    // 03/12/2026 (Bloco 3): loja grande aberta por secções → nome, total,
    // foto e sub-categorias vêm do servidor (só os 1ºs 12 estão em memória).
    final List<({String nome, int total, String? foto, String subs})>
        categories;
    if (restaurantStore.lojaPorPartes(restaurantId)) {
      categories = [
        for (final s in restaurantStore.secoesDaLoja(restaurantId))
          (
            nome: s.nome,
            total: s.total,
            foto: s.foto,
            subs: s.subcategorias.isNotEmpty
                ? s.subcategorias.map(_cap).take(3).join(', ')
                : _subCatsLabel(s.produtos, s.nome),
          ),
      ]..sort((a, b) => b.total.compareTo(a.total));
    } else {
      final counts = <String, List<PartnerProduct>>{};
      for (final p in products) {
        counts.putIfAbsent(_categoryOf(p), () => []).add(p);
      }
      categories = [
        for (final e in counts.entries)
          (
            nome: e.key,
            total: e.value.length,
            foto: _photoFor(e.value),
            subs: _subCatsLabel(e.value, e.key),
          ),
      ]..sort((a, b) => b.total.compareTo(a.total));
    }

    if (categories.isEmpty) {
      // Hotfix (2026-06-12): durante o full-load da loja, mostrar spinner em
      // vez do falso "Sem categorias" (que piscava enquanto carregava).
      if (restaurantStore.storeProductsLoading(restaurantId)) {
        return const Center(child: CircularProgressIndicator());
      }
      return Center(
        child: Text(
          'Sem categorias disponíveis.'.tr,
          style: TextStyle(color: context.tema.textoSecundario),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.only(top: 8, bottom: 24),
      itemCount: categories.length,
      separatorBuilder: (_, __) =>
          Divider(height: 1, color: context.tema.divisor),
      itemBuilder: (context, i) {
        final entry = categories[i];
        final catName = entry.nome;

        return _CategoryListTile(
          categoryName: catName,
          productCount: entry.total,
          photoUrl: entry.foto,
          subCatsLabel: entry.subs,
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => StoreProductsScreen(
                restaurantId: restaurantId,
                storeName: storeName,
                initialCategory: catName,
                isPartnerStore: isPartnerStore,
              ),
            ),
          ),
        );
      },
    );
  }
}

class _CategoryListTile extends StatelessWidget {
  const _CategoryListTile({
    required this.categoryName,
    required this.productCount,
    required this.photoUrl,
    required this.subCatsLabel,
    required this.onTap,
  });

  final String categoryName;
  final int productCount;
  final String? photoUrl;
  final String subCatsLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            // Thumbnail 60×60
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: SizedBox(
                width: 60,
                height: 60,
                child: _Thumbnail(photoUrl: photoUrl),
              ),
            ),
            const SizedBox(width: 14),
            // Texto
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    categoryName,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: context.tema.texto,
                    ),
                  ),
                  if (subCatsLabel.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      subCatsLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: context.tema.textoSecundario,
                      ),
                    ),
                  ],
                  const SizedBox(height: 2),
                  Text(
                    '{0} produto{1}'.trArgs([productCount, productCount != 1 ? 's' : '']),
                    style: TextStyle(
                      fontSize: 11,
                      color: context.tema.textoSecundario,
                    ),
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right,
                color: context.tema.textoSecundario, size: 22),
          ],
        ),
      ),
    );
  }
}

class _Thumbnail extends StatelessWidget {
  const _Thumbnail({required this.photoUrl});
  final String? photoUrl;

  @override
  Widget build(BuildContext context) {
    final url = photoUrl;
    if (url != null && url.isNotEmpty) {
      return FotoRede(url, largura: 60, altura: 60, erro: const _Placeholder());
    }
    return const _Placeholder();
  }
}

class _Placeholder extends StatelessWidget {
  const _Placeholder();
  @override
  Widget build(BuildContext context) => Container(
        color: const Color(0xFFE8F5E9),
        child: const Center(
          child: Icon(Icons.category_outlined,
              size: 24, color: AppColors.primary),
        ),
      );
}
