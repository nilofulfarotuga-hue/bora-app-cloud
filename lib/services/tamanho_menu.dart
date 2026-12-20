// Tamanho do menu manda em tudo (Danilo, 20/12/2026, missão fecho-20-12, bloco 2):
// menu GRANDE = bebida e batata grandes; menu MÉDIO = tudo médio; sem mistura.
// Provas: pedido da4dd1ab (McMenu McChicken Médio com "Fanta Laranja Zero Grande") e
// c5a69e82 (McMenu Big Mac Grande com "Fuze Tea Médio").
//
// Só ecrã: não mexe em preços nem na conta do servidor. Vale para McMenu e menus iguais
// (Burger King, KFC) que tenham um grupo "Tamanho" e outros grupos com opções por tamanho.
import '../models/product_option.dart';

enum TamanhoMenu { pequeno, medio, grande }

final RegExp _reTamanho = RegExp(
  r'\b(pequen[oa]|small|m[eé]di[oa]|medium|grande|large)\b',
  caseSensitive: false,
);

/// O tamanho que um texto diz ("Grande (Large)", "Fanta Laranja Zero Grande"), ou `null`.
TamanhoMenu? tamanhoDoTexto(String texto) {
  final m = _reTamanho.firstMatch(texto);
  if (m == null) return null;
  final t = m.group(1)!.toLowerCase();
  if (t.startsWith('pequen') || t == 'small') return TamanhoMenu.pequeno;
  if (t.startsWith('m')) return TamanhoMenu.medio;
  return TamanhoMenu.grande;
}

/// O grupo do tamanho do menu ("Tamanho", "Selecione o Tamanho").
bool ehGrupoDoTamanho(ProductOptionGroup g) => g.name.toLowerCase().contains('tamanho');

/// O tamanho escolhido em "Selecione o Tamanho", ou `null` (ainda não escolheu / sem grupo / sem palavra de tamanho).
TamanhoMenu? tamanhoEscolhido(List<ProductOptionGroup> grupos, Map<String, Set<String>> sel) {
  for (final g in grupos) {
    if (!ehGrupoDoTamanho(g)) continue;
    final ids = sel[g.id];
    if (ids == null || ids.isEmpty) return null;
    for (final it in g.items) {
      if (ids.contains(it.id)) return tamanhoDoTexto(it.name);
    }
  }
  return null;
}

/// As opções a mostrar no grupo [g] dado o tamanho escolhido: fora do grupo do tamanho, só as do
/// tamanho escolhido e as que não trazem tamanho no nome (o tamanho segue o menu). Defensivo: sem
/// tamanho escolhido, ou se o filtro esvaziasse o grupo, mostra tudo.
List<ProductOptionItem> itensVisiveis(ProductOptionGroup g, TamanhoMenu? escolhido) {
  if (escolhido == null || ehGrupoDoTamanho(g)) return g.items;
  final f = g.items.where((it) {
    final t = tamanhoDoTexto(it.name);
    return t == null || t == escolhido;
  }).toList();
  return f.isEmpty ? g.items : f;
}
