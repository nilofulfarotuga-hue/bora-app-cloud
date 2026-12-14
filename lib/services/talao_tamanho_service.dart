// Missão estafeta-nao-se-engana (14/12/2026, pedido be861155 — Intermarché).
//
// Depois de subir a foto do talão e ANTES de fechar a compra, a app pede ao
// robô do talão (`ocr-receipt`, modo `tamanho_antes`) para comparar o tamanho
// impresso com o do pedido. Se não bater ("PANT.CH A.CASP.500" contra 225 ml)
// o estafeta vê um aviso vermelho e escolhe [Vou trocar] ou [Fica assim]; a
// escolha vai para o servidor (modo `tamanho_escolha`: order_lifecycle_errors
// e, se ficar assim, uma linha ao Telegram do admin).
//
// Só lê e avisa: não mexe no total do talão, no acerto nem em nenhum valor.
// Falhou (sem rede, robô lento)? Não trava a compra: segue como antes.
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Um artigo cujo tamanho no talão não bate com o do pedido.
@immutable
class AlertaTamanhoTalao {
  const AlertaTamanhoTalao({
    required this.item,
    required this.pedido,
    required this.talao,
    this.productId,
    this.linha,
    this.diferencaCents,
  });

  final String item;
  final String pedido;
  final String talao;
  final String? productId;
  final String? linha;
  final int? diferencaCents;

  factory AlertaTamanhoTalao.fromJson(Map<String, dynamic> m) =>
      AlertaTamanhoTalao(
        item: (m['item'] ?? '').toString(),
        pedido: (m['pedido'] ?? '').toString(),
        talao: (m['talao'] ?? '').toString(),
        productId: m['product_id']?.toString(),
        linha: m['linha']?.toString(),
        diferencaCents: (m['diferenca_cents'] as num?)?.round(),
      );

  Map<String, dynamic> toJson() => {
        'item': item,
        'pedido': pedido,
        'talao': talao,
        if (productId != null) 'product_id': productId,
        if (linha != null) 'linha': linha,
        if (diferencaCents != null) 'diferenca_cents': diferencaCents,
      };
}

class TalaoTamanhoService {
  TalaoTamanhoService._();

  /// O robô pode demorar a ler a foto; passado isto, a compra segue.
  static const Duration limite = Duration(seconds: 25);

  /// Lê a lista `alertas_tamanho` de uma resposta do robô.
  static List<AlertaTamanhoTalao> deResposta(Object? data) {
    if (data is! Map) return const [];
    final l = data['alertas_tamanho'];
    if (l is! List) return const [];
    return l
        .whereType<Map>()
        .map((m) => AlertaTamanhoTalao.fromJson(Map<String, dynamic>.from(m)))
        .where((a) => a.pedido.isNotEmpty && a.talao.isNotEmpty)
        .toList(growable: false);
  }

  /// Compara a foto acabada de subir com o pedido. Lista vazia = nada a avisar
  /// (ou o robô não respondeu a tempo).
  static Future<List<AlertaTamanhoTalao>> antesDeFechar({
    required String orderId,
    required String photoPath,
  }) async {
    try {
      final r = await Supabase.instance.client.functions.invoke(
        'ocr-receipt',
        body: {
          'order_id': orderId,
          'modo': 'tamanho_antes',
          'photo_path': photoPath,
        },
      ).timeout(limite);
      return deResposta(r.data);
    } catch (e) {
      debugPrint('[TalaoTamanho] antes: $e');
      return const [];
    }
  }

  /// Guarda a escolha do estafeta ('trocar' ou 'fica'). Nunca lança.
  static Future<bool> guardarEscolha({
    required String orderId,
    required bool fica,
    required List<AlertaTamanhoTalao> alertas,
  }) async {
    try {
      final r = await Supabase.instance.client.functions.invoke(
        'ocr-receipt',
        body: {
          'order_id': orderId,
          'modo': 'tamanho_escolha',
          'escolha': fica ? 'fica' : 'trocar',
          'alertas': alertas.map((a) => a.toJson()).toList(),
        },
      ).timeout(const Duration(seconds: 15));
      return r.data is Map && (r.data as Map)['ok'] == true;
    } catch (e) {
      debugPrint('[TalaoTamanho] escolha: $e');
      return false;
    }
  }
}
