import 'dart:convert';

import 'package:bora_app/auth/auth_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Reabrir a app com uma conta que é cliente, estafeta E loja.
///
/// Cicatriz (30/12/2026): o pedido dos Ovos piscava e sumia do painel da loja.
/// A sessão dizia `bora_role: client`, o aparelho dizia "parceiro", e ficavam
/// as duas contas ativas — a lista de pedidos passava a ser a do cliente.

const _json = {'content-type': 'application/json; charset=utf-8'};
const _email = 'varios.papeis@bora.app';
const _uid = '00000000-0000-4000-8000-000000003012';

String _b64(Map<String, Object?> m) =>
    base64Url.encode(utf8.encode(jsonEncode(m))).replaceAll('=', '');

Future<http.Response> _servidor(http.Request pedido) async {
  if (!pedido.url.path.endsWith('/auth/v1/token')) {
    return http.Response('[]', 200, headers: _json);
  }
  final exp =
      DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch ~/
          1000;
  return http.Response(
      jsonEncode({
        'access_token': '${_b64({'alg': 'HS256', 'typ': 'JWT'})}.'
            '${_b64({'sub': _uid, 'exp': exp, 'role': 'authenticated'})}.x',
        'token_type': 'bearer',
        'expires_in': 3600,
        'refresh_token': 'refresh-de-teste',
        'user': {
          'id': _uid,
          'aud': 'authenticated',
          'role': 'authenticated',
          'email': _email,
          'app_metadata': <String, Object?>{},
          'user_metadata': {'bora_role': 'client', 'bora_name': 'Teste'},
          'created_at': '2026-01-01T00:00:00Z',
        },
      }),
      200,
      headers: _json);
}

Map<String, Object> _aparelho(String papel) => {
      'bora_app.user_role': papel,
      'bora_auth.client_account': jsonEncode(
          {'email': _email, 'phone': '910000000', 'name': 'Teste'}),
      'bora_auth.driver_account': jsonEncode({
        'email': _email,
        'phone': '910000000',
        'name': 'Teste',
        'vehicleType': 'car',
        'licensePlate': 'AA-00-AA',
      }),
      'bora_auth.partner_account': jsonEncode({
        'email': _email,
        'restaurantName': 'Loja de Teste',
        'address': 'Guarda',
        'phone': '910000000',
      }),
    };

Future<AuthStore> _reabrir(String papel) async {
  SharedPreferences.setMockInitialValues(_aparelho(papel));
  final auth = AuthStore();
  await Future<void>.delayed(const Duration(milliseconds: 300));
  return auth;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await Supabase.initialize(
      url: 'http://127.0.0.1:1',
      publishableKey: 'teste',
      debug: false,
      authOptions: const FlutterAuthClientOptions(detectSessionInUri: false),
      httpClient: MockClient(_servidor),
    );
    await Supabase.instance.client.auth
        .signInWithPassword(email: _email, password: 'teste');
  });

  test('loja em uso: reabre só como loja, sem o cliente ligado', () async {
    final auth = await _reabrir('partner');
    addTearDown(auth.dispose);
    expect(auth.currentPartner?.email, _email);
    expect(auth.currentClient, isNull,
        reason: 'com o cliente ligado, os pedidos da loja desaparecem');
    expect(auth.currentDriver, isNull);
  });

  test('estafeta em uso: reabre só como estafeta', () async {
    final auth = await _reabrir('driver');
    addTearDown(auth.dispose);
    expect(auth.currentDriver?.email, _email);
    expect(auth.currentClient, isNull);
    expect(auth.currentPartner, isNull);
  });

  test('cliente em uso: continua a reabrir como cliente', () async {
    final auth = await _reabrir('client');
    addTearDown(auth.dispose);
    expect(auth.currentClient?.email, _email);
    expect(auth.currentDriver, isNull);
    expect(auth.currentPartner, isNull);
  });
}
