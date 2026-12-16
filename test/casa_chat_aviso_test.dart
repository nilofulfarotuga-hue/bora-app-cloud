// casa-chat-aviso (15/12/2026): o chat dos pedidos de Casa avisa e abre cedo.
//
// Sem rede: o cliente vê o chat já no estado "orcamentos" (com o sinal de
// mensagens por ler), o store marca como lido, e o painel admin escreve como
// Equipa Bora pela RPC `casa_enviar_mensagem`. O aviso push em si vive no
// trigger do servidor — aqui prova-se o texto da migração e, no emulador/servidor,
// a chegada (ver relatório da missão).
import 'dart:io';

import 'package:bora_app/models/casa_models.dart';
import 'package:bora_app/screens/admin/admin_casa_pedidos_tab.dart';
import 'package:bora_app/screens/client/casa/casa_chat_screen.dart';
import 'package:bora_app/screens/client/casa/casa_pedido_screen.dart';
import 'package:bora_app/stores/casa_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

CasaPedido _pedidoOrcamentos() => CasaPedido.fromJson({
      'id': 'p1',
      'servico_id': 's2',
      'servico_nome': 'Montagem grande ou cozinha',
      'oficio': 'montagem',
      'oficio_nome': 'Montagem de móveis',
      'modo': 'orcamento',
      'quantidade': 1,
      'estado': 'orcamentos',
      'payment_method': 'cash',
      'payment_status': 'unpaid',
      'scheduled_at': '2026-12-20T10:00:00Z',
      'created_at': '2026-12-15T09:00:00Z',
      'morada': {'street': 'Rua do Comércio 5', 'city': 'Guarda'},
      'orcamentos': [],
    });

void main() {
  group('Chat no estado orcamentos (cliente)', () {
    testWidgets('mostra o cartão de mensagens, sem profissional escolhido',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 3200));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final store = CasaStore.semRede(pedidos: [_pedidoOrcamentos()]);
      await tester.pumpWidget(ChangeNotifierProvider<CasaStore>.value(
        value: store,
        child: MaterialApp(home: CasaPedidoScreen(pedido: _pedidoOrcamentos())),
      ));
      await tester.pump();
      expect(find.byKey(const Key('casa_cliente_chat_orcamentos')),
          findsOneWidget);
      expect(find.text('Abrir mensagens'), findsOneWidget);
    });

    testWidgets('a Equipa Bora aparece com esse nome no chat do cliente',
        (tester) async {
      final store = CasaStore.semRede(mensagens: {
        'p1': const [
          CasaMensagem(id: 'm1', senderRole: 'admin', texto: 'Olá, precisa de ajuda?'),
          CasaMensagem(id: 'm2', senderRole: 'client', texto: 'Sim, obrigada.'),
        ],
      });
      await tester.pumpWidget(ChangeNotifierProvider<CasaStore>.value(
        value: store,
        child: const MaterialApp(
            home: CasaChatScreen(pedidoId: 'p1', titulo: 'Conversa sobre o pedido')),
      ));
      await tester.pump();
      expect(find.text('Equipa Bora'), findsOneWidget);
      expect(find.text('Olá, precisa de ajuda?'), findsOneWidget);
      // Tira o temporizador de releitura (15 s) antes de acabar.
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('Mensagens por ler (store)', () {
    test('carrega o mapa do servidor e marca como lidas', () async {
      final chamadas = <String>[];
      final store = CasaStore.comServidor(rpc: (fn, params) async {
        chamadas.add(fn);
        if (fn == 'casa_mensagens_por_ler') return {'p1': 2, 'p2': 1};
        return 1;
      });
      await store.carregarPorLer();
      expect(store.porLer('p1'), 2);
      expect(store.totalPorLer, 3);
      await store.marcarLidas('p1');
      expect(store.porLer('p1'), 0);
      expect(store.porLer('p2'), 1);
      expect(chamadas, contains('casa_marcar_mensagens_lidas'));
    });

    test('servidor sem a função nova: o sinal fica a zero, sem rebentar',
        () async {
      final store = CasaStore.comServidor(
          rpc: (fn, params) async => throw Exception('function does not exist'));
      await store.carregarPorLer();
      expect(store.totalPorLer, 0);
    });
  });

  group('Painel admin escreve no chat do pedido', () {
    testWidgets('envia como admin pela RPC e limpa o campo', (tester) async {
      tester.view.physicalSize = const Size(1400, 4000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final chamadas = <(String, Map<String, dynamic>)>[];
      Future<dynamic> rpc(String fn, Map<String, dynamic> p) async {
        chamadas.add((fn, p));
        if (fn == 'admin_casa_pedido') {
          return {
            'id': 'x1',
            'estado': 'orcamentos',
            'servico_nome': 'Montar um móvel',
            'oficio': 'montagem',
            'modo': 'orcamento',
            'total_cents': 0,
            'morada': {'street': 'Rua A', 'city': 'Guarda', 'postal': '6300-000'},
            'cliente': {'nome': 'Ana'},
            'mensagens': [
              {'id': 'm1', 'sender_role': 'client', 'message': 'Olá', 'created_at': '2026-12-15T10:00:00Z'},
            ],
          };
        }
        return {'ok': true};
      }

      await tester.pumpWidget(
          MaterialApp(home: AdminCasaPedidoScreen(id: 'x1', rpc: rpc)));
      await tester.pumpAndSettle();
      expect(find.text('Olá'), findsOneWidget);
      await tester.enterText(
          find.byKey(const Key('admin_casa_msg_campo')), 'Já vamos ajudar.');
      await tester.pump();
      await tester.tap(find.byKey(const Key('admin_casa_msg_enviar')));
      await tester.pumpAndSettle();
      final envios = [for (final c in chamadas) if (c.$1 == 'casa_enviar_mensagem') c.$2];
      expect(envios, [
        {'p_pedido_id': 'x1', 'p_texto': 'Já vamos ajudar.'}
      ]);
    });
  });

  group('Migração casa_chat_aviso', () {
    final sql = File('supabase/migrations/20261215213000_casa_chat_aviso.sql')
        .readAsStringSync();

    test('trigger a seguir a cada linha nova, com o título pedido', () {
      expect(sql, contains('AFTER INSERT ON public.casa_mensagens'));
      expect(sql, contains("'Nova mensagem sobre o seu pedido'"));
      expect(sql, contains('FOR EACH ROW'));
    });

    test('abre o chat em orcamentos e o convidado conta como profissional', () {
      expect(sql, contains("p.estado = 'orcamentos'"));
      expect(sql, contains('offered_profissional_ids'));
    });

    test('nada de dinheiro: não toca em pagamentos nem preços', () {
      for (final palavra in [
        'payment_status =',
        'preco_cents =',
        'comissao_cents =',
        'stripe',
      ]) {
        expect(sql.toLowerCase().contains(palavra.toLowerCase()), isFalse,
            reason: palavra);
      }
    });
  });
}
