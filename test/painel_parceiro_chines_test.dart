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

/// Ecrãs que um restaurante parceiro usa: todo o texto tem de ter chinês. Um texto
/// novo aqui sem tradução faz falhar o teste (28/12/2026: faltava o ecrã dos pratos).
const _ecrasDoParceiro = <String>[
  'lib/screens/partner/reservations/partner_client_profiles_screen.dart',
  'lib/screens/partner/reservations/partner_floor_plan_editor_screen.dart',
  'lib/screens/partner/reservations/partner_pacing_rules_screen.dart',
  'lib/screens/partner/reservations/partner_reservations_home_screen.dart',
  'lib/screens/partner/reservations/partner_reservations_screen.dart',
  'lib/screens/partner/reservations/partner_reservations_stats_screen.dart',
  'lib/screens/partner/reservations/partner_table_form_screen.dart',
  'lib/screens/partner/reservations/partner_walk_in_screen.dart',
  'lib/screens/partner/reservations/sugerir_horario_sheet.dart',
  'lib/models/assistente_parceiro_model.dart',
  'lib/models/saude_loja.dart',
  'lib/screens/add_product_screen.dart',
  'lib/screens/avaliacoes_loja_screen.dart',
  'lib/screens/chat_screen.dart',
  'lib/screens/connect/connect_payments_screen.dart',
  'lib/screens/connect/connect_statement_screen.dart',
  'lib/screens/forgot_password_screen.dart',
  'lib/screens/notifications_screen.dart',
  'lib/screens/partner/assistente_parceiro_screen.dart',
  'lib/screens/partner/depois_entrega/partner_depois_entrega_screen.dart',
  'lib/screens/partner/equipa/partner_equipa_screen.dart',
  'lib/screens/partner/moeda_guarda_balcao_screen.dart',
  'lib/screens/partner/partner_agendados_screen.dart',
  'lib/screens/partner/partner_destaque_bora_screen.dart',
  'lib/screens/partner/partner_saude_loja_screen.dart',
  'lib/screens/partner/talao_cozinha_screen.dart',
  'lib/screens/partner_call_driver_screen.dart',
  'lib/screens/partner_dados_fiscais_screen.dart',
  'lib/screens/partner_dashboard_screen.dart',
  'lib/screens/partner_earnings_screen.dart',
  'lib/screens/partner_entry_screen.dart',
  'lib/screens/partner_hours_screen.dart',
  'lib/screens/partner_login_screen.dart',
  'lib/screens/partner_products_screen.dart',
  'lib/screens/product_options_manage_screen.dart',
  'lib/screens/support_chat_screen.dart',
  'lib/screens/support_email_form_screen.dart',
  'lib/screens/support_screen.dart',
  'lib/widgets/avaliacoes/etiqueta_mais_gostado.dart',
  'lib/widgets/avaliacoes/nota_loja_avaliacoes.dart',
  'lib/widgets/bora_support_fab.dart',
  'lib/widgets/descricao_ia_cartao.dart',
  'lib/widgets/etiquetas_menu_editor.dart',
  'lib/widgets/order_edit/partner_order_edit_section.dart',
  'lib/widgets/partner/agendados_contagem.dart',
  'lib/widgets/partner/aviso_pagamento_estafeta.dart',
  'lib/widgets/partner/cartao_modo_ocupado.dart',
  'lib/widgets/partner/horarios_especiais_parceiro.dart',
  'lib/widgets/partner/mais_tempo_chips.dart',
  'lib/widgets/partner/painel_avaliacoes_e_funil.dart',
  'lib/widgets/partner/partner_agendados_atalho.dart',
  'lib/widgets/partner/partner_entregas_semanais_atalho.dart',
  'lib/widgets/partner/quando_chamar_estafeta.dart',
  'lib/widgets/partner/trocar_loja_topo.dart',
  'lib/widgets/partner_fatura_linha.dart',
  'lib/widgets/partner_monthly_statement_card.dart',
  'lib/widgets/partner_weekly_closeout_card.dart',
  'lib/widgets/promocao_parceiro_form.dart',
];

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

  test('os ecrãs do parceiro não têm texto por traduzir', () {
    final literal = RegExp(r"'((?:[^'\\\n]|\\.)*)'");
    final chave = RegExp(r"((?:'(?:[^'\\\n]|\\.)*'\s*)+)\)?\s*\.tr(?:Args)?\b");
    final faltam = <String>[];
    for (final f in _ecrasDoParceiro) {
      for (final m in chave.allMatches(File(f).readAsStringSync())) {
        final k = literal
            .allMatches(m[1]!)
            .map((x) => x[1]!)
            .join()
            .replaceAll(r"\'", "'")
            .replaceAll(r'\n', '\n')
            .replaceAll(r'\$', r'$');
        if (k.isNotEmpty && !kStringsZh.containsKey(k)) faltam.add('$f: $k');
      }
    }
    expect(faltam, isEmpty, reason: faltam.join('\n'));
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
