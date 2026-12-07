import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../l10n/tr.dart';
import 'interruptores_app.dart';

/// nota-90 B29 (06/12/2026) — Porta certa.
///
/// Na entrega o estafeta guarda o pino exato da porta (onde está agora) e uma
/// foto da entrada; na próxima entrega na mesma morada o estafeta que a levar vê
/// o pino e a foto. Só estafetas (o atribuído ao pedido) e o admin veem; o
/// cliente nunca vê. Tudo passa pelas funções do servidor
/// `estafeta_porta_certa_ler` / `estafeta_porta_certa_guardar` (PROPOSTA
/// `PROPOSTA_20261206_nota90_b29_porta_certa.sql`); a foto sobe pela Edge
/// Function `upload-order-photo`, com nome `porta_*` (é o nome que a política do
/// balde deixa abrir aos estafetas).
class PortaCerta {
  const PortaCerta({
    required this.id,
    required this.lat,
    required this.lng,
    this.fotoUrl,
    this.nota,
    this.atualizadaEm,
    this.destePedido = false,
  });

  final String id;
  final double lat;
  final double lng;
  final String? fotoUrl;
  final String? nota;
  final DateTime? atualizadaEm;

  /// Foi guardada neste mesmo pedido (pelo próprio estafeta, agora).
  final bool destePedido;

  /// `null` quando o JSON não traz uma porta válida (sem pino).
  static PortaCerta? deJson(Object? j) {
    if (j is! Map) return null;
    final lat = j['pino_lat'];
    final lng = j['pino_lng'];
    if (lat is! num || lng is! num) return null;
    String? texto(Object? v) {
      final s = v?.toString().trim() ?? '';
      return s.isEmpty ? null : s;
    }

    return PortaCerta(
      id: '${j['id'] ?? ''}',
      lat: lat.toDouble(),
      lng: lng.toDouble(),
      fotoUrl: texto(j['foto_url']),
      nota: texto(j['nota']),
      atualizadaEm: DateTime.tryParse('${j['atualizado_em'] ?? ''}'),
      destePedido: j['deste_pedido'] == true,
    );
  }
}

/// O que o servidor respondeu à leitura.
class LeituraPortaCerta {
  const LeituraPortaCerta({required this.ligado, this.porta});

  /// Interruptor `feature_porta_certa` ligado no servidor.
  final bool ligado;
  final PortaCerta? porta;

  static const desligado = LeituraPortaCerta(ligado: false);
}

typedef ChamarRpcPortaCerta = Future<dynamic> Function(
    String funcao, Map<String, dynamic> params);
typedef EnviarFotoPortaCerta = Future<String?> Function(
    Uint8List bytes, String nomeFicheiro);

class PortaCertaService {
  PortaCertaService({
    ChamarRpcPortaCerta? rpc,
    EnviarFotoPortaCerta? enviarFoto,
    Future<bool> Function()? interruptor,
  })  : _rpc = rpc ?? _rpcSupabase,
        _enviarFoto = enviarFoto ?? _enviarFotoSupabase,
        _interruptor = interruptor ?? _interruptorDoPainel;

  static PortaCertaService instance = PortaCertaService();

  final ChamarRpcPortaCerta _rpc;
  final EnviarFotoPortaCerta _enviarFoto;

  /// Interruptor `feature_porta_certa` lido na app (cache de 2 min): desligado,
  /// nem se pergunta ao servidor.
  final Future<bool> Function() _interruptor;

  static Future<bool> _interruptorDoPainel() =>
      InterruptoresApp.instance.ligado(InterruptoresApp.portaCerta);

  /// Tamanho máximo da nota (igual ao servidor).
  static const notaMax = 200;

  static Future<dynamic> _rpcSupabase(
          String funcao, Map<String, dynamic> params) =>
      Supabase.instance.client
          .rpc(funcao, params: params)
          .timeout(const Duration(seconds: 10));

