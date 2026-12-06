// nota-90 · B15 (05/12/2026): TEMPOS JUSTOS e GARANTIA DE PONTUALIDADE.
//
// A regra da promessa vive no servidor (função SQL `_promessa_entrega_calcular`).
// `calcularPromessa` é o espelho dela em Dart e estes casos são OS MESMOS da prova
// SQL (docs/propostas/nota-90-2026-12-05/b15/prova_b15.sql, secção 3): se um dos
// lados mudar a regra sem o outro, um dos dois falha.
import 'package:bora_app/screens/admin/admin_menu_registry.dart';
import 'package:bora_app/screens/admin/admin_tempos_justos_screen.dart';
import 'package:bora_app/services/interruptores_app.dart';
import 'package:bora_app/services/promessa_entrega_service.dart';
import 'package:bora_app/utils/promessa_entrega.dart';
import 'package:bora_app/widgets/promessa_entrega_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

void main() {
  group('arredondamento e faixas', () {
    test('arredonda ao múltiplo de 5 mais próximo', () {
      expect(arredondaA5(32.4), 30);
      expect(arredondaA5(32.5), 35);
      expect(arredondaA5(37.4), 35);
      expect(arredondaA5(37.6), 40);
      expect(arredondaA5(39.0), 40);
      expect(arredondaA5(44.4), 45);
    });

    test('faixas do dia: manhã 06–12, almoço 12–15, tarde 15–19, jantar 19–22, noite 22–06', () {
      expect([5, 6, 11, 12, 14, 15, 18, 19, 21, 22].map(faixaDoDia).toList(),
          ['noite', 'manha', 'manha', 'almoco', 'almoco', 'tarde', 'tarde', 'jantar', 'jantar', 'noite']);
    });
  });

  group('calcularPromessa (os casos da prova SQL)', () {
    // cliente a 2,0 km: estrada = 5,6 min; referência do tipo "restaurante" = 30–40
    const estrada = 5.6;

    test('loja com dados, sábado ao jantar: mediana → de, P80 → até, de 5 em 5', () {
      // 33,4+5,6 = 39,0 → 40 ; 38,8+5,6 = 44,4 → 45 ; o fim fica 10 min depois do início
      final p = calcularPromessa(
        semEstradaMediana: 33.4, semEstradaP80: 38.8, fonteDados: 'dia_faixa', estradaMin: estrada,
        referenciaDe: 30, referenciaAte: 40, diaSemana: 6, faixa: 'jantar');
      expect(p, const PromessaEntrega(40, 50, fonte: 'dia_faixa'));
    });

    test('poucas entregas na faixa: usa a loja inteira', () {
      final p = calcularPromessa(
        semEstradaMediana: 31.4, semEstradaP80: 38.0, fonteDados: 'loja', estradaMin: estrada,
        referenciaDe: 30, referenciaAte: 40, diaSemana: 2, faixa: 'almoco');
      expect(p, const PromessaEntrega(35, 45, fonte: 'loja'));
    });

    test('SÁBADO AO JANTAR NO McDONALD\'S (cadeia, sem dados): nunca menos de 40–50', () {
      final p = calcularPromessa(
        estradaMin: estrada, referenciaDe: 30, referenciaAte: 40, cadeia: true, diaSemana: 6, faixa: 'jantar');
      expect(p.deMin, greaterThanOrEqualTo(40));
      expect(p.ateMin, greaterThanOrEqualTo(50));
      expect(p, const PromessaEntrega(40, 50, fonte: 'referencia_tipo'));
    });

    test('cadeia ao fim de semana: vale ao almoço e ao jantar, sábado e domingo; não vale nos outros casos', () {
      PromessaEntrega em(int dia, String faixa, {bool cadeia = true}) => calcularPromessa(
          estradaMin: estrada, referenciaDe: 30, referenciaAte: 40, cadeia: cadeia, diaSemana: dia, faixa: faixa);
      expect(em(7, 'almoco'), const PromessaEntrega(40, 50, fonte: 'referencia_tipo'));
      expect(em(6, 'almoco'), const PromessaEntrega(40, 50, fonte: 'referencia_tipo'));
      expect(em(2, 'jantar'), const PromessaEntrega(30, 40, fonte: 'referencia_tipo'), reason: 'terça não é fim de semana');
      expect(em(6, 'tarde'), const PromessaEntrega(30, 40, fonte: 'referencia_tipo'), reason: 'à tarde não se aplica');
      expect(em(6, 'jantar', cadeia: false), const PromessaEntrega(30, 40, fonte: 'referencia_tipo'),
          reason: 'loja que não é cadeia fica pela referência');
    });

    test('cadeia com dados piores que o mínimo: ficam os dados (o mínimo só sobe, nunca baixa)', () {
      final p = calcularPromessa(
        semEstradaMediana: 50, semEstradaP80: 65, fonteDados: 'dia_faixa', estradaMin: estrada,
        referenciaDe: 30, referenciaAte: 40, cadeia: true, diaSemana: 6, faixa: 'jantar');
      expect(p, const PromessaEntrega(55, 70, fonte: 'dia_faixa'));
    });

    test('loja rápida: nunca abaixo da referência pública', () {
      // os dados dariam 20–30; a referência do tipo é 30–40
      final p = calcularPromessa(
        semEstradaMediana: 12.9, semEstradaP80: 15.0, fonteDados: 'dia_faixa', estradaMin: estrada,
        referenciaDe: 30, referenciaAte: 40, diaSemana: 6, faixa: 'jantar');
      expect(p, const PromessaEntrega(30, 40, fonte: 'dia_faixa'));
      // com a referência da PRÓPRIA loja em 20–30 passa a 20–30
      final q = calcularPromessa(
        semEstradaMediana: 12.9, semEstradaP80: 15.0, fonteDados: 'dia_faixa', estradaMin: estrada,
        referenciaDe: 20, referenciaAte: 30, referenciaDaLoja: true, diaSemana: 6, faixa: 'jantar');
      expect(q, const PromessaEntrega(20, 30, fonte: 'dia_faixa'));
    });

    test('sem dados: referência do tipo de loja (supermercado 45–60)', () {
      final p = calcularPromessa(estradaMin: estrada, referenciaDe: 45, referenciaAte: 60, diaSemana: 2, faixa: 'almoco');
      expect(p, const PromessaEntrega(45, 60, fonte: 'referencia_tipo'));
    });

    test('sem dados nem referência: a conta de sempre (estrada + 8 min, janela de 10)', () {
      expect(calcularPromessa(estradaMin: estrada, diaSemana: 2, faixa: 'almoco'),
          const PromessaEntrega(10, 20, fonte: 'omissao'));
      expect(calcularPromessa(estradaMin: 14, diaSemana: 2, faixa: 'almoco'),
          const PromessaEntrega(20, 30, fonte: 'omissao'));
    });

    test('carga do momento soma aos dois lados (30–40 com +15 = 45–55)', () {
      final p = calcularPromessa(
        estradaMin: estrada, cargaMin: 15, referenciaDe: 30, referenciaAte: 40, diaSemana: 2, faixa: 'jantar');
      expect(p, const PromessaEntrega(45, 55, fonte: 'referencia_tipo'));
    });

    test('o intervalo nunca começa abaixo de 10 min e o fim fica sempre 10 min depois', () {
      final p = calcularPromessa(
        semEstradaMediana: 2, semEstradaP80: 3, estradaMin: 1, diaSemana: 3, faixa: 'tarde');
      expect(p.deMin, 10);
      expect(p.ateMin, 20);
    });
  });

  group('textos', () {
    test('o intervalo com a hora: "35–45 min · até às 13:10"', () {
      expect(textoPromessa(35, 45, DateTime(2026, 12, 5, 12, 25)), '35–45 min · até às 13:10');
      expect(textoPromessa(40, 50, DateTime(2026, 12, 5, 23, 30)), '40–50 min · até às 00:20');
    });

    test('a promessa gravada no pedido: "Chega entre as 13:00 e as 13:10"', () {
      expect(textoPromessaDoPedido(DateTime(2026, 12, 5, 13, 0), DateTime(2026, 12, 5, 13, 10)),
          'Chega entre as 13:00 e as 13:10');
    });

    test('tokens em euros (1 token = 0,005 €)', () {
      expect(eurosDosTokens(200), '1,00 €');
      expect(eurosDosTokens(12000), '60,00 €');
    });
  });

  group('interruptores', () {
    tearDown(() {
      InterruptoresApp.instance.esquecer();
      PromessaEntregaService.instance.esquecer();
    });

    test('os dois nascem DESLIGADOS na app (sem resposta do servidor)', () {
      InterruptoresApp.instance.esquecer();
      expect(InterruptoresApp.instance.ligadoAgora(InterruptoresApp.temposJustos), isFalse);
      expect(InterruptoresApp.instance.ligadoAgora(InterruptoresApp.garantiaPontualidade), isFalse);
      expect(InterruptoresApp.temposJustos, 'feature_tempos_justos');
      expect(InterruptoresApp.garantiaPontualidade, 'feature_garantia_pontualidade');
    });

    test('desligado: o serviço nem vai ao servidor e não dá promessa (o ecrã mostra o tempo de antes)', () async {
      InterruptoresApp.instance.definirParaTeste({InterruptoresApp.temposJustos: false});
      var idas = 0;
      PromessaEntregaService.instance.leitorDeLojas = (lat, lng) async {
        idas++;
        return [
          {'restaurant_id': 'loja-1', 'de_min': 40, 'ate_min': 50, 'fonte': 'loja'},
        ];
      };
      await PromessaEntregaService.instance.garantir(const LatLng(40.558, -7.27));
      expect(idas, 0);
      expect(PromessaEntregaService.instance.daLoja('loja-1'), isNull);
      expect(await PromessaEntregaService.instance.doPedido('p1'), isNull);
    });

    test('ligado: uma ida ao servidor por morada e a mesma promessa para todos os ecrãs', () async {
      InterruptoresApp.instance.definirParaTeste({InterruptoresApp.temposJustos: true});
      var idas = 0;
      PromessaEntregaService.instance.leitorDeLojas = (lat, lng) async {
        idas++;
        return [
          {'restaurant_id': 'loja-1', 'de_min': 40, 'ate_min': 50, 'fonte': 'loja'},
        ];
      };
      await PromessaEntregaService.instance.garantir(const LatLng(40.558, -7.27));
      await PromessaEntregaService.instance.garantir(const LatLng(40.558, -7.27));
      expect(idas, 1, reason: 'a segunda leitura da mesma morada vem da memória');
      expect(PromessaEntregaService.instance.daLoja('loja-1'), const PromessaEntrega(40, 50, fonte: 'loja'));
      expect(PromessaEntregaService.instance.daLoja('outra'), isNull);
    });

    test('servidor a falhar: não rebenta e não dá promessa', () async {
      InterruptoresApp.instance.definirParaTeste({InterruptoresApp.temposJustos: true});
      PromessaEntregaService.instance.leitorDeLojas = (lat, lng) async => throw Exception('sem rede');
      PromessaEntregaService.instance.leitorDoPedido = (id) async => throw Exception('sem rede');
      await PromessaEntregaService.instance.garantir(const LatLng(40.558, -7.27));
      expect(PromessaEntregaService.instance.daLoja('loja-1'), isNull);
      expect(await PromessaEntregaService.instance.doPedido('p1'), isNull);
    });

    test('a promessa do pedido lê-se do que o servidor gravou', () async {
      InterruptoresApp.instance.definirParaTeste({InterruptoresApp.temposJustos: true});
      PromessaEntregaService.instance.leitorDoPedido = (id) async => {
            'order_id': id,
            'prometido_de': '2026-12-05T13:00:00Z',
            'prometido_ate': '2026-12-05T13:25:00Z',
            'adiado_min': 15,
            'compensado_tokens': 200,
          };
      final p = await PromessaEntregaService.instance.doPedido('p1');
      expect(p!.ate.toUtc(), DateTime.utc(2026, 12, 5, 13, 25));
      expect(p.adiadoMin, 15);
      expect(p.compensadoTokens, 200);
      PromessaEntregaService.instance.leitorDoPedido = (id) async => null;
      expect(await PromessaEntregaService.instance.doPedido('sem-promessa'), isNull);
    });
  });

  group('widgets', () {
    tearDown(() {
      InterruptoresApp.instance.esquecer();
      PromessaEntregaService.instance.esquecer();
    });

    Widget app(Widget filho) => MaterialApp(home: Scaffold(body: filho));
    final de = DateTime(2026, 12, 5, 13, 0);
    final ate = DateTime(2026, 12, 5, 13, 10);

    testWidgets('AVISO DA GARANTIA: pedido atrasado e compensado mostra o pedido de desculpa com os tokens', (t) async {
      await t.pumpWidget(app(AvisoPromessaPedidoCorpo(
        promessa: PromessaDoPedido(de: de, ate: ate, compensadoTokens: 200),
        entregue: true,
        garantiaLigada: true,
      )));
      expect(find.byKey(const Key('aviso_promessa_pedido')), findsOneWidget);
      expect(find.text('Chegámos atrasados. Desculpa!'), findsOneWidget);
      expect(find.text('Pusemos 200 tokens (1,00 €) na tua conta para usares no próximo pedido.'), findsOneWidget);
    });

    testWidgets('pedido entregue a horas (sem compensação): não mostra aviso nenhum', (t) async {
      await t.pumpWidget(app(AvisoPromessaPedidoCorpo(
        promessa: PromessaDoPedido(de: de, ate: ate),
        entregue: true,
        garantiaLigada: true,
      )));
      expect(find.byKey(const Key('aviso_promessa_pedido')), findsNothing);
    });

    testWidgets('garantia desligada: mesmo com tokens no registo, a página não fala em compensação', (t) async {
      await t.pumpWidget(app(AvisoPromessaPedidoCorpo(
        promessa: PromessaDoPedido(de: de, ate: ate, compensadoTokens: 200),
        entregue: true,
        garantiaLigada: false,
      )));
      expect(find.text('Chegámos atrasados. Desculpa!'), findsNothing);
    });

    testWidgets('pedido em curso: mostra a hora prometida; se a loja pediu mais tempo, a nova hora', (t) async {
      await t.pumpWidget(app(AvisoPromessaPedidoCorpo(
        promessa: PromessaDoPedido(de: de, ate: ate),
        entregue: false,
        garantiaLigada: false,
      )));
      expect(find.text('Chega entre as 13:00 e as 13:10'), findsOneWidget);

      await t.pumpWidget(app(AvisoPromessaPedidoCorpo(
        promessa: PromessaDoPedido(de: de, ate: DateTime(2026, 12, 5, 13, 25), adiadoMin: 15),
        entregue: false,
        garantiaLigada: false,
      )));
      expect(find.text('Nova hora de chegada: até às 13:25'), findsOneWidget);
      expect(find.text('A loja precisou de mais um pouco de tempo. Obrigado pela paciência.'), findsOneWidget);
    });

    testWidgets('carrinho e checkout: DESLIGADO não ocupa espaço; LIGADO mostra "Chega em 40–50 min · até às HH:MM"', (t) async {
      InterruptoresApp.instance.definirParaTeste({InterruptoresApp.temposJustos: false});
      PromessaEntregaService.instance.leitorDeLojas = (lat, lng) async => [
            {'restaurant_id': 'loja-1', 'de_min': 40, 'ate_min': 50, 'fonte': 'loja'},
          ];
      final linha = LinhaPromessaEntrega(
        restaurantId: 'loja-1',
        cliente: const LatLng(40.558, -7.27),
        agora: DateTime(2026, 12, 5, 12, 20),
      );
      await t.pumpWidget(app(linha));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('linha_promessa_entrega')), findsNothing);

      InterruptoresApp.instance.definirParaTeste({InterruptoresApp.temposJustos: true});
      await t.pumpWidget(app(const SizedBox.shrink()));
      await t.pumpWidget(app(linha));
      await t.pumpAndSettle();
      expect(find.text('Chega em 40–50 min · até às 13:10'), findsOneWidget);
    });

    testWidgets('builder das listas: sem promessa entrega null (o cartão mostra o tempo de antes)', (t) async {
      InterruptoresApp.instance.definirParaTeste({InterruptoresApp.temposJustos: false});
      PromessaEntrega? visto = const PromessaEntrega(1, 2);
      await t.pumpWidget(app(PromessaEntregaDaLoja(
        restaurantId: 'loja-1',
        cliente: const LatLng(40.558, -7.27),
        builder: (context, p) {
          visto = p;
          return const SizedBox.shrink();
        },
      )));
      await t.pumpAndSettle();
      expect(visto, isNull);
    });
  });

  group('painel admin', () {
    test('está no menu do painel', () {
      final item = adminMenuAllItems().where((i) => i.id == 'operacao_tempos_justos').toList();
      expect(item, hasLength(1));
      expect(item.first.title, 'Tempos justos e garantia');
      expect(item.first.builder(), isA<AdminTemposJustosScreen>());
    });

    test('diz por que a garantia está desligada, com os números', () {
      expect(temposJustosMotivoGarantia({'motivo': null}), isNull);
      expect(temposJustosMotivoGarantia({'motivo': 'faltam_dias_de_dados', 'dias_dados': 3, 'min_dias': 7}),
          contains('3 de 7 dias'));
      expect(
          temposJustosMotivoGarantia(
              {'motivo': 'abaixo_da_percentagem', 'pct_a_horas': 83.3, 'min_pct': 85}),
          contains('83,3% dos pedidos'));
      expect(temposJustosMotivoGarantia({'motivo': 'interruptor_desligado'}), contains('interruptor'));
    });

    test('custo do mês em tokens e euros, com o teto', () {
      expect(temposJustosCustoDoMes({'mes_tokens': 800, 'teto_tokens': 12000, 'teto_atingido': false}),
          '800 tokens (4,00 €) de um teto de 12000 tokens (60,00 €).');
      expect(temposJustosCustoDoMes({'mes_tokens': 400, 'teto_tokens': 500, 'teto_atingido': true}),
          contains('TETO ATINGIDO'));
    });

    test('estado de cada pedido atrasado em português', () {
      expect(temposJustosEstadoPedido('pago'), 'Pago');
      expect(temposJustosEstadoPedido('teto_mensal'), 'Não pago: teto do mês atingido');
      expect(temposJustosEstadoPedido('limite_diario'), 'Não pago: o cliente já recebeu hoje');
    });

    testWidgets('o ecrã mostra o estado, o custo do mês, os tempos e os pedidos', (t) async {
      t.view.physicalSize = const Size(1200, 5000);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(
        home: AdminTemposJustosScreen(
          carregar: () async => {
            'estado': {
              'interruptor': true, 'tempos_justos': true, 'ativa': false, 'motivo': 'abaixo_da_percentagem',
              'dias_dados': 7, 'min_dias': 7, 'pedidos_7d': 12, 'a_horas_7d': 10, 'min_pedidos_7d': 10,
              'pct_a_horas': 83.3, 'min_pct': 85, 'tokens_por_pedido': 200, 'mes_tokens': 800,
              'teto_tokens': 12000, 'teto_atingido': false,
            },
            'ultima_corrida': {'pedidos': 20, 'lojas': 2, 'linhas': 8},
            'lojas': [
              {
                'restaurant_id': 'loja-dados', 'nome': 'Tasca com Dados', 'dia_semana': 6, 'faixa': 'jantar', 'n': 10,
                'aceit_med': 2.0, 'aceit_p80': 2.0, 'prep_med': 18.0, 'prep_p80': 18.0,
                'recolha_med': 10.0, 'recolha_p80': 10.0, 'total_med': 39.0, 'total_p80': 44.4,
              },
            ],
            'promessas_agora': [
              {
                'restaurant_id': 'loja-dados', 'nome': 'Tasca com Dados', 'cadeia': false,
                'promessa': {'de_min': 40, 'ate_min': 50, 'fonte': 'dia_faixa'},
              },
            ],
            'referencias': [
              {'id': 1, 'tipo_loja': 'restaurant', 'de_min': 30, 'ate_min': 40, 'fonte': 'semente', 'conferido': false},
            ],
            'compensados': [
              {'order_id': 'G-16min', 'estado': 'pago', 'tokens': 200, 'atraso_min': 16.0, 'quando': '05/12 13:30', 'loja': 'Tasca com Dados'},
            ],
            'erros_7d': 0,
          },
        ),
      ));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('tj_interruptor_tempos')), findsOneWidget);
      expect(find.byKey(const Key('tj_interruptor_garantia')), findsOneWidget);
      expect(find.textContaining('Desligada sozinha: só 83,3% dos pedidos'), findsOneWidget);
      expect(find.textContaining('800 tokens (4,00 €) de um teto de 12000 tokens (60,00 €)'), findsOneWidget);
      expect(find.textContaining('10 de 12 (83,3%)'), findsOneWidget);
      expect(find.textContaining('Promete agora: 40–50 min'), findsWidgets);
      expect(find.textContaining('Tipo: Restaurantes'), findsOneWidget);
      expect(find.textContaining('A CONFERIR'), findsOneWidget);
      expect(find.textContaining('05/12 13:30 · Tasca com Dados · Pago'), findsOneWidget);
      expect(find.textContaining('200 tokens (1,00 €)'), findsWidgets);
    });
  });
}
