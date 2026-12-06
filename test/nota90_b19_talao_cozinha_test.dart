// nota-90 B19 (06/12/2026) — talão de cozinha: texto, bytes ESC/POS, pedido →
// talão, ecrã do parceiro, interruptor e painel admin.
import 'dart:io';

import 'package:bora_app/models/order_model.dart';
import 'package:bora_app/screens/admin/admin_menu_registry.dart';
import 'package:bora_app/screens/admin/admin_platform_settings_screen.dart'
    show kInterruptoresApp;
import 'package:bora_app/screens/admin/admin_talao_cozinha_screen.dart';
import 'package:bora_app/screens/partner/talao_cozinha_screen.dart';
import 'package:bora_app/services/interruptores_app.dart';
import 'package:bora_app/services/talao_cozinha.dart';
import 'package:bora_app/services/talao_cozinha_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _pasta = 'test/fixtures/nota90_b19';

void main() {
  final teste = TalaoCozinha.deTeste(rodape: 'Obrigado! Bora');

  group('talão em texto (pré-visualização)', () {
    test('58 mm igual ao ficheiro de pré-visualização', () {
      final esperado = File('$_pasta/talao_teste_58mm.txt').readAsStringSync();
      expect('${talaoEmTexto(teste)}\n', esperado);
    });

    test('80 mm igual ao ficheiro de pré-visualização', () {
      final esperado = File('$_pasta/talao_teste_80mm.txt').readAsStringSync();
      expect('${talaoEmTexto(teste, largura: LarguraPapel.mm80)}\n', esperado);
    });

    test('nenhuma linha passa da largura do rolo e não há preços', () {
      for (final l in LarguraPapel.values) {
        final linhas = talaoEmTexto(teste, largura: l).split('\n');
        for (final linha in linhas) {
          expect(linha.length, lessThanOrEqualTo(l.colunas), reason: linha);
        }
      }
      final t = talaoEmTexto(teste);
      expect(t.contains('€'), isFalse);
      expect(t, contains('2x Hambúrguer da casa'));
      expect(t, contains('   - Ponto: Bem passado'));
      expect(t, contains('NOTA: Sem cebola'));
      expect(t, contains('4 artigos'));
      expect(t, contains('*** TESTE ***'));
      // Hora de Lisboa (12:30 UTC em dezembro = 12:30 em Lisboa).
      expect(t, contains('06/12 12:30'));
    });

    test('partirTexto parte pelas palavras, recua e corta palavras gigantes', () {
      expect(partirTexto('1x Açaí com granola, banana e mel', 20, recuo: '   '),
          ['1x Açaí com granola,', '   banana e mel']);
      expect(partirTexto('abcdefghij', 4), ['abcd', 'efgh', 'ij']);
      expect(partirTexto('', 10), isEmpty);
    });
  });

  group('bytes ESC/POS', () {
    test('iguais byte a byte ao ficheiro de pré-visualização', () {
      final esperado = File('$_pasta/talao_teste_58mm.hex').readAsStringSync();
      expect('${hexDosBytes(talaoEscPos(teste))}\n', esperado);
    });

    test('começa por iniciar + página PC858 e acaba com avanço + corte', () {
      final b = talaoEscPos(teste);
      expect(b.sublist(0, 5), [0x1B, 0x40, 0x1B, 0x74, 19]);
      expect(b.sublist(b.length - 7), [0x1B, 0x64, 4, 0x1D, 0x56, 66, 0]);
      // Título em letra dupla.
      final s = String.fromCharCodes(b);
      expect(s.contains('\x1D\x21\x11COZINHA\n\x1D\x21\x00'), isTrue);
      // Bytes fora do ASCII só da página de código (nada de UTF-8 cru).
      expect(b.contains(0xC3), isFalse);
    });

    test('acentos portugueses vão pela página PC858', () {
      expect(codificarPc858('Hambúrguer'), [0x48, 0x61, 0x6D, 0x62, 0xA3, 0x72, 0x67, 0x75, 0x65, 0x72]);
      expect(codificarPc858('ç ã õ é ê í ó ô à Ç Ã É'),
          [0x87, 32, 0xC6, 32, 0xE4, 32, 0x82, 32, 0x88, 32, 0xA1, 32, 0xA2, 32, 0x93, 32, 0x85, 32, 0x80, 32, 0xC7, 32, 0x90]);
      expect(codificarPc858('2.º — 5 €'), [0x32, 0x2E, 0xA7, 32, 0x2D, 32, 0x35, 32, 0xD5]);
      expect(codificarPc858('🍕'), [0x3F]);
    });

    test('cópias repetem o talão com corte entre cada (máx. 3)', () {
      final um = talaoEscPos(teste);
      expect(talaoEscPos(teste, copias: 2).length, um.length * 2);
      expect(talaoEscPos(teste, copias: 9).length, um.length * 3);
      expect(talaoEscPos(teste, cortar: false).length, um.length - 4);
    });
  });

  group('PDF (letra Courier, só Latin-1)', () {
    test('textoLatin1 troca aspas curvas e travessões, emojis saem "?"', () {
      expect(textoLatin1('Sem “cebola” — já’ …'), 'Sem "cebola" - já\' ...');
      expect(textoLatin1('Açaí 🍕\nº'), 'Açaí ?\nº');
    });

    test('cópias dão páginas no mesmo PDF (uma só janela)', () async {
      final um = await pdfDoTalao(teste);
      final tres = await pdfDoTalao(teste, copias: 3);
      int paginas(List<int> b) =>
          RegExp(r'/Type\s*/Page[^s]').allMatches(String.fromCharCodes(b)).length;
      expect(paginas(um), 1);
      expect(paginas(tres), 3);
    });
  });

  group('pedido → talão', () {
    OrderModel pedido(Map<String, dynamic> extra) => OrderModel.fromSupabase({
          'id': 'abc123def456',
          'status': 'preparing',
          'service_type': 'restaurant',
          'is_partner_store': true,
          'payment_method': 'card',
          'price': 20.0,
          'total': 20.0,
          'customer_name': 'Bruna Costa Silva',
          'customer_notes': 'Sem cebola',
          'created_at': '2026-07-10T11:05:00Z',
          'items': [
            {
              'productId': 'p1',
              'name': 'Pizza Margherita',
              'price': 9.5,
              'quantity': 2,
              'selected_options': [
                {'group': 'Tamanho', 'items': ['Grande']},
                {'group': 'Extras', 'items': ['Azeitonas', 'Orégãos']},
              ],
            },
            {'productId': 'p2', 'name': 'Água', 'price': 1.0, 'quantity': 1},
          ],
          ...extra,
        });

    test('leva código curto, primeiro nome, opções e nota; sem preços', () {
      final t = talaoDoPedido(pedido({}), loja: 'Pizzaria');
      expect(t.codigo, 'ABC123');
      expect(t.cliente, 'Bruna');
      expect(t.tipo, 'ENTREGA');
      expect(t.artigos, 3);
      expect(t.linhas.first.opcoes, ['Tamanho: Grande', 'Extras: Azeitonas, Orégãos']);
      final texto = talaoEmTexto(t);
      expect(texto, contains('Pedido #ABC123'));
      // Verão: 11:05 UTC = 12:05 em Lisboa.
      expect(texto, contains('10/07 12:05'));
      expect(texto, contains('NOTA: Sem cebola'));
      expect(texto.contains('9.5'), isFalse);
      expect(texto.contains('20'), isFalse);
    });

    test('take-away e agendado aparecem no tipo', () {
      expect(talaoDoPedido(pedido({'service_type': 'takeaway'}), loja: 'L').tipo, 'TAKE-AWAY');
      final ag = talaoDoPedido(pedido({'scheduled_for': '2026-12-24T13:30:00Z'}), loja: 'L');
      expect(ag.tipo, 'AGENDADO 13:30');
    });

    test('pedido acabado de aceitar leva "Pronto às" pela hora escolhida', () {
      // O objeto local ainda não traz ready_at_promised: vem de prontoEm.
      final t = talaoDoPedido(pedido({}),
          loja: 'L', prontoEm: DateTime.utc(2026, 7, 10, 11, 30));
      expect(t.prontoAs, '12:30');
      expect(talaoEmTexto(t), contains('Pronto às 12:30'));
      // A hora do servidor, quando existe, manda.
      final s = talaoDoPedido(
          pedido({'ready_at_promised': '2026-07-10T11:40:00Z'}),
          loja: 'L',
          prontoEm: DateTime.utc(2026, 7, 10, 11, 30));
      expect(s.prontoAs, '12:40');
    });

    test('codigoCurtoPedido', () {
      expect(codigoCurtoPedido('abc'), 'ABC');
      expect(codigoCurtoPedido('ab12cd34'), 'AB12CD');
    });
  });

  group('interruptor', () {
    tearDown(() => InterruptoresApp.instance.esquecer());

    test('nasce desligado na app e está na lista do painel', () {
      expect(InterruptoresApp.talaoCozinha, 'feature_talao_cozinha');
      expect(InterruptoresApp.instance.ligadoAgora(InterruptoresApp.talaoCozinha), isFalse);
      expect(kInterruptoresApp, contains('feature_talao_cozinha'));
    });

    testWidgets('cartão e botão do pedido somem com o interruptor desligado', (t) async {
      InterruptoresApp.instance.definirParaTeste({InterruptoresApp.talaoCozinha: false});
      await t.pumpWidget(const MaterialApp(
        home: Scaffold(body: TalaoCozinhaCartao(restaurantId: 'r1', loja: 'Loja')),
      ));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('talao_cartao')), findsNothing);
    });

    testWidgets('com o interruptor ligado o cartão aparece e abre o ecrã', (t) async {
      SharedPreferences.setMockInitialValues({});
      InterruptoresApp.instance.definirParaTeste({InterruptoresApp.talaoCozinha: true});
      await t.pumpWidget(const MaterialApp(
        home: Scaffold(body: TalaoCozinhaCartao(restaurantId: 'r1', loja: 'Loja')),
      ));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('talao_cartao')), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('talao_cartao')));
      await t.pumpAndSettle();
      expect(find.byType(TalaoCozinhaScreen), findsOneWidget);
    });
  });

  group('ecrã do parceiro', () {
    testWidgets('mostra o talão de teste e guarda "imprimir sozinho ao aceitar"', (t) async {
      SharedPreferences.setMockInitialValues({});
      await t.pumpWidget(const MaterialApp(
        home: TalaoCozinhaScreen(restaurantId: 'r1', loja: 'Tasca do Zé'),
      ));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('talao_pre_visualizacao')), findsOneWidget);
      expect(find.textContaining('Tasca do Zé'), findsOneWidget);
      expect(find.textContaining('2x Hambúrguer da casa'), findsOneWidget);

      await t.tap(find.byKey(const ValueKey('talao_automatico')));
      await t.pumpAndSettle();
      final p = await TalaoCozinhaService.instance.preferencias();
      expect(p.automatico, isTrue);

      await t.tap(find.text('80 mm'));
      await t.pumpAndSettle();
      expect((await TalaoCozinhaService.instance.preferencias()).largura, LarguraPapel.mm80);
    });

    test('aoAceitar não imprime com o interruptor desligado', () async {
      SharedPreferences.setMockInitialValues({TalaoCozinhaService.chaveAutomatico: true});
      InterruptoresApp.instance.definirParaTeste({InterruptoresApp.talaoCozinha: false});
      final o = OrderModel.fromSupabase({
        'id': 'x1',
        'status': 'preparing',
        'service_type': 'restaurant',
        'items': const [],
      });
      expect(await TalaoCozinhaService.instance.aoAceitar(o, loja: 'L', restaurantId: 'r'), isFalse);
      InterruptoresApp.instance.esquecer();
    });

    test('aoAceitar não imprime sem "imprimir sozinho" ligado no aparelho', () async {
      SharedPreferences.setMockInitialValues({});
      InterruptoresApp.instance.definirParaTeste({InterruptoresApp.talaoCozinha: true});
      final o = OrderModel.fromSupabase({
        'id': 'x1',
        'status': 'preparing',
        'service_type': 'restaurant',
        'items': const [],
      });
      expect(await TalaoCozinhaService.instance.aoAceitar(o, loja: 'L', restaurantId: 'r'), isFalse);
      InterruptoresApp.instance.esquecer();
    });
  });

  group('painel admin', () {
    test('entrada no menu dos Parceiros', () {
      final parceiros = adminMenuSections().firstWhere((s) => s.id == 'parceiros');
      final item = parceiros.items.firstWhere((i) => i.id == 'parceiros_talao_cozinha');
      expect(item.title, 'Talão de cozinha (impressão)');
      expect(item.matches('impressora termica'), isTrue);
      expect(item.builder(), isA<AdminTalaoCozinhaScreen>());
    });

    test('CSV: uma linha por loja, hora de Lisboa', () {
      final linhas = linhasCsvTalao([
        {
          'restaurant_id': 'r1',
          'nome': 'Loja A',
          'impressoes': 3,
          'automaticas': 1,
          'testes': 1,
          'ultima': '2026-07-10T11:05:00Z',
        },
      ]);
      expect(linhas, [
        ['r1', 'Loja A', 3, 1, 1, '10/07/2026 12:05'],
      ]);
      expect(cabecalhoCsvTalao.length, linhas.first.length);
      expect(quandoLisboaTalao(null), '');
    });
  });
}
