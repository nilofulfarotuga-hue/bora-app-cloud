// baresi 03/12/2026 — loja escondida (so_lista_permissao):
// 1) ao entrar/sair da conta o catálogo recarrega (antes a loja abria com o
//    menu vazio até se atualizar a página);
// 2) o link /#/loja/{id} de uma loja escondida, sem acesso, pede para entrar
//    em vez de dizer "não encontrámos esta loja".
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bora_app/screens/deep_link_store_screen.dart';
import 'package:bora_app/stores/restaurant_store.dart';

void main() {
  group('RestaurantStore.sessaoMudouDePessoa', () {
    test('visitante (sem sessão) que entra na conta → recarrega', () {
      expect(RestaurantStore.sessaoMudouDePessoa(null, 'u1'), isTrue);
    });
    test('sessão anónima que passa a conta real → recarrega', () {
      expect(RestaurantStore.sessaoMudouDePessoa('anon-1', 'u1'), isTrue);
    });
    test('sair da conta → recarrega (a loja escondida tem de desaparecer)', () {
      expect(RestaurantStore.sessaoMudouDePessoa('u1', null), isTrue);
    });
    test('trocar de conta → recarrega', () {
      expect(RestaurantStore.sessaoMudouDePessoa('u1', 'u2'), isTrue);
    });
    test('renovar o token da mesma pessoa → não recarrega', () {
      expect(RestaurantStore.sessaoMudouDePessoa('u1', 'u1'), isFalse);
      expect(RestaurantStore.sessaoMudouDePessoa(null, null), isFalse);
    });
  });

  group('lojaEstaEscondida', () {
    const id = 'baresi-pastelaria-guarda';
    test('a loja vem na lista das escondidas para mim → escondida', () {
      expect(lojaEstaEscondida(<dynamic>['outra', id], id), isTrue);
    });
    test('lista vazia (estou na lista de quem vê) → não escondida', () {
      expect(lojaEstaEscondida(<dynamic>[], id), isFalse);
    });
    test('resposta estranha ou nula → não escondida (cai no "não encontrámos")', () {
      expect(lojaEstaEscondida(null, id), isFalse);
      expect(lojaEstaEscondida('baresi-pastelaria-guarda', id), isFalse);
      expect(lojaEstaEscondida(<dynamic>['baresi-pastelaria-guarda-2'], id), isFalse);
    });
  });

  testWidgets('aviso da loja escondida: texto certo e botão Entrar chama o login',
      (tester) async {
    var entrou = 0;
    await tester.pumpWidget(MaterialApp(
      home: LojaEscondidaAviso(onEntrar: () => entrou++),
    ));
    expect(find.text('Esta loja ainda não está aberta.'), findsOneWidget);
    expect(find.text('Entra com a tua conta para a ver.'), findsOneWidget);
    // não revela nada da loja
    expect(find.textContaining('Baresi'), findsNothing);
    await tester.tap(find.widgetWithText(FilledButton, 'Entrar'));
    await tester.pump();
    expect(entrou, 1);
  });
}
