import 'package:flutter/foundation.dart';
import 'package:flutter_stripe/flutter_stripe.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/cleaning_qualidade_models.dart';
import '../models/falha_de_acao.dart';
import 'stripe_contas.dart';

/// O que os ecrãs da qualidade da limpeza pedem ao servidor. Interface para os testes
/// poderem trocar o servidor por um falso (sem rede).
abstract class LimpezaQualidadeApi {
  Future<QualidadeDefs> definicoes();
  Future<List<CleaningPhoto>> fotos(String bookingId);
  Future<String?> urlFoto(String path);
  Future<void> enviarFoto(String bookingId, String kind, Uint8List bytes, {String extensao = 'jpg'});
  Future<List<CleaningExtra>> catalogoExtras();

  /// Preço/h da limpeza «Uma vez» (cleaning_hourly_cents), para MOSTRAR o preço dos extras.
  Future<int> centsPorHora();
  Future<Map<String, dynamic>?> juntarExtras(String bookingId, List<String> codigos);
  Future<TempoExtraEstado> tempoExtra(String bookingId);
  Future<TempoExtraPedido> pedirTempoExtra(String bookingId, int horas, String metodo, String chave);
  Future<TempoExtraPedido> responderTempoExtra(String pedidoId, bool aceitar);
  Future<String> cobrarTempoExtra(String pedidoId, {String? telefone});
  Future<String> confirmarTempoExtra(String pedidoId);

  /// 3D Secure (01/12): o banco pediu confirmação ao cobrar o cartão guardado. Abre a confirmação do
  /// banco no telemóvel e relê o pagamento. Devolve o estado ('pago', 'a_cobrar', 'falhou').
  Future<String> autenticarTempoExtra(String pedidoId);
  Future<GarantiaEstado> garantia(String bookingId);
  Future<void> pedirGarantia(String bookingId, String motivo, DateTime quando);
}

/// Implementação real (Supabase). Todas as leituras falham em silêncio para «desligado»:
/// enquanto as PROPOSTAS do servidor não estiverem aplicadas, a app simplesmente não mostra nada.
class LimpezaQualidadeService implements LimpezaQualidadeApi {
  LimpezaQualidadeService([SupabaseClient? client]) : _client = client;
  final SupabaseClient? _client;
  SupabaseClient get _sb => _client ?? Supabase.instance.client;

  static const bucket = 'cleaning-photos';

  @override
  Future<QualidadeDefs> definicoes() async {
    try {
      final res = await _sb.rpc('cleaning_qualidade_definicoes_ler').timeout(kAcaoTimeout);
      if (res is Map) return QualidadeDefs.fromJson(Map<String, dynamic>.from(res));
    } catch (e) {
      debugPrint('LimpezaQualidade.definicoes => $e');
    }
    return QualidadeDefs.desligado;
  }

  @override
  Future<List<CleaningPhoto>> fotos(String bookingId) async {
    try {
      final res = await _sb.rpc('cleaning_photos_list', params: {'p_booking_id': bookingId}).timeout(kAcaoTimeout);
      return [
        for (final f in (res as List? ?? const []))
          if (f is Map) CleaningPhoto.fromJson(Map<String, dynamic>.from(f)),
      ];
    } catch (e) {
      debugPrint('LimpezaQualidade.fotos => $e');
      return const [];
    }
  }

  @override
  Future<String?> urlFoto(String path) async {
    try {
      return await _sb.storage.from(bucket).createSignedUrl(path, 3600).timeout(kAcaoTimeout);
    } catch (e) {
      debugPrint('LimpezaQualidade.urlFoto => $e');
      return null;
    }
  }

  @override
  Future<void> enviarFoto(String bookingId, String kind, Uint8List bytes, {String extensao = 'jpg'}) async {
    final ext = extensao.toLowerCase().replaceAll('.', '');
    final nome = '${DateTime.now().millisecondsSinceEpoch}.$ext';
    final path = CleaningPhoto.caminho(bookingId, kind, nome);
    final tipo = switch (ext) { 'png' => 'image/png', 'webp' => 'image/webp', 'heic' => 'image/heic', _ => 'image/jpeg' };
    await _sb.storage
        .from(bucket)
        .uploadBinary(path, bytes, fileOptions: FileOptions(contentType: tipo, upsert: false))
        .timeout(const Duration(seconds: 60));
    await _sb.rpc('cleaning_photo_register',
        params: {'p_booking_id': bookingId, 'p_kind': kind, 'p_path': path}).timeout(kAcaoTimeout);
  }

  @override
  Future<List<CleaningExtra>> catalogoExtras() async {
    try {
      final res = await _sb.rpc('cleaning_extras_catalogo').timeout(kAcaoTimeout);
      return [
        for (final e in (res as List? ?? const []))
          if (e is Map) CleaningExtra.fromJson(Map<String, dynamic>.from(e)),
      ];
    } catch (e) {
      debugPrint('LimpezaQualidade.catalogoExtras => $e');
      return const [];
    }
  }

  @override
  Future<int> centsPorHora() async {
    try {
      final res = await _sb.rpc('get_setting', params: {'p_key': 'cleaning_hourly_cents'}).timeout(kAcaoTimeout);
      final v = res is num ? res.toInt() : int.tryParse('${res ?? ''}'.replaceAll('"', ''));
      if (v != null && v > 0) return v;
    } catch (e) {
      debugPrint('LimpezaQualidade.centsPorHora => $e');
    }
    return 1200;
  }

