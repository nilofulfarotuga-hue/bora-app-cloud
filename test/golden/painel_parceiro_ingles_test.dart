// Painel do parceiro em PT e EN (missão jyosmi-parceiro-2026-12-02, bloco 1).
//
// Fotografa, pela fábrica de fotos do CI (sem rede, sem emulador), peças reais
// do painel do parceiro nos dois idiomas, e confirma que o botão PT/EN muda o
// texto. As fotos ficam em test/golden/_fotos/painel_parceiro_*.png.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bora_app/l10n/bora_lang.dart';
import 'package:bora_app/l10n/tr.dart';
import 'package:bora_app/models/restaurant_model.dart' as loja;
import 'package:bora_app/models/weekly_hours.dart' as servicos;
import 'package:bora_app/widgets/editor_destaque_loja.dart';
import 'package:bora_app/widgets/language_toggle.dart';
import 'package:bora_app/widgets/pausa_do_dia_editor.dart';
import 'package:bora_app/widgets/services/weekly_hours_editor.dart';

import 'fabrica_de_fotos.dart';

Widget _painel() {
  const semana = <int, servicos.DayHours>{
    1: servicos.DayHours(isWorking: true, start: '12:00', end: '23:00', breakStart: '15:00', breakEnd: '19:00'),
    2: servicos.DayHours(isWorking: true, start: '12:00', end: '23:00', breakStart: '15:00', breakEnd: '19:00'),
    3: servicos.DayHours.closed,
    4: servicos.DayHours(isWorking: true, start: '12:00', end: '23:00', breakStart: '15:00', breakEnd: '19:00'),
    5: servicos.DayHours(isWorking: true, start: '12:00', end: '23:00', breakStart: '15:00', breakEnd: '19:00'),
    6: servicos.DayHours(isWorking: true, start: '12:00', end: '23:00', breakStart: '15:00', breakEnd: '19:00'),
    7: servicos.DayHours(isWorking: true, start: '12:00', end: '23:00', breakStart: '15:00', breakEnd: '19:00'),
  };
  return Scaffold(
    appBar: AppBar(
      backgroundColor: const Color(0xFF16A34A),
      foregroundColor: Colors.white,
      title: Text('Loja'.tr),
      actions: const [LanguageToggle()],
    ),
    body: ListView(
      padding: const EdgeInsets.all(12),
      children: [
        EditorDestaqueLoja(
          produtos: const [ProdutoEscolhivel('p1', 'Combinado Tradicional'), ProdutoEscolhivel('p2', 'Poke de Salmão')],
          inicial: null,
          onGuardar: (_, __) async {},
        ),
        const SizedBox(height: 12),
        PausaDoDiaEditor(
          day: const loja.DayHours(open: '12:00', close: '23:00', breakStart: '15:00', breakEnd: '19:00'),
          onChanged: (_) {},
        ),
        const SizedBox(height: 12),
        WeeklyHoursEditor(week: semana, onChanged: (_) {}),
      ],
    ),
  );
}

void main() {
  setUpAll(() async {
    await carregaFonteInter();
    await carregaFontesSdk();
  });
  tearDown(() => BoraLang.notifier.value = AppLang.pt);

  const tel = ('telemovel', Size(390, 1500));

  testWidgets('painel do parceiro em português', (tester) async {
    BoraLang.notifier.value = AppLang.pt;
    await fotografaTela(tester, nome: 'painel_parceiro_pt', tamanho: tel, tela: _painel());
    expect(find.text('Loja'), findsOneWidget);
  });

  testWidgets('painel do parceiro em inglês', (tester) async {
    BoraLang.notifier.value = AppLang.en;
    await fotografaTela(tester, nome: 'painel_parceiro_en', tamanho: tel, tela: _painel());
    expect(find.text('Store'), findsOneWidget);
    expect(find.text('Loja'), findsNothing);
  });

  test('o botão PT/EN só muda o idioma; o português continua a ser a origem', () {
    BoraLang.notifier.value = AppLang.en;
    expect('Pausar a loja'.tr, 'Pause the store');
    expect('Pedido de reserva enviado'.tr, 'Reservation request sent');
    BoraLang.notifier.value = AppLang.pt;
    expect('Pausar a loja'.tr, 'Pausar a loja');
  });
}
