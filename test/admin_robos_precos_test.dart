// Missão robo-precos-2026-12-21 — painel "Robôs de preços", testes sem rede.
// Os números imitam o ensaio do servidor de 21/12 (aplicar: 1 subida de 20,1%, 1 por confirmar,
// 1 mais barato na Glovo; leitura vazia do PC = erro).
import 'package:bora_app/screens/admin/admin_menu_registry.dart';
import 'package:bora_app/screens/admin/admin_robos_precos_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

List<Map<String, dynamic>> _lojas() => [
      {
        'loja': 'continente-guarda',
        'nome': 'Continente',
        'motor': 'mercados',
        'fonte': 'glovo',
        'ligado': true,
        'ensaio': true,
        'saude': {'estado': 'ok', 'motivo': null},
        'ultima_boa': '2026-12-21T10:40:00Z',
        'ultima': {
          'id': 150,
          'estado': 'ensaio',
          'ensaio': true,
          'iniciada_em': '2026-12-21T10:20:00Z',
          'terminada_em': '2026-12-21T10:40:00Z',
          'lidos': 3,
          'ligados': 3,
          'subiram': 1,
          'por_confirmar': 1,
          'media_subida': 20.1,
          'max_subida': 20.1,
          'erro': null,
        },
      },
      {
        'loja': 'intermarche-guarda',
        'nome': 'Intermarché',
        'motor': 'mercados',
        'fonte': 'uber',
        'ligado': true,
        'ensaio': false,
        'saude': {'estado': 'erro', 'motivo': 'última leitura: leu zero produtos'},
        'ultima_boa': null,
        'ultima': {
          'id': 144,
          'estado': 'erro',
          'ensaio': false,
          'iniciada_em': '2026-12-21T10:00:00Z',
          'terminada_em': '2026-12-21T10:00:01Z',
          'lidos': 0,
          'erro': 'leu zero produtos',
        },
      },
      {
        'loja': 'burgerking-guarda',
        'nome': 'Burger King',
        'motor': 'restaurantes',
        'fonte': 'glovo',
        'ligado': false,
        'ensaio': true,
        'saude': null,
        'ultima_boa': null,
        'ultima': null,
      },
    ];

Future<void> _abrir(WidgetTester t, List<Map<String, dynamic>> lojas) async {
  t.view.physicalSize = const Size(1000, 3000);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(home: AdminRobosPrecosScreen(carregar: () async => lojas)));
  await t.pumpAndSettle();
}

void main() {
  testWidgets('mostra por loja: última boa, lidos, subidas, por confirmar e o ensaio', (t) async {
    await _abrir(t, _lojas());
    expect(find.text('Continente'), findsOneWidget);
    expect(find.text('ENSAIO'), findsNWidgets(2)); // Continente e Burger King
    expect(find.textContaining('subiriam 1'), findsOneWidget);
    expect(find.textContaining('média 20,1%'), findsOneWidget);
    expect(find.textContaining('por confirmar 1'), findsOneWidget);
    expect(find.textContaining('ensaio, nada gravado'), findsOneWidget);
  });

  testWidgets('leitura vazia aparece como erro e alarme; sem leitura boa diz nenhuma', (t) async {
    await _abrir(t, _lojas());
    expect(find.text('Erro: leu zero produtos'), findsOneWidget);
    expect(find.text('Alarme: última leitura: leu zero produtos'), findsOneWidget);
    expect(find.textContaining('Uber (lido pelo Chrome do PC)'), findsOneWidget);
    expect(find.text('Última leitura boa: nenhuma'), findsNWidgets(2));
    expect(find.byIcon(Icons.error_outline), findsOneWidget);
  });

  testWidgets('robô desligado: Atualizar agora fica sem efeito', (t) async {
    await _abrir(t, _lojas());
    // FilledButton.icon é uma subclasse: lê-se pela chave, como ButtonStyleButton
    final b = t.widget<ButtonStyleButton>(find.byKey(const Key('robo_precos_agora_burgerking-guarda')));
    expect(b.onPressed, isNull);
    final c = t.widget<ButtonStyleButton>(find.byKey(const Key('robo_precos_agora_continente-guarda')));
    expect(c.onPressed, isNotNull);
    expect(find.text('Ainda não houve leituras.'), findsOneWidget);
  });

  testWidgets('sem robôs: diz que não há nenhum', (t) async {
    await _abrir(t, const []);
    expect(find.text('Nenhum robô configurado.'), findsOneWidget);
  });

  test('o painel tem a entrada Robôs de preços', () {
    final item = adminMenuAllItems().where((i) => i.id == 'parceiros_robos_precos');
    expect(item, hasLength(1));
    expect(item.first.title, 'Robôs de preços');
  });
}
