// Missão estafeta-nao-se-engana, bloco B5 (14/12/2026): código de barras que
// aprende sozinho — base para o futuro, DESLIGADO.
//
// Como fazem a Instacart, a Shipt e a Uber Eats: o estafeta lê o código de
// barras de cada produto e a app avisa se não é o do pedido. Nós ainda não
// temos códigos no catálogo, por isso eles aprendem-se: cada leitura fica em
// `product_ean_vistos`; quando o mesmo EAN é visto 2 vezes num produto em
// talões sem alerta de tamanho, grava-se em `products.ean` (servidor,
// migração 20261214200000). Se o EAN lido for de OUTRO produto, a app avisa
// "Este não é o produto do pedido".
//
// Tudo atrás de `estafeta_codigo_barras_ativo` (platform_settings, começa a
// false; interruptor no painel admin). Decisão da missão (opção mais segura):
// sem pacote nativo de câmara novo nesta versão (um pacote nativo novo pode
// partir o build Android/iPhone que só corre depois de juntar); o botão abre
// um campo para escrever os 13 números do código, que funciona igual nas 3
// plataformas. A câmara entra quando o interruptor for para ligar.
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'definicoes_cache.dart';
import 'interruptores_app.dart';

/// Resultado de uma leitura.
@immutable
class LeituraEan {
  const LeituraEan({required this.ok, this.outroProduto});

  final bool ok;

  /// Nome do produto a quem este EAN já pertence, quando não é o do pedido.
  final String? outroProduto;

  bool get produtoErrado => (outroProduto ?? '').isNotEmpty;
}

class CodigoBarrasService {
  CodigoBarrasService._();

  static const String chaveInterruptor = InterruptoresApp.codigoBarrasEstafeta;

  /// EAN-8, UPC-A (12), EAN-13 ou GTIN-14, só algarismos, com o dígito de
  /// controlo certo.
  static bool eanValido(String ean) {
    final s = ean.trim();
    if (!RegExp(r'^(\d{8}|\d{12,14})$').hasMatch(s)) return false;
    final d = s.split('').map(int.parse).toList();
    final controlo = d.removeLast();
    var soma = 0;
    for (var i = 0; i < d.length; i++) {
      // A contar da direita: posições ímpares × 3.
      final peso = (d.length - i).isOdd ? 3 : 1;
      soma += d[i] * peso;
    }
    return (10 - soma % 10) % 10 == controlo;
  }

  /// O interruptor (falso em erro: o botão não aparece).
  static Future<bool> ativo() async {
    try {
      final v = await lerDefinicao(Supabase.instance.client, chaveInterruptor);
      return v == true || v == 'true' || v == '"true"';
    } catch (_) {
      return false;
    }
  }

  /// Regista a leitura e diz se o EAN já é de outro produto.
  static Future<LeituraEan> registar({
    required String orderId,
    required String productId,
    required String ean,
  }) async {
    try {
      final r = await Supabase.instance.client.rpc('estafeta_ean_visto',
          params: {
            'p_order_id': orderId,
            'p_product_id': productId,
            'p_ean': ean.trim(),
          });
      if (r is Map) {
        return LeituraEan(
          ok: r['ok'] == true,
          outroProduto: r['outro_produto'] as String?,
        );
      }
      return const LeituraEan(ok: false);
    } catch (e) {
      debugPrint('[CodigoBarras] $e');
      return const LeituraEan(ok: false);
    }
  }
}
