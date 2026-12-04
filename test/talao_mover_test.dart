// Mover o talão para o pedido certo (missão mover-talao-2026-12-04).
//
// Lado da app (quem faz as contas é o servidor — prova numa transação desfeita
// em supabase/tests/mover_talao_prova_rollback.sql, gémea desta, com o caso Fuku
// e o caso de clientes diferentes a cartão e as somas de reembolso e carteira):
// - o botão "Este talão é do outro pedido" só aparece na viagem com 2+ compras;
// - mostra os pedidos pela letra e o nome (A — Isabel, B — Luís), marca o que o
//   robô acha que é o certo e pede ao servidor estafeta_mover_talao(origem, destino);
// - pedido que não pode (entregue, já com talão) não se toca e diz porquê;
// - o erro do servidor aparece, nunca é engolido;
// - depois, "Falta o talão do A" com o botão para tirar a foto do talão certo.

import 'package:bora_app/models/order_model.dart';
import 'package:bora_app/models/viagem_model.dart';
import 'package:bora_app/services/talao_mover_service.dart';
import 'package:bora_app/widgets/talao_trocado.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

const _nigiri = '2d9cfd27-nigiri';
const _sashimi = 'accc11c5-sashimi';

Map<String, dynamic> _ped(String id, String letra, String cor, String cliente,
        {bool compra = true, bool feita = false, String itens = '', String status = 'onTheWay'}) =>
    {
      'order_id': id,
      'letra': letra,
      'cor': cor,
      'cliente': cliente,
      'codigo': '#${id.substring(0, 4).toUpperCase()}',
      'status': status,
      'compra': compra,
      'compra_feita': feita,
      'loja': 'Fuku Sushi',
      'itens_resumo': itens,
      'precisa_codigo': false,
    };

Viagem _viagem(List<Map<String, dynamic>> pedidos) => Viagem.fromJson({
      'ok': true,
      'atual': 'E:${pedidos.first['order_id']}',
      'paragens': [
        for (var i = 0; i < pedidos.length; i++)
          {
            'ordem': i + 1,
            'chave': 'E:${pedidos[i]['order_id']}',
            'tipo': 'entrega',
            'atual': i == 0,
            'pedidos': [pedidos[i]],
          },
      ],
    });

/// Fuku Sushi 03/12: a mesma cliente pediu nigiri (A) e sashimi (B); o talão
/// do sashimi (11,65 €) ficou gravado no nigiri.
Viagem _fuku({bool sashimiFeito = false}) => _viagem([
      _ped(_nigiri, 'A', '#2563EB', 'Isabel Sousa', feita: true, itens: 'T4 Nigiri Misto'),
      _ped(_sashimi, 'B', '#9333EA', 'Isabel Sousa',
          feita: sashimiFeito, status: 'driverAccepted', itens: 'T2 Sashimi'),
    ]);

Map<String, dynamic> _destinosFuku({bool podeB = true, String? mensagemB}) => {
      'ok': true,
      'origem': {
        'order_id': _nigiri,
        'letra': 'A',
        'cliente': 'Isabel Sousa',
        'talao_cents': 1165,
        'tem_talao': true,
        'pontos': 0.063,
      },
      'alerta': {
        'parece_de': _sashimi,
        'pontos': {'este': 0.063, 'outro': 1.0},
      },
      'destinos': [
        {
          'order_id': _sashimi,
          'letra': 'B',
          'cor': '#9333EA',
          'cliente': 'Isabel Sousa',
          'loja': 'Fuku Sushi',
          'itens_resumo': 'T2 Sashimi',
          'pontos': 1.0,
          'pode': podeB,
          'erro': podeB ? null : 'DESTINO_JA_TEM_TALAO',
          'mensagem': mensagemB,
        },
      ],
    };

OrderModel _pedido({
  required String id,
  OrderServiceType tipo = OrderServiceType.restaurant,
  OrderStatus estado = OrderStatus.onTheWay,
  bool fechada = true,
  double? valorLoja,
  bool parceiro = false,
}) =>
    OrderModel(
      id: id,
      total: 16.57,
      serviceType: tipo,
      status: estado,
      createdAt: DateTime.utc(2026, 12, 3, 20),
      vendorName: 'Fuku Sushi',
      pickupLocation: const LatLng(40.5373, -7.2680),
      destination: const LatLng(40.5560, -7.2500),
      isPurchaseFinalized: fechada,
      finalPurchaseValue: valorLoja,
      isPartnerStore: parceiro,
    );

Future<void> _montar(WidgetTester t, Viagem v, {void Function(ViagemPedido)? onMovido}) async {
  await t.pumpWidget(MaterialApp(
    home: Scaffold(body: Center(child: TalaoTrocadoBotao(viagem: v, onMovido: onMovido))),
  ));
}

