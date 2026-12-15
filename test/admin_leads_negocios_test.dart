import 'package:bora_app/screens/admin/admin_leads_negocios_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _lead(int id, String nome, String site, {String nicho = 'cabeleireiro'}) => {
      'id': id,
      'nicho': nicho,
      'nome': nome,
      'telefone': '271 000 000',
      'morada': 'Guarda',
      'nota': 4.5,
      'avaliacoes': 12,
      'site': site == 'ok' ? 'https://exemplo.pt' : null,
      'site_estado': site,
      'maps_url': null,
      'estado': 'novo',
      'notas': null,
    };

void main() {
  testWidgets('mostra os leads, filtra por site e muda o estado', (t) async {
    t.view.physicalSize = const Size(412, 1400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final chamadas = <String>[];
    await t.pumpWidget(MaterialApp(
      home: AdminLeadsNegociosScreen(rpc: (nome, p) async {
        chamadas.add('$nome ${p['p_acao'] ?? ''} ${p['p_valor'] ?? ''}'.trim());
        return nome == 'admin_leads_lista' ? [_lead(1, 'Sem Site', 'sem_site'), _lead(2, 'Com Site', 'ok')] : null;
      }),
    ));
    await t.pumpAndSettle();
    expect(find.text('2 de 2 negócios'), findsOneWidget);

    await t.tap(find.text('Site: todos'));
    await t.pumpAndSettle();
    await t.tap(find.text('sem site').last);
    await t.pumpAndSettle();
    expect(find.text('1 de 2 negócios'), findsOneWidget);
    expect(find.text('Com Site'), findsNothing);

    await t.tap(find.text('novo').last);
    await t.pumpAndSettle();
    await t.tap(find.text('interessa').last);
    await t.pumpAndSettle();
    expect(chamadas, contains('admin_leads_acao estado interessa'));
    expect(t.takeException(), isNull);
  });

  testWidgets('antes da migração diz o que falta em vez de partir', (t) async {
    await t.pumpWidget(MaterialApp(
      home: AdminLeadsNegociosScreen(rpc: (_, __) async => throw Exception('PGRST202')),
    ));
    await t.pumpAndSettle();
    expect(find.text('A tabela dos leads ainda não foi criada no servidor.'), findsOneWidget);
    expect(find.text('Tentar de novo'), findsOneWidget);
  });
}
