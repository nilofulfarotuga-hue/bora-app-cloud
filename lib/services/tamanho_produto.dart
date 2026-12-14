// Missão estafeta-nao-se-engana (14/12/2026, pedido be861155 — Intermarché).
//
// A cliente pediu "Pantene - Champô Nutri-Plex Anticaspa, 225ml" e o estafeta
// levou o frasco de 500 ml (talão "PANT.CH A.CASP.500", 4,72 € de prejuízo):
// o tamanho estava no fim do nome, em letra pequena. A lista de compras passa
// a mostrar o tamanho numa etiqueta grande.
//
// A fonte de verdade é o servidor: `public.tamanho_do_produto(nome)` e a RPC
// `public.estafeta_info_itens(p_order_id)` (migração 20261214182806). Este
// ficheiro tem:
//   * [tamanhoDoNome] — cópia em Dart da MESMA regra, usada quando a RPC falha
//     (sem rede, pedido antigo). O teste test/tamanho_produto_test.dart prova
//     que dá o mesmo resultado que o SQL nos exemplos da missão.
//   * [InfoItemEstafeta] e [EstafetaInfoItensService] — a leitura da RPC.
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const String _unidades =
    '(kg|kgs|quilos?|gramas?|grs?|g|ml|cl|dl|litros?|lts?|lt|l|unidades|'
    'unidade|unid|und|un|pecas|peca|rolos|doses|capsulas|saquetas|'
    'comprimidos|toalhitas|pedacos)';

// Postgres: '\M' (fim de palavra) == Dart '\b' depois de uma letra da unidade;
// '\m' (início de palavra) == '\b' antes de uma letra.
final RegExp _multiplo = RegExp(
    r'(\d+)\s*[x×]\s*(\d+(?:[.,]\d+)?)\s*' + _unidades + r'\b');
final RegExp _pack = RegExp(r'\bpack\s*(?:de\s*)?(\d+)');
final RegExp _simples = RegExp(r'(\d+(?:[.,]\d+)?)\s*' + _unidades + r'\b');
final RegExp _pmg =
    RegExp(r'\b(pequen[oa]s?|medi[oa]s?|grandes?|familiar)\b');

const Map<String, String> _semAcento = {
  'á': 'a', 'à': 'a', 'â': 'a', 'ã': 'a', 'ä': 'a', 'å': 'a',
  'é': 'e', 'è': 'e', 'ê': 'e', 'ë': 'e',
  'í': 'i', 'ì': 'i', 'î': 'i', 'ï': 'i',
  'ó': 'o', 'ò': 'o', 'ô': 'o', 'õ': 'o', 'ö': 'o',
  'ú': 'u', 'ù': 'u', 'û': 'u', 'ü': 'u',
  'ç': 'c', 'ñ': 'n', 'ý': 'y', 'ÿ': 'y', '×': 'x',
};

/// `public.f_unaccent`: minúsculas e sem acentos.
String _normalizar(String s) {
  final b = StringBuffer();
  for (final ch in s.toLowerCase().split('')) {
    b.write(_semAcento[ch] ?? ch);
  }
  return b.toString();
}

/// `public.unidade_tamanho`.
String _unidade(String u) {
  if (const {'kg', 'kgs', 'quilo', 'quilos'}.contains(u)) return 'kg';
  if (RegExp(r'^(g|gr|grs|grama|gramas)$').hasMatch(u)) return 'g';
  if (const {'ml', 'cl', 'dl'}.contains(u)) return u;
  if (RegExp(r'^(l|lt|lts|litro|litros)$').hasMatch(u)) return 'L';
  if (RegExp(r'^(un|und|unid|unidade|unidades)$').hasMatch(u)) return 'un';
  if (u.startsWith('peca')) return 'peças';
  if (u.startsWith('pedaco')) return 'pedaços';
  if (u.startsWith('capsula')) return 'cápsulas';
  return u;
}

