import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Colunas de `restaurants` e `products` que a app pode ler directamente, e as
/// funções guardadas para o que é privado.
///
/// Missão fecho-tudo-2026-12-07, BLOCO C (segurança). Até aqui o visitante sem
/// conta e qualquer conta liam TODAS as colunas das lojas (NIF, IBAN, telefones,
/// email, token de notificação, conta Stripe, data de nascimento, documentos) e
/// o preço de balcão dos produtos (o que a loja recebe). O servidor vai fechar
/// essas colunas (fase 2: permissões por coluna). Com permissões por coluna, um
/// `select()` / `select('*')` falha INTEIRO com "permission denied" — por isso
/// toda a leitura de `restaurants` lista as colunas, e o que é privado vem das
/// funções guardadas abaixo (só o dono da loja, quem participa no pedido ou o
/// admin recebem dados).
///
/// Regra: nunca `select()` em `restaurants`; nunca pedir uma coluna de
/// [privadas] nem de [produtoPrivadas] numa leitura directa. O teste
/// `test/seguranca_colunas_lojas_test.dart` vigia o `lib/` inteiro.
class LojaColunas {
  LojaColunas._();

  /// Colunas de `restaurants` que deixam de ser legíveis por leitura directa.
  static const List<String> privadas = [
    'phone',
    'email',
    'whatsapp',
    'nif',
    'iban',
    'legal_name',
    'birth_date',
    'business_registration_number',
    'owner_doc_url',
    'activity_doc_url',
    'mbway_phone',
    'fcm_token',
    'alert_call_phone',
    'alert_call_webhook_url',
    'stripe_account_id',
    'stripe_account_status',
    'stripe_charges_enabled',
    'stripe_payouts_enabled',
    'stripe_requirements',
    'stripe_onboarded_at',
    'stripe_account_owner',
    'approved_by',
    'rejection_reason',
  ];

  /// O dono da loja: só se lê com sessão (o visitante não precisa e na fase 2
  /// não pode). As políticas e os filtros `.eq('user_id', uid)` do parceiro
  /// precisam delas.
  static const List<String> dono = ['user_id', 'user_'];

  /// Colunas de `products` que só o dono da loja e o admin leem
  /// (por [precosBalcao]).
  static const List<String> produtoPrivadas = [
    'partner_shelf_price',
    'shelf_price_per_kg',
  ];

  /// Tudo o que `RestaurantStore.lojaDaLinha` usa (menos telefone e email,
  /// que deixam de ser públicos) mais os filtros da lista.
  static const String modelo = 'id,name,address,category,cuisine_type,'
      'photo_url,is_partner,extra_categories,is_online,lat,lng,'
      'reservations_enabled,takeaway_enabled,curbside_enabled,'
      'takeaway_default_prep_minutes,business_hours,avg_rating,ratings_count,'
      'hero_image_url,coming_soon,coming_soon_text,app_markup_pct,pausa_ate,'
      'busy_extra_minutes,busy_until,is_active_admin,approval_status,'
      'entrega_propria';

  /// [modelo] e, com sessão, as colunas do dono.
  static String doModelo({required bool comSessao}) =>
      comSessao ? '$modelo,${dono.join(',')}' : modelo;

  /// [doModelo] para a sessão actual do cliente Supabase.
  static String doModeloAgora(SupabaseClient sb) =>
      doModelo(comSessao: sb.auth.currentUser != null);

  /// A linha pública com os dados privados por cima (os privados ganham).
  static Map<String, dynamic> juntar(
    Map<String, dynamic> publica,
    Map<String, dynamic>? privada,
  ) {
    if (privada == null || privada.isEmpty) return publica;
    return {...publica, ...privada};
  }

  /// Converte a resposta de `lojas_dados_privados` num mapa id → colunas.
  @visibleForTesting
  static Map<String, Map<String, dynamic>> privadosPorId(Object? resposta) {
    final out = <String, Map<String, dynamic>>{};
    if (resposta is! List) return out;
    for (final linha in resposta) {
      if (linha is! Map) continue;
      final m = Map<String, dynamic>.from(linha);
      final id = (m['id'] ?? '').toString();
      if (id.isEmpty) continue;
      out[id] = m;
    }
    return out;
  }

