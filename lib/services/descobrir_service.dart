// lib/services/descobrir_service.dart
//
// Secção "Descobrir" do cliente (nota-90-2026-12-05, bloco B9). Tudo vem do
// servidor e é SÓ LEITURA:
//  - `descobrir_colecoes()` → por coleção, a ordem das lojas (sem contagens);
//  - tabela `listas_prontas` → as listas prontas de mercado ativas;
//  - `descobrir_lista_do_mercado(lista, mercado)` → cada pedido de produto
//    resolvido no catálogo do mercado, com as marcas à escolha.
// Não mexe em preços: os produtos vêm no formato do catálogo e o carrinho
// enche-se pelo caminho normal (`encherCarrinhoDaLista`).
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/descobrir.dart';
import '../models/partner_product.dart';
import '../utils/sessao.dart';
import 'interruptores_app.dart';

/// De onde a secção lê. Existe para os testes trocarem o servidor.
abstract class DescobrirFonte {
  /// O interruptor `feature_descobrir`.
  Future<bool> ligado();

  /// As coleções que o servidor mostra agora (já só as visíveis).
  Future<List<ColecaoLojas>> colecoes();

  /// As listas prontas ativas, pela ordem do painel.
  Future<List<ListaPronta>> listas();

  /// Resolve a lista [slug] no catálogo do mercado [restaurantId]. Lança se o
  /// servidor não responder a tempo (quem chama mostra o erro no ecrã).
  Future<ListaResolvida> resolver(
    String slug,
    String restaurantId,
    PartnerProduct? Function(Map<String, dynamic> linha) produto,
  );
}

class DescobrirService implements DescobrirFonte {
  DescobrirService._();
  static final DescobrirService instance = DescobrirService._();

  static const Duration _limite = Duration(seconds: 12);

  /// A lista tem de ir ao carrinho em menos de 10 segundos: o servidor tem 8
  /// para resolver o catálogo (medido em produção a 05/12/2026: 2,2 s para os
  /// 8 produtos do "Pequeno-almoço" no Continente).
  static const Duration limiteResolver = Duration(seconds: 8);

  @override
  Future<bool> ligado() =>
      InterruptoresApp.instance.ligado(InterruptoresApp.descobrir);

  @override
  Future<List<ColecaoLojas>> colecoes() async {
    // A função está fechada a quem não tem sessão: o visitante nem a chama.
    if (!temSessao()) return const [];
    try {
      final res = await Supabase.instance.client
          .rpc('descobrir_colecoes')
          .timeout(_limite);
      if (res is! List) return const [];
      return [
        for (final e in res.whereType<Map>())
          if (ColecaoLojas.fromJson(e.cast<String, dynamic>()) case final c?) c,
      ];
    } catch (e) {
      debugPrint('[Descobrir] colecoes: $e');
      return const [];
    }
  }

  @override
  Future<List<ListaPronta>> listas() async {
    if (!temSessao()) return const [];
    try {
      final res = await Supabase.instance.client
          .from('listas_prontas')
          .select('id, slug, titulo, descricao, icone, itens, ordem, ativa')
          .eq('ativa', true)
          .order('ordem')
          .order('titulo')
          .timeout(_limite);
      return [
        for (final e in (res as List).whereType<Map>())
          if (ListaPronta.fromJson(e.cast<String, dynamic>()) case final l?)
            if (l.itens.isNotEmpty) l,
      ];
    } catch (e) {
      debugPrint('[Descobrir] listas: $e');
      return const [];
    }
  }

  @override
  Future<ListaResolvida> resolver(
    String slug,
    String restaurantId,
    PartnerProduct? Function(Map<String, dynamic> linha) produto,
  ) async {
    final res = await Supabase.instance.client.rpc(
      'descobrir_lista_do_mercado',
      params: {'p_lista': slug, 'p_restaurant_id': restaurantId},
    ).timeout(limiteResolver);
    if (res is! Map) throw StateError('resposta_invalida');
    return ListaResolvida.fromJson(res.cast<String, dynamic>(), produto);
  }
}
