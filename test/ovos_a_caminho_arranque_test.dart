// Ovos Fulfaro, 30/12/2026: depois de atualizar a app, o painel da loja abriu
// sem o pedido da cliente e sem o botão "A caminho". Duas causas:
//  1. no arranque ficavam DUAS contas activas (cliente, vinda do metadata da
//     sessão, e parceiro, vinda do aparelho) e o OrderStore lia só os pedidos
//     feitos pelo dono como cliente;
//  2. a leitura das lojas não pedia `entrega_propria`, por isso a loja parecia
//     ter estafeta. Servidor de brincar: nada toca em produção.
import 'dart:convert';

import 'package:bora_app/auth/auth_store.dart';
import 'package:bora_app/services/loja_colunas.dart';
import 'package:bora_app/stores/restaurant_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _json = {'content-type': 'application/json; charset=utf-8'};
const _email = 'dono.teste.ovos@bora.app';
const _uid = '00000000-0000-4000-8000-000000003012';

String _b64(Map<String, Object?> m) =>
    base64Url.encode(utf8.encode(jsonEncode(m))).replaceAll('=', '');

Future<http.Response> _servidor(http.Request req) async {
  if (req.url.path.endsWith('/auth/v1/token')) {
    final exp = DateTime.now()
            .add(const Duration(hours: 1))
            .millisecondsSinceEpoch ~/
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
            // A conta nasceu cliente e o metadata nunca muda.
            'user_metadata': {'bora_role': 'client', 'bora_name': 'Dono'},
            'created_at': '2026-10-15T00:00:00Z',
          },
        }),
        200,
        headers: _json);
  }
  return http.Response('[]', 200, headers: _json, request: req);
}

/// O que o aparelho tem guardado: cliente e parceiro, com o papel [papel].
Map<String, Object> _aparelho(String papel) => {
      'bora_app.user_role': papel,
      'bora_auth.client_account': jsonEncode(
          {'name': 'Dono', 'email': _email, 'phone': '', 'photoUrl': ''}),
      'bora_auth.partner_account': jsonEncode({
        'restaurantName': 'Ovos Fulfaro',
        'address': 'Guarda',
        'phone': '',
        'email': _email,
      }),
    };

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

  Future<AuthStore> arrancar(String papel) async {
    SharedPreferences.setMockInitialValues(_aparelho(papel));
    final auth = AuthStore();
    addTearDown(auth.dispose);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    return auth;
  }

  test('arranque como loja: só a conta de parceiro fica activa', () async {
    final auth = await arrancar('partner');
    expect(auth.currentPartner?.email, _email);
    expect(auth.currentClient, isNull,
        reason: 'com o cliente activo o painel lê os pedidos do dono, '
            'não os da loja');
    expect(auth.currentDriver, isNull);
  });

  test('arranque como cliente: só a conta de cliente fica activa', () async {
    final auth = await arrancar('client');
    expect(auth.currentClient?.email, _email);
    expect(auth.currentPartner, isNull);
  });

  test('a leitura das lojas pede entrega_propria e o modelo guarda-a', () {
    expect(LojaColunas.modelo.split(','), contains('entrega_propria'));
    final loja = RestaurantStore.lojaDaLinha({
      'id': 'ovos',
      'name': 'Ovos Fulfaro',
      'category': 'store',
      'entrega_propria': true,
    });
    expect(loja.entregaPropria, isTrue);
  });
}
