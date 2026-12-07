// APP LEVE (07/12/2026): quando `loja_secoes` falha, a app repete com espera
// crescente e depois mostra erro com "Tentar de novo". NUNCA descarrega a loja
// inteira (23 mil produtos do Continente) como plano B: foi isso que afundou
// o servidor a 07/12 às 09:08.
import 'dart:convert';

import 'package:bora_app/stores/restaurant_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _loja = 'mercado-grande-teste';
final _pedidosProdutosDaLoja = <Uri>[];

http.Response _json(http.Request req, Object corpo) => http.Response(
      jsonEncode(corpo),
      200,
      request: req,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

Map<String, dynamic> _respostaPorPartes() => {
      'por_partes': true,
      'por_secao': 12,
      'secoes': <dynamic>[],
      'promocoes': <dynamic>[],
      'populares': <dynamic>[],
    };

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'http://127.0.0.1:1',
      publishableKey: 'teste',
      debug: false,
      authOptions: const FlutterAuthClientOptions(detectSessionInUri: false),
      httpClient: MockClient((req) async {
        if (req.url.path == '/rest/v1/products' &&
            req.url.query.contains(_loja)) {
          _pedidosProdutosDaLoja.add(req.url);
        }
        return _json(req, const []);
      }),
    );
  });

  setUp(_pedidosProdutosDaLoja.clear);

  RestaurantStore novaLoja() => RestaurantStore()
    ..esperasLojaSecoes = const [
      Duration(milliseconds: 10),
      Duration(milliseconds: 20),
      Duration(milliseconds: 40),
    ];

  test('falha sempre: 4 pedidos, erro e nenhum download da loja inteira',
      () async {
    final store = novaLoja();
    var pedidos = 0;
    store.pedidoLojaSecoesParaTeste = (_) async {
      pedidos++;
      throw Exception('statement timeout');
    };
    await store.abrirLoja(_loja);

    expect(pedidos, 4, reason: '1 pedido + 3 repetições');
    expect(store.lojaComErro(_loja), isTrue);
    expect(store.storeProductsLoading(_loja), isFalse);
    expect(store.storeFullyLoaded(_loja), isFalse);
    expect(_pedidosProdutosDaLoja, isEmpty,
        reason: 'não pode ler products da loja inteira como recurso');
  });

  test('"Tentar de novo" volta a pedir e limpa o erro quando já responde',
      () async {
    final store = novaLoja();
    var falhar = true;
    store.pedidoLojaSecoesParaTeste = (_) async {
      if (falhar) throw Exception('timeout');
      return _respostaPorPartes();
    };
    await store.abrirLoja(_loja);
    expect(store.lojaComErro(_loja), isTrue);

    falhar = false;
    await store.tentarLojaDeNovo(_loja);
    expect(store.lojaComErro(_loja), isFalse);
    expect(store.lojaPorPartes(_loja), isTrue);
    expect(_pedidosProdutosDaLoja, isEmpty);
  });

  test('falha à primeira, sucesso à segunda: sem erro', () async {
    final store = novaLoja();
    var n = 0;
    store.pedidoLojaSecoesParaTeste = (_) async {
      if (++n < 2) throw Exception('timeout');
      return _respostaPorPartes();
    };
    await store.abrirLoja(_loja);
    expect(n, 2);
    expect(store.lojaComErro(_loja), isFalse);
    expect(store.lojaPorPartes(_loja), isTrue);
  });

  test('servidor diz loja pequena (por_partes=false): segue o caminho antigo',
      () async {
    final store = novaLoja();
    store.pedidoLojaSecoesParaTeste = (_) async => {'por_partes': false};
    await store.abrirLoja(_loja);
    expect(store.lojaComErro(_loja), isFalse);
    expect(_pedidosProdutosDaLoja, isNotEmpty,
        reason: 'loja pequena conhecida pelo servidor lê os produtos');
  });
}
