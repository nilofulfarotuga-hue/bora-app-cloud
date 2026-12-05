// noite-farmacia-17-11 (3.1): a janela do MB WAY do pedido espera 4 minutos, o botão
// voltar do Android não a fecha sem perguntar e só fecha como pago quando o pedido fica pago.
// Pedido 1006af87 (16/11 14:03): a janela fechou 33 s depois do envio, o pedido foi cancelado
// e o cliente pagou às 14:04:47.
import 'dart:io';

import 'package:bora_app/widgets/mbway_espera_pedido_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Resultado {
  bool? valor;
  bool fechou = false;
  MbwayFimEspera? fim;
}

Future<_Resultado> _abrir(
  WidgetTester t, {
  required Future<String?> Function(String) ler,
  int segundos = 240,
  Duration Function()? saltoDoRelogio,
}) async {
  final r = _Resultado();
  await t.pumpWidget(MaterialApp(
    home: Builder(
      builder: (ctx) => Scaffold(
        body: Center(
          child: ElevatedButton(
            onPressed: () async {
              r.valor = await showDialog<bool>(
                context: ctx,
                barrierDismissible: false,
                builder: (_) => MbwayEsperaPedidoDialog(
                  orderId: 'pedido-teste',
                  amount: 12.5,
                  segundos: segundos,
                  lerEstadoPagamento: ler,
                  onFim: (f) => r.fim = f,
                  // O relógio dos testes (anda com o pump), mais o salto que o
                  // teste pedir (a app esteve a dormir).
                  agora: () => t.binding.clock.now().add(saltoDoRelogio?.call() ?? Duration.zero),
                ),
              );
              r.fechou = true;
            },
            child: const Text('pagar'),
          ),
        ),
      ),
    ),
  ));
  await t.tap(find.text('pagar'));
  await t.pump();
  return r;
}

