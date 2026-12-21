// Prato do dia (missão churrasqueira-mileu-2026-12-21, bloco 3).
// products.dias_semana: 1 = segunda … 7 = domingo; vazio = todos os dias.
// Prova: (1) a linha do banco lê-se sem partir produtos antigos; (2) o menu
// do cliente só mostra os pratos do dia; (3) o carrinho recusa o prato fora
// do dia, venha de onde vier; (4) o checkout trava um carrinho cheio ontem.
import 'package:bora_app/models/cart_item.dart';
import 'package:bora_app/models/order_model.dart';
import 'package:bora_app/models/partner_product.dart';
import 'package:bora_app/services/prato_do_dia.dart';
import 'package:bora_app/stores/cart_store.dart';
import 'package:bora_app/stores/restaurant_store.dart';
import 'package:bora_app/utils/hora_lisboa.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _loja = 'churrasqueira-do-mileu-guarda';

PartnerProduct _prato(String id, {List<int> dias = const [], bool disp = true}) =>
    PartnerProduct(
      id: id,
      restaurantId: _loja,
      name: id,
      description: '',
      price: 10,
      photoUrl: '',
      isAvailable: disp,
      diasSemana: dias,
    );

CartItem _linha(String id) =>
    CartItem(productId: id, name: id, price: 10, basePrice: 10, quantity: 1);

CartStore _carrinho() => CartStore()
  ..configureSession(
    serviceType: OrderServiceType.restaurant,
    vendorName: 'Churrasqueira do Mileu',
  );

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'http://127.0.0.1:1',
      anonKey: 'teste',
      debug: false,
      authOptions: const FlutterAuthClientOptions(detectSessionInUri: false),
      httpClient: MockClient((req) async => http.Response('[]', 200,
          request: req,
          headers: {'content-type': 'application/json; charset=utf-8'})),
    );
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    PratoDoDia.limpar();
  });

  group('linha do banco (dias_semana)', () {
    test('sem a coluna, null ou vazio = todos os dias', () {
      expect(diasDaLinha({}), isEmpty);
      expect(diasDaLinha({'dias_semana': null}), isEmpty);
      expect(diasDaLinha({'dias_semana': []}), isEmpty);
    });

    test('ordena, tira repetidos e ignora valores fora de 1..7', () {
      expect(diasDaLinha({'dias_semana': [6, 5, 5, 0, 9, 'x']}), [5, 6]);
    });

    test('disponivelNoDia: vazio serve todos; com dias só esses', () {
      expect(_prato('frango').disponivelNoDia(4), isTrue);
      final rancho = _prato('rancho', dias: [1]);
      expect(rancho.disponivelNoDia(1), isTrue);
      expect(rancho.disponivelNoDia(2), isFalse);
    });
  });

  group('aviso ao cliente', () {
    test('um dia de semana, fim de semana e vários dias', () {
      PratoDoDia.lembrar('bras', [2]);
      PratoDoDia.lembrar('lombo', [6]);
      PratoDoDia.lembrar('jantar', [5, 6]);
      expect(PratoDoDia.mensagem('bras'), 'Este prato só se pede à terça.');
      expect(PratoDoDia.mensagem('lombo'), 'Este prato só se pede ao sábado.');
      expect(PratoDoDia.mensagem('jantar'),
          'Este prato só se pede nestes dias: sexta e sábado.');
    });

    test('lembrar com lista vazia tira o produto do registo', () {
      PratoDoDia.lembrar('rancho', [1]);
      expect(PratoDoDia.foraDoDia('rancho', dia: 2), isTrue);
      PratoDoDia.lembrar('rancho', const []);
      expect(PratoDoDia.foraDoDia('rancho', dia: 2), isFalse);
    });
  });

  group('menu do cliente', () {
    test('mostra só os pratos do dia; o painel vê todos', () {
      final store = RestaurantStore();
      store.definirProdutosParaTeste(_loja, [
        _prato('frango'),
        _prato('rancho', dias: [1]),
        _prato('bras', dias: [2]),
        _prato('esgotado', disp: false),
      ]);

      final segunda = store
          .partnerProductsForRestaurant(_loja, onlyAvailable: true, dia: 1)
          .map((p) => p.id);
      expect(segunda, ['frango', 'rancho']);

      final terca = store
          .partnerProductsForRestaurant(_loja, onlyAvailable: true, dia: 2)
          .map((p) => p.id);
      expect(terca, ['frango', 'bras']);

      // O dono e o admin continuam a ver a ementa inteira.
      expect(store.partnerProductsForRestaurant(_loja), hasLength(4));
      // Sem dispose(): a carga inicial da loja ainda corre em fundo (servidor
      // de mentira) e avisaria os ouvintes depois de fechada.
    });
  });

  group('carrinho', () {
    final hoje = paredeLisboa(DateTime.now()).weekday;
    final outroDia = hoje % 7 + 1;

    test('recusa o prato de outro dia e diz porquê', () {
      PratoDoDia.lembrar('rancho', [outroDia]);
      final cart = _carrinho();
      expect(cart.addItem(_linha('rancho')), isFalse);
      expect(cart.items, isEmpty);
      expect(cart.ultimaRecusaPorDia, startsWith('Este prato só se pede'));
    });

    test('aceita o prato de hoje e os pratos sem dias', () {
      PratoDoDia.lembrar('prato-de-hoje', [hoje]);
      final cart = _carrinho();
      expect(cart.addItem(_linha('prato-de-hoje')), isTrue);
      expect(cart.ultimaRecusaPorDia, isNull);
      expect(cart.addItem(_linha('frango')), isTrue);
      expect(cart.items, hasLength(2));
      expect(cart.pratoForaDoDiaDaEntrega, isNull);
    });

    test('carrinho cheio ontem: o checkout trava o prato que já não é de hoje',
        () {
      PratoDoDia.lembrar('rancho', [hoje]);
      final cart = _carrinho();
      expect(cart.addItem(_linha('rancho')), isTrue);
      // Virou o dia (ou o dono mudou a ementa) com o prato no carrinho.
      PratoDoDia.lembrar('rancho', [outroDia]);
      expect(cart.pratoForaDoDiaDaEntrega,
          startsWith('rancho · Este prato só se pede'));
    });
  });
}
