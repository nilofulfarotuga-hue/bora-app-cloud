// 23/12/2026 — "se desse para ver a localização dele, eu sabia se ele estava
// lá ainda": casa, limpeza e lavagem no mapa do painel.
import 'package:bora_app/screens/admin/admin_servicos_ao_vivo.dart';
import 'package:bora_app/services/servico_localizacao.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

final _agora = DateTime.utc(2026, 12, 23, 21);

Map<String, dynamic> _s(String id, {num? metros, int minutos = 1}) => {
      'id': id,
      'categoria': 'casa',
      'servico': 'Montar móvel médio',
      'estado': 'chegou',
      'a_decorrer': true,
      'cliente_nome': 'Ana',
      'pro_nome': 'Rui',
      'pro_user_id': 'u1',
      'morada': 'Rua A, Guarda',
      'total_cents': 4000,
      'payment_method': 'cash',
      'lat': 40.5,
      'lng': -7.2,
      'chegou_em': '2026-12-23T17:58:00Z',
      if (metros != null) ...{
        'pro_lat': 40.5,
        'pro_lng': -7.2,
        'distancia_m': metros,
        'pro_posicao_em':
            _agora.subtract(Duration(minutes: minutos)).toIso8601String(),
      },
    };

void main() {
  test('diz se ainda está na casa, e não finge que uma posição velha é de agora',
      () {
    expect(servicoOndeEsta(_s('a', metros: 40), _agora),
        'Na casa do cliente (há 1 min)');
    expect(servicoOndeEsta(_s('a', metros: 2300), _agora),
        'A 2,3 km da casa (há 1 min)');
    expect(servicoOndeEsta(_s('a', metros: 40, minutos: 70), _agora),
        'Última posição há 1 h 10 min: na casa do cliente');
    expect(servicoOndeEsta(_s('a'), _agora), startsWith('Sem localização'));
    expect(servicoDesde(_s('a'), _agora), 'há 3 h 02 min');
  });

  test('três trabalhos na mesma casa: três casas, um só profissional', () {
    final pinos = servicosMarcadores(
        [_s('a', metros: 10), _s('b', metros: 10), _s('c', metros: 10)],
        agora: _agora);
    expect(pinos, hasLength(4));
  });

  testWidgets('a lista mostra estado, posição e cliente', (tester) async {
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: ServicosAoVivoLista(
                servicos: [_s('a', metros: 40)], agora: _agora))));
    expect(find.textContaining('Chegou, ainda não iniciou'), findsOneWidget);
    expect(find.text('Na casa do cliente (há 1 min)'), findsOneWidget);
    expect(find.textContaining('Ana'), findsOneWidget);
  });

  testWidgets('a explicação diz quem vê e que se pode recusar', (tester) async {
    await tester.pumpWidget(
        const MaterialApp(home: ServicoLocalizacaoExplicacao()));
    expect(find.textContaining('a equipa Bora vê onde estás'), findsOneWidget);
    expect(find.textContaining('Se recusares'), findsOneWidget);
    expect(find.text('Agora não'), findsOneWidget);
  });
}
