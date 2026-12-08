import 'package:bora_app/screens/client/checkin_premios_screen.dart';
import 'package:bora_app/services/checkin_premios_service.dart';
import 'package:bora_app/utils/checkin_regras.dart';
import 'package:bora_app/widgets/checkin/checkin_barra_proximo.dart';
import 'package:bora_app/widgets/checkin/checkin_festa_premio.dart';
import 'package:bora_app/widgets/checkin/checkin_mes_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Check-in por níveis de pedidos (Danilo, 08/12/2026, missão checkin-niveis):
/// prémio pequeno (< 6,50 €) pede 1 pedido, médio (6,50 € a < 10 €) 2, grande
/// (>= 10 €, limpeza e lavagem) 3; contam pedidos entregues e pagos nos últimos
/// 30 dias com pelo menos 10 € em produtos. A CONTA é do servidor
/// (`client_checkin_premios`); estes testes provam que a app mostra o que ele diz.

Map<String, dynamic> _marco(String chave, int dia, String tipo, String titulo,
        {int? valor, int? precisos, int? faltam, bool atingido = false}) =>
    {
      'chave': chave, 'dia': dia, 'tipo': tipo, 'titulo': titulo, 'descricao': '',
      'atingido': atingido, 'faltam': atingido ? 0 : dia - 12,
      if (valor != null) 'valor_cents': valor,
      if (precisos != null) 'pedidos_precisos': precisos,
      if (faltam != null) 'pedidos_faltam': faltam,
    };

Map<String, dynamic> _vale(String id, String estado,
        {int valor = 630, int? precisos, int? faltam, String chave = 'salgados', String tipo = 'produto'}) =>
    {
      'id': id, 'marco': 14, 'chave': chave, 'tipo': tipo, 'estado': estado,
      'titulo': '2 salgados da Keli', 'valor_cents': valor,
      'loja_id': 'sabores-brasil-guarda', 'loja_nome': 'Sabores do Brasil',
      'valido_ate': '2027-01-07T10:00:00Z',
      'esperar_ate': estado == 'a_espera_pedido' ? '2027-01-07T10:00:00Z' : null,
      if (precisos != null) 'pedidos_precisos': precisos,
      if (faltam != null) 'pedidos_faltam': faltam,
    };

/// O JSON novo de `client_checkin_premios()` (servidor de 08/12/2026).
Map<String, dynamic> _json({int validos = 1, List<Map<String, dynamic>>? vales}) => {
      'ok': true,
      'marcos_ativos': true,
      'ciclo_dias': 30,
      'dias_seguidos': 12,
      'dia_marco': 12,
      'hoje_feito': true,
      'texto': 'Faz o check-in todos os dias.',
      'marcos': [
        {'chave': 'semana', 'dia': 7, 'tipo': 'tokens', 'titulo': 'os tokens do Dia 7', 'descricao': '',
         'atingido': true, 'faltam': 0, 'tokens': 40, 'pedidos_precisos': 0, 'pedidos_faltam': 0},
        _marco('leonidas_barra', 8, 'produto', 'uma barra de chocolate Leonidas',
            valor: 280, precisos: 1, faltam: 0, atingido: true),
        _marco('acai', 19, 'produto', 'um açaí do Goola', valor: 922, precisos: 2, faltam: 2 - validos < 0 ? 0 : 2 - validos),
        _marco('boom_mes', 28, 'produto', 'o hambúrguer do mês da Boom', valor: 1610, precisos: 3, faltam: 3 - validos),
        _marco('mes', 30, 'servico', '2 horas de limpeza ou uma lavagem exterior do carro', precisos: 3, faltam: 3 - validos),
      ],
      'proximo': {'chave': 'acai', 'dia': 19, 'titulo': 'um açaí do Goola', 'faltam': 7},
      'tokens_por_dia': [5, 5, 10, 10, 15, 15, 40],
      'pedidos': {
        'validos': validos,
        'dias': 30,
        'minimo_produtos_cents': 1000,
        'niveis': [
          {'nivel': 'pequeno', 'ate_cents': 650, 'pedidos': 1},
          {'nivel': 'medio', 'desde_cents': 650, 'ate_cents': 1000, 'pedidos': 2},
          {'nivel': 'grande', 'desde_cents': 1000, 'pedidos': 3},
        ],
      },
      'regras_url': 'https://boraguarda.com/regras-checkin',
      'vales': vales ?? const [],
      'novos': const [],
    };

