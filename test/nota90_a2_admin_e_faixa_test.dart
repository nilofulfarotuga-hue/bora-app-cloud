// nota-90 · Adendo 2 (05/12/2026) — o funil do convite por link no painel
// admin (PT-BR) e a faixa "Convida um amigo" da home, com servidor falso.
import 'package:bora_app/models/convite.dart';
import 'package:bora_app/screens/admin/admin_convite_link_tab.dart';
import 'package:bora_app/services/convite_service.dart';
import 'package:bora_app/services/interruptores_app.dart';
import 'package:bora_app/widgets/home/convite_amigos_faixa.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> _funil() => {
      'dias': 30,
      'totais': {
        'cliques': 42,
        'contas_criadas': 7,
        'primeiros_pedidos': 3,
        'pagos': 2,
        'a_espera': 1,
        'nao_contam': 1,
        'tokens_pagos': 4000,
        'cents_pagos': 2000,
      },
      'mes': {'pagos': 2, 'cents_pagos': 2000},
      'valores': {
        'ok': true,
        'falta': <String>[],
        'premio_convida_tokens': 1000,
        'premio_amigo_tokens': 1000,
      },
      'por_pessoa': [
        {
          'user_id': 'u1',
          'codigo': 'BORA-ANA-1A2B',
          'nome': 'Ana',
          'cliques': 40,
          'contas_criadas': 6,
          'primeiros_pedidos': 3,
          'pagos': 2,
          'a_espera': 1,
          'nao_contam': 0,
          'tokens_pagos': 2000,
        },
      ],
      'atencao': [
        {
          'invite_id': 'i-espera',
          'estado': 'a_espera',
          'motivo': 'teto_mensal_pessoa',
          'codigo': 'BORA-ANA-1A2B',
          'quem_convidou': 'Ana',
          'convidado': 'Rui',
        },
        {
          'invite_id': 'i-nao',
          'estado': 'nao_conta',
          'motivo': 'telemovel_repetido',
          'codigo': 'BORA-ZE-9Z8Y',
          'quem_convidou': 'Zé',
          'convidado': 'Zé 2',
        },
      ],
    };

Map<String, dynamic> _definicoes() => {
      kChaveConviteLink: false,
      'referral_referrer_reward_cents': 500,
      'referral_invited_reward_cents': 500,
      'referral_min_first_order_cents': 1000,
      'referral_invite_expires_days': 30,
      'referral_max_pagos_mes_por_pessoa': 20,
      'referral_teto_global_mes_cents': 0,
      'referral_teto_tokens_por_premio': 1000,
      'referral_cliques_max_dia_por_codigo': 200,
    };

class _ApiRegras implements ConviteApi {
  _ApiRegras(this._regras);
  final ConviteRegras _regras;

  @override
  Future<ConviteRegras> regras() async => _regras;

  @override
  Future<ConviteEstado> meuEstado({String? aparelho}) =>
      throw UnimplementedError();

  @override
  Future<ResultadoConvite> aplicar(String codigo,
          {String? aparelho,
          OrigemConvite origem = OrigemConvite.codigo}) async =>
      ResultadoConvite.erro;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('painel admin · aba Link (funil)', () {
    late List<bool> interruptor;
    late List<(String, int, String)> gravados;
    late List<String> reavaliados;

    Future<void> abrir(WidgetTester tester) async {
      interruptor = [];
      gravados = [];
      reavaliados = [];
      tester.view.physicalSize = const Size(1400, 6000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: AdminConviteLinkTab(
            carregarFunil: () async => _funil(),
            carregarDefinicoes: () async => _definicoes(),
            gravarInterruptor: (v) async => interruptor.add(v),
            gravarValor: (c, v, m) async => gravados.add((c, v, m)),
            reavaliar: (id) async {
              reavaliados.add(id);
              return {'estado': 'a_espera', 'motivo': 'teto_mensal_pessoa'};
            },
          ),
        ),
      ));
      await tester.pumpAndSettle();
    }

    Finder linha(String rotulo, String valor) => find.ancestor(
        of: find.text(valor),
        matching:
            find.ancestor(of: find.text(rotulo), matching: find.byType(Row)));

    testWidgets('mostra o funil, os valores e os tetos', (tester) async {
      await abrir(tester);
      expect(linha('Cliques no link', '42'), findsWidgets);
      expect(linha('Contas criadas', '7'), findsWidgets);
      expect(linha('Primeiros pedidos entregues', '3'), findsWidgets);
      expect(linha('Convites pagos', '2'), findsWidgets);
      expect(find.text('4000 (≈20,00 €)'), findsOneWidget);
      // Por pessoa: cliques, contas criadas, primeiros pedidos, tokens pagos.
      expect(find.text('Ana · BORA-ANA-1A2B'), findsOneWidget);
      expect(
          find.textContaining(
              'Cliques 40 · Contas criadas 6 · Primeiros pedidos 3 · Pagos 2'),
          findsOneWidget);
      expect(find.text('2000 tokens'), findsOneWidget);
      // Valores e tetos, em euros quando são centavos.
      expect(find.text('Prêmio de quem convida'), findsOneWidget);
      expect(find.text('5,00 €'), findsNWidgets(2));
      expect(find.text('10,00 €'), findsOneWidget);
      expect(find.text('20'), findsOneWidget);
      // O que não foi pago aparece com o motivo, em português do Brasil.
      expect(
          find.textContaining(
              'Em espera: quem convidou já atingiu o teto de convites pagos do mês'),
          findsOneWidget);
      expect(
          find.textContaining(
              'Não conta: esse celular já foi usado em outra conta'),
          findsOneWidget);
    });

