import 'package:flutter/material.dart';

import '../config/bora_tema.dart';
import '../l10n/tr.dart';

// Alergénios em falta (missão fechar-tudo-2026-11-10, E6).
//
// Reg. (UE) 1169/2011, art. 14.º e 44.º, e DL 26/2016: na venda à distância a
// informação sobre os 14 alergénios tem de estar disponível ANTES da compra;
// para comida não pré-embalada pode ser dada pela loja, desde que se diga ao
// cliente como a obter. Enquanto o prato não tem os alergénios preenchidos
// (`products.allergens` vazio), a app diz para contactar a loja antes de
// pagar — na ficha do produto e no carrinho. As frases ficam escritas no
// widget (com `.tr`) para o dicionário inglês as apanhar.

/// O produto ainda não tem os alergénios preenchidos.
bool alergeniosEmFalta(List<String>? allergens) =>
    allergens == null || allergens.isEmpty;

/// Algum artigo do carrinho está sem os alergénios preenchidos? Um artigo que
/// não aparece no menu carregado conta como "sem informação".
bool carrinhoComAlergeniosEmFalta(
  Iterable<String> idsDosArtigos,
  Map<String, List<String>> alergeniosPorProduto, {
  Set<String> semComida = const {},
}) =>
    idsDosArtigos.any((id) =>
        !semComida.contains(id) && alergeniosEmFalta(alergeniosPorProduto[id]));

/// Categorias de produto que não são comida: nunca pedem os 14 alergénios
/// (13/12/2026, Danilo: as camisolas do Guarda FC mostravam o aviso).
/// Comparação sem maiúsculas.
const Set<String> kCategoriasProdutoSemAlergenios = {'camisolas'};

bool categoriaSemAlergenios(String categoria) =>
    kCategoriasProdutoSemAlergenios.contains(categoria.trim().toLowerCase());

class AvisoAlergenios extends StatelessWidget {
  const AvisoAlergenios({super.key, this.noCarrinho = false, this.produtos = false});

  /// No carrinho junta uma segunda frase (há pratos sem a lista).
  final bool noCarrinho;

  /// Loja que não vende pratos (ex.: os ovos): diz "produtos" em vez de
  /// "pratos" (13/12/2026).
  final bool produtos;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey('aviso-alergenios'),
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: context.tema.aviso.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: context.tema.aviso.withValues(alpha: 0.45)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline, size: 18, color: context.tema.texto),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Alergénios: contacta a loja antes de pagar.'.tr,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: context.tema.texto,
                  ),
                ),
                if (noCarrinho) ...[
                  const SizedBox(height: 2),
                  Text(
                    produtos
                        ? 'Há produtos sem a lista dos 14 alergénios. Se tens alergias ou intolerâncias, confirma com a loja antes de pagar.'.tr
                        : 'Há pratos sem a lista dos 14 alergénios. Se tens alergias ou intolerâncias, confirma com a loja antes de pagar.'.tr,
                    style: TextStyle(
                      fontSize: 12,
                      color: context.tema.textoSecundario,
                      height: 1.35,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