void main() {
  group('modelo: lê o que o servidor manda', () {
    test('pedidos, níveis, regras_url e pedidos por prémio', () {
      final e = CheckinPremiosEstado.fromJson(_json(validos: 1, vales: [
        _vale('v1', 'a_espera_pedido', valor: 1610, precisos: 3, faltam: 2),
      ]));
      expect(e.pedidos, isNotNull);
      expect(e.pedidos!.validos, 1);
      expect(e.pedidos!.dias, 30);
      expect(e.pedidos!.minimoProdutosCents, 1000);
      expect(e.pedidos!.niveis.map((n) => '${n.nivel}:${n.pedidos}'), ['pequeno:1', 'medio:2', 'grande:3']);
      expect(e.linkRegras, 'https://boraguarda.com/regras-checkin');
      final acai = e.marcos.firstWhere((m) => m.chave == 'acai');
      expect(acai.pedidosPrecisos, 2);
      expect(acai.pedidosFaltam, 1);
      expect(e.pedidosFaltamPara('boom_mes'), 2);
      expect(e.pedidosFaltamPara('nao_existe'), isNull);
      expect(e.vales.single.pedidosPrecisos, 3);
      expect(e.vales.single.pedidosFaltam, 2);
    });

    test('servidor antigo: sem pedidos nem link do servidor (cai no do site)', () {
      final e = CheckinPremiosEstado.fromJson(const {'ok': true});
      expect(e.pedidos, isNull);
      expect(e.regrasUrl, isNull);
      expect(e.linkRegras, kRegrasCheckinUrl);
      expect(kRegrasCheckinUrl, 'https://boraguarda.com/regras-checkin');
    });

    test('juntar (Levantar/Continuar) não perde os pedidos', () {
      final e = CheckinPremiosEstado.fromJson(_json());
      final j = e.juntar(CheckinPremiosEstado.fromJson(const {'ok': true, 'ciclo_dias': 30}));
      expect(j.pedidos?.validos, 1);
      expect(j.linkRegras, 'https://boraguarda.com/regras-checkin');
    });
  });

  group('textos', () {
    test('euros curtos: redondo sem cêntimos', () {
      expect(eurosCurto(1000), '10 €');
      expect(eurosCurto(650), '6,50 €');
    });

    test('precisas de N pedidos', () {
      expect(textoPedidosPrecisos(1), 'Precisas de 1 pedido');
      expect(textoPedidosPrecisos(3), 'Precisas de 3 pedidos');
      expect(textoPedidosPrecisos(0), '');
      expect(textoPedidosPrecisos(null), '');
    });

    test('faltam X pedidos (de pelo menos 10 € em produtos) para libertar', () {
      expect(textoPedidosFaltam(1), 'Falta 1 pedido (de pelo menos 10 € em produtos) para libertar o prémio');
      expect(textoPedidosFaltam(2), 'Faltam 2 pedidos (de pelo menos 10 € em produtos) para libertar o prémio');
      expect(textoPedidosFaltam(2, minimoCents: 1250),
          'Faltam 2 pedidos (de pelo menos 12,50 € em produtos) para libertar o prémio');
      expect(textoPedidosFaltam(0), '');
    });

    test('estado do vale à espera: usa o número do servidor', () {
      CheckinVale v(int? f) => CheckinVale.fromJson(_vale('x', 'a_espera_pedido', faltam: f, precisos: 3));
      expect(textoEstadoVale(v(2)), 'Faltam 2 pedidos para libertar o prémio');
      expect(textoEstadoVale(v(1)), 'Falta 1 pedido para libertar o prémio');
      expect(textoEstadoVale(v(0)), 'Já tens os pedidos: o prémio fica livre em breve.');
      final antigo = CheckinVale.fromJson(_vale('y', 'a_espera_pedido'));
      expect(textoEstadoVale(antigo), 'Falta 1 pedido para desbloquear o prémio', reason: 'servidor antigo');
    });
  });

  group('ecrãs', () {
    testWidgets('Os meus prémios: pedidos válidos, níveis, faltam X, "Fazer um pedido" e "Ver regras"', (t) async {
      final abertos = <String>[];
      var pedidos = 0;
      await t.pumpWidget(MaterialApp(
        home: CheckinPremiosScreen(
          carregar: () async => CheckinPremiosEstado.fromJson(_json(validos: 1, vales: [
            _vale('v1', 'a_espera_pedido', valor: 1610, precisos: 3, faltam: 2, chave: 'boom_mes'),
            _vale('v2', 'por_usar', precisos: 1),
          ])),
          fazerPedido: (_) => pedidos++,
          abrirRegras: (u) async {
            abertos.add(u);
            return true;
          },
        ),
      ));
      await t.pumpAndSettle();
      expect(find.text('Tens 1 pedido que conta para os prémios.'), findsOneWidget);
      expect(find.text('Prémios pequenos (menos de 6,50 €): 1 pedido'), findsOneWidget);
      expect(find.text('Prémios médios (de 6,50 € a menos de 10 €): 2 pedidos'), findsOneWidget);
      expect(find.text('Prémios grandes (10 € ou mais, limpeza e lavagem): 3 pedidos'), findsOneWidget);
      expect(
        find.text('Faltam 2 pedidos (de pelo menos 10 € em produtos) para libertar o prémio. Tens até 07/01.'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('btn_fazer_pedido_v1')), findsOneWidget);
      expect(find.byKey(const Key('btn_fazer_pedido_v2')), findsNothing, reason: 'prémio por usar não pede pedidos');
      expect(find.byKey(const Key('btn_usar_v2')), findsOneWidget);

      await t.tap(find.byKey(const Key('btn_fazer_pedido_v1')));
      await t.pumpAndSettle();
      expect(pedidos, 1);

      await t.tap(find.byKey(const Key('btn_ver_regras_checkin')));
      await t.pumpAndSettle();
      expect(abertos, ['https://boraguarda.com/regras-checkin']);
    });

    testWidgets('calendário: cada prémio diz quantos pedidos pede e quantos faltam', (t) async {
      await t.pumpWidget(MaterialApp(
        home: Scaffold(body: CheckinMesSheet(estado: CheckinPremiosEstado.fromJson(_json(validos: 1)))),
      ));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('checkin_pedidos_resumo')), findsOneWidget);
      expect(find.text('Precisas de 1 pedido · já os tens'), findsOneWidget);
      expect(find.text('Precisas de 2 pedidos · falta 1'), findsOneWidget);
      expect(find.text('Precisas de 3 pedidos · faltam 2'), findsNWidgets(2));
      expect(find.byKey(const Key('checkin_marco_pedidos_7')), findsNothing, reason: 'os tokens do Dia 7 não pedem pedidos');
      expect(find.byKey(const Key('checkin_cal_pedidos_19')), findsOneWidget);
      expect(find.byKey(const Key('checkin_cal_pedidos_7')), findsNothing);
      expect(find.byKey(const Key('checkin_cal_legenda_pedidos')), findsOneWidget);
      expect(find.byKey(const Key('btn_ver_regras_checkin')), findsOneWidget);
    });

    testWidgets('barra do próximo prémio: "Precisas de N pedidos"', (t) async {
      final e = CheckinPremiosEstado.fromJson(_json(validos: 0));
      final acai = e.marcos.firstWhere((m) => m.chave == 'acai');
      await t.pumpWidget(MaterialApp(
        home: Scaffold(body: CheckinBarraProximo(marco: acai, faltam: 7, progresso: 0.3, precisaPedido: false)),
      ));
      expect(find.text('Vale 9,22 € · Precisas de 2 pedidos'), findsOneWidget);
    });

    testWidgets('festa do degrau: faltam X pedidos; com os pedidos feitos não avisa', (t) async {
      const g = CheckinDegrau(chave: 'boom_mes', dia: 28, titulo: 'o hambúrguer do mês da Boom', tipo: 'produto');
      await t.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: CheckinFestaPremio(guardado: g, onQueroEste: () {}, precisaPedido: false, pedidosFaltam: 3),
          ),
        ),
      ));
      expect(
        find.text('Faltam 3 pedidos (de pelo menos 10 € em produtos) para libertar o prémio. '
            'O prémio fica guardado e abre sozinho quando os tiveres.'),
        findsOneWidget,
      );
      await t.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: CheckinFestaPremio(guardado: g, onQueroEste: () {}, precisaPedido: true, pedidosFaltam: 0),
          ),
        ),
      ));
      expect(find.byKey(const Key('checkin_falta_pedido')), findsNothing,
          reason: 'o servidor novo diz 0 em falta: a regra antiga (precisa_pedido) não conta');
    });
  });
}
