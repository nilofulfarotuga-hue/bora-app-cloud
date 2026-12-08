// 07/12/2026 — missão fecho-tudo-2026-12-07, bloco A: CARA NOVA DO CLIENTE.
//
// As peças da cara nova, uma a uma (os 4 ecrãs inteiros estão em
// test/golden/cara_nova_cliente_fotos_test.dart):
//  · os conjuntos de cores (verde-escuro 0F5132, creme FBF7F1) cumprem o
//    contraste AA que o desenho promete;
//  · os títulos em Space Grotesk só na cara nova; o v2 fica em Inter;
//  · o interruptor nasce DESLIGADO (app, migração e painel em PT-BR);
//  · o embrulho só pendura a cara nova com o interruptor ligado E o v2;
//  · a faixa da garantia e o "Pedir em grupo" só com os seus interruptores.
import 'dart:io';

import 'package:bora_app/config/bora_tema.dart';
import 'package:bora_app/screens/admin/admin_platform_settings_screen.dart';
import 'package:bora_app/services/interruptores_app.dart';
import 'package:bora_app/services/promessa_entrega_service.dart';
import 'package:bora_app/utils/promessa_entrega.dart';
import 'package:bora_app/widgets/cara_nova/cara_nova.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

Widget _app(BoraTema tema, Widget filho) => MaterialApp(
      theme: temaDados(tema),
      home: Scaffold(body: SingleChildScrollView(child: filho)),
    );

Future<GarantiaPontualidade> _garantiaLigada() async =>
    const GarantiaPontualidade(ligada: true, tokens: 200, atrasoMin: 15);

Future<GarantiaPontualidade> _garantiaDesligada() async =>
    GarantiaPontualidade.desligada;

