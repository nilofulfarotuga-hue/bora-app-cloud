// Missão ganhos-simples-2026-12-04 — o ecrã de Ganhos simples (estilo Uber
// Driver), a prioridade com tokens no despacho e a conversão de tokens.
//
// Os números vêm da semana real 30/11–06/12 da conta de trabalho do Danilo
// (meus_ganhos_semana, conferida ao cêntimo com SELECT a orders a 04/12).

import 'dart:io';

import 'package:bora_app/screens/ganhos_screen.dart';
import 'package:bora_app/widgets/ganhos_semana_resumo.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

String _ler(String p) => File(p).readAsStringSync();

Map<String, dynamic> _semana3011() => {
      'ok': true,
      'semana_inicio': '2026-11-30',
      'semana_fim': '2026-12-06',
      'semana_txt': '30/11 – 06/12',
      'e_semana_atual': true,
      'tem_semana_seguinte': false,
      'hoje': '2026-12-04',
      'hoje_cents': 501,
      'total_cents': 4953,
      'trabalhos': 11,
      'tokens': 470,
      'online_min': null,
      'dias': [
        {'dia': '2026-11-30', 'rotulo': 'seg', 'total_cents': 1436, 'trabalhos': 3},
        {'dia': '2026-12-01', 'rotulo': 'ter', 'total_cents': 0, 'trabalhos': 0},
        {'dia': '2026-12-02', 'rotulo': 'qua', 'total_cents': 0, 'trabalhos': 0},
        {'dia': '2026-12-03', 'rotulo': 'qui', 'total_cents': 3016, 'trabalhos': 7},
        {'dia': '2026-12-04', 'rotulo': 'sex', 'total_cents': 501, 'trabalhos': 1},
        {'dia': '2026-12-05', 'rotulo': 'sáb', 'total_cents': 0, 'trabalhos': 0},
        {'dia': '2026-12-06', 'rotulo': 'dom', 'total_cents': 0, 'trabalhos': 0},
      ],
      'por_papel': [
        {'papel': 'entregas', 'titulo': 'Entregas', 'total_cents': 4953, 'trabalhos': 11},
        {'papel': 'limpeza', 'titulo': 'Limpeza', 'total_cents': 0, 'trabalhos': 0},
        {'papel': 'lavagem', 'titulo': 'Lavagem de carros', 'total_cents': 0, 'trabalhos': 0},
        {'papel': 'casa', 'titulo': 'Casa e manutenção', 'total_cents': 0, 'trabalhos': 0},
      ],
      'lista': [
        for (var i = 0; i < 11; i++)
          {
            'papel': 'entregas',
            'quando_txt': i == 0 ? '04/12 14:17' : '03/12 1$i:00',
            'dia': i == 0 ? '2026-12-04' : '2026-12-03',
            'descricao': i == 0 ? 'Entrega · Burger King' : 'Entrega · Loja $i',
            'ganhou_cents': i == 0 ? 501 : 400,
            'tokens': 40,
            'recebeu_em_mao_cents': i == 1 ? 1250 : 0,
          },
      ],
      'bora_mbway': '931992662',
      'bora_iban': 'PT50 0000 0000 0000 0000 0000 0',
    };

Map<String, dynamic> _extrato({String direcao = 'bora_pays_driver', num net = 44.25}) => {
      'ok': true,
      'semana_em_curso': {
        'direction': direcao,
        'net_balance': net,
        'parcelas': [
          {'qty': 11, 'label': 'Entregas', 'value_cents': 4953},
          {'label': 'Compras que adiantou do bolso', 'value_cents': 7593},
          {'label': 'Tokens convertidos', 'value_cents': 829},
          {'label': 'Dinheiro que recebeu em mão (devolve à Bora)', 'value_cents': -8950},
        ],
      },
      'acertos': const [],
    };

Widget _app(Widget filho) => MaterialApp(
      home: Scaffold(body: SingleChildScrollView(child: filho)),
    );

