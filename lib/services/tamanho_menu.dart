// Tamanho do menu manda em tudo (Danilo, 20/12/2026, missão fecho-20-12, bloco 2):
// menu GRANDE = bebida e batata grandes; menu MÉDIO = tudo médio; sem mistura.
// Provas: pedido da71450d (McMenu McChicken Médio com "Fanta Laranja Zero Grande") e
// c5a69e82 (McMenu Big Mac Grande com "Fuze Tea Médio").
//
// Só ecrã: não mexe em preços nem na conta do servidor. Vale para McMenu e menus iguais
// (Burger King, KFC) que tenham um grupo "Tamanho" e outros grupos com opções por tamanho.
import '../models/product_option.dart';

enum TamanhoMenu { pequeno, medio, grande }

final RegExp _reTamanho = RegExp(
  r'\b(pequen[oa]s?|small|m[eé]di[oa]s?|medium|grandes?|large)\b',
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

/// Correção do Juiz (20/12/2026, revisão do #193): NUNCA se esconde nenhuma bebida. No catálogo real a
/// palavra de tamanho no nome da bebida ("Coca-Cola Média", "Fuze Tea … Médio") é só a bebida base e há
/// erros ("Fanta Laranja Zero Grande" nos McMenus e "… Média" no Share Box): filtrar por ela tirava a
/// Coca-Cola, o Sumol e o Fuze Tea do menu Grande. Quem manda é o grupo do tamanho (o +1,57 € do Grande
/// paga bebida e batata grandes); a bebida mostra-se sem tamanho ([nomeSemTamanho]).
List<ProductOptionItem> itensVisiveis(ProductOptionGroup g, TamanhoMenu? escolhido) => g.items;

/// O produto é um menu com grupo de tamanho ("Selecione o Tamanho" com Médio/Grande).
bool temGrupoDoTamanho(List<ProductOptionGroup> grupos) =>
    grupos.any((g) => ehGrupoDoTamanho(g) && g.items.any((i) => tamanhoDoTexto(i.name) != null));

/// "Coca-Cola Zero Média" → "Coca-Cola Zero"; "Fuze Tea Pêssego Hibisco Zero Açúcar Médio" → "Fuze Tea Pêssego
/// Hibisco Zero Açúcar"; "Batata" fica igual. Nunca devolve texto vazio.
String nomeSemTamanho(String nome) {
  final s = nome.replaceAll(_reTamanho, ' ').replaceAll(RegExp(r'\(\s*\)'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
  return s.isEmpty ? nome : s;
}
