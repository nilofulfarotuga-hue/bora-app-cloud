// nota-90 B26 (06/12/2026) — Pedidos à espera (app do estafeta + painel admin).
// _p1 é exatamente o que estafeta_pedidos_a_espera() devolveu para o pedido P1 na prova SQL
// local (docs/propostas/nota-90-2026-12-05/b26/saida_prova.txt, T2). A corrida de dois
// estafetas (só um fica) está provada no servidor, na mesma pasta; aqui prova-se que a app
// mostra certo o que o servidor decide e nunca deixa carregar duas vezes.
import 'dart:async';

import 'package:bora_app/l10n/bora_lang.dart';
import 'package:bora_app/l10n/tr.dart';
import 'package:bora_app/models/pedido_a_espera_model.dart';
import 'package:bora_app/screens/admin/admin_pedidos_a_espera_screen.dart';
import 'package:bora_app/screens/driver/pedidos_a_espera_screen.dart';
import 'package:bora_app/services/interruptores_app.dart';
import 'package:bora_app/services/pedidos_a_espera_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _p1 = <String, dynamic>{
  'loja': 'Sushi Teste', 'ganho': 4.60, 'gorjeta': 1.00, 'recolha': 'Rua do Comércio',
  'servico': 'restaurant', 'order_id': 'P1-perto', 'paragens': 2, 'km_entrega': 2.1,
  'pode_ficar': true, 'a_espera_seg': 240, 'entrega_zona': 'Guarda', 'precisa_carro': false,
  'km_ate_recolha': 0.3, 'oferecido_a_outro': false, 'oferta_faltam_seg': null,
};
const _p2 = <String, dynamic>{
  'loja': 'Pizza Teste', 'ganho': 5.00, 'gorjeta': 0, 'order_id': 'P2-oferta-C', 'paragens': 2,
  'km_entrega': 3.0, 'km_ate_recolha': 0.4, 'pode_ficar': true, 'a_espera_seg': 120,
  'oferecido_a_outro': true, 'oferta_faltam_seg': 40,
};
const _p6 = <String, dynamic>{
  'loja': 'Favor', 'ganho': 5.50, 'order_id': 'P6-favor', 'paragens': 4, 'km_entrega': 1.5,
  'km_ate_recolha': 0.0, 'pode_ficar': true, 'a_espera_seg': 30, 'servico': 'errand',
};

Map<String, dynamic> _lista([List<Map<String, dynamic>> pedidos = const [_p6, _p1, _p2]]) =>
    {'ok': true, 'ligado': true, 'online': true, 'raio_km': 5, 'pedidos': pedidos};

/// topo-estafeta-uber (08/12/2026): o ecrã ganhou a caixa "Como funciona" no
/// topo; num ecrã de telemóvel alto os cartões continuam todos à vista.
Future<void> _alto(WidgetTester t) async {
  await t.binding.setSurfaceSize(const Size(420, 1400));
  addTearDown(() => t.binding.setSurfaceSize(null));
}

