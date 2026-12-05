// nota-90 (achado-9, 05/12/2026): o aviso `mbway_falhas_dia` apontava para um
// ecrã que não existia. Estes testes guardam o ecrã, a rota, o rótulo do aviso
// e as definições do alerta editáveis no painel.
import 'dart:io';

import 'package:bora_app/screens/admin/admin_mbway_falhas_screen.dart';
import 'package:bora_app/screens/admin/admin_notifications_inbox_screen.dart';
import 'package:bora_app/screens/admin/admin_platform_settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('o dia aparece como DD/MM', () {
    expect(mbwayDiaPtBr('2026-12-03'), '03/12');
    expect(mbwayDiaPtBr(null), '—');
    expect(mbwayDiaPtBr('ontem'), 'ontem');
  });

  test('o resumo soma os dias e diz quantos clientes ficaram sem pagar', () {
    expect(mbwayResumoFalhas(const []), 'Nenhum pagamento MB WAY neste período.');
    final dias = <Map<String, dynamic>>[
      {'dia': '2026-12-03', 'tentativas': 5, 'pagas': 3, 'falhadas': 2, 'taxa_pct': 40.0, 'clientes_sem_pagar': 1},
      {'dia': '2026-12-02', 'tentativas': 3, 'pagas': 3, 'falhadas': 0, 'taxa_pct': 0, 'clientes_sem_pagar': 0},
    ];
    final r = mbwayResumoFalhas(dias);
    expect(r, contains('8 pagamentos MB WAY em 2 dia(s)'));
    expect(r, contains('6 entraram'));
    expect(r, contains('2 falharam (25,0%)'));
    expect(r, contains('1 cliente ficou sem conseguir pagar.'));
    // Números que cheguem como texto ou a faltar não rebentam.
    expect(mbwayResumoFalhas([
      {'dia': '2026-12-01', 'tentativas': '2', 'pagas': null, 'falhadas': '0'},
    ]), contains('2 pagamentos MB WAY em 1 dia(s): 0 entraram, 0 falharam (0,0%)'));
  });

  test('as definições do alerta lêem-se em português, com o padrão quando faltam', () {
    expect(mbwayTextoDefinicao('mbway_alerta_falha_ativo', true), 'Alerta ligado');
    expect(mbwayTextoDefinicao('mbway_alerta_falha_ativo', false), 'Alerta desligado');
    expect(mbwayTextoDefinicao('mbway_alerta_falha_ativo', null), 'Alerta ligado');
    expect(mbwayTextoDefinicao('mbway_alerta_falha_pct', 20), contains('20%'));
    expect(mbwayTextoDefinicao('mbway_alerta_falha_pct', null), contains('15%'));
    expect(mbwayTextoDefinicao('mbway_alerta_falha_min_tentativas', null), contains('3 pagamentos'));
  });

  testWidgets('o ecrã mostra o resumo, as regras do alerta e um cartão por dia', (t) async {
    await t.pumpWidget(MaterialApp(
      home: AdminMbwayFalhasScreen(
        carregar: (dias) async => [
          {'dia': '2026-12-03', 'tentativas': 5, 'pagas': 3, 'falhadas': 2, 'taxa_pct': 40.0, 'clientes_sem_pagar': 1},
          {'dia': '2026-12-02', 'tentativas': 3, 'pagas': 3, 'falhadas': 0, 'taxa_pct': 0, 'clientes_sem_pagar': 0},
        ],
        carregarDefinicoes: () async => {'mbway_alerta_falha_ativo': true, 'mbway_alerta_falha_pct': 15},
      ),
    ));
    await t.pumpAndSettle();
    expect(find.text('MB WAY: falhas por dia'), findsOneWidget);
    expect(find.byKey(const Key('mbway_falhas_resumo')), findsOneWidget);
    expect(find.text('03/12'), findsOneWidget);
    expect(find.text('40,0% de falhas'), findsOneWidget);
    expect(find.text('02/12'), findsOneWidget);
    expect(find.textContaining('Alerta ligado'), findsOneWidget);
    expect(find.textContaining('Avisa acima de 15%'), findsOneWidget);
    expect(find.byKey(const Key('mbway_falhas_ajustar')), findsOneWidget);
  });

  testWidgets('sem pagamentos e com erro do servidor: o ecrã diz o que se passa', (t) async {
    await t.pumpWidget(MaterialApp(
      home: AdminMbwayFalhasScreen(carregar: (_) async => [], carregarDefinicoes: () async => {}),
    ));
    await t.pumpAndSettle();
    expect(find.text('Sem pagamentos MB WAY neste período.'), findsOneWidget);

    await t.pumpWidget(MaterialApp(
      home: AdminMbwayFalhasScreen(
        key: const Key('com_erro'),
        carregar: (_) async => throw Exception('so_admin'),
        carregarDefinicoes: () async => throw Exception('rede'),
      ),
    ));
    await t.pumpAndSettle();
    expect(find.textContaining('Erro ao carregar'), findsOneWidget);
  });

  test('o aviso tem nome em português e leva ao ecrã', () {
    expect(AdminNotificationsInboxScreen.rotulosPorTipo, contains('mbway_falhas_dia'));
    expect(AdminNotificationsInboxScreen.rotaDoAviso('mbway_falhas_dia', '/admin/mbway-falhas'), '/admin/mbway-falhas');
    final main = File('lib/main.dart').readAsStringSync();
    expect(main, contains("'/admin/mbway-falhas': (_) => const AdminMbwayFalhasScreen()"));
    final menu = File('lib/screens/admin/admin_menu_registry.dart').readAsStringSync();
    expect(menu, contains("id: 'operacao_mbway_falhas'"));
  });

  test('as 3 definições do alerta estão na lista das editáveis do painel', () {
    expect(kChavesAlertaMbway, [
      'mbway_alerta_falha_ativo',
      'mbway_alerta_falha_pct',
      'mbway_alerta_falha_min_tentativas',
    ]);
    final fonte = File('lib/screens/admin/admin_platform_settings_screen.dart').readAsStringSync();
    expect(fonte, contains('if (kChavesAlertaMbway.contains(key)) return true;'));
    expect(fonte, contains('if (kChavesAlertaMbway.contains(key)) return false;'));
  });

  test('achado-37: o painel recusa valores sem sentido nas 3 definições do alerta', () {
    const pct = 'mbway_alerta_falha_pct';
    expect(erroAlertaMbway(pct, 30), isNull);
    expect(erroAlertaMbway(pct, 0), isNull);
    expect(erroAlertaMbway(pct, 100), isNull);
    expect(erroAlertaMbway(pct, 12.5), isNull);
    expect(erroAlertaMbway(pct, 101), isNotNull);
    expect(erroAlertaMbway(pct, -1), isNotNull);
    expect(erroAlertaMbway(pct, '50%'), isNotNull);
    const min = 'mbway_alerta_falha_min_tentativas';
    expect(erroAlertaMbway(min, 5), isNull);
    expect(erroAlertaMbway(min, 1), isNull);
    expect(erroAlertaMbway(min, 0), isNotNull);
    expect(erroAlertaMbway(min, 2.5), isNotNull);
    expect(erroAlertaMbway(min, 'muitas'), isNotNull);
    const ativo = 'mbway_alerta_falha_ativo';
    expect(erroAlertaMbway(ativo, true), isNull);
    expect(erroAlertaMbway(ativo, false), isNull);
    expect(erroAlertaMbway(ativo, 1), isNotNull);
    expect(erroAlertaMbway(ativo, 'sim'), isNotNull);
    // Outras chaves não são com esta validação.
    expect(erroAlertaMbway('delivery_fee_base', 'x'), isNull);
    // E a validação está mesmo ligada ao gravar.
    final fonte = File('lib/screens/admin/admin_platform_settings_screen.dart').readAsStringSync();
    expect(fonte, contains('erroAlertaMbway(s.key, parsed)'));
  });
}
