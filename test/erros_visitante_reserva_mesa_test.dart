// Reservar mesa como visitante sem conta (missão erros-visitante-2026-12-15, ponto 2).
//
// Cicatriz (relatório forcar-erro-2026-12-15, folha 5): o visitante escolhia
// dia, hora, mesa, escrevia nome e telemóvel e só no fim via "Não foi possível
// enviar o pedido. Tente de novo." — o servidor recusava por PERMISSÃO (401) e
// o ecrã só traduzia `convidado_sem_conta`, que não é o erro que vem.
//
// O que se prova aqui:
//  - ao tocar em reservar, o visitante é levado logo a entrar na conta, ANTES
//    de qualquer envio, e tudo o que escreveu continua lá;
//  - depois de entrar, o pedido segue com o que ele escreveu;
//  - se não entrar, nada é enviado e diz-lhe porquê;
//  - a recusa por permissão do servidor traduz-se em "Entra ou cria conta";
//  - com tudo vazio, o primeiro aviso é o de cima (a hora), não o do telemóvel;
//  - o ecrã fala por "tu", como o resto da app.
//
// Meia-noite (21/12/2026): o ecrã só mostra horas de hoje a partir de agora +30 min.
// Perto da meia-noite não sobra nenhuma e o teste carregava na mesa em vez da
// hora. Agora o pedido é para AMANHÃ, escolhido no calendário (onde todas as horas
// aceitam toque), a hora é carregada pelo texto, e há um teste próprio para o dia
// sem horas.
import 'dart:io';

import 'package:bora_app/screens/client/reservation/free_reservation_screen.dart';
import 'package:bora_app/utils/hora_lisboa.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _Servidor {
  final List<String> chamadas = [];
  final List<Map<String, dynamic>> reservas = [];
  Object? erroAoReservar;
  // Fim do turno. '00:00' = um turno que hoje já acabou (simula a meia-noite a
  // qualquer hora do dia: hoje não sobra nenhuma hora, amanhã sobra a 00:00).
  String fim = '23:45';

  Future<dynamic> call(String funcao, Map<String, dynamic> params) async {
    chamadas.add(funcao);
    if (funcao == 'client_reserva_mesas_livres') {
      return {
        'ok': true,
        'inicio': '00:00',
        'fim': fim,
        'large_group': false,
        'mesas': [
          {'id': 'm1', 'numero': '4', 'capacity': 4},
        ],
      };
    }
    if (funcao == 'client_create_free_reservation') {
      if (erroAoReservar != null) throw erroAoReservar!;
      reservas.add(params);
      return {'mesa': '4'};
    }
    throw StateError('função inesperada: $funcao');
  }
}

class _Conta {
  bool entrou = false;
  int pedidos = 0;
  bool aceita = true;
  final List<String> textosQuandoPediu = [];
}

Future<void> _abre(WidgetTester t, _Servidor s, _Conta c,
    {bool comConta = false}) async {
  await t.binding.setSurfaceSize(const Size(600, 2200));
  addTearDown(() => t.binding.setSurfaceSize(null));
  c.entrou = comConta;
  await t.pumpWidget(MaterialApp(
    // Como em lib/main.dart: o calendário (showDatePicker) precisa das línguas.
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    supportedLocales: const [Locale('pt', 'PT'), Locale('en')],
    home: FreeReservationScreen(
      restaurantId: 'r1',
      restaurantName: 'Jyosmi',
      servidor: s.call,
      temConta: () => c.entrou,
      pedirConta: (context) async {
        c.pedidos++;
        // O que estava escrito no momento em que se pediu a conta.
        c.textosQuandoPediu.addAll(t
            .widgetList<TextField>(find.byType(TextField))
            .map((f) => f.controller?.text ?? ''));
        c.entrou = c.aceita;
        return c.aceita;
      },
    ),
  ));
  await t.pumpAndSettle();
}

/// Amanhã (relógio de Lisboa, como o ecrã), escolhido no calendário do ecrã.
DateTime _amanha() {
  final h = horaLisboa(DateTime.now());
  return DateTime(h.year, h.month, h.day + 1);
}

String _ddmm(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}';

Future<void> _escolheAmanha(WidgetTester t) async {
  final hoje = horaLisboa(DateTime.now());
  final amanha = _amanha();
  await t.tap(find.byIcon(Icons.calendar_today_outlined));
  await t.pumpAndSettle();
  if (amanha.month != hoje.month) {
    await t.tap(find.byIcon(Icons.chevron_right)); // fim do mês: mês seguinte
    await t.pumpAndSettle();
  }
  await t.tap(find.descendant(
      of: find.byType(CalendarDatePicker), matching: find.text('${amanha.day}')));
  await t.pumpAndSettle();
  await t.tap(find.text('OK'));
  await t.pumpAndSettle();
  expect(find.text(_ddmm(amanha)), findsOneWidget,
      reason: 'o botão do dia tem de mostrar amanhã');
}

