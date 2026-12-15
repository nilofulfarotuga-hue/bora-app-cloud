// 15/12/2026: o autoteste Android (3 perfis) rebentou com
// "setState() called after dispose(): _ChatScreenState" vindo de
// mostrarFolhaDenuncia. Bloquear espera pelo servidor; se a pessoa sai do chat
// antes da resposta, o onMudou redesenhava um ecrã já fechado.
import 'dart:async';

import 'package:bora_app/services/bloqueio_service.dart';
import 'package:bora_app/widgets/bora_denunciar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _ChatFalso extends StatefulWidget {
  const _ChatFalso();
  @override
  State<_ChatFalso> createState() => _ChatFalsoState();
}

class _ChatFalsoState extends State<_ChatFalso> {
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(actions: [
          BotaoDenunciar(
            orderId: 'pedido-teste',
            refDoOutro: 'pessoa-teste',
            onMudou: () => setState(() {}),
          ),
        ]),
        body: const SizedBox.shrink(),
      );
}

void main() {
  tearDown(() {
    BloqueioService.servidorParaTestes = null;
    BloqueioService.esquecer();
  });

  Future<Completer<bool>> abrirChatEBloquear(WidgetTester tester) async {
    // Ecrã alto: a folha (5 motivos + bloquear) passa dos 9/16 de um telemóvel
    // normal e transborda; isso está registado à parte (e2e_log, 15/12/2026).
    tester.view.physicalSize = const Size(1080, 3600);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final resposta = Completer<bool>();
    BloqueioService.servidorParaTestes =
        (ref, {required bool bloquear}) => resposta.future;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (ctx) => TextButton(
          onPressed: () => Navigator.of(ctx).push(
            MaterialPageRoute<void>(builder: (_) => const _ChatFalso()),
          ),
          child: const Text('abrir chat'),
        ),
      ),
    ));
    await tester.tap(find.text('abrir chat'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.flag_outlined));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bloquear esta pessoa'));
    await tester.pump();
    return resposta;
  }

  testWidgets('sair do chat antes de o servidor responder não rebenta', (tester) async {
    final resposta = await abrirChatEBloquear(tester);

    // A pessoa sai do chat (fecha a folha e o chat) enquanto o servidor pensa.
    final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
    nav.popUntil((r) => r.isFirst);
    await tester.pumpAndSettle();
    expect(find.byType(_ChatFalso), findsNothing);

    resposta.complete(true);
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(BloqueioService.estaBloqueado('pessoa-teste'), isTrue);
  });

  testWidgets('com o chat aberto continua a fechar a folha e a avisar', (tester) async {
    final resposta = await abrirChatEBloquear(tester);
    resposta.complete(true);
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byType(_ChatFalso), findsOneWidget);
    expect(find.text('Pessoa bloqueada.'), findsOneWidget);
  });
}
