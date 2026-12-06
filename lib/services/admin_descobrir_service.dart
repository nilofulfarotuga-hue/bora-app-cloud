// lib/services/admin_descobrir_service.dart
//
// Painel admin da secção "Descobrir" (nota-90-2026-12-05, bloco B9).
//  - interruptor `feature_descobrir` e configuração `descobrir_colecoes`
//    por `admin_update_setting` (fica registado em admin_audit_log);
//  - `descobrir_colecoes(p_tudo => true)`: as 6 coleções com as lojas que
//    cada uma mostra agora (só admin);
//  - tabelas `descobrir_lojas_da_terra` e `listas_prontas` (RLS: só admin
//    escreve). Uma lista nunca é apagada: desativa-se.
// Não mexe em preços nem em pedidos.
import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/descobrir.dart';

const kChaveDescobrirLigado = 'feature_descobrir';
const kChaveDescobrirColecoes = 'descobrir_colecoes';

/// Uma loja na lista "Lojas da terra" do painel.
class LojaDaTerraAdmin {
  const LojaDaTerraAdmin({
    required this.id,
    required this.nome,
    required this.daTerra,
  });
  final String id;
  final String nome;
  final bool daTerra;

  LojaDaTerraAdmin com({required bool daTerra}) =>
      LojaDaTerraAdmin(id: id, nome: nome, daTerra: daTerra);
}

/// O que o painel lê e grava. Existe para os testes trocarem o servidor.
abstract class AdminDescobrirFonte {
  /// `null` = a linha do interruptor não existe (migração por aplicar).
  Future<bool?> ligado();
  Future<void> definirLigado(bool valor);

  /// A configuração `descobrir_colecoes` (mapa vazio se não existir).
  Future<Map<String, dynamic>> config();
  Future<void> gravarConfig(Map<String, dynamic> config);

  /// As 6 coleções, mesmo desligadas ou com poucas lojas.
  Future<List<ColecaoLojas>> colecoes();

  /// Todas as lojas aprovadas, com a marca "da terra".
  Future<List<LojaDaTerraAdmin>> lojas();
  Future<void> marcarDaTerra(String restaurantId, bool daTerra);

  /// Todas as listas prontas (ativas e desativadas).
  Future<List<ListaPronta>> listas();

  /// Cria (id null) ou atualiza uma lista.
  Future<void> gravarLista(ListaPronta lista);
}

class AdminDescobrirService implements AdminDescobrirFonte {
  AdminDescobrirService._();
  static final AdminDescobrirService instance = AdminDescobrirService._();

  static const Duration _limite = Duration(seconds: 12);

  SupabaseClient get _sb => Supabase.instance.client;

  Future<Object?> _valor(String chave) async {
    final linha = await _sb
        .from('platform_settings')
        .select('value')
        .eq('key', chave)
        .maybeSingle()
        .timeout(_limite);
    return linha?['value'];
  }

  @override
  Future<bool?> ligado() async {
    final v = await _valor(kChaveDescobrirLigado);
    if (v == null) return null;
    return '$v'.replaceAll('"', '').trim().toLowerCase() != 'false';
  }

  @override
  Future<void> definirLigado(bool valor) async {
    await _sb.rpc('admin_update_setting', params: {
      'p_key': kChaveDescobrirLigado,
      'p_value': valor,
    }).timeout(_limite);
  }

  @override
  Future<Map<String, dynamic>> config() async {
    final v = await _valor(kChaveDescobrirColecoes);
    return v is Map ? v.cast<String, dynamic>() : <String, dynamic>{};
  }

  @override
  Future<void> gravarConfig(Map<String, dynamic> config) async {
    await _sb.rpc('admin_update_setting', params: {
      'p_key': kChaveDescobrirColecoes,
      'p_value': config,
    }).timeout(_limite);
  }

  @override
  Future<List<ColecaoLojas>> colecoes() async {
    final res = await _sb
        .rpc('descobrir_colecoes', params: {'p_tudo': true}).timeout(_limite);
    return [
      for (final e in (res as List).whereType<Map>())
        if (ColecaoLojas.fromJson(e.cast<String, dynamic>()) case final c?) c,
    ];
  }

  @override
  Future<List<LojaDaTerraAdmin>> lojas() async {
    final lojas = await _sb
        .from('restaurants')
        .select('id, name')
        .eq('approval_status', 'approved')
        .order('name')
        .timeout(_limite);
    final marcas = await _sb
        .from('descobrir_lojas_da_terra')
        .select('restaurant_id, da_terra')
        .timeout(_limite);
    final daTerra = <String>{
      for (final m in (marcas as List).whereType<Map>())
        if (m['da_terra'] == true) '${m['restaurant_id']}',
    };
    return [
      for (final l in (lojas as List).whereType<Map>())
        LojaDaTerraAdmin(
          id: '${l['id']}',
          nome: '${l['name'] ?? l['id']}',
          daTerra: daTerra.contains('${l['id']}'),
        ),
    ];
  }

  @override
  Future<void> marcarDaTerra(String restaurantId, bool daTerra) async {
    await _sb.from('descobrir_lojas_da_terra').upsert({
      'restaurant_id': restaurantId,
      'da_terra': daTerra,
      'atualizado_em': DateTime.now().toUtc().toIso8601String(),
      'atualizado_por': _sb.auth.currentUser?.id,
    }, onConflict: 'restaurant_id').timeout(_limite);
  }

  @override
  Future<List<ListaPronta>> listas() async {
    final res = await _sb
        .from('listas_prontas')
        .select('id, slug, titulo, descricao, icone, itens, ordem, ativa')
        .order('ordem')
        .order('titulo')
        .timeout(_limite);
    return [
      for (final e in (res as List).whereType<Map>())
        if (ListaPronta.fromJson(e.cast<String, dynamic>()) case final l?) l,
    ];
  }

  @override
  Future<void> gravarLista(ListaPronta lista) async {
    final dados = <String, dynamic>{
      'titulo': lista.titulo,
      'descricao': lista.descricao,
      'icone': lista.icone,
      'itens': [for (final i in lista.itens) i.toJson()],
      'ordem': lista.ordem,
      'ativa': lista.ativa,
      'atualizado_em': DateTime.now().toUtc().toIso8601String(),
    };
    final id = lista.id;
    if (id == null) {
      await _sb
          .from('listas_prontas')
          .insert({...dados, 'slug': lista.slug}).timeout(_limite);
    } else {
      await _sb
          .from('listas_prontas')
          .update(dados)
          .eq('id', id)
          .timeout(_limite);
    }
  }
}