Future<void> _preenche(WidgetTester t, {String hora = '20:00'}) async {
  await _escolheAmanha(t);
  // Carrega na hora pelo texto (antes era "o primeiro ChoiceChip", que perto da
  // meia-noite já era a mesa).
  await t.tap(find.widgetWithText(ChoiceChip, hora));
  await t.pumpAndSettle();
  await t.tap(find.text('4 · até 4'));
  await t.pumpAndSettle();
  final campos = find.byType(TextField);
  await t.enterText(campos.at(0), 'Rita Sousa');
  await t.enterText(campos.at(1), '912345678');
  await t.enterText(campos.at(2), 'aniversário');
  await t.pumpAndSettle();
}

List<String> _textos(WidgetTester t) => t
    .widgetList<TextField>(find.byType(TextField))
    .map((f) => f.controller?.text ?? '')
    .toList();

void main() {
  testWidgets(
      'visitante: ao tocar em reservar pede logo a conta, nada é enviado antes, '
      'e o que escreveu segue no pedido', (t) async {
    final s = _Servidor();
    final c = _Conta();
    await _abre(t, s, c);
    expect(find.byKey(const Key('reserva-precisa-conta')), findsOneWidget);
    await _preenche(t);

    await t.tap(find.text('Pedir reserva (grátis)'));
    // O diálogo de "enviado" fica aberto com o botão a rodar por baixo: não
    // dá para esperar que tudo pare.
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));

    expect(c.pedidos, 1, reason: 'tem de pedir a conta ao tocar em reservar');
    expect(c.textosQuandoPediu, ['Rita Sousa', '912345678', 'aniversário']);
    expect(s.reservas, hasLength(1));
    final r = s.reservas.single;
    expect(r['p_client_name'], 'Rita Sousa');
    expect(r['p_client_phone'], '912345678');
    expect(r['p_notes'], 'aniversário');
    expect(r['p_table_id'], 'm1');
    final a = _amanha();
    expect(r['p_date'],
        '${a.year.toString().padLeft(4, '0')}-${a.month.toString().padLeft(2, '0')}-${a.day.toString().padLeft(2, '0')}');
    expect(r['p_time'], '20:00:00');
    expect(find.text('Pedido de reserva enviado'), findsOneWidget);
  });

  testWidgets(
      'perto da meia-noite (hoje já sem horas): diz que não há horas hoje e '
      'amanhã a reserva segue', (t) async {
    final s = _Servidor()..fim = '00:00';
    final c = _Conta();
    await _abre(t, s, c, comConta: true);

    // Hoje: nenhuma hora para tocar.
    expect(find.text('Já não há horas para hoje neste turno.'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, '00:00'), findsNothing);

    await _preenche(t, hora: '00:00');
    await t.tap(find.text('Pedir reserva (grátis)'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));

    expect(s.reservas, hasLength(1));
    expect(s.reservas.single['p_time'], '00:00:00');
    expect(s.reservas.single['p_table_id'], 'm1');
    expect(find.text('Pedido de reserva enviado'), findsOneWidget);
  });

  testWidgets('visitante que não entra: nada é enviado e o escrito fica',
      (t) async {
    final s = _Servidor();
    final c = _Conta()..aceita = false;
    await _abre(t, s, c);
    await _preenche(t);

    await t.tap(find.text('Pedir reserva (grátis)'));
    await t.pumpAndSettle();

    expect(s.chamadas, isNot(contains('client_create_free_reservation')));
    expect(find.text('Entra ou cria conta para reservar.'), findsOneWidget);
    expect(_textos(t), ['Rita Sousa', '912345678', 'aniversário']);
  });

  testWidgets('recusa por permissão do servidor diz para entrar na conta',
      (t) async {
    final s = _Servidor()
      ..erroAoReservar = const PostgrestException(
          message: 'permission denied for function client_create_free_reservation',
          code: '42501');
    final c = _Conta();
    await _abre(t, s, c, comConta: true);
    await _preenche(t);

    await t.tap(find.text('Pedir reserva (grátis)'));
    await t.pumpAndSettle();

    expect(find.text('Entra ou cria conta para reservar.'), findsOneWidget);
    expect(find.text('Não foi possível enviar o pedido. Tenta de novo.'),
        findsNothing);
  });

  testWidgets('tudo vazio: o primeiro aviso é a hora (o campo de cima)',
      (t) async {
    final s = _Servidor();
    final c = _Conta();
    await _abre(t, s, c, comConta: true);

    await t.tap(find.text('Pedir reserva (grátis)'));
    await t.pumpAndSettle();

    expect(find.text('Escolhe a hora.'), findsOneWidget);
    expect(find.text('Escreve o teu número de telemóvel.'), findsNothing);
    expect(s.chamadas, isNot(contains('client_create_free_reservation')));
  });

  test('as reservas falam por "tu", como o resto da app', () {
    final formal = RegExp(
        r"'[^']*\b(Escolha|Escreva|Tente|Entre ou crie|Já tem|Tem demasiadas|"
        r"não paga|e recebe a|para si|Os seus|Cancelada por si|Receba)\b[^']*'\s*\.tr");
    for (final caminho in [
      'lib/screens/client/reservation/free_reservation_screen.dart',
      'lib/screens/client/reservation/reservation_details_screen.dart',
      'lib/screens/client/reservation/reservation_payment_method_sheet.dart',
    ]) {
      final achados = formal
          .allMatches(File(caminho).readAsStringSync())
          .map((m) => m.group(0))
          .toList();
      expect(achados, isEmpty, reason: '$caminho ainda trata por "você"');
    }
  });
}
