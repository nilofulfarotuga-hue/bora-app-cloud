import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../utils/promessa_entrega.dart';
import 'interruptores_app.dart';

/// A promessa gravada num pedido (tabela `pedido_promessas`, lida pela função
/// `promessa_do_pedido`).
class PromessaDoPedido {
  const PromessaDoPedido({
    required this.de,
    required this.ate,
    this.adiadoMin = 0,
    this.compensadoTokens = 0,
  });

  /// Início e fim do intervalo prometido (o fim já inclui o tempo a mais que a
  /// loja pediu).
  final DateTime de;
  final DateTime ate;

  /// Minutos que a loja pediu a mais depois de o pedido estar feito.
  final int adiadoMin;

  /// Tokens que a garantia de pontualidade deu por este pedido (0 = nenhum).
  final int compensadoTokens;

  static PromessaDoPedido? deMapa(Object? dados) {
    if (dados is! Map) return null;
    final de = DateTime.tryParse('${dados['prometido_de'] ?? ''}');
    final ate = DateTime.tryParse('${dados['prometido_ate'] ?? ''}');
    if (de == null || ate == null) return null;
    return PromessaDoPedido(
      de: de,
      ate: ate,
      adiadoMin: (dados['adiado_min'] as num?)?.toInt() ?? 0,
      compensadoTokens: (dados['compensado_tokens'] as num?)?.toInt() ?? 0,
    );
  }
}

/// TEMPOS JUSTOS (nota-90 · B15, 05/12/2026) — o ÚNICO sítio da app que vai
/// buscar a promessa de entrega. Listas, página da loja, carrinho e checkout
/// leem daqui, por isso mostram todos o mesmo intervalo; o servidor grava esse
/// mesmo intervalo no pedido quando ele é criado.
///
/// Interruptor `feature_tempos_justos` desligado (o estado de fábrica), sem
/// rede ou sem resposta: [daLoja] devolve `null` e cada ecrã mostra o tempo
/// que mostrava antes.
class PromessaEntregaService extends ChangeNotifier {
  PromessaEntregaService._();
  static final PromessaEntregaService instance = PromessaEntregaService._();

  /// Só para testes: troca a ida ao servidor.
  @visibleForTesting
  Future<List<Map<String, dynamic>>> Function(double lat, double lng)? leitorDeLojas;
  @visibleForTesting
  Future<Object?> Function(String orderId)? leitorDoPedido;

  final Map<String, PromessaEntrega> _porLoja = <String, PromessaEntrega>{};
  String? _chave;
  DateTime? _lidoEm;
  Future<void>? _aLer;
  String? _chaveALer;

  @visibleForTesting
  void esquecer() {
    _porLoja.clear();
    _chave = null;
    _lidoEm = null;
    _aLer = null;
    _chaveALer = null;
    leitorDeLojas = null;
    leitorDoPedido = null;
  }

  /// A promessa em memória para a loja, ou `null` (mostrar o tempo de antes).
  PromessaEntrega? daLoja(String? restaurantId) => restaurantId == null ? null : _porLoja[restaurantId];

  static String _chaveDe(LatLng p) => '${p.latitude.toStringAsFixed(3)},${p.longitude.toStringAsFixed(3)}';

  /// Garante as promessas das lojas para a morada [cliente]. Uma ida ao
  /// servidor por morada, com memória de 2 minutos. Nunca lança.
  Future<void> garantir(LatLng? cliente) async {
    if (cliente == null) return;
    final ligado = await InterruptoresApp.instance.ligado(InterruptoresApp.temposJustos);
    if (!ligado) {
      if (_porLoja.isNotEmpty) {
        _porLoja.clear();
        _chave = null;
        notifyListeners();
      }
      return;
    }
    final chave = _chaveDe(cliente);
    final fresco = _chave == chave && _lidoEm != null && DateTime.now().difference(_lidoEm!).inMinutes < 2;
    if (fresco) return;
    if (_aLer != null && _chaveALer == chave) return _aLer;
    _chaveALer = chave;
    final leitura = _ler(cliente, chave);
    _aLer = leitura;
    try {
      await leitura;
    } finally {
      if (identical(_aLer, leitura)) _aLer = null;
    }
  }

  Future<void> _ler(LatLng cliente, String chave) async {
    try {
      final linhas = await (leitorDeLojas ?? _lerLojasNoServidor)(cliente.latitude, cliente.longitude);
      final novo = <String, PromessaEntrega>{};
      for (final l in linhas) {
        final id = l['restaurant_id'] as String?;
        final de = (l['de_min'] as num?)?.toInt();
        final ate = (l['ate_min'] as num?)?.toInt();
        if (id == null || de == null || ate == null) continue;
        novo[id] = PromessaEntrega(de, ate, fonte: '${l['fonte'] ?? ''}');
      }
      _porLoja
        ..clear()
        ..addAll(novo);
      _chave = chave;
      _lidoEm = DateTime.now();
      notifyListeners();
    } catch (e) {
      debugPrint('[PromessaEntrega] leitura falhou: $e');
    }
  }

  static Future<List<Map<String, dynamic>>> _lerLojasNoServidor(double lat, double lng) async {
    final r = await Supabase.instance.client
        .rpc('promessas_entrega', params: {'p_lat': lat, 'p_lng': lng}).timeout(const Duration(seconds: 8));
    return (r as List).cast<Map<String, dynamic>>();
  }

  /// A promessa gravada no pedido, ou `null` (interruptor desligado, pedido
  /// sem promessa, sem rede). Nunca lança.
  Future<PromessaDoPedido?> doPedido(String orderId) async {
    try {
      if (!await InterruptoresApp.instance.ligado(InterruptoresApp.temposJustos)) return null;
      final dados = await (leitorDoPedido ?? _lerPedidoNoServidor)(orderId);
      return PromessaDoPedido.deMapa(dados);
    } catch (e) {
      debugPrint('[PromessaEntrega] promessa do pedido falhou: $e');
      return null;
    }
  }

  static Future<Object?> _lerPedidoNoServidor(String orderId) => Supabase.instance.client
      .rpc('promessa_do_pedido', params: {'p_order_id': orderId}).timeout(const Duration(seconds: 8));
}