    testWidgets('liga o interruptor pela função do painel', (tester) async {
      await abrir(tester);
      await tester.tap(find.byKey(const ValueKey('convite-admin-interruptor')));
      await tester.pumpAndSettle();
      expect(interruptor, [true]);
      expect(find.text('Convite por link ligado.'), findsOneWidget);
    });

    testWidgets('editar um valor exige motivo e grava com ele',
        (tester) async {
      await abrir(tester);
      Future<void> editar(String valor, String motivo) async {
        await tester.tap(find.descendant(
            of: find.byKey(const ValueKey(
                'convite-admin-referral_max_pagos_mes_por_pessoa')),
            matching: find.byIcon(Icons.edit_outlined)));
        await tester.pumpAndSettle();
        await tester.enterText(
            find.byKey(const ValueKey('convite-valor')), valor);
        await tester.enterText(
            find.byKey(const ValueKey('convite-motivo')), motivo);
        await tester.tap(find.text('Gravar'));
        await tester.pumpAndSettle();
      }

      await editar('10', '');
      expect(gravados, isEmpty);
      expect(find.text('Sem motivo (mínimo 3 letras) não gravo o valor.'),
          findsOneWidget);

      await editar('-5', 'teste');
      expect(gravados, isEmpty);

      await editar('10', 'baixar o teto');
      expect(gravados,
          [('referral_max_pagos_mes_por_pessoa', 10, 'baixar o teto')]);
    });

    testWidgets('Reavaliar só existe nos que estão em espera', (tester) async {
      await abrir(tester);
      expect(find.byKey(const ValueKey('convite-reavaliar-i-nao')),
          findsNothing);
      await tester.tap(find.byKey(const ValueKey('convite-reavaliar-i-espera')));
      await tester.pumpAndSettle();
      expect(reavaliados, ['i-espera']);
      expect(find.textContaining('Continua em espera'), findsOneWidget);
    });

    testWidgets('função por instalar: diz o erro dentro do ecrã',
        (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: AdminConviteLinkTab(
            carregarFunil: () async => throw StateError('sem função'),
            carregarDefinicoes: () async => _definicoes(),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('convite-admin-erro')), findsOneWidget);
    });

    test('motivos em português do Brasil', () {
      expect(motivoConviteEmPtBr('mesmo_aparelho'),
          'o mesmo aparelho já foi usado em outra conta');
      expect(motivoConviteEmPtBr(null), 'sem motivo registrado');
      // Revisão de dinheiro (05/12/2026): conta de demonstração não conta, e o
      // "Reavaliar" de um pedido entretanto reembolsado explica-se em português.
      expect(motivoConviteEmPtBr('conta_demo'),
          'uma das duas contas é de demonstração ou de teste');
      expect(motivoConviteEmPtBr('pedido_reembolsado_ou_cancelado'),
          'o pedido foi reembolsado ou cancelado');
      expect(motivoConviteEmPtBr('outro'), 'outro');
    });
  });

  group('faixa da home', () {
    const regras = ConviteRegras(ativo: true, premioConvidaCents: 500);

    Future<void> abrir(WidgetTester tester,
        {required bool ligado, ConviteRegras r = regras}) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ConviteAmigosFaixa(
            entrada: ConviteEntrada(
                api: _ApiRegras(r), ligado: () async => ligado),
          ),
        ),
      ));
      await tester.pumpAndSettle();
    }

    testWidgets('ligado: mostra o prémio lido do servidor', (tester) async {
      await abrir(tester, ligado: true);
      expect(find.text('Convida um amigo e ganha 5,00 €'), findsOneWidget);
    });

    testWidgets('desligado no painel: não aparece', (tester) async {
      await abrir(tester, ligado: false);
      expect(find.byKey(const ValueKey('convite-faixa')), findsNothing);
    });

    testWidgets('servidor diz que não está ativo: não aparece',
        (tester) async {
      await abrir(tester, ligado: true, r: ConviteRegras.semResposta);
      expect(find.byKey(const ValueKey('convite-faixa')), findsNothing);
    });
  });

  test('o interruptor nasce DESLIGADO na app', () {
    InterruptoresApp.instance.esquecer();
    expect(InterruptoresApp.instance.ligadoAgora(InterruptoresApp.conviteLink),
        isFalse);
  });
}