void main() {
  test('espera 4 minutos (o MB WAY leva ~4 min a chegar)', () {
    expect(mbwayEsperaPedidoSegundos, 240);
  });

  testWidgets('botão voltar não fecha: pergunta; "Continuar à espera" mantém a janela', (t) async {
    final r = await _abrir(t, ler: (_) async => 'pending');
    expect(find.textContaining('4:00'), findsOneWidget);
    await t.binding.handlePopRoute(); // botão voltar do Android
    await t.pump();
    expect(find.byKey(const Key('mbway_cancelar_confirmar')), findsOneWidget);
    await t.tap(find.byKey(const Key('mbway_continuar_espera')));
    await t.pump();
    expect(r.fechou, isFalse);
    expect(find.byKey(const Key('mbway_segundos')), findsOneWidget);
    await t.pump(const Duration(seconds: 5));
    expect(find.textContaining('3:55'), findsOneWidget);
    // fecha o teste sem deixar temporizadores: cancela de verdade
    await t.tap(find.byKey(const Key('mbway_cancelar')));
    await t.pump();
    await t.tap(find.byKey(const Key('mbway_cancelar_sim')));
    await t.pumpAndSettle();
    expect(r.fechou, isTrue);
    expect(r.valor, isFalse);
    await t.pump(const Duration(seconds: 5)); // deixa acabar os temporizadores
  });

  testWidgets('pedido fica pago → fecha como pago, mesmo com a pergunta aberta', (t) async {
    var estado = 'pending';
    final r = await _abrir(t, ler: (_) async => estado);
    await t.tap(find.byKey(const Key('mbway_cancelar')));
    await t.pump();
    expect(find.byKey(const Key('mbway_cancelar_confirmar')), findsOneWidget);
    estado = 'paid';
    await t.pump(const Duration(seconds: 4));
    await t.pumpAndSettle();
    expect(r.fechou, isTrue);
    expect(r.valor, isTrue);
    expect(find.byKey(const Key('mbway_cancelar_confirmar')), findsNothing);
    await t.pump(const Duration(seconds: 5));
  });

  // nota-90 (B1, 05/12/2026): 7 MB WAY recusados pela Stripe em 3 a 43 s desde 01/11
  // (pedidos 01e28f4a, 2faa329d, 8ae2a67d, f5077b06, 2250efca...). O servidor cancelava o
  // pedido e a janela continuava a contar até aos 4 minutos.
  testWidgets('a Stripe recusa (failed) → fecha logo sem pago, sem esperar os 4 minutos', (t) async {
    var estado = 'pending';
    final r = await _abrir(t, ler: (_) async => estado);
    await t.pump(const Duration(seconds: 4));
    expect(r.fechou, isFalse, reason: 'à espera, ainda não falhou');
    estado = 'failed';
    await t.pump(const Duration(seconds: 4));
    await t.pumpAndSettle();
    expect(r.fechou, isTrue);
    expect(r.valor, isFalse);
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('pedido cancelado sem cobrança, com a pergunta aberta → fecha as duas', (t) async {
    var estado = 'pending';
    final r = await _abrir(t, ler: (_) async => estado);
    await t.tap(find.byKey(const Key('mbway_cancelar')));
    await t.pump();
    expect(find.byKey(const Key('mbway_cancelar_confirmar')), findsOneWidget);
    estado = 'cancelled_no_charge';
    await t.pump(const Duration(seconds: 4));
    await t.pumpAndSettle();
    expect(r.fechou, isTrue);
    expect(r.valor, isFalse);
    expect(find.byKey(const Key('mbway_cancelar_confirmar')), findsNothing);
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('mostra o lembrete de aprovar na app MB WAY e a barra do tempo', (t) async {
    final r = await _abrir(t, ler: (_) async => 'pending', segundos: 3);
    expect(find.byKey(const Key('mbway_lembrete')), findsOneWidget);
    expect(find.textContaining('Aprova na app MB WAY'), findsOneWidget);
    expect(find.byKey(const Key('mbway_barra_tempo')), findsOneWidget);
    await t.pump(const Duration(seconds: 4));
    await t.pumpAndSettle();
    expect(r.fechou, isTrue);
    await t.pump(const Duration(seconds: 5));
  });

  test('estados que já não vale a pena esperar', () {
    expect(mbwayPagamentoFalhou('failed'), isTrue);
    expect(mbwayPagamentoFalhou('cancelled_no_charge'), isTrue);
    expect(mbwayPagamentoFalhou('refunded'), isTrue);
    expect(mbwayPagamentoFalhou('pending'), isFalse);
    expect(mbwayPagamentoFalhou('paid'), isFalse);
    expect(mbwayPagamentoFalhou(null), isFalse);
  });

  test('tempo que falta em minutos e segundos', () {
    expect(mbwayTempoRestante(240), '4:00');
    expect(mbwayTempoRestante(235), '3:55');
    expect(mbwayTempoRestante(9), '0:09');
    expect(mbwayTempoRestante(-3), '0:00');
  });

  testWidgets('o tempo acaba → fecha sem pago', (t) async {
    final r = await _abrir(t, ler: (_) async => 'pending', segundos: 3);
    await t.pump(const Duration(seconds: 4));
    await t.pumpAndSettle();
    expect(r.fechou, isTrue);
    expect(r.valor, isFalse);
    await t.pump(const Duration(seconds: 5));
  });

  // ── achado-7 e achado-8 (revisão de 05/12/2026) ────────────────────────────

  test('pedido cancelado sem pagar conta como "já cancelado", seja qual for o estado do pagamento', () {
    expect(mbwayEstadoDaLinha(null), isNull);
    expect(mbwayEstadoDaLinha({'payment_status': 'pending', 'status': 'created'}), 'pending');
    expect(mbwayEstadoDaLinha({'payment_status': 'pending', 'status': 'cancelled'}), mbwayEstadoPedidoCancelado);
    expect(mbwayEstadoDaLinha({'payment_status': 'failed', 'status': 'cancelled'}), mbwayEstadoPedidoCancelado);
    expect(mbwayEstadoDaLinha({'payment_status': null, 'status': 'cancelled'}), mbwayEstadoPedidoCancelado);
    // A Stripe recusou mas o pedido ainda existe: quem abriu a janela é que o cancela.
    expect(mbwayEstadoDaLinha({'payment_status': 'failed', 'status': 'created'}), 'failed');
    // Pago ou devolvido ganham sempre ao "cancelado".
    expect(mbwayEstadoDaLinha({'payment_status': 'paid', 'status': 'cancelled'}), 'paid');
    expect(mbwayEstadoDaLinha({'payment_status': 'refunded', 'status': 'cancelled'}), 'refunded');
  });

  test('cada estado do servidor dá o motivo certo do fim da espera', () {
    expect(mbwayFimDoEstado('paid'), MbwayFimEspera.pago);
    expect(mbwayFimDoEstado('failed'), MbwayFimEspera.recusado);
    expect(mbwayFimDoEstado('cancelled_no_charge'), MbwayFimEspera.pedidoCancelado);
    expect(mbwayFimDoEstado(mbwayEstadoPedidoCancelado), MbwayFimEspera.pedidoCancelado);
    expect(mbwayFimDoEstado('refunded'), MbwayFimEspera.devolvido);
    expect(mbwayFimDoEstado('pending'), isNull);
    expect(mbwayFimDoEstado(null), isNull);
    // Tudo o que conta como falhado tem motivo (senão a janela ficava à espera).
    for (final e in mbwayEstadosFalhados) {
      expect(mbwayFimDoEstado(e), isNotNull, reason: e);
    }
  });

  testWidgets('quem abre a janela recebe o motivo: recusado, devolvido, já cancelado', (t) async {
    for (final caso in {
      'failed': MbwayFimEspera.recusado,
      'refunded': MbwayFimEspera.devolvido,
      mbwayEstadoPedidoCancelado: MbwayFimEspera.pedidoCancelado,
    }.entries) {
      final r = await _abrir(t, ler: (_) async => caso.key);
      await t.pump(const Duration(seconds: 4));
      await t.pump();
      expect(r.fechou, isTrue, reason: caso.key);
      expect(r.valor, isFalse, reason: caso.key);
      expect(r.fim, caso.value, reason: caso.key);
    }
  });

  testWidgets('tempo esgotado e desistência também dizem o motivo', (t) async {
    var r = await _abrir(t, ler: (_) async => 'pending', segundos: 5);
    await t.pump(const Duration(seconds: 6));
    await t.pump();
    expect(r.fechou, isTrue);
    expect(r.fim, MbwayFimEspera.tempoEsgotado);
    await t.pump(const Duration(seconds: 5)); // deixa acabar os temporizadores

    r = await _abrir(t, ler: (_) async => 'pending');
    await t.tap(find.byKey(const Key('mbway_cancelar')));
    await t.pump();
    await t.tap(find.byKey(const Key('mbway_cancelar_sim')));
    await t.pump();
    await t.pump();
    expect(r.fechou, isTrue);
    expect(r.valor, isFalse);
    expect(r.fim, MbwayFimEspera.desistiu);
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('com um ecrã aberto por cima, fecha a janela e não o ecrã de cima', (t) async {
    // Cicatriz possível: o cliente volta do MB WAY por uma notificação da Bora,
    // que abre um ecrã por cima da janela. Antes, o pop fechava esse ecrã e a
    // janela ficava presa, com o checkout a rodar para sempre.
    var estado = 'pending';
    final r = await _abrir(t, ler: (_) async => estado);
    final navegador = t.state<NavigatorState>(find.byType(Navigator));
    navegador.push(MaterialPageRoute<void>(
      builder: (_) => const Scaffold(body: Text('ecrã da notificação')),
    ));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.text('ecrã da notificação'), findsOneWidget);

    estado = 'paid';
    await t.pump(const Duration(seconds: 4));
    await t.pump();
    expect(r.fechou, isTrue, reason: 'a janela do MB WAY tem de fechar');
    expect(r.valor, isTrue);
    expect(r.fim, MbwayFimEspera.pago);
    expect(find.text('ecrã da notificação'), findsOneWidget, reason: 'o ecrã de cima fica onde estava');
    expect(find.byKey(const Key('mbway_segundos')), findsNothing);
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('a contagem segue o relógio: a app dormiu 2 minutos e a janela mostra o que falta de verdade', (t) async {
    var dormiu = Duration.zero;
    final r = await _abrir(t, ler: (_) async => 'pending', saltoDoRelogio: () => dormiu);
    expect(find.textContaining('4:00'), findsOneWidget);
    // O iPhone suspendeu a app enquanto o cliente estava no MB WAY: os
    // temporizadores pararam, o relógio não.
    dormiu = const Duration(minutes: 2);
    await t.pump(const Duration(seconds: 1));
    await t.pump();
    expect(find.textContaining('1:59'), findsOneWidget);
    expect(r.fechou, isFalse);
    // E se dormiu mais do que o tempo todo, fecha logo ao voltar.
    dormiu = const Duration(minutes: 5);
    await t.pump(const Duration(seconds: 1));
    await t.pump();
    expect(r.fechou, isTrue);
    expect(r.fim, MbwayFimEspera.tempoEsgotado);
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets(
      'achado-35: pagou no banco e voltou depois do prazo — a última leitura manda, não lê "tempo esgotado"',
      (t) async {
    var dormiu = Duration.zero;
    // O servidor já tem o pedido pago, mas responde devagar (rede a acordar).
    final r = await _abrir(
      t,
      ler: (_) async {
        await Future<void>.delayed(const Duration(milliseconds: 300));
        return 'paid';
      },
      saltoDoRelogio: () => dormiu,
    );
    expect(find.textContaining('4:00'), findsOneWidget);
    // O telemóvel suspendeu a Bora 5 minutos enquanto o cliente aprovava.
    dormiu = const Duration(minutes: 5);
    await t.pump(const Duration(seconds: 1));
    await t.pump(const Duration(milliseconds: 400));
    await t.pump();
    expect(r.fechou, isTrue);
    expect(r.fim, MbwayFimEspera.pago, reason: 'quem pagou não pode ler "tempo esgotado"');
    expect(r.valor, isTrue);
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('achado-35: voltou depois do prazo e o servidor não responde — fecha como tempo esgotado',
      (t) async {
    var dormiu = Duration.zero;
    final r = await _abrir(
      t,
      ler: (_) async => throw Exception('sem rede'),
      saltoDoRelogio: () => dormiu,
    );
    dormiu = const Duration(minutes: 5);
    await t.pump(const Duration(seconds: 1));
    await t.pump();
    expect(r.fechou, isTrue);
    expect(r.fim, MbwayFimEspera.tempoEsgotado);
    expect(r.valor, isFalse);
    await t.pump(const Duration(seconds: 5));
  });

  group('achado-41: o checkout usa o motivo que a janela dá', () {
    test('cancelado ou devolvido no servidor = não se manda cancelar outra vez', () {
      expect(mbwayJaFechadoNoServidor(MbwayFimEspera.pedidoCancelado), isTrue);
      expect(mbwayJaFechadoNoServidor(MbwayFimEspera.devolvido), isTrue);
      // Recusado: o pedido ainda existe, cancela-se. Tempo esgotado e desistência também.
      expect(mbwayJaFechadoNoServidor(MbwayFimEspera.recusado), isFalse);
      expect(mbwayJaFechadoNoServidor(MbwayFimEspera.tempoEsgotado), isFalse);
      expect(mbwayJaFechadoNoServidor(MbwayFimEspera.desistiu), isFalse);
      expect(mbwayJaFechadoNoServidor(MbwayFimEspera.pago), isFalse);
      expect(mbwayJaFechadoNoServidor(null), isFalse);
    });

    test('quem pagou e foi devolvido lê que o dinheiro volta, não "tenta outra vez" a seco', () {
      expect(mbwayMotivoDoFim(MbwayFimEspera.devolvido), contains('o dinheiro volta à tua conta'));
      expect(mbwayMotivoDoFim(MbwayFimEspera.pedidoCancelado), contains('não foi cobrado nada'));
      expect(mbwayMotivoDoFim(MbwayFimEspera.recusado), contains('recusado na app MB WAY'));
      // Sem motivo certo, quem abriu a janela usa a sua frase geral.
      expect(mbwayMotivoDoFim(MbwayFimEspera.tempoEsgotado), isNull);
      expect(mbwayMotivoDoFim(MbwayFimEspera.desistiu), isNull);
      expect(mbwayMotivoDoFim(null), isNull);
    });

    test('o ecrã de pagamento recebe o motivo e salta o cancelamento nos dois sítios', () {
      final ecra = File('lib/screens/payment_method_screen.dart').readAsStringSync();
      expect(ecra, contains('onFim: (fim) => _fimEsperaMbway = fim'));
      // Os dois caminhos que abrem a janela (pedido "já tratado" e o normal).
      expect('mbwayJaFechadoNoServidor(_fimEsperaMbway)'.allMatches(ecra).length, 2);
      // A guarda vem ANTES do cancelamento no caminho normal.
      final guarda = ecra.lastIndexOf('mbwayJaFechadoNoServidor(_fimEsperaMbway)');
      final cancela = ecra.lastIndexOf('_bailOutAndCancel(mbwayOrderId, ficarNoPagamento: true)');
      expect(guarda, greaterThan(0));
      expect(guarda, lessThan(cancela));
      // E a frase geral antiga já não está presa ao fim da espera.
      expect(ecra, isNot(contains('_mostrarFalhaMbway(mbwayNaoConfirmado')));
    });
  });
}
