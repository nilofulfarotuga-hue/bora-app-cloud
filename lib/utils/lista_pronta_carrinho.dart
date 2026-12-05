/// Lista pronta → linhas do carrinho (nota-90-2026-12-05, bloco B9).
///
/// Faz EXATAMENTE o que o "+" da loja faz (`store_products_screen.dart`):
/// preço = `PricingService.applyMarkup(preço de catálogo, parceiro?)`, o preço
/// de catálogo segue em `basePrice`. Nenhum preço nem taxa se calcula aqui.
library;

import '../models/cart_item.dart';
import '../models/descobrir.dart';
import '../models/partner_product.dart';
import '../services/pricing_service.dart';
import '../services/promocoes_service.dart';

/// O produto pode entrar no carrinho num toque? Não, se não tiver preço ou se
/// tiver QUALQUER grupo de opções (regra do "+" de 04/12/2026: produto com
/// opções abre a ficha, nunca entra direto).
bool podeEntrarDireto(
  PartnerProduct produto, {
  required bool Function(String productId) temOpcoes,
}) =>
    produto.price > 0 &&
    produto.id.isNotEmpty &&
    !produto.id.contains(' ') &&
    !produto.hasRequiredOptions &&
    !temOpcoes(produto.id);

/// O preço de catálogo que o servidor vai cobrar: o promocional se a loja
/// [lojaId] tiver promoção ativa neste produto (lida antes com
/// `PromocoesLoja.instance.garantir`), senão o preço normal. Igual ao "+" do
/// cartão do mercado (`market_product_card.dart`).
double precoDeCatalogo(PartnerProduct produto, {String? lojaId}) =>
    lojaId == null || lojaId.isEmpty
        ? produto.price
        : PromocoesLoja.instance
            .precoDeCatalogo(lojaId, produto.id, produto.price);

/// O preço que o cliente vê e paga por uma unidade: o mesmo do cartão do
/// produto na loja.
double precoMostrado(PartnerProduct produto,
        {required bool lojaParceira, String? lojaId}) =>
    PricingService.applyMarkup(
        precoDeCatalogo(produto, lojaId: lojaId), lojaParceira);

/// Uma linha de carrinho por escolha. Escolhas que não podem entrar direto
/// ([podeEntrarDireto]) ficam de fora.
List<CartItem> itensParaOCarrinho(
  Iterable<EscolhaLista> escolhas, {
  required bool lojaParceira,
  required bool Function(String productId) temOpcoes,
  String? lojaId,
}) {
  final out = <CartItem>[];
  for (final e in escolhas) {
    final p = e.produto;
    if (!podeEntrarDireto(p, temOpcoes: temOpcoes)) continue;
    out.add(CartItem(
      productId: p.id,
      name: p.name,
      price: precoMostrado(p, lojaParceira: lojaParceira, lojaId: lojaId),
      basePrice: precoDeCatalogo(p, lojaId: lojaId),
      quantity: e.unidades,
      ageRestricted: p.ageRestricted,
      variableWeight: p.variableWeight,
      depositUnits: p.depositUnits,
    ));
  }
  return out;
}
