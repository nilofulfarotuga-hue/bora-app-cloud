// lib/services/lista_barata_service.dart
//
// "Lista mais barata da Guarda" (nota-90 B33, 06/12/2026). Fala com o servidor:
//  - interruptor `feature_lista_mais_barata` (nasce desligado);
//  - `lista_mais_barata(itens, origem)` → a comparação (só leitura do catálogo;
//    regista a comparação para o painel);
//  - Edge Function `lista-barata-foto` → lê a foto da lista com o Claude Haiku
//    (porteiro ia_claude_pode, ia_gastos e ração por dia no servidor).
// Não mexe em preços nem em dinheiro: os totais vêm do servidor e o carrinho
// enche-se pelo caminho normal (`encherCarrinhoDaLista`).
import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/lista_barata.dart';
import '../utils/sessao.dart';
import 'interruptores_app.dart';

/// O que a leitura da foto devolveu.
class LeituraFotoLista {
  const LeituraFotoLista({required this.ok, this.itens = const [], this.motivo});

  final bool ok;
  final List<ItemListaBarata> itens;

  /// desligado · racao_esgotada · ia_indisponivel · formato · tamanho · rede
  final String? motivo;
}

/// De onde a "Lista mais barata" lê. Existe para os testes trocarem o servidor.
abstract class ListaBarataFonte {
  Future<bool> ligado();

  /// Compara a lista. Lança se o servidor não responder a tempo.
  Future<ResultadoListaBarata> comparar(
    List<ItemListaBarata> itens, {
    String origem = 'escrito',
  });

  /// Lê a lista de uma foto (JPEG, PNG ou WebP).
  Future<LeituraFotoLista> lerFoto(Uint8List bytes, String mime);
}

class ListaBarataService implements ListaBarataFonte {
  ListaBarataService._();
  static final ListaBarataService instance = ListaBarataService._();

  /// 15 produtos em 4 lojas: ~1 s no servidor (medido a 06/12 com as
  /// pesquisas da função em produção, só leitura). Margem para rede fraca.
  static const Duration limiteComparar = Duration(seconds: 15);
  static const Duration limiteFoto = Duration(seconds: 40);

  @override
  Future<bool> ligado() async {
    if (!temSessao()) return false;
    return InterruptoresApp.instance.ligado(InterruptoresApp.listaMaisBarata);
  }

  @override
  Future<ResultadoListaBarata> comparar(
    List<ItemListaBarata> itens, {
    String origem = 'escrito',
  }) async {
    final res = await Supabase.instance.client.rpc(
      'lista_mais_barata',
      params: {
        'p_itens': [for (final e in itens) e.toJson()],
        'p_origem': origem,
      },
    ).timeout(limiteComparar);
    if (res is! Map) throw StateError('resposta_invalida');
    return ResultadoListaBarata.fromJson(res.cast<String, dynamic>());
  }

  @override
  Future<LeituraFotoLista> lerFoto(Uint8List bytes, String mime) async {
    try {
      final res = await Supabase.instance.client.functions.invoke(
        'lista-barata-foto',
        body: {'imagem_base64': base64Encode(bytes), 'mime': mime},
      ).timeout(limiteFoto);
      final d = res.data;
      if (d is! Map) return const LeituraFotoLista(ok: false, motivo: 'rede');
      if (d['ok'] != true) {
        return LeituraFotoLista(
            ok: false, motivo: '${d['reason'] ?? d['error'] ?? 'rede'}');
      }
      return LeituraFotoLista(ok: true, itens: [
        for (final e in (d['itens'] as List? ?? const []).whereType<Map>())
          if ('${e['nome'] ?? ''}'.trim().length >= 2)
            ItemListaBarata(
              nome: '${e['nome']}'.trim(),
              unidades: ((e['unidades'] as num?)?.toInt() ?? 1).clamp(1, 20),
            ),
      ]);
    } catch (e) {
      debugPrint('[ListaBarata] foto: $e');
      return const LeituraFotoLista(ok: false, motivo: 'rede');
    }
  }
}