void main() {
  group('Resumo da semana (o topo do ecrã Ganhos)', () {
    testWidgets('semana, total, tokens, dia de hoje e os dois números',
        (tester) async {
      tester.view.physicalSize = const Size(1170, 2532);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_app(GanhosSemanaResumo(
          dadosDeTeste: _semana3011(), extratoDeTeste: _extrato())));

      expect(find.text('30/11 – 06/12'), findsOneWidget);
      expect(
          tester.widget<Text>(find.byKey(const ValueKey('ganhos_total_semana'))).data,
          '49,53 €');
      expect(find.text('+470 tokens'), findsOneWidget);
      // abre no dia de hoje (sexta 04/12): 5,01 € de 1 trabalho
      expect(find.text('Sexta, 04/12 · 5,01 € · 1 trabalho'), findsOneWidget);
      // linha do melhor dia: 30,16 €
      expect(find.text('30,16 €'), findsOneWidget);
      expect(find.text('Trabalhos'), findsOneWidget);
      expect(find.text('Tokens ganhos'), findsOneWidget);
      // sem registo fiável de tempo online, não aparece "Online"
      expect(find.text('Online'), findsNothing);
    });

    testWidgets('tocar numa barra mostra o total e os trabalhos desse dia',
        (tester) async {
      await tester.pumpWidget(_app(GanhosSemanaResumo(
          dadosDeTeste: _semana3011(), extratoDeTeste: _extrato())));
      await tester.tap(find.byKey(const ValueKey('ganhos_barra_3')));
      await tester.pump();
      expect(find.text('Quinta, 03/12 · 30,16 € · 7 trabalhos'), findsOneWidget);
    });

    testWidgets('tipos de trabalho lidos das inscrições, com a Casa',
        (tester) async {
      await tester.pumpWidget(_app(GanhosSemanaResumo(
          dadosDeTeste: _semana3011(), extratoDeTeste: _extrato())));
      expect(find.text('Entregas'), findsOneWidget);
      expect(find.text('Limpeza'), findsOneWidget);
      expect(find.text('Lavagem de carros'), findsOneWidget);
      expect(find.text('Casa e manutenção'), findsOneWidget);
    });

    testWidgets('acerto numa frase; parcelas só ao abrir', (tester) async {
      await tester.pumpWidget(_app(GanhosSemanaResumo(
          dadosDeTeste: _semana3011(), extratoDeTeste: _extrato())));
      expect(find.text('A Bora paga-te 44,25 € na segunda-feira'), findsOneWidget);
      expect(find.text('Compras que adiantou do bolso'), findsNothing);
      await tester.ensureVisible(find.text('Ver como chegámos a este valor'));
      await tester.tap(find.text('Ver como chegámos a este valor'));
      await tester.pump();
      expect(find.text('Compras que adiantou do bolso'), findsOneWidget);
      expect(find.text('Tokens convertidos'), findsOneWidget);
      expect(find.text('−89,50 €'), findsOneWidget);
    });

    testWidgets('quando a pessoa deve: frase com o IBAN da Bora',
        (tester) async {
      await tester.pumpWidget(_app(GanhosSemanaResumo(
          dadosDeTeste: _semana3011(),
          extratoDeTeste: _extrato(direcao: 'driver_pays_bora', net: -12.0))));
      expect(find.text('Deves 12,00 € à Bora — IBAN PT50 0000 0000 0000 0000 0000 0'),
          findsOneWidget);
    });

    testWidgets('trabalhos: 5 primeiro, "Ver mais" abre de 10 em 10',
        (tester) async {
      await tester.pumpWidget(_app(GanhosSemanaResumo(
          dadosDeTeste: _semana3011(), extratoDeTeste: _extrato())));
      expect(find.text('04/12 14:17 · Burger King · 5,01 € · +40 tokens'),
          findsOneWidget);
      expect(find.text('Recebeste em mão: 12,50 €'), findsOneWidget);
      expect(find.text('Ver mais (6)'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const ValueKey('ganhos_ver_mais')));
      await tester.tap(find.byKey(const ValueKey('ganhos_ver_mais')));
      await tester.pump();
      expect(find.byKey(const ValueKey('ganhos_ver_mais')), findsNothing);
      expect(find.textContaining('Loja 10'), findsOneWidget);
    });

    testWidgets('painel admin: PT-BR e a mesma frase na 3.ª pessoa',
        (tester) async {
      await tester.pumpWidget(_app(GanhosSemanaResumo(
          admin: true,
          dadosDeTeste: _semana3011(),
          extratoDeTeste: _extrato())));
      expect(find.text('A Bora paga 44,25 € na segunda-feira'), findsOneWidget);
      expect(find.text('Ver como chegamos a este valor'), findsOneWidget);
    });
  });

  group('Bloco T — erros da conversão em português', () {
    test('o código do servidor nunca chega ao estafeta', () {
      expect(
          erroConversaoEmPortugues(
              'PostgrestException(message: token_withdrawal_weekly_cap_exceeded: already=1657 new=1 cap=829 balance=1658)'),
          'Já converteste o máximo desta semana. Volta na segunda-feira.');
      expect(
          erroConversaoEmPortugues('token_withdrawal_weekly_eur_cap_exceeded: x'),
          'Já converteste o máximo de 10 € desta semana. Volta na segunda-feira.');
      expect(erroConversaoEmPortugues('INSUFFICIENT_TOKENS: balance=1'),
          'Não tens tokens suficientes.');
      expect(erroConversaoEmPortugues('qualquer outra coisa'),
          'Não foi possível converter os tokens. Tenta de novo.');
    });

    test('depois de converter o ecrã volta a ler saldo e acerto', () {
      final s = _ler('lib/screens/ganhos_screen.dart');
      final i = s.indexOf("'driver_convert_tokens'");
      final depois = s.substring(i, i + 1400);
      expect(depois, contains('_carregarTokens(uid)'));
      expect(depois, contains('recarregar()'));
      expect(s, contains('Entram no acerto de segunda-feira.'));
    });
  });

  group('Ecrã simples', () {
    test('o "?" já não flutua por cima dos valores', () {
      final s = _ler('lib/screens/ganhos_screen.dart');
      expect(s, isNot(contains('floatingActionButton')));
      expect(s, contains('BoraSupportFab.abrir(context)'));
    });

    test('o resto vive fechado em "Histórico e detalhes"', () {
      final s = _ler('lib/screens/ganhos_screen.dart');
      expect(s, contains("'Histórico e detalhes'"));
      expect(s, contains("so: {'acertos'}"));
      expect(s, contains("so: {'taloes'}"));
      expect(s, contains("'Gorjetas (30 dias)'"));
      expect(s, contains("'Contas com a Bora'"));
    });

    test('o cartão "Ganhos de hoje" lê a mesma função do gráfico', () {
      final s = _ler('lib/widgets/ganho_de_hoje_card.dart');
      expect(s, contains("rpc('meus_ganhos_semana')"));
      expect(_ler('lib/screens/handyman/handyman_home_screen.dart'),
          contains('GanhoDeHojeCard('));
    });
  });

  group('Bloco P — prioridade com tokens no despacho', () {
    test('mesma loja acima de tudo, depois prioridade, depois distância', () {
      final s = _ler(
          'supabase/migrations/20261204173123_dispatch_prioridade_com_tokens.sql');
      expect(s,
          contains('ORDER BY x.leva_mesma_loja DESC, x.d_prio DESC, x.km ASC NULLS LAST'));
      expect(s, contains('d.priority_until > now()'));
    });
  });
}
