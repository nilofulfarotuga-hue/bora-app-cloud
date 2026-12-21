import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../config/app_colors.dart';
import '../config/app_spacing.dart';
import '../l10n/tr.dart';
import '../models/cart_item.dart';
import '../models/partner_product.dart';
import '../screens/product_detail_screen.dart';
import '../services/interruptores_app.dart';
import '../services/pricing_service.dart';
import '../stores/cart_store.dart';
import '../stores/restaurant_store.dart';
import '../utils/cart_feedback.dart';
import '../utils/euros.dart';
import 'bora/foto_rede.dart';
import '../config/bora_tema.dart';

/// Os produtos que a tira "Juntar mais" oferece (paridade pequena 5,
/// 29/10/2026): até [max] da MESMA loja, do mais barato para o mais caro,
/// sem esgotados. Só serve para escolher; quem adiciona é o carrinho.
List<PartnerProduct> produtosParaJuntarMais(
  Iterable<PartnerProduct> daLoja, {
  int max = 3,
}) {
  final lista = daLoja
      .where((p) =>
          p.isAvailable &&
          p.price > 0 &&
          !p.id.startsWith('premio-checkin-'))
      .toList()
    ..sort((a, b) {
      final c = a.price.compareTo(b.price);
      return c != 0 ? c : a.name.compareTo(b.name);
    });
  return lista.take(max).toList();
}

/// A tira só aparece quando ainda falta alguma coisa ao carrinho: gastar mais
/// para a entrega grátis ou para deixar de pagar a taxa de pedido pequeno.
///
/// A frase de "quanto falta" NÃO é escrita aqui (29/10/2026): o resumo do
/// carrinho já a mostra, mesmo por cima da tira, e o emulador apanhou-a
/// repetida. Aqui só se decide se há razão para oferecer produtos.
bool juntarMaisPrecisa({
  required double faltaEntregaGratis,
  required double faltaMinimo,
}) =>
    faltaEntregaGratis > 0 || faltaMinimo > 0;

/// "Juntar mais" no carrinho: 3 produtos baratos da mesma loja, para chegar
/// à entrega grátis ou ao mínimo sem sair do carrinho. Só junta produtos pelo
/// método normal do carrinho: não toca em preços nem em taxas.
class JuntarMaisTira extends StatefulWidget {
  const JuntarMaisTira({super.key});

  @override
  State<JuntarMaisTira> createState() => _JuntarMaisTiraState();
}

class _JuntarMaisTiraState extends State<JuntarMaisTira> {
  bool _ligado = true;

  @override
  void initState() {
    super.initState();
    InterruptoresApp.instance.ligado(InterruptoresApp.juntarMais).then((v) {
      if (mounted && v != _ligado) setState(() => _ligado = v);
    });
  }

  void _adicionar(BuildContext context, CartStore cart, PartnerProduct p) {
    // Opções obrigatórias (tamanho, acompanhamento) ou venda ao peso: o "+"
    // abre o detalhe em vez de adicionar logo.
    // 04/12/2026: qualquer grupo de opções (mesmo opcional) abre a ficha.
    if (p.hasRequiredOptions ||
        p.soldByWeight ||
        context.read<RestaurantStore>().temOpcoes(p.id)) {
      Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (_) => ProductDetailScreen(
            product: p,
            isPartnerStore: cart.isPartnerStore,
          ),
        ),
      );
      return;
    }
    cart.addItem(CartItem(
      productId: p.id,
      name: p.name,
      price: PricingService.applyMarkup(p.price, cart.isPartnerStore),
      basePrice: p.price,
      ageRestricted: p.ageRestricted,
      variableWeight: p.variableWeight,
    ));
    showAddedToCartSnack(context, '{0} no carrinho'.trArgs([p.name]));
  }

  @override
  Widget build(BuildContext context) {
    if (!_ligado) return const SizedBox.shrink();
    final cart = context.watch<CartStore>();
    if (cart.items.isEmpty || cart.isTakeaway && cart.faltaParaMinimo <= 0) {
      return const SizedBox.shrink();
    }
    final precisa = juntarMaisPrecisa(
      faltaEntregaGratis: cart.isTakeaway ? 0 : cart.faltaParaEntregaGratis,
      faltaMinimo: cart.faltaParaMinimo,
    );
    final lojaId = cart.vendorRestaurantId;
    if (!precisa || lojaId == null) return const SizedBox.shrink();
    final store = context.watch<RestaurantStore>();
    final noCarrinho = {for (final i in cart.items) i.productId};
    // Prato do dia (21/12/2026): nunca sugerir um prato de outro dia.
    final dia = cart.diaDaEntrega;
    final sugestoes = produtosParaJuntarMais(
      store
          .partnerProductsForRestaurant(lojaId)
          .where((p) => !noCarrinho.contains(p.id) && p.disponivelNoDia(dia)),
    );
    if (sugestoes.isEmpty) return const SizedBox.shrink();
    return Padding(
      key: const Key('tira_juntar_mais'),
      padding: const EdgeInsets.only(top: Spacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Juntar mais'.tr,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: Spacing.sm),
          SizedBox(
            height: 86,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: sugestoes.length,
              separatorBuilder: (_, __) => const SizedBox(width: Spacing.sm),
              itemBuilder: (_, i) => _CartaoJuntar(
                produto: sugestoes[i],
                preco: PricingService.applyMarkup(
                    sugestoes[i].price, cart.isPartnerStore),
                onAdd: () => _adicionar(context, cart, sugestoes[i]),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CartaoJuntar extends StatelessWidget {
  const _CartaoJuntar({
    required this.produto,
    required this.preco,
    required this.onAdd,
  });

  final PartnerProduct produto;
  final double preco;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 230,
      padding: const EdgeInsets.all(Spacing.sm),
      decoration: BoxDecoration(
        color: context.tema.superficie,
        borderRadius: BorderRadius.circular(Radii.lg),
        border: Border.all(color: context.tema.divisor),
      ),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(Radii.md),
            child: SizedBox(
              width: 56,
              height: 56,
              child: produto.photoUrl.isEmpty
                  ? Container(
                      color: AppColors.primary.withValues(alpha: 0.10),
                      alignment: Alignment.center,
                      child: const Icon(Icons.fastfood_outlined,
                          color: AppColors.primary),
                    )
                  : FotoRede(
                      produto.photoUrl,
                      largura: 56,
                      altura: 56,
                      erro: Container(
                        color: AppColors.primary.withValues(alpha: 0.10),
                        alignment: Alignment.center,
                        child: const Icon(Icons.fastfood_outlined,
                            color: AppColors.primary),
                      ),
                    ),
            ),
          ),
          const SizedBox(width: Spacing.sm),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  produto.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w600),
                ),
                Text(
                  eur(preco),
                  style: TextStyle(
                      fontSize: 16, color: context.tema.textoSecundario),
                ),
              ],
            ),
          ),
          Semantics(
            button: true,
            label: 'Juntar {0}'.trArgs([produto.name]),
            child: InkWell(
              key: Key('juntar_${produto.id}'),
              onTap: onAdd,
              borderRadius: BorderRadius.circular(22),
              child: Container(
                width: 44,
                height: 44,
                decoration: const BoxDecoration(
                  color: AppColors.primary,
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.add, color: Colors.white),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
