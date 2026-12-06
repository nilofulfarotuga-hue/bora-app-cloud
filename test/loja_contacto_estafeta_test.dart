// Telefone da loja para o estafeta até recolher o pedido (pedido do Danilo,
// 06/12/2026: "até eu recolher o pedido tem que ter o número do restaurante").
// Correção do Danilo (18:13): só lojas PARCEIRAS mostram telefone, ao
// estafeta e ao cliente (chat). Sem rede: o número e o "é parceira" entram
// por telefoneParaTeste / parceiraParaTeste.
import 'package:bora_app/models/order_model.dart';
import 'package:bora_app/stores/restaurant_store.dart';
import 'package:bora_app/widgets/loja_contacto_estafeta.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

OrderModel _pedido(OrderStatus status, {String? restaurantId = 'sabores-brasil-guarda'}) =>
    OrderModel.fromSupabase({
      'id': 'p-1',
      'status': status.name,
      'restaurant_id': restaurantId,
      'vendor_name': 'Sabores do Brasil',
      'client_phone': '+351900000000',
      'customer_name': 'Karen',
      'created_at': DateTime(2026, 12, 6, 16, 51).toIso8601String(),
      'items': const [],
    });

Widget _app(Widget w) => MaterialApp(home: Scaffold(body: w));

void main() {
  group('mostrarPara', () {
    test('antes de recolher mostra a loja', () {
      for (final s in [
        OrderStatus.created,
        OrderStatus.preparing,
        OrderStatus.callingDriver,
        OrderStatus.driverAccepted,
      ]) {
        expect(LojaContactoEstafeta.mostrarPara(_pedido(s)), isTrue, reason: s.name);
      }
    });

    test('depois de recolher já não mostra (fica só o cliente)', () {
      for (final s in [
        OrderStatus.pickedUp,
        OrderStatus.onTheWay,
        OrderStatus.delivered,
        OrderStatus.cancelled,
        OrderStatus.rejected,
      ]) {
        expect(LojaContactoEstafeta.mostrarPara(_pedido(s)), isFalse, reason: s.name);
      }
    });
  });

  test('limpar tira espaços e traços', () {
    expect(LojaContactoEstafeta.limpar(' +351 937 402-120 '), '+351937402120');
    expect(LojaContactoEstafeta.limpar('  '), isNull);
    expect(LojaContactoEstafeta.limpar(null), isNull);
  });

  testWidgets('loja parceira com número mostra "Ligar à loja"', (t) async {
    await t.pumpWidget(_app(LojaContactoEstafeta(
      order: _pedido(OrderStatus.driverAccepted),
      telefoneParaTeste: '+351937402120',
      parceiraParaTeste: true,
    )));
    expect(find.text('Sabores do Brasil'), findsOneWidget);
    expect(find.byKey(const Key('btn_ligar_loja')), findsOneWidget);
    expect(find.text('Ligar à loja'), findsOneWidget);
  });

  testWidgets('loja sem número não mostra botão (nunca inventa)', (t) async {
    await t.pumpWidget(_app(LojaContactoEstafeta(
      order: _pedido(OrderStatus.driverAccepted),
      telefoneParaTeste: '',
      parceiraParaTeste: true,
    )));
    expect(find.byKey(const Key('btn_ligar_loja')), findsNothing);
  });

  testWidgets('loja NÃO parceira não mostra cartão, telefone nem botão',
      (t) async {
    await t.pumpWidget(_app(LojaContactoEstafeta(
      order: _pedido(OrderStatus.driverAccepted),
      telefoneParaTeste: '+351937402120',
      parceiraParaTeste: false,
    )));
    expect(find.text('Sabores do Brasil'), findsNothing);
    expect(find.byKey(const Key('btn_ligar_loja')), findsNothing);
    expect(find.text('Ligar à loja'), findsNothing);
  });

  group('só parceiras (estafeta e chat do cliente usam telefoneSeParceira)', () {
    test('parceira com telefone devolve o número', () {
      final loja = RestaurantStore.lojaDaLinha({
        'id': 'jyosmi',
        'name': 'Jyosmi Sushi',
        'is_partner': true,
        'phone': '+351 937 402 120',
      });
      expect(LojaContactoEstafeta.telefoneSeParceira(loja), '+351937402120');
    });

    test('não-parceira nunca devolve número', () {
      final loja = RestaurantStore.lojaDaLinha({
        'id': 'mcdonalds-guarda',
        'name': "McDonald's",
        'is_partner': false,
        'phone': '+351 271 000 000',
      });
      expect(LojaContactoEstafeta.telefoneSeParceira(loja), isNull);
      expect(LojaContactoEstafeta.telefoneSeParceira(null), isNull);
    });

    test('linha do Supabase: número só se is_partner', () {
      expect(
          LojaContactoEstafeta.telefoneDaLinha(
              {'is_partner': true, 'phone': '', 'whatsapp': '+351 900 000 000'}),
          '+351900000000');
      expect(
          LojaContactoEstafeta.telefoneDaLinha(
              {'is_partner': false, 'phone': '+351271000000'}),
          isNull);
      expect(
          LojaContactoEstafeta.telefoneDaLinha({'phone': '+351271000000'}),
          isNull);
      expect(LojaContactoEstafeta.telefoneDaLinha(null), isNull);
    });
  });
}