  static Future<String?> _enviarFotoSupabase(
      Uint8List bytes, String nomeFicheiro) async {
    final up = await Supabase.instance.client.functions.invoke(
      'upload-order-photo',
      body: {'fileBase64': base64Encode(bytes), 'fileName': nomeFicheiro},
    ).timeout(const Duration(seconds: 40));
    final data = up.data;
    return (data is Map && data['success'] == true)
        ? data['url'] as String?
        : null;
  }

  /// Nome do ficheiro da foto: tem de começar por `porta_` (o servidor e a
  /// política do balde só aceitam esse nome).
  static String nomeDaFoto(String orderId, DateTime agora) =>
      'porta_${orderId}_${agora.millisecondsSinceEpoch}.jpg';

  /// A porta guardada para a morada do pedido. Nunca lança: sem rede ou com
  /// erro do servidor devolve "desligado" (a app simplesmente não mostra nada).
  Future<LeituraPortaCerta> ler(String orderId) async {
    try {
      if (!await _interruptor()) return LeituraPortaCerta.desligado;
      final r = await _rpc('estafeta_porta_certa_ler', {'p_order_id': orderId});
      if (r is! Map || r['ok'] != true || r['ligado'] != true) {
        return LeituraPortaCerta.desligado;
      }
      return LeituraPortaCerta(ligado: true, porta: PortaCerta.deJson(r['porta']));
    } catch (e) {
      debugPrint('[porta-certa] ler $orderId: $e');
      return LeituraPortaCerta.desligado;
    }
  }

  /// Guarda o pino (onde o estafeta está agora) e, se houver, a foto e a nota.
  /// Devolve `null` quando ficou guardado; senão o código do erro (ver
  /// [mensagemDoErro]). Nunca lança.
  Future<String?> guardar({
    required String orderId,
    required double lat,
    required double lng,
    Uint8List? foto,
    String? nota,
    DateTime? agora,
  }) async {
    final textoNota = (nota ?? '').trim();
    if (textoNota.length > notaMax) return 'nota_longa';
    String? url;
    if (foto != null) {
      try {
        url = await _enviarFoto(foto, nomeDaFoto(orderId, agora ?? DateTime.now()));
      } catch (e) {
        debugPrint('[porta-certa] foto $orderId: $e');
        url = null;
      }
      if (url == null) return 'foto_falhou';
    }
    try {
      final r = await _rpc('estafeta_porta_certa_guardar', {
        'p_order_id': orderId,
        'p_lat': lat,
        'p_lng': lng,
        'p_foto_url': url,
        'p_nota': textoNota.isEmpty ? null : textoNota,
      });
      if (r is Map && r['ok'] == true) return null;
      return (r is Map ? r['error'] as String? : null) ?? 'erro';
    } on TimeoutException {
      return 'sem_rede';
    } catch (e) {
      debugPrint('[porta-certa] guardar $orderId: $e');
      return 'sem_rede';
    }
  }

  /// O erro em PT-PT, para o estafeta ler.
  static String mensagemDoErro(String codigo) => switch (codigo) {
        'longe_da_morada' =>
          'Estás longe da morada do cliente. Guarda a porta quando estiveres à porta.'.tr,
        'url_invalida' || 'foto_falhou' =>
          'Não foi possível enviar a foto. Tenta outra vez.'.tr,
        'nota_longa' => 'A nota pode ter no máximo 200 letras.'.tr,
        'sem_ponto_entrega' =>
          'Este pedido não tem o ponto da morada no mapa: não dá para guardar a porta.'.tr,
        'estado_invalido' =>
          'Só dá para guardar a porta durante a entrega.'.tr,
        'desligado' => 'A porta certa está desligada de momento.'.tr,
        'sem_posicao' =>
          'Não foi possível saber onde estás. Liga a localização e tenta outra vez.'.tr,
        'sem_rede' =>
          'Sem ligação. Verifica a internet e tenta outra vez.'.tr,
        _ => 'Não foi possível guardar a porta. Tenta outra vez.'.tr,
      };
}
