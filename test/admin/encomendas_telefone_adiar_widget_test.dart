import 'package:bora_app/widgets/admin/encomendas_telefone_aguardar_card.dart';
import 'package:bora_app/utils/hora_lisboa.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// 29/11/2026 — botões "+5/+10/+15 min" e "Escolher hora" no cartão
/// "Encomendas por telefone a aguardar": chamam `admin_adiar_chamada_estafeta`
/// uma só vez, mudam logo a hora no cartão e explicam o "não" em PT-BR.
void main() {
  final agora = DateTime.utc(2026, 11, 29, 19, 12);

  Map<String, dynamic> lista({bool adiada = false, String chama = '2026-11-29T19:27:00Z'}) => {
        'agora': agora.toIso8601String(),
        'pedidos': [
          {
            'order_id': 'teste-adiar-1',
            'loja': 'Jyosmi Sushi',
            'cliente': 'Maria',
            'criado_em': '2026-11-29T19:00:00Z',
            'encomendado_em': '2026-11-29T19:12:00Z',
            'chama_estafeta_as': chama,
            'chamada_adiada': adiada,
            'agendado_para': '2026-11-29T20:00:00Z',
          }
        ],
      };

  Future<List<MapEntry<String, Map<String, dynamic>?>>> montar(
    WidgetTester tester,
    Future<dynamic> Function(String, Map<String, dynamic>?) servidor,
  ) async {
    final chamadas = <MapEntry<String, Map<String, dynamic>?>>[];
    await tester.binding.setSurfaceSize(const Size(400, 900));
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: EncomendasTelefoneAguardarCard(
            som: () {},
            rpc: (f, p) {
              chamadas.add(MapEntry(f, p));
              return servidor(f, p);
            },
          ),
        ),
      ),
    ));
    await tester.pump();
    return chamadas;
  }

  Future<void> desmontar(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.binding.setSurfaceSize(null);
  }

  testWidgets('+10 min chama a RPC uma vez e mostra a hora nova', (tester) async {
    var adiado = false;
    final chamadas = await montar(tester, (f, p) async {
      if (f == 'admin_adiar_chamada_estafeta') {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        adiado = true;
        return {'ok': true, 'chama_estafeta_as': '2026-11-29T19:37:00Z', 'chama_as_hhmm': '19:37'};
      }
      return adiado ? lista(adiada: true, chama: '2026-11-29T19:37:00Z') : lista();
    });

    expect(find.text('+5 min'), findsOneWidget);
    expect(find.text('+10 min'), findsOneWidget);
    expect(find.text('+15 min'), findsOneWidget);
    expect(find.text('Escolher hora'), findsOneWidget);
    expect(find.text('Chamar estafeta já'), findsOneWidget);
    expect(find.textContaining('entregador automático às 19:27'), findsOneWidget);
    expect(find.text('Entrega marcada para 20:00'), findsOneWidget);
    expect(find.text('Hora mudada à mão'), findsNothing);

    // toque duplo: só uma chamada ao servidor
    await tester.tap(find.text('+10 min'));
    await tester.tap(find.text('+10 min'), warnIfMissed: false);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();

    final adiar = chamadas.where((c) => c.key == 'admin_adiar_chamada_estafeta').toList();
    expect(adiar, hasLength(1));
    expect(adiar.single.value, {'p_order_id': 'teste-adiar-1', 'p_minutos': 10});
    expect(find.textContaining('entregador automático às 19:37'), findsOneWidget);
    expect(find.text('Hora mudada à mão'), findsOneWidget);
    expect(find.text('Estafeta vai ser chamado às 19:37.'), findsOneWidget);

    await desmontar(tester);
  });

  testWidgets('resposta ok:false aparece em português simples', (tester) async {
    await montar(tester, (f, p) async {
      if (f == 'admin_adiar_chamada_estafeta') {
        return {'ok': false, 'motivo': 'estafeta_ja_chamado'};
      }
      return lista();
    });
    await tester.tap(find.text('+5 min'));
    await tester.pump();
    await tester.pump();
    expect(find.text('O estafeta já foi chamado. Não dá para adiar.'), findsOneWidget);
    // botões voltam a ficar ativos
    final b = tester.widget<OutlinedButton>(find.widgetWithText(OutlinedButton, '+5 min'));
    expect(b.onPressed, isNotNull);
    await desmontar(tester);
  });

  testWidgets('sem rede: mensagem de erro e não fica preso', (tester) async {
    await montar(tester, (f, p) async {
      if (f == 'admin_adiar_chamada_estafeta') {
        throw Exception('ClientException: Failed host lookup');
      }
      return lista();
    });
    await tester.tap(find.text('+15 min'));
    await tester.pump();
    await tester.pump();
    expect(find.byType(SnackBar), findsOneWidget);
    final b = tester.widget<OutlinedButton>(find.widgetWithText(OutlinedButton, '+15 min'));
    expect(b.onPressed, isNotNull);
    await desmontar(tester);
  });

  testWidgets('Escolher hora manda a hora de Lisboa ao servidor', (tester) async {
    final chamadas = await montar(tester, (f, p) async {
      if (f == 'admin_adiar_chamada_estafeta') {
        return {'ok': true, 'chama_estafeta_as': p!['p_hora'], 'chama_as_hhmm': '19:27'};
      }
      return lista();
    });
    await tester.tap(find.text('Escolher hora'));
    await tester.pumpAndSettle();
    expect(find.text('Chamar o estafeta às (hora de Lisboa)'), findsOneWidget);
    // o diálogo é maior que o ecrã de teste: carrega no botão pelo próprio onPressed
    tester.widget<ButtonStyleButton>(find.ancestor(of: find.text('Confirmar'), matching: find.byWidgetPredicate((w) => w is ButtonStyleButton))).onPressed!();
    await tester.pumpAndSettle();
    expect(find.text('Chamar o estafeta às (hora de Lisboa)'), findsNothing);
    final adiar = chamadas.where((c) => c.key == 'admin_adiar_chamada_estafeta').single.value!;
    expect(adiar['p_order_id'], 'teste-adiar-1');
    expect(adiar.containsKey('p_minutos'), isFalse);
    // abre na hora atual da chamada (19:27 no relógio de Lisboa)
    expect(horaLisboa(DateTime.parse(adiar['p_hora'] as String)).hour, 19);
    expect(horaLisboa(DateTime.parse(adiar['p_hora'] as String)).minute, 27);
    await desmontar(tester);
  });
}
