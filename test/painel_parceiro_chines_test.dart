import 'dart:convert';
import 'dart:io';

import 'package:bora_app/l10n/bora_lang.dart';
import 'package:bora_app/l10n/strings_en.dart';
import 'package:bora_app/l10n/strings_zh.dart';
import 'package:bora_app/l10n/tr.dart';
import 'package:bora_app/widgets/language_toggle.dart';
import 'package:bora_app/widgets/partner/partner_lang_sync.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Chinês no painel do parceiro (28/12/2026, a dona do Fuku Sushi fala chinês).
void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    BoraLang.notifier.value = AppLang.pt;
  });
  tearDown(() => BoraLang.notifier.value = AppLang.pt);

  test('traduz para chinês e, se faltar, fica em português', () {
    BoraLang.notifier.value = AppLang.zh;
    expect('Aceitar pedido'.tr, '接受订单');
    expect('Pronto às {0} · mudar'.trArgs(['19:30']), '19:30 做好 · 更改');
    expect('frase que não existe'.tr, 'frase que não existe');
  });

  test('o ficheiro gerado está em dia com o JSON e as chaves existem', () {
    final json = jsonDecode(
        File('tool/l10n/traducoes_zh/pt-zh-parceiro.json').readAsStringSync()) as Map<String, dynamic>;
    expect(kStringsZh, json);
    final orfas = kStringsZh.keys.where((k) => !kStringsEn.containsKey(k)).toList();
    expect(orfas, isEmpty, reason: 'chaves que já não existem na app');
  });

  test('nenhuma tradução inventa um marcador', () {
    final m = RegExp(r'\{\d\}');
    for (final e in kStringsZh.entries) {
      final pt = m.allMatches(e.key).map((x) => x[0]).toSet();
      final zh = m.allMatches(e.value).map((x) => x[0]).toSet();
      expect(zh.difference(pt), isEmpty, reason: e.key);
    }
  });

  testWidgets('botão 中文 muda o idioma e guarda-o no aparelho', (tester) async {
    AppLang? avisado;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        appBar: AppBar(actions: [
          LanguageToggle(comChines: true, onChanged: (l) => avisado = l),
        ]),
      ),
    ));
    await tester.tap(find.text('中文'));
    await tester.pumpAndSettle();
    expect(BoraLang.current, AppLang.zh);
    expect(avisado, AppLang.zh);
    BoraLang.notifier.value = AppLang.pt;
    await BoraLang.load();
    expect(BoraLang.current, AppLang.zh);
    await tester.tap(find.text('PT'));
    await tester.pumpAndSettle();
    expect(BoraLang.current, AppLang.pt);
  });

  testWidgets('no painel, o menu de idioma muda para chinês', (tester) async {
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(appBar: AppBar(actions: const [PartnerLanguageToggle()]))));
    await tester.tap(find.text('PT'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('中文'));
    await tester.pumpAndSettle();
    expect(BoraLang.current, AppLang.zh);
    expect(find.text('中文'), findsOneWidget);
  });

  testWidgets('na app do cliente continua só PT e EN', (tester) async {
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(appBar: AppBar(actions: const [LanguageToggle()]))));
    expect(find.text('中文'), findsNothing);
  });
}
