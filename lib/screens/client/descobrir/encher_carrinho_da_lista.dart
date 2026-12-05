// Lista pronta de mercado → carrinho (nota-90-2026-12-05, bloco B9).
//
// O mesmo caminho do Bora Assistente e da Receita do Dia
// (`encherCarrinhoDaProposta`), que é o da própria loja:
//   1. abre o mercado pelo caminho normal (`abrirLoja`), que pergunta se há
//      carrinho de outra loja e configura a sessão do CartStore;
//   2. mete cada escolha com o MESMO CartItem do "+" da loja
//      (`itensParaOCarrinho`: preço pelo PricingService, opções nunca saltadas);
//   3. abre o carrinho.
// Não calcula preços nem taxas.

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../l10n/tr.dart';
import '../../../models/descobrir.dart';
import '../../../models/restaurant_model.dart';
import '../../../services/promocoes_service.dart';
import '../../../stores/cart_store.dart';
import '../../../stores/restaurant_store.dart';
import '../../../utils/home_destino.dart';
import '../../../utils/lista_pronta_carrinho.dart';
import '../../../widgets/bora/coming_soon.dart';
import '../../cart_screen.dart';

void _aviso(BuildContext context, String msg) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(msg)));
}

/// Devolve `true` se o carrinho ficou cheio e o ecrã do carrinho abriu.
Future<bool> encherCarrinhoDaLista(
  BuildContext context,
  RestaurantModel mercado,
  List<EscolhaLista> escolhas,
) async {
  if (escolhas.isEmpty) {
    _aviso(context, 'Esta lista não tem produtos para levar.'.tr);
    return false;
  }

  // Caminho normal da loja: diálogo de carrinho de outra loja + sessão do
  // carrinho + ecrã do mercado por baixo (para o cliente juntar mais coisas).
  await abrirLoja(context, mercado);
  if (!context.mounted) return false;

  final cart = context.read<CartStore>();
  // Se recusou trocar de carrinho, o mercado não abriu: pára aqui.
  if (cart.vendorName != mercado.name) return false;

  if (cart.lojaFechada) {
    showLojaFechadaSnackBar(context, cart.avisoLojaFechada);
    return false;
  }

  // Promoções da loja lidas antes, para o preço ser o que o servidor cobra.
  final temOpcoes = context.read<RestaurantStore>().temOpcoes;
  await PromocoesLoja.instance.garantir(mercado.id);
  if (!context.mounted) return false;
  final itens = itensParaOCarrinho(
    escolhas,
    lojaParceira: mercado.isPartner,
    temOpcoes: temOpcoes,
    lojaId: mercado.id,
  );
  var metidos = 0;
  for (final item in itens) {
    try {
      cart.addItem(item);
      metidos++;
    } catch (e) {
      debugPrint('[Descobrir] artigo ignorado ${item.productId}: $e');
    }
  }

  if (metidos == 0) {
    _aviso(context, 'Não consegui meter os artigos no carrinho.'.tr);
    return false;
  }

  _aviso(context, '{0} artigos no carrinho'.trArgs([metidos]));
  await Navigator.push(
    context,
    MaterialPageRoute(builder: (_) => const CartScreen()),
  );
  return true;
}