void _chamou((String, Map<String, dynamic>?) c, String fn, Map<String, dynamic> params) {
  expect(c.$1, fn);
  expect(c.$2, params);
}

void main() {
  final chamadas = <(String, Map<String, dynamic>?)>[];

  setUp(() => chamadas.clear());
  tearDown(() => TalaoMoverService.rpcParaTeste = null);

  group('quando aparece o botão', () {
    test('Fuku: 2 compras na viagem, a do nigiri já com talão → origem A', () {
      final o = TalaoMoverService.origensPossiveis(_fuku());
      expect(o.map((p) => p.letra), ['A']);
    });

    test('uma só compra (o outro é recolha de parceiro) → sem botão', () {
      final v = _viagem([
        _ped(_nigiri, 'A', '#2563EB', 'Isabel', feita: true),
        _ped(_sashimi, 'B', '#9333EA', 'Luís', compra: false),
      ]);
      expect(TalaoMoverService.origensPossiveis(v), isEmpty);
    });

    test('2 compras sem nenhum talão ainda → sem botão', () {
      final v = _viagem([
        _ped(_nigiri, 'A', '#2563EB', 'Isabel'),
        _ped(_sashimi, 'B', '#9333EA', 'Luís'),
      ]);
      expect(TalaoMoverService.origensPossiveis(v), isEmpty);
    });

    testWidgets('sem viagem de compras não desenha nada', (t) async {
      await _montar(t, Viagem.vazia);
      expect(find.text('Este talão é do outro pedido'), findsNothing);
    });
  });

  group('Fuku Sushi (sashimi gravado no nigiri, mesma cliente)', () {
    testWidgets('mostra B — Isabel, marca o que o robô leu e move A → B', (t) async {
      TalaoMoverService.rpcParaTeste = (fn, p) async {
        chamadas.add((fn, p));
        if (fn == 'estafeta_talao_destinos') return _destinosFuku();
        if (fn == 'estafeta_mover_talao') {
          return {'ok': true, 'idempotente': false, 'valor_talao_cents': 1165, 'de': _nigiri, 'para': _sashimi};
        }
        return null;
      };
      ViagemPedido? movido;
      await _montar(t, _fuku(), onMovido: (o) => movido = o);

      await t.tap(find.text('Este talão é do outro pedido'));
      await t.pumpAndSettle();
      // Uma só origem possível: vai direto à lista de destinos.
      _chamou(chamadas.single, 'estafeta_talao_destinos', {'p_origem': _nigiri});
      expect(find.text('O talão gravado no A — Isabel é de que pedido?'), findsOneWidget);
      expect(find.text('Talão de 11,65 €'), findsOneWidget);
      expect(find.text('B — Isabel'), findsOneWidget);
      expect(find.textContaining('O talão lido parece deste pedido.'), findsOneWidget);

      await t.tap(find.byKey(const Key('talao_destino_B')));
      await t.pumpAndSettle();
      expect(find.text('Passar o talão para o B — Isabel?'), findsOneWidget);
      expect(find.textContaining('O talão de 11,65 € sai do A — Isabel e fica no B — Isabel.'), findsOneWidget);
      expect(find.textContaining('tirar a foto do talão certo do A — Isabel'), findsOneWidget);

      await t.tap(find.byKey(const Key('btn_confirmar_mover_talao')));
      await t.pumpAndSettle();
      _chamou(chamadas.last, 'estafeta_mover_talao', {'p_origem': _nigiri, 'p_destino': _sashimi});
      expect(movido?.orderId, _nigiri);
      expect(find.textContaining('Talão passado para o B — Isabel'), findsOneWidget);
    });

    testWidgets('cancelar na confirmação não chama o servidor', (t) async {
      TalaoMoverService.rpcParaTeste = (fn, p) async {
        chamadas.add((fn, p));
        return fn == 'estafeta_talao_destinos' ? _destinosFuku() : null;
      };
      await _montar(t, _fuku());
      await t.tap(find.text('Este talão é do outro pedido'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('talao_destino_B')));
      await t.pumpAndSettle();
      await t.tap(find.text('Cancelar'));
      await t.pumpAndSettle();
      expect(chamadas.map((c) => c.$1), ['estafeta_talao_destinos']);
    });
  });

  group('clientes diferentes (A — Isabel, B — Luís)', () {
    Viagem doisClientes() => _viagem([
          _ped(_nigiri, 'A', '#2563EB', 'Isabel Sousa', feita: true),
          _ped(_sashimi, 'B', '#9333EA', 'Luís Martins', feita: true),
        ]);

    testWidgets('2 pedidos com talão: pergunta primeiro qual tem o talão errado', (t) async {
      TalaoMoverService.rpcParaTeste = (fn, p) async {
        chamadas.add((fn, p));
        return {
          'ok': true,
          'origem': {'order_id': _sashimi, 'talao_cents': 990, 'tem_talao': true},
          'destinos': [
            {
              'order_id': _nigiri,
              'letra': 'A',
              'cor': '#2563EB',
              'cliente': 'Isabel Sousa',
              'pode': false,
              'erro': 'DESTINO_JA_TEM_TALAO',
              'mensagem': 'Esse pedido já tem o seu talão. Fala com o suporte.',
            },
          ],
        };
      };
      await _montar(t, doisClientes());
      await t.tap(find.text('Este talão é do outro pedido'));
      await t.pumpAndSettle();
      expect(find.text('Que pedido tem o talão errado?'), findsOneWidget);
      expect(find.text('A — Isabel'), findsOneWidget);
      expect(find.text('B — Luís'), findsOneWidget);

      await t.tap(find.byKey(const Key('talao_origem_B')));
      await t.pumpAndSettle();
      _chamou(chamadas.single, 'estafeta_talao_destinos', {'p_origem': _sashimi});
      // O A já tem o seu talão: não se toca e diz porquê.
      expect(find.textContaining('Esse pedido já tem o seu talão.'), findsOneWidget);
      await t.tap(find.byKey(const Key('talao_destino_A')));
      await t.pumpAndSettle();
      expect(find.text('Passar o talão para o A — Isabel?'), findsNothing);
      expect(chamadas.length, 1);
    });

    testWidgets('servidor recusa (já entregue): a mensagem aparece e a folha fica aberta', (t) async {
      TalaoMoverService.rpcParaTeste = (fn, p) async {
        chamadas.add((fn, p));
        if (fn == 'estafeta_talao_destinos') return _destinosFuku();
        return {
          'ok': false,
          'erro': 'PEDIDO_FECHADO',
          'mensagem': 'Um dos pedidos já foi entregue ou cancelado. Já não se move o talão.',
        };
      };
      ViagemPedido? movido;
      await _montar(t, _fuku(), onMovido: (o) => movido = o);
      await t.tap(find.text('Este talão é do outro pedido'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('talao_destino_B')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('btn_confirmar_mover_talao')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('talao_mover_erro')), findsOneWidget);
      expect(find.text('Um dos pedidos já foi entregue ou cancelado. Já não se move o talão.'), findsOneWidget);
      expect(movido, isNull);
    });

    testWidgets('sem ligação: aviso curto, nada movido', (t) async {
      TalaoMoverService.rpcParaTeste = (fn, p) async {
        if (fn == 'estafeta_talao_destinos') return _destinosFuku();
        throw Exception('SocketException');
      };
      await _montar(t, _fuku());
      await t.tap(find.text('Este talão é do outro pedido'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('talao_destino_B')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('btn_confirmar_mover_talao')));
      await t.pumpAndSettle();
      expect(find.text('Sem ligação. Tenta outra vez.'), findsOneWidget);
    });
  });

  group('depois de mover: falta o talão da origem', () {
    test('compra fechada sem valor da loja → falta o talão', () {
      expect(TalaoMoverService.faltaTalao(_pedido(id: _nigiri)), isTrue);
      expect(TalaoMoverService.faltaTalao(_pedido(id: _nigiri, tipo: OrderServiceType.storeShopping)), isTrue);
    });

    test('com talão, ainda por comprar, parceiro, entregue ou Favor → não', () {
      expect(TalaoMoverService.faltaTalao(_pedido(id: 'x', valorLoja: 9.90)), isFalse);
      expect(TalaoMoverService.faltaTalao(_pedido(id: 'x', fechada: false)), isFalse);
      expect(TalaoMoverService.faltaTalao(_pedido(id: 'x', parceiro: true)), isFalse);
      expect(TalaoMoverService.faltaTalao(_pedido(id: 'x', estado: OrderStatus.delivered)), isFalse);
      expect(TalaoMoverService.faltaTalao(_pedido(id: 'x', tipo: OrderServiceType.errand)), isFalse);
    });

    testWidgets('"Falta o talão do A — Isabel" e o botão para tirar a foto', (t) async {
      var tocou = 0;
      await t.pumpWidget(MaterialApp(
        home: Scaffold(body: FaltaTalaoAviso(rotulo: 'A — Isabel', onTirar: () => tocou++)),
      ));
      expect(find.text('Falta o talão do A — Isabel'), findsOneWidget);
      await t.tap(find.text('Tirar o talão do A'));
      expect(tocou, 1);
    });
  });

  test('textos de erro sem mensagem do servidor', () {
    expect(TalaoMoverService.mensagemDoErro('DESTINO_JA_TEM_TALAO'),
        'Esse pedido já tem o seu talão. Fala com o suporte.');
    expect(TalaoMoverService.mensagemDoErro('XPTO'), startsWith('Não foi possível passar o talão'));
    expect(TalaoMoverService.mensagemDoErro('XPTO', 'Do servidor.'), 'Do servidor.');
    expect(TalaoMoverService.euros(1165), '11,65 €');
  });
}