  @override
  Future<Map<String, dynamic>?> juntarExtras(String bookingId, List<String> codigos) async {
    final res = await _sb.rpc('cleaning_booking_set_extras',
        params: {'p_booking_id': bookingId, 'p_codigos': codigos}).timeout(kAcaoTimeout);
    return res is Map ? Map<String, dynamic>.from(res) : null;
  }

  @override
  Future<TempoExtraEstado> tempoExtra(String bookingId) async {
    try {
      final res = await _sb.rpc('cleaning_tempo_extra_estado', params: {'p_booking_id': bookingId}).timeout(kAcaoTimeout);
      if (res is Map) return TempoExtraEstado.fromJson(Map<String, dynamic>.from(res));
    } catch (e) {
      debugPrint('LimpezaQualidade.tempoExtra => $e');
    }
    return TempoExtraEstado.nada;
  }

  @override
  Future<TempoExtraPedido> pedirTempoExtra(String bookingId, int horas, String metodo, String chave) async {
    final res = await _sb.rpc('cleaning_tempo_extra_pedir', params: {
      'p_booking_id': bookingId,
      'p_horas': horas,
      'p_metodo': metodo,
      'p_idempotency_key': chave,
    }).timeout(kAcaoTimeout);
    return TempoExtraPedido.fromJson(Map<String, dynamic>.from(res as Map));
  }

  @override
  Future<TempoExtraPedido> responderTempoExtra(String pedidoId, bool aceitar) async {
    final res = await _sb.rpc('cleaning_tempo_extra_responder',
        params: {'p_id': pedidoId, 'p_aceitar': aceitar}).timeout(kAcaoTimeout);
    return TempoExtraPedido.fromJson(Map<String, dynamic>.from(res as Map));
  }

  Future<String> _edge(Map<String, dynamic> body) async {
    final res = await _sb.functions.invoke('cleaning-tempo-extra', body: body).timeout(const Duration(seconds: 40));
    final data = res.data;
    if (data is Map && data['estado'] is String) return data['estado'] as String;
    if (data is Map && data['error'] != null) throw Exception('${data['error']}');
    return 'a_cobrar';
  }

  @override
  Future<String> cobrarTempoExtra(String pedidoId, {String? telefone}) =>
      _edge({'action': 'cobrar', 'pedido_id': pedidoId, if (telefone != null) 'phone': telefone});

  @override
  Future<String> confirmarTempoExtra(String pedidoId) => _edge({'action': 'confirmar', 'pedido_id': pedidoId});

  @override
  Future<String> autenticarTempoExtra(String pedidoId) async {
    // A confirmação do banco usa o SDK nativo da Stripe (o cartão do plano só se guarda no telemóvel).
    if (kIsWeb) throw Exception('confirma_no_telemovel');
    final res = await _sb.functions
        .invoke('cleaning-tempo-extra', body: {'action': 'autenticar', 'pedido_id': pedidoId})
        .timeout(const Duration(seconds: 40));
    final d = res.data is Map ? Map<String, dynamic>.from(res.data as Map) : const <String, dynamic>{};
    if (d['error'] != null) throw Exception('${d['error']}');
    final cs = d['client_secret'] as String?;
    final pm = d['payment_method_id'] as String?;
    if (cs == null || pm == null) return '${d['estado'] ?? 'a_cobrar'}';
    // O plano é da conta Stripe da EMPRESA: a chave publicável tem de ser a dessa conta.
    await StripeContas.usarChave(StripeContas.chavePara(d['stripe_account'] as String?));
    await Stripe.instance.confirmPayment(
      paymentIntentClientSecret: cs,
      data: PaymentMethodParams.cardFromMethodId(
        paymentMethodData: PaymentMethodDataCardFromMethod(paymentMethodId: pm),
      ),
    );
    return confirmarTempoExtra(pedidoId);
  }

  /// PAINEL ADMIN (PT-BR): devolução manual de um tempo extra pago. Marca no servidor (com motivo e
  /// auditoria) e, no cartão/MB Way, pede a devolução à Stripe pela Edge. Devolve o estado final.
  Future<String> adminDevolverTempoExtra(String pedidoId, String motivo, {required bool pagarProfissional}) async {
    final res = await _sb.rpc('admin_cleaning_tempo_extra_devolver', params: {
      'p_id': pedidoId,
      'p_motivo': motivo,
      'p_pagar_profissional': pagarProfissional,
    }).timeout(kAcaoTimeout);
    final estado = res is Map ? '${res['estado'] ?? ''}' : '';
    if (estado != 'a_devolver') return estado;
    return _edge({'action': 'devolver', 'pedido_id': pedidoId});
  }

  @override
  Future<GarantiaEstado> garantia(String bookingId) async {
    try {
      final res = await _sb.rpc('cleaning_garantia_estado', params: {'p_booking_id': bookingId}).timeout(kAcaoTimeout);
      if (res is Map) return GarantiaEstado.fromJson(Map<String, dynamic>.from(res));
    } catch (e) {
      debugPrint('LimpezaQualidade.garantia => $e');
    }
    return GarantiaEstado.nada;
  }

  @override
  Future<void> pedirGarantia(String bookingId, String motivo, DateTime quando) async {
    await _sb.rpc('cleaning_garantia_pedir', params: {
      'p_booking_id': bookingId,
      'p_motivo': motivo,
      'p_quando': quando.toUtc().toIso8601String(),
    }).timeout(kAcaoTimeout);
  }
}
