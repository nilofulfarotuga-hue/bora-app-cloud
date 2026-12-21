import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/cart_item.dart';
import '../models/product_option.dart';

/// Escolhas obrigatórias (20/12/2026, caso do Menu McCrispy do Rodrigo sem
/// bebida nem acompanhamento): um produto com grupo obrigatório NUNCA entra
/// no carrinho nem é pago sem as escolhas feitas. Três camadas:
///   1. [exigeEscolha] — o `CartStore.addItem` recusa a linha sem escolhas;
///   2. [primeiraFalta] — o checkout volta a validar cada linha, no servidor,
///      antes de pagar ("Falta escolher: <grupo>");
///   3. o servidor (`create_order`) recusa também (ESCOLHA_OBRIGATORIA).
class OpcoesObrigatorias {
  OpcoesObrigatorias._();

  static final Set<String> _comGrupoObrigatorio = <String>{};

  /// A loja carregou os produtos: guarda os ids que têm grupo obrigatório.
  static void registar(Iterable<String> productIds) {
    _comGrupoObrigatorio
      ..clear()
      ..addAll(productIds);
  }

  /// O produto tem grupo obrigatório (conhecido da última carga da loja)?
  static bool exigeEscolha(String productId) =>
      _comGrupoObrigatorio.contains(productId);

  @visibleForTesting
  static void limpar() => _comGrupoObrigatorio.clear();

  /// Quantas escolhas o grupo pede: `min_choices`, e pelo menos 1 se o grupo
  /// é obrigatório (antes `is_required` com `min_choices = 0` deixava passar).
  static int minimoExigido(ProductOptionGroup g) {
    final base = g.minChoices < 0 ? 0 : g.minChoices;
    return g.isRequired && base < 1 ? 1 : base;
  }

  /// O grupo conta para a regra? Só se pede escolha e há opções disponíveis.
  static bool _conta(ProductOptionGroup g) =>
      minimoExigido(g) >= 1 && g.items.any((i) => i.isAvailable);

  /// Nomes dos grupos obrigatórios sem escolhas suficientes, pela ordem do
  /// grupo. Vazio = tudo escolhido.
  static List<String> gruposEmFalta(
    List<ProductOptionGroup> grupos,
    List<SelectedOption> escolhas,
  ) {
    final ordenados = [...grupos]
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    final falta = <String>[];
    for (final g in ordenados) {
      if (!_conta(g)) continue;
      var n = 0;
      for (final e in escolhas) {
        if (e.group == g.name) n += e.items.length;
      }
      if (n < minimoExigido(g)) falta.add(g.name);
    }
    return falta;
  }

  /// Mensagem PT-PT para o cliente.
  static String mensagemFalta(List<String> grupos) =>
      'Falta escolher: ${grupos.join(', ')}';

  /// Valida cada linha do carrinho contra `product_option_groups`. Devolve a
  /// mensagem ("Falta escolher: …") e o nome do produto, ou `null` se tudo
  /// bate. Se a leitura falhar (rede), devolve `null`: o servidor recusa na
  /// mesma, por isso nunca se bloqueia um pedido bom por um erro de rede.
  static Future<FaltaEscolha?> primeiraFalta(
    List<CartItem> itens, {
    SupabaseClient? client,
  }) async {
    final ids = itens.map((i) => i.productId).where((i) => i.isNotEmpty).toSet();
    if (ids.isEmpty) return null;
    try {
      final res = await (client ?? Supabase.instance.client)
          .from('product_option_groups')
          .select(
              'id,product_id,name,is_required,min_choices,max_choices,sort_order,product_option_items(id,name,is_available)')
          .inFilter('product_id', ids.toList());
      final porProduto = <String, List<ProductOptionGroup>>{};
      for (final r in (res as List)) {
        final g = ProductOptionGroup.fromMap(r as Map<String, dynamic>);
        porProduto.putIfAbsent(g.productId, () => []).add(g);
      }
      for (final item in itens) {
        final grupos = porProduto[item.productId];
        if (grupos == null) continue;
        final falta = gruposEmFalta(grupos, item.selectedOptions);
        if (falta.isNotEmpty) {
          return FaltaEscolha(
              produto: item.name, mensagem: mensagemFalta(falta));
        }
      }
    } catch (e) {
      debugPrint('[OpcoesObrigatorias] validação ao pagar falhou: $e');
    }
    return null;
  }
}

class FaltaEscolha {
  const FaltaEscolha({required this.produto, required this.mensagem});
  final String produto;
  final String mensagem;
}