/// O tamanho escrito no nome do produto, igual a `public.tamanho_do_produto`:
/// "225 ml", "6 x 33 cl", "pack 3 · 15 ml", "1,5 L", "MÉDIO", "200 g · GRANDE".
/// `null` quando o nome não diz o tamanho.
String? tamanhoDoNome(String? nome) {
  final n = _normalizar(nome ?? '');
  final r = <String>[];
  final mx = _multiplo.firstMatch(n);
  if (mx != null) {
    r.add('${mx.group(1)} x ${mx.group(2)} ${_unidade(mx.group(3)!)}');
  } else {
    final mp = _pack.firstMatch(n);
    if (mp != null) r.add('pack ${mp.group(1)}');
    final ms = _simples.firstMatch(n);
    if (ms != null) r.add('${ms.group(1)} ${_unidade(ms.group(2)!)}');
  }
  final mg = _pmg.firstMatch(n);
  if (mg != null) {
    final w = mg.group(1)!;
    r.add(w.startsWith('pequen')
        ? 'PEQUENO'
        : w.startsWith('medi')
            ? 'MÉDIO'
            : w.startsWith('grande')
                ? 'GRANDE'
                : w.toUpperCase());
  }
  return r.isEmpty ? null : r.join(' · ');
}

/// A letra P/M/G de um tamanho ("MÉDIO" → "M", "200 g · GRANDE" → "G").
/// Também lê a escolha de tamanho de um menu ("Médio (Medium)", "Grande").
/// `null` quando não há P/M/G.
String? letraPmg(String? tamanho) {
  final n = _normalizar(tamanho ?? '');
  final m = _pmg.firstMatch(n);
  if (m == null) return null;
  final w = m.group(1)!;
  if (w.startsWith('pequen')) return 'P';
  if (w.startsWith('medi')) return 'M';
  if (w.startsWith('grande')) return 'G';
  return null; // "familiar" não é P/M/G: fica só a palavra.
}

/// A palavra do P/M/G para pôr ao lado da letra.
String palavraPmg(String letra) =>
    const {'P': 'PEQUENO', 'M': 'MÉDIO', 'G': 'GRANDE'}[letra] ?? letra;

/// O tamanho sem a palavra P/M/G (que já vai no círculo vermelho):
/// "60 g · MÉDIO" → "60 g"; "MÉDIO" → null.
String? tamanhoSemPmg(String? tamanho) {
  if (tamanho == null) return null;
  final partes = tamanho
      .split(' · ')
      .where((p) => letraPmg(p) == null)
      .toList(growable: false);
  return partes.isEmpty ? null : partes.join(' · ');
}

/// Uma linha da RPC `estafeta_info_itens`.
@immutable
class InfoItemEstafeta {
  const InfoItemEstafeta({
    required this.productId,
    this.tamanho,
    this.foto,
    this.outrosTamanhos = const [],
  });

  final String productId;
  final String? tamanho;
  final String? foto;

  /// Tamanhos dos irmãos disponíveis na mesma loja ("500 ml", "1 L").
  final List<String> outrosTamanhos;

  factory InfoItemEstafeta.fromJson(Map<String, dynamic> m) =>
      InfoItemEstafeta(
        productId: (m['product_id'] ?? '').toString(),
        tamanho: (m['tamanho'] as String?)?.trim().isEmpty ?? true
            ? null
            : (m['tamanho'] as String).trim(),
        foto: m['foto'] as String?,
        outrosTamanhos: ((m['outros_tamanhos'] as List?) ?? const [])
            .where((e) => e != null && e.toString().trim().isNotEmpty)
            .map((e) => e.toString())
            .toList(growable: false),
      );

  /// Sem resposta do servidor: o tamanho tirado do nome em Dart, sem irmãos.
  factory InfoItemEstafeta.doNome(String productId, String nome) =>
      InfoItemEstafeta(productId: productId, tamanho: tamanhoDoNome(nome));
}

/// Lê `estafeta_info_itens` uma vez ao abrir a lista de compras.
class EstafetaInfoItensService {
  EstafetaInfoItensService._();

  /// Converte a resposta da RPC num mapa productId → info (o 1.º de cada).
  static Map<String, InfoItemEstafeta> deResposta(Object? resposta) {
    final out = <String, InfoItemEstafeta>{};
    if (resposta is! List) return out;
    for (final r in resposta) {
      if (r is! Map) continue;
      final info = InfoItemEstafeta.fromJson(Map<String, dynamic>.from(r));
      if (info.productId.isEmpty) continue;
      out.putIfAbsent(info.productId, () => info);
    }
    return out;
  }

  /// `null` quando a chamada falha (a lista usa então [tamanhoDoNome]).
  static Future<Map<String, InfoItemEstafeta>?> buscar(String orderId) async {
    try {
      final r = await Supabase.instance.client
          .rpc('estafeta_info_itens', params: {'p_order_id': orderId});
      return deResposta(r);
    } catch (e) {
      debugPrint('[EstafetaInfoItens] $e');
      return null;
    }
  }
}
