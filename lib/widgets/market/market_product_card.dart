import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/app_colors.dart';
import '../../config/bora_tema.dart';
import '../../models/cart_item.dart';
import '../../models/partner_product.dart';
import '../../screens/product_detail_screen.dart';
import '../../services/pricing_service.dart';
import '../../services/promocoes_service.dart';
import '../../stores/cart_store.dart';
import '../../stores/restaurant_store.dart';
import '../../utils/cart_feedback.dart';
import '../bora/coming_soon.dart';
import '../bora/maior_18.dart';
import '../bora/peso_variavel_nota.dart';
import '../bora/weight_price_text.dart';
import '../deposito_volta_nota.dart';
import '../preco_com_promocao.dart';

import '../../l10n/tr.dart';
import '../bora/foto_rede.dart';

/// Card horizontal estilo Glovo para secções de produtos no interior do mercado.
/// Largura fixa ~160px, altura ~220px — adequado para scroll horizontal.
///
/// Comportamento do botão "+":
///   - sem variantes → CartStore.addItem() directo + SnackBar
///   - com variantes → Navigator.push ProductDetailScreen
class MarketProductCard extends StatelessWidget {
  const MarketProductCard({
    super.key,
    required this.product,
    required this.restaurantId,
    required this.storeName,
    required this.isPartnerStore,
  });

  final PartnerProduct product;
  final String restaurantId;
  final String storeName;
  final bool isPartnerStore;

  static const double _cardWidth = 160;
  static const double _imageHeight = 120;
  // Adendo 2 (13/12/2026): a cor vem do tema. Com AppColors.textPrimary fixo
  // o preço ficava preto no cartão escuro (modo escuro, todos os mercados).
  static TextStyle _estiloPreco(BuildContext context) => TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.bold,
        color: context.tema.texto,
      );

  void _handleAdd(BuildContext context) {
    final lojaStore = context.read<RestaurantStore>();
    final variants = lojaStore.variantsForProduct(product.id);
    // 2026-09-18: produto com grupo obrigatório (ex.: ao peso, "Escolhe a
    // quantidade") nunca entra directo — senão o cliente levava 1 kg ao
    // preço de 200 g sem escolher nada.
    // 04/12/2026: qualquer grupo de opções (mesmo opcional) abre a ficha.
    if (variants.isNotEmpty ||
        product.hasRequiredOptions ||
        lojaStore.temOpcoes(product.id)) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => ProductDetailScreen(
            product: product,
            isPartnerStore: isPartnerStore,
          ),
        ),
      );
      return;
    }
    // B1 (2026-06-11): price = exibido/cobrado (markup não-parceiro);
    // basePrice = puro de catálogo (vai em product_lines.unit_price).
    // Com promoção ativa o preço de catálogo é o promocional (o que o
    // servidor cobra); sem promoção é product.price, como sempre.
    final catalogo = PromocoesLoja.instance
        .precoDeCatalogo(restaurantId, product.id, product.price);
    context.read<CartStore>().addItem(CartItem(
          productId: product.id,
          name: product.name,
          price: PricingService.applyMarkup(catalogo, isPartnerStore),
          basePrice: catalogo,
          quantity: 1,
          ageRestricted: product.ageRestricted,
          variableWeight: product.variableWeight,
          depositUnits: product.depositUnits,
        ));
    showAddedToCartSnack(context, '{0} no carrinho'.trArgs([product.name]));
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => ProductDetailScreen(
            product: product,
            isPartnerStore: isPartnerStore,
          ),
        ),
      ),
      child: SizedBox(
        width: _cardWidth,
        child: Card(
          elevation: 1,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _ProductImage(product: product),
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 6, 8, 4),
                child: Text(
                  product.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    height: 1.3,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    // B1 (2026-06-11): preço exibido = preço COBRADO =
                    // products.price com markup runtime (applyMarkup;
                    // parceiro = puro). Só se risca o preço (adendo 5 · item 4)
                    // quando o servidor já aplica a promoção: PrecoComPromocao
                    // não mostra nada de novo com o interruptor desligado.
                    // Depósito Volta (09/11/2026): nota curta por baixo.
                    Expanded(
                      child: DepositoVoltaNota.porBaixoDoPreco(
                        unidades: product.depositUnits,
                        preco: PrecoComPromocao(
                          restaurantId: restaurantId,
                          productId: product.id,
                          isPartnerStore: isPartnerStore,
                          estiloPreco: _estiloPreco(context),
                          semPromocao: WeightPriceText(
                            displayPrice: PricingService.applyMarkup(
                                product.price, isPartnerStore),
                            soldByWeight: product.soldByWeight,
                            style: _estiloPreco(context),
                          ),
                        ),
                      ),
                    ),
                    _AddButton(onTap: () => _handleAdd(context)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProductImage extends StatelessWidget {
  const _ProductImage({required this.product});
  final PartnerProduct product;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        SizedBox(
          width: double.infinity,
          height: MarketProductCard._imageHeight,
          child: product.photoUrl.isNotEmpty
              ? FotoRede(product.photoUrl, erro: const _Placeholder())
              : const _Placeholder(),
        ),
        if (product.isOnSale)
          Positioned(
            top: 6,
            left: 6,
            child: Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: AppColors.accent,
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                'Promoção'.tr,
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 10,
                    fontWeight: FontWeight.bold),
              ),
            ),
          ),
        // Missão maiores-18: etiqueta "+18" no canto da foto.
        if (product.ageRestricted)
          const Positioned(
            bottom: 6,
            left: 6,
            child: Maior18Badge(),
          ),
        // 31/10/2026: produto ao quilo (mercado não-parceiro) — selo
        // "Preço aproximado" por cima da foto, sem mexer na altura do cartão.
        if (product.variableWeight)
          const Positioned(
            bottom: 6,
            right: 6,
            child: PesoVariavelNota(variableWeight: true, compacta: true),
          ),
      ],
    );
  }
}

class _Placeholder extends StatelessWidget {
  const _Placeholder();
  @override
  Widget build(BuildContext context) => Container(
        color: const Color(0xFFF0F0F0),
        child: const Center(
          child: Icon(Icons.image_outlined,
              size: 32, color: Color(0xFFBDBDBD)),
        ),
      );
}

class _AddButton extends StatelessWidget {
  const _AddButton({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    // Loja em "Em breve": botão cinzento (não invisível) + mensagem ao toque.
    final comingSoon = context.watch<CartStore>().vendorBlocksAddToCart;
    // Loja fechada (fora de horario): o "+" para e diz porque, com a hora a
    // que abre. Ver e navegar continua livre — so o adicionar e que trava.
    final fechada = context.watch<CartStore>().lojaFechada;
    final avisoFechada = context.watch<CartStore>().avisoLojaFechada;
    // identifier estável para o E2E tocar o "+" pequeno do card por id
    // (btn_add_carrinho), em vez de adivinhar a coordenada do ícone sem texto.
    return Semantics(
      identifier: 'btn_add_carrinho',
      button: true,
      child: GestureDetector(
        onTap: fechada
            ? () => showLojaFechadaSnackBar(context, avisoFechada)
            : comingSoon
                ? () => showComingSoonBlockedSnackBar(context)
                : onTap,
        child: Container(
          width: 28,
          height: 28,
          decoration: BoxDecoration(
            color: (comingSoon || fechada)
                ? Colors.grey.shade400
                : AppColors.primary,
            shape: BoxShape.circle,
          ),
          child: Icon(Icons.add,
              color: Colors.white, size: 18, semanticLabel: 'Adicionar'.tr),
        ),
      ),
    );
  }
}