void main() {
  setUp(() => BoraLang.notifier.value = AppLang.pt);

  group('modelo', () {
    test('o pedido P1 da prova SQL: ganho com gorjeta, km, paragens, espera', () {
      final p = PedidoAEspera.fromMap(_p1);
      expect(p.ganhoTotal, closeTo(5.60, 0.001));
      expect(eurosEstafeta(p.ganhoTotal), '5,60 €');
      expect(kmEstafeta(p.kmAteRecolha), '0,3 km');
      expect(p.paragensTexto, '2 paragens');
      expect(p.esperaTexto, 'à espera há 4 min');
      expect(p.disponivel, isTrue);
    });
    test('oferecido a outro ou estafeta cheio: sem botão', () {
      expect(PedidoAEspera.fromMap(_p2).disponivel, isFalse);
      expect(PedidoAEspera.fromMap({..._p1, 'pode_ficar': false}).disponivel, isFalse);
      expect(PedidoAEspera.fromMap(_p6).paragensTexto, '4 paragens');
      expect(PedidoAEspera.fromMap({..._p1, 'a_espera_seg': 20}).esperaTexto, 'à espera agora');
    });
    test('estados da lista viram avisos em PT-PT', () {
      expect(ListaPedidosAEspera.fromMap(const {'ok': true, 'ligado': false}).aviso,
          'Os pedidos livres perto estão desligados neste momento.');
      expect(ListaPedidosAEspera.fromMap(const {'ok': true, 'ligado': true, 'online': false}).aviso,
          'Fica online para ver os pedidos livres perto de ti.');
      expect(ListaPedidosAEspera.fromMap(const {'ok': true, 'ligado': true, 'sem_gps': true}).aviso,
          contains('GPS'));
      expect(ListaPedidosAEspera.fromMap(const {'ok': true, 'ligado': true, 'raio_km': 5, 'pedidos': []}).aviso,
          'Não há pedidos livres até 5,0 km de ti. Estás em dia!');
      expect(ListaPedidosAEspera.fromMap(const {'ok': false, 'error': 'unauthorized'}).aviso,
          startsWith('Não foi possível ler'));
      expect(ListaPedidosAEspera.fromMap('lixo').ok, isFalse);
      expect(ListaPedidosAEspera.fromMap(_lista()).aviso, isNull);
    });
    test('respostas do servidor a "Fico com este"', () {
      expect(ResultadoFicoComEste.fromMap(const {'ok': true, 'via': 'pedidos_a_espera'}).mensagem,
          'É teu! O pedido já está na tua lista.');
      final tarde = ResultadoFicoComEste.fromMap(const {'ok': false, 'error': 'ja_tem_estafeta'});
      expect(tarde.mensagem, 'Outro estafeta ficou com este pedido primeiro.');
      expect(tarde.pedidoSaiu, isTrue);
      expect(ResultadoFicoComEste.fromMap(const {'ok': false, 'error': 'oferecido_a_outro', 'faltam_seg': 40}).mensagem,
          'Este pedido está a ser oferecido a outro estafeta. Tenta daqui a 40 s.');
      for (final e in const ['estafeta_ocupado', 'estafeta_offline', 'precisa_carro', 'longe_demais',
          'estafeta_sem_nif_atividade', 'desligado', 'pedido_indisponivel', 'rede']) {
        expect(ResultadoFicoComEste.fromMap({'ok': false, 'error': e}).mensagem, isNotEmpty, reason: e);
      }
      // Revisão 07/12: pedido que já não existe diz que saiu (não "tenta outra vez").
      final saiu = ResultadoFicoComEste.fromMap(const {'ok': false, 'error': 'pedido_inexistente'});
      expect(saiu.mensagem, 'Este pedido já não existe. A lista foi atualizada.');
      expect(saiu.pedidoSaiu, isTrue);
      expect(ResultadoFicoComEste.fromMap(const {'ok': false, 'error': 'pedido_indisponivel'}).mensagem,
          'Este pedido não está disponível para ti.');
    });
    test('em inglês sai traduzido', () {
      BoraLang.notifier.value = AppLang.en;
      addTearDown(() => BoraLang.notifier.value = AppLang.pt);
      expect('Fico com este'.tr, "I'll take it");
      expect(PedidoAEspera.fromMap(_p6).paragensTexto, '4 stops');
    });
  });

  group('serviço', () {
    test('chama as RPCs certas com o pedido', () async {
      final chamadas = <String>[];
      final s = PedidosAEsperaService(chamar: (f, p) async {
        chamadas.add('$f $p');
        return f == 'estafeta_pedidos_a_espera' ? _lista() : {'ok': true};
      });
      final l = await s.listar();
      expect(l.pedidos.map((p) => p.orderId), ['P6-favor', 'P1-perto', 'P2-oferta-C']);
      expect((await s.ficoComEste('P1-perto')).ok, isTrue);
      expect(chamadas, ['estafeta_pedidos_a_espera {}', 'estafeta_fico_com_este {p_order_id: P1-perto}']);
    });
    test('erro de rede nunca rebenta', () async {
      final s = PedidosAEsperaService(chamar: (f, p) async => throw Exception('rede'));
      expect((await s.listar()).ok, isFalse);
      expect((await s.ficoComEste('x')).ok, isFalse);
    });
  });

  group('ecrã do estafeta', () {
    testWidgets('mostra ganho grande, km e paragens; oferta de outro sem botão', (t) async {
      final s = PedidosAEsperaService(chamar: (f, p) async => _lista());
      await _alto(t);
      await t.pumpWidget(MaterialApp(home: PedidosAEsperaScreen(service: s, recarregarCada: null)));
      await t.pumpAndSettle();
      // topo-estafeta-uber (08/12/2026): nome claro e "Como funciona" no topo.
      expect(find.text('Pedidos livres perto'), findsOneWidget);
      expect(find.text('Pedidos à espera'), findsNothing);
      expect(find.byKey(const Key('pedidos_espera_como_funciona')), findsOneWidget);
      expect(
          find.text(
              "Aqui vês os pedidos perto de ti que ainda não têm estafeta. Escolhe um e carrega em 'Fico com este': fica teu, sem esperares que te toque. Se outro estafeta carregar primeiro, fica com ele."),
          findsOneWidget);
      expect(find.byKey(const Key('pedido_espera_ganho_P1-perto')), findsOneWidget);
      expect(find.text('5,60 €'), findsOneWidget);
      expect(find.text('com 1,00 € de gorjeta'), findsOneWidget);
      expect(find.text('0,3 km até à recolha · 2,1 km de entrega · 2 paragens'), findsOneWidget);
      expect(find.byKey(const Key('pedido_espera_fico_P1-perto')), findsOneWidget);
      expect(find.byKey(const Key('pedido_espera_fico_P2-oferta-C')), findsNothing);
      expect(find.byKey(const Key('pedido_espera_oferecido_P2-oferta-C')), findsOneWidget);
      final ganho = t.widget<Text>(find.byKey(const Key('pedido_espera_ganho_P1-perto')));
      expect(ganho.style!.fontSize, greaterThanOrEqualTo(28));
    });

    testWidgets('dois toques rápidos = um só pedido ao servidor; ficou -> avisa e chama aoFicar',
        (t) async {
      var fico = 0;
      final ficou = <String>[];
      final resposta = Completer<Object?>();
      final s = PedidosAEsperaService(chamar: (f, p) async {
        if (f == 'estafeta_pedidos_a_espera') return _lista();
        fico++;
        return resposta.future;
      });
      await _alto(t);
      await t.pumpWidget(MaterialApp(
          home: PedidosAEsperaScreen(
              service: s, recarregarCada: null, aoFicar: (id) async => ficou.add(id))));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('pedido_espera_fico_P1-perto')));
      await t.pump();
      await t.tap(find.byKey(const Key('pedido_espera_fico_P1-perto')), warnIfMissed: false);
      await t.tap(find.byKey(const Key('pedido_espera_fico_P6-favor')), warnIfMissed: false);
      await t.pump();
      expect(fico, 1);
      resposta.complete({'ok': true, 'order_id': 'P1-perto', 'via': 'pedidos_a_espera'});
      await t.pumpAndSettle();
      expect(ficou, ['P1-perto']);
      expect(find.text('É teu! O pedido já está na tua lista.'), findsOneWidget);
    });

    testWidgets('outro chegou primeiro: avisa e recarrega a lista sem o pedido', (t) async {
      var leituras = 0;
      final s = PedidosAEsperaService(chamar: (f, p) async {
        if (f == 'estafeta_pedidos_a_espera') {
          leituras++;
          return leituras == 1 ? _lista() : _lista(const [_p6, _p2]);
        }
        return {'ok': false, 'error': 'ja_tem_estafeta'};
      });
      await _alto(t);
      await t.pumpWidget(MaterialApp(home: PedidosAEsperaScreen(service: s, recarregarCada: null)));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('pedido_espera_fico_P1-perto')));
      await t.pumpAndSettle();
      expect(find.text('Outro estafeta ficou com este pedido primeiro.'), findsOneWidget);
      expect(leituras, 2);
      expect(find.byKey(const Key('pedido_espera_P1-perto')), findsNothing);
    });

    testWidgets('desligado no servidor: aviso, sem lista', (t) async {
      final s = PedidosAEsperaService(chamar: (f, p) async => {'ok': true, 'ligado': false, 'pedidos': []});
      await t.pumpWidget(MaterialApp(home: PedidosAEsperaScreen(service: s, recarregarCada: null)));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('pedidos_espera_aviso')), findsOneWidget);
      expect(find.text('Os pedidos livres perto estão desligados neste momento.'), findsOneWidget);
    });

    testWidgets('atalho no ecrã de casa só com o interruptor ligado', (t) async {
      InterruptoresApp.instance.definirParaTeste({InterruptoresApp.pedidosAEspera: false});
      addTearDown(InterruptoresApp.instance.esquecer);
      await t.pumpWidget(const MaterialApp(home: Scaffold(body: BotaoPedidosAEspera())));
      await t.pump();
      expect(find.byKey(const Key('btn_pedidos_a_espera')), findsNothing);

      InterruptoresApp.instance.definirParaTeste({InterruptoresApp.pedidosAEspera: true});
      await t.pumpWidget(const MaterialApp(home: Scaffold(body: BotaoPedidosAEspera(key: ValueKey('ligado')))));
      await t.pump();
      expect(find.byKey(const Key('btn_pedidos_a_espera')), findsOneWidget);
    });

    test('sem resposta do servidor o interruptor fica desligado', () {
      InterruptoresApp.instance.esquecer();
      expect(InterruptoresApp.instance.ligadoAgora(InterruptoresApp.pedidosAEspera), isFalse);
    });
  });

  group('painel admin (PT-BR)', () {
    final painel = <String, dynamic>{
      'ligado': false,
      'raio_km': 5,
      'a_espera_agora': [
        {'order_id': 'P1-perto', 'loja': 'Sushi Teste', 'a_espera_min': 4, 'oferecido_a': null, 'ganho': 4.6},
      ],
      'totais': {'ficou': 21, 'ja_tem_estafeta': 21, 'longe_demais': 2},
      'ultimas': [
        {'quando': '06/12 21:23:10', 'pedido': 'T-trinco', 'estafeta': 'Estafeta A', 'resultado': 'ficou', 'km': 0.13, 'ganho': 4.2},
        {'quando': '06/12 21:23:12', 'pedido': 'T-trinco', 'estafeta': 'Estafeta "B"', 'resultado': 'ja_tem_estafeta', 'km': 0.1, 'ganho': 4.2},
      ],
    };

    testWidgets('vê, liga e mostra totais', (t) async {
      t.view.physicalSize = const Size(1080, 3200);
      t.view.devicePixelRatio = 1.0;
      addTearDown(t.view.reset);
      final gravado = <String>[];
      await t.pumpWidget(MaterialApp(
        home: AdminPedidosAEsperaScreen(
          ler: (d) async => painel,
          configurar: ({ligado, raioKm}) async {
            gravado.add('ligado=$ligado raio=$raioKm');
            return {'ok': true};
          },
        ),
      ));
      await t.pumpAndSettle();
      expect(find.text('Pegaram: 21 · chegaram tarde: 21 · outras recusas: 2'), findsOneWidget);
      expect(find.text('Procurando entregador agora: 1'), findsOneWidget);
      expect(find.textContaining('chegou tarde (outro pegou antes)'), findsOneWidget);
      await t.tap(find.byKey(const Key('admin_pedidos_espera_interruptor')));
      await t.pumpAndSettle();
      expect(gravado, ['ligado=true raio=null']);
    });

    test('CSV com cabeçalho, resultado em PT-BR e aspas escapadas', () {
      final csv = csvPedidosAEspera([
        for (final u in painel['ultimas'] as List) Map<String, dynamic>.from(u as Map),
      ]);
      final linhas = csv.trim().split('\n');
      expect(linhas.first, 'quando_lisboa;pedido;estafeta;resultado;km;ganho');
      expect(linhas[1], '"06/12 21:23:10";"T-trinco";"Estafeta A";"pegou o pedido";"0.13";"4.2"');
      expect(linhas[2], '"06/12 21:23:12";"T-trinco";"Estafeta ""B""";"chegou tarde (outro pegou antes)";"0.1";"4.2"');
    });
  });
}
