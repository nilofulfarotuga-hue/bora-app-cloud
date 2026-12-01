// Missão robo-glovo-mcdonalds-2026-12-01 — painel do robô Glovo dos restaurantes, testes sem rede.
// Os dados imitam a corrida 63 real (01/12/2026).
import 'package:bora_app/screens/admin/admin_menu_registry.dart';
import 'package:bora_app/screens/admin/admin_robo_glovo_restaurantes_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _estado({
  bool ligado = true,
  List<Map<String, dynamic>> corridas = const [],
  List<Map<String, dynamic>> porConfirmar = const [],
}) =>
    {
      'lojas': [
        {
          'loja': 'mcdonalds-guarda',
          'nome': "McDonald's",
          'ligado': ligado,
          'glovo_slug': 'mcdonalds-grd',
          'site_base': 'https://www.mcdonalds.pt',
          'divisor': 1.15,
          'so_sobe': true,
          'agenda_dia': 1,
          'agenda_hora': 6,
          'categorias': ['Bebidas', 'Acompanhamentos e Molhos', 'Sanduíches e McMenus'],
          'balcao_nomes': 246,
          'balcao_visto_em': '2026-12-01T16:45:00Z',
        },
      ],
      'corridas': corridas,
      'por_confirmar': porConfirmar,
    };

final _ok = <String, dynamic>{
  'id': 63,
  'loja': 'mcdonalds-guarda',
  'origem': 'manual',
  'estado': 'ok',
  'iniciada_em': '2026-12-01T16:56:10Z',
  'lidos': 106,
  'conhecidos': 105,
  'cobertura': 100,
  'pedidos_glovo': 13,
  'mudou_preco': 5,
  'esgotou': 0,
  'voltou': 0,
  'novos': 0,
  'mao': 0,
  'suspeitos': 0,
  'exemplos': {
    'precos': [
      {'nome': 'Double Cheeseburger', 'de': 5.48, 'para': 5.57},
    ],
    'nao_baixou': [
      {'nome': 'Big Mac®', 'base': 5.82, 'daria': 5.65},
    ],
    'por_confirmar': [
      {'nome': 'Condimento Pizza McShaker Fries', 'motivo': 'não está no site oficial (https://www.mcdonalds.pt)'},
    ],
    'fotos': {'copiadas': 27, 'falhas': []},
    'site': {'nota': 'site oficial respondeu 403 ao servidor', 'paginas_lidas': 0, 'paginas_recusadas': 2},
  },
};

final _pendente = <String, dynamic>{
  'id': 1,
  'loja': 'mcdonalds-guarda',
  'nome': 'Condimento Pizza McShaker Fries',
  'preco_glovo': 1.15,
  'preco_bora': 1.0,
  'seccao': 'Acompanhamentos e molhos',
  'categoria': 'Acompanhamentos e Molhos',
  'motivo': 'não está no site oficial (https://www.mcdonalds.pt)',
  'estado': 'pendente',
  'visto_em': '2026-12-01T16:56:29Z',
};

Future<void> _abrir(WidgetTester t, Map<String, dynamic> estado) async {
  t.view.physicalSize = const Size(900, 2400);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(home: AdminRoboGlovoRestaurantesScreen(carregar: () async => estado)));
  await t.pumpAndSettle();
}

void main() {
  testWidgets('mostra ligado, Atualizar agora, por confirmar com Aprovar/Ignorar e a leitura', (t) async {
    await _abrir(t, _estado(corridas: [_ok], porConfirmar: [_pendente]));
    expect(find.text('Robô ligado'), findsOneWidget);
    expect(find.text('Atualizar agora'), findsOneWidget);
    expect(find.text('Por confirmar (1)'), findsOneWidget);
    expect(find.text('Condimento Pizza McShaker Fries'), findsOneWidget);
    expect(find.byKey(const Key('robo_rest_aprovar_1')), findsOneWidget);
    expect(find.byKey(const Key('robo_rest_ignorar_1')), findsOneWidget);
    expect(find.textContaining('Glovo € 1,15 → balcão € 1,00'), findsOneWidget);
    expect(find.textContaining('preços subidos 5'), findsOneWidget);
    expect(find.textContaining('Fotos copiadas para o Storage: 27'), findsOneWidget);
    expect(find.textContaining('246 nomes'), findsOneWidget);
    // o detalhe abre ao tocar
    await t.tap(find.textContaining("McDonald's ·"));
    await t.pumpAndSettle();
    expect(find.textContaining('Preço subiu: Double Cheeseburger — € 5,48 → € 5,57'), findsOneWidget);
    expect(find.textContaining('Mais barato no Glovo, não baixei: Big Mac®'), findsOneWidget);
  });

  testWidgets('desligado: diz que não lê e o botão fica apagado', (t) async {
    await _abrir(t, _estado(ligado: false));
    expect(find.text('Robô desligado'), findsOneWidget);
    expect(find.text('Ainda não houve leituras.'), findsOneWidget);
    expect(find.text('Nada à espera de decisão.'), findsOneWidget);
    final b = t.widget<ButtonStyleButton>(find.byKey(const Key('robo_rest_agora')));
    expect(b.onPressed, isNull);
  });

  testWidgets('leitura em andamento: botão mostra que está a ler', (t) async {
    await _abrir(t, _estado(corridas: [
      {'id': 64, 'loja': 'mcdonalds-guarda', 'origem': 'agendado', 'estado': 'em_curso', 'iniciada_em': '2026-12-07T06:30:00Z', 'fase': 'glovo'},
    ]));
    expect(find.text('Lendo o Glovo…'), findsOneWidget);
    expect(find.textContaining('Fase: glovo'), findsOneWidget);
  });

  test('o robô está no menu do painel (paridade admin)', () {
    final item = adminMenuAllItems().where((i) => i.id == 'parceiros_robo_glovo_restaurantes');
    expect(item, hasLength(1));
    expect(item.first.title, 'Robô Glovo — Restaurantes');
  });
}