void main() {
  tearDown(() {
    InterruptoresApp.instance.esquecer();
    PromessaEntregaService.instance.esquecer();
  });

  group('cores e letra da cara nova', () {
    for (final t in [BoraTema.caraNovaClaro, BoraTema.caraNovaEscuro]) {
      test('${t.nome}: todos os pares de texto cumprem AA', () {
        final falham = [
          for (final p in t.paresDeTexto)
            if (!p.cumpre) p.toString(),
        ];
        expect(falham, isEmpty);
      });
      test('${t.nome}: é cara nova, é v2 e titula em Space Grotesk', () {
        expect(t.ehCaraNova, isTrue);
        expect(t.ehV2, isTrue);
        final dados = temaDados(t);
        expect(dados.textTheme.headlineMedium?.fontFamily, 'SpaceGrotesk');
        expect(dados.appBarTheme.titleTextStyle?.fontFamily, 'SpaceGrotesk');
        expect(dados.textTheme.bodyMedium?.fontFamily, isNot('SpaceGrotesk'));
      });
    }

    test('o claro é verde-escuro sobre creme, com cantos iguais', () {
      final t = BoraTema.caraNovaClaro;
      expect(t.fundo, const Color(0xFFFBF7F1));
      expect(t.marca, const Color(0xFF0F5132));
      expect(t.acao, const Color(0xFF0F5132));
      expect(t.barraTopo, const Color(0xFF0F5132));
      expect(BoraTema.caraNovaEscuro.barraTopo, const Color(0xFF0F5132));
      for (final c in [BoraTema.caraNovaClaro, BoraTema.caraNovaEscuro]) {
        expect([c.raioMd, c.raioLg, c.raioXxl], [14, 20, 28]);
      }
    });

    test('o v2 de hoje fica igual: Inter nos títulos, não é cara nova', () {
      for (final t in [BoraTema.v2Claro, BoraTema.v2Escuro]) {
        expect(t.ehCaraNova, isFalse);
        expect(t.letraTitulos, 'Inter');
        expect(temaDados(t).textTheme.headlineMedium?.fontFamily, 'Inter');
      }
    });
  });

  group('interruptor feature_cara_nova_cliente', () {
    test('chave certa e nasce desligado na app', () {
      expect(InterruptoresApp.caraNovaCliente, 'feature_cara_nova_cliente');
      InterruptoresApp.instance.esquecer();
      expect(
          InterruptoresApp.instance
              .ligadoAgora(InterruptoresApp.caraNovaCliente),
          isFalse);
    });

    test('a migração cria-o desligado e não mexe em dinheiro', () {
      final sql = File('supabase/migrations/'
              '20261207213012_fecho_tudo_a_feature_cara_nova_cliente.sql')
          .readAsStringSync();
      expect(sql, contains("'feature_cara_nova_cliente'"));
      expect(sql, contains("'false'::jsonb"));
      expect(sql.toLowerCase(), contains('on conflict (key) do nothing'));
      expect(sql.toLowerCase(), isNot(contains('update ')));
    });

    test('está no painel admin com rótulo em PT-BR', () {
      expect(kInterruptoresApp, contains('feature_cara_nova_cliente'));
      final rotulo = kRotulosVisualV2['feature_cara_nova_cliente'];
      expect(rotulo, isNotNull);
      expect(rotulo, contains('telas'));
    });
  });

  group('CaraNovaCliente (o embrulho dos 4 ecrãs)', () {
    Future<BoraTema> temaDentro(WidgetTester tester, BoraTema base,
        {required bool ligar}) async {
      late BoraTema lido;
      await tester.pumpWidget(MaterialApp(
        theme: temaDados(base),
        home: CaraNovaCliente(
          ligar: ligar,
          builder: (context) {
            lido = context.tema;
            return const SizedBox();
          },
        ),
      ));
      return lido;
    }

    testWidgets('ligado + v2 claro → cara nova clara', (tester) async {
      expect(await temaDentro(tester, BoraTema.v2Claro, ligar: true),
          same(BoraTema.caraNovaClaro));
    });
    testWidgets('ligado + v2 escuro → cara nova escura', (tester) async {
      expect(await temaDentro(tester, BoraTema.v2Escuro, ligar: true),
          same(BoraTema.caraNovaEscuro));
    });
    testWidgets('desligado → fica o v2', (tester) async {
      expect(await temaDentro(tester, BoraTema.v2Claro, ligar: false),
          same(BoraTema.v2Claro));
    });
    testWidgets('ligado mas sem v2 (v1) → fica o v1', (tester) async {
      expect(await temaDentro(tester, BoraTema.v1, ligar: true),
          same(BoraTema.v1));
    });
    testWidgets('sem parâmetro lê o interruptor da app', (tester) async {
      InterruptoresApp.instance
          .definirParaTeste({InterruptoresApp.caraNovaCliente: true});
      late BoraTema lido;
      await tester.pumpWidget(MaterialApp(
        theme: temaDados(BoraTema.v2Claro),
        home: CaraNovaCliente(builder: (context) {
          lido = context.tema;
          return const SizedBox();
        }),
      ));
      await tester.pump();
      expect(lido, same(BoraTema.caraNovaClaro));
    });
  });

  group('peças com interruptor próprio', () {
    test('a garantia de 200 tokens é "1 €"', () {
      expect(eurosDaGarantia(200), '1 €');
      expect(eurosDaGarantia(400), '2 €');
      expect(eurosDaGarantia(300), eurosDosTokens(300));
    });

    testWidgets('faixa da garantia aparece com a garantia ligada',
        (tester) async {
      await tester.pumpWidget(_app(BoraTema.caraNovaClaro,
          const FaixaGarantiaPontualidade(ler: _garantiaLigada)));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('faixa_garantia_pontualidade')),
          findsOneWidget);
      expect(find.text('Chega a horas ou ganhas 1 €.'), findsOneWidget);
    });

    testWidgets('faixa da garantia some com a garantia desligada',
        (tester) async {
      await tester.pumpWidget(_app(BoraTema.caraNovaClaro,
          const FaixaGarantiaPontualidade(ler: _garantiaDesligada)));
      await tester.pumpAndSettle();
      expect(
          find.byKey(const Key('faixa_garantia_pontualidade')), findsNothing);
    });

    test('a garantia lida da app exige tempos justos E garantia', () async {
      InterruptoresApp.instance.definirParaTeste({
        InterruptoresApp.temposJustos: true,
        InterruptoresApp.garantiaPontualidade: false,
      });
      expect((await GarantiaPontualidade.ler()).ligada, isFalse);
      InterruptoresApp.instance.definirParaTeste({
        InterruptoresApp.temposJustos: true,
        InterruptoresApp.garantiaPontualidade: true,
        InterruptoresApp.garantiaTokens: 200,
        InterruptoresApp.garantiaAtrasoMin: 15,
      });
      final g = await GarantiaPontualidade.ler();
      expect([g.ligada, g.tokens, g.atrasoMin], [true, 200, 15]);
    });

    testWidgets('"Pedir em grupo" só com o interruptor e abre o ecrã do grupo',
        (tester) async {
      Widget? aberto;
      await tester.pumpWidget(_app(
          BoraTema.caraNovaClaro,
          BotaoPedirEmGrupoLoja(
            restaurantId: 'tasca-da-se',
            lojaNome: 'Tasca da Sé',
            ligar: true,
            abrir: (ecra) => aberto = ecra,
          )));
      await tester.tap(find.byKey(const Key('cara_nova_pedir_em_grupo')));
      expect(aberto, isNotNull);

      await tester.pumpWidget(const SizedBox()); // estado novo
      await tester.pumpWidget(_app(
          BoraTema.caraNovaClaro,
          const BotaoPedirEmGrupoLoja(
            restaurantId: 'tasca-da-se',
            lojaNome: 'Tasca da Sé',
            ligar: false,
          )));
      expect(find.byKey(const Key('cara_nova_pedir_em_grupo')), findsNothing);
    });

    testWidgets('carrinho: hora prometida e frase da garantia só ligada',
        (tester) async {
      InterruptoresApp.instance
          .definirParaTeste({InterruptoresApp.temposJustos: true});
      PromessaEntregaService.instance.leitorDeLojas = (lat, lng) async => [
            {
              'restaurant_id': 'tasca-da-se',
              'de_min': 35,
              'ate_min': 45,
              'fonte': 'teste'
            },
          ];
      Widget carrinho(LerGarantia ler) => _app(
          BoraTema.caraNovaClaro,
          ChegadaPrometidaCarrinho(
            restaurantId: 'tasca-da-se',
            cliente: const LatLng(40.54, -7.27),
            agora: DateTime(2026, 12, 7, 12),
            lerGarantia: ler,
          ));

      await tester.pumpWidget(carrinho(_garantiaLigada));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('cara_nova_chegada_carrinho')),
          findsOneWidget);
      expect(
          find.text(textoPromessaDoPedido(
              DateTime(2026, 12, 7, 12, 35), DateTime(2026, 12, 7, 12, 45))),
          findsOneWidget);
      expect(find.byKey(const Key('cara_nova_garantia_carrinho')),
          findsOneWidget);

      await tester.pumpWidget(const SizedBox()); // estado novo
      await tester.pumpWidget(carrinho(_garantiaDesligada));
      await tester.pumpAndSettle();
      expect(
          find.byKey(const Key('cara_nova_garantia_carrinho')), findsNothing);
    });

    testWidgets('carrinho sem promessa não ocupa espaço', (tester) async {
      InterruptoresApp.instance
          .definirParaTeste({InterruptoresApp.temposJustos: true});
      PromessaEntregaService.instance.leitorDeLojas = (lat, lng) async => [];
      await tester.pumpWidget(_app(
          BoraTema.caraNovaClaro,
          const ChegadaPrometidaCarrinho(
            restaurantId: 'tasca-da-se',
            cliente: LatLng(40.54, -7.27),
            lerGarantia: _garantiaLigada,
          )));
      await tester.pumpAndSettle();
      expect(
          find.byKey(const Key('cara_nova_chegada_carrinho')), findsNothing);
    });
  });
}