  /// Colunas privadas das lojas (`lojas_dados_privados`): o dono recebe as
  /// suas, o admin todas; os outros nada. Sem [ids]: todas as que a sessão
  /// pode ver. Falha de rede → mapa vazio (o ecrã abre sem esses campos).
  static Future<Map<String, Map<String, dynamic>>> dadosPrivados(
    SupabaseClient sb, {
    List<String>? ids,
  }) async {
    if (sb.auth.currentUser == null) return const {};
    try {
      final r = await sb.rpc('lojas_dados_privados',
          params: {'p_ids': ids}).timeout(const Duration(seconds: 12));
      return privadosPorId(r);
    } catch (e) {
      debugPrint('[LojaColunas] lojas_dados_privados falhou: $e');
      return const {};
    }
  }

  /// Telefone (senão WhatsApp) da loja PARCEIRA do pedido, só para quem
  /// participa nele (`loja_telefone_do_pedido`). null = sem número ou sem
  /// direito.
  static Future<String?> telefoneDoPedido(
      SupabaseClient sb, String orderId) async {
    if (orderId.isEmpty || sb.auth.currentUser == null) return null;
    try {
      final r = await sb.rpc('loja_telefone_do_pedido',
          params: {'p_order_id': orderId}).timeout(const Duration(seconds: 10));
      final t = (r ?? '').toString().trim();
      return t.isEmpty ? null : t;
    } catch (e) {
      debugPrint('[LojaColunas] loja_telefone_do_pedido falhou: $e');
      return null;
    }
  }

  /// Nome, nome legal, NIF e morada da loja do pedido, para o cartão
  /// "Vendedor" (`loja_vendedor_do_pedido`). null = sem direito ou falha.
  static Future<Map<String, dynamic>?> vendedorDoPedido(
      SupabaseClient sb, String orderId) async {
    if (orderId.isEmpty || sb.auth.currentUser == null) return null;
    try {
      final r = await sb.rpc('loja_vendedor_do_pedido',
          params: {'p_order_id': orderId}).timeout(const Duration(seconds: 8));
      return r is Map ? Map<String, dynamic>.from(r) : null;
    } catch (e) {
      debugPrint('[LojaColunas] loja_vendedor_do_pedido falhou: $e');
      return null;
    }
  }

  /// Converte a resposta de `lojas_precos_balcao` em id → preços.
  @visibleForTesting
  static Map<String, PrecosBalcao> precosPorId(Object? resposta) {
    final out = <String, PrecosBalcao>{};
    if (resposta is! List) return out;
    for (final linha in resposta) {
      if (linha is! Map) continue;
      final id = (linha['id'] ?? '').toString();
      if (id.isEmpty) continue;
      out[id] = PrecosBalcao(
        balcao: _num(linha['partner_shelf_price']),
        porKg: _num(linha['shelf_price_per_kg']),
      );
    }
    return out;
  }

  /// Preço de balcão e preço por quilo dos produtos de uma loja
  /// (`lojas_precos_balcao`): só o dono e o admin recebem linhas.
  static Future<Map<String, PrecosBalcao>> precosBalcao(
    SupabaseClient sb,
    String restaurantId, {
    List<String>? ids,
  }) async {
    if (restaurantId.isEmpty || sb.auth.currentUser == null) return const {};
    try {
      final r = await sb.rpc('lojas_precos_balcao', params: {
        'p_restaurant_id': restaurantId,
        'p_ids': ids,
      }).timeout(const Duration(seconds: 15));
      return precosPorId(r);
    } catch (e) {
      debugPrint('[LojaColunas] lojas_precos_balcao falhou: $e');
      return const {};
    }
  }

  /// Loja antiga sem dono gravado com o email desta conta
  /// (`parceiro_loja_pelo_email`). null = nenhuma.
  static Future<String?> lojaPeloMeuEmail(SupabaseClient sb) async {
    if (sb.auth.currentUser == null) return null;
    try {
      final r = await sb
          .rpc('parceiro_loja_pelo_email')
          .timeout(const Duration(seconds: 10));
      final id = (r ?? '').toString().trim();
      return id.isEmpty ? null : id;
    } catch (e) {
      debugPrint('[LojaColunas] parceiro_loja_pelo_email falhou: $e');
      return null;
    }
  }

  static double? _num(Object? v) =>
      v == null ? null : double.tryParse(v.toString());
}

/// O que a loja recebe por um produto (`partner_shelf_price`) e, ao peso, por
/// quilo (`shelf_price_per_kg`).
@immutable
class PrecosBalcao {
  const PrecosBalcao({this.balcao, this.porKg});
  final double? balcao;
  final double? porKg;
}
