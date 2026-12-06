// nota-90-2026-12-05 · B10 — PAINEL ADMIN da página inicial viva (PT-BR).
//
// O admin: liga e desliga cada parte em separado, vê o tempo lido, vê o que a
// página mostra em cada horário (a mesma função pura do app) e cria, muda, liga
// e desliga eventos. Nenhum teste vai ao servidor: as quatro chamadas são
// trocadas por funções de brincar.
import 'dart:async';

import 'package:bora_app/screens/admin/admin_inicio_vivo_screen.dart';
import 'package:bora_app/screens/admin/admin_menu_registry.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

const _feriado = <String, dynamic>{
  'id': 'ev-1',
  'dia': '2026-12-08',
  'tipo': 'feriado_nacional',
  'titulo': 'Imaculada Conceição',
  'subtitulo': 'Hoje é feriado: pede sem saíres de casa.',
  'titulo_en': 'Immaculate Conception',
  'subtitulo_en': 'It\'s a public holiday: order without leaving home.',
  'tipo_destino': 'categoria',
  'destino': 'restaurantes',
  'ativo': true,
};

const _feriadoMunicipalHoje = <String, dynamic>{
  'id': 'ev-2',
  'dia': '2026-12-05',
  'tipo': 'feriado_municipal',
  'titulo': 'Feriado municipal',
  'subtitulo': null,
  'titulo_en': null,
  'subtitulo_en': null,
  'tipo_destino': 'cozinha',
  'destino': 'pizza',
  'ativo': true,
};

const _chuvaEFrio = <String, dynamic>{
  'temperatura': 4.3,
  'chuva': true,
  'codigo': 61,
  'fonte': 'open-meteo',
  'lido_em': '2026-12-05T13:07:00+00:00',
  'fresco': true,
};

Map<String, dynamic> _resumo({
  bool viva = true,
  bool tempo = true,
  bool eventos = true,
  bool paraTi = true,
  Map<String, dynamic>? tempoLido = _chuvaEFrio,
  List<Map<String, dynamic>> lista = const [_feriadoMunicipalHoje, _feriado],
  num frio = 10,
  num calor = 25,
}) =>
    {
      'ok': true,
      'hoje': '2026-12-05',
      'interruptores': {
        'feature_inicio_vivo': viva,
        'inicio_vivo_tempo': tempo,
        'inicio_vivo_eventos': eventos,
        'inicio_vivo_para_ti': paraTi,
      },
      'frio_ate': frio,
      'calor_desde': calor,
      'tempo': tempoLido,
      'eventos': lista,
    };

Future<void> _abrir(
  WidgetTester t, {
  Future<Map<String, dynamic>> Function()? carregar,
  Future<Map<String, dynamic>> Function(String chave, Object valor)? configurar,
  Future<Map<String, dynamic>> Function(Map<String, dynamic> evento)? guardarEvento,
  Future<Map<String, dynamic>> Function()? pedirTempo,
  int hora = 13,
}) async {
  // ecrã alto: a lista toda fica construída (os cartões de baixo também)
  t.view.physicalSize = const Size(900, 5000);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  await t.pumpWidget(MaterialApp(
    home: AdminInicioVivoScreen(
      carregar: carregar ?? () async => _resumo(),
      configurar: configurar ?? (_, __) async => _resumo(),
      guardarEvento: guardarEvento ?? (_) async => _resumo(),
      pedirTempo: pedirTempo ?? () async => {'ok': true, 'pedido': true},
      relogio: () => DateTime(2026, 12, 5, hora),
    ),
  ));
  await t.pumpAndSettle();
}

/// As linhas "1. …", "2. …" do cartão de uma faixa horária.
List<String> _ordem(WidgetTester t, String faixa) => t
    .widgetList<Text>(find.descendant(
        of: find.byKey(Key('inicio_vivo_faixa_$faixa')), matching: find.byType(Text)))
    .map((w) => w.data ?? '')
    .where((s) => RegExp(r'^\d+\. ').hasMatch(s))
    .toList();

bool _ligado(WidgetTester t, String chave) =>
    t.widget<SwitchListTile>(find.byKey(Key('inicio_vivo_sw_$chave'))).value;

void main() {
  group('datas do painel', () {
    test('dia para mostrar e dia para guardar', () {
      expect(diaParaMostrar('2026-12-25'), '25/12/2026');
      expect(diaParaMostrar(null), '');
      expect(diaParaGuardar('25/12/2026'), '2026-12-25');
      expect(diaParaGuardar(' 5/1/2027 '), '2027-01-05');
      expect(diaParaGuardar('31/02/2026'), isNull, reason: 'dia que não existe');
      expect(diaParaGuardar('2026-12-25'), isNull);
      expect(diaParaGuardar('amanhã'), isNull);
    });
  });

  group('interruptores: cada parte liga e desliga em separado', () {
    testWidgets('mostra os quatro com o valor do servidor', (t) async {
      await _abrir(t, carregar: () async => _resumo(tempo: false));
      expect(find.text('Página inicial viva'), findsWidgets);
      expect(_ligado(t, 'feature_inicio_vivo'), isTrue);
      expect(_ligado(t, 'inicio_vivo_tempo'), isFalse);
      expect(_ligado(t, 'inicio_vivo_eventos'), isTrue);
      expect(_ligado(t, 'inicio_vivo_para_ti'), isTrue);
    });

    for (final chave in [
      'feature_inicio_vivo',
      'inicio_vivo_tempo',
      'inicio_vivo_eventos',
      'inicio_vivo_para_ti',
    ]) {
      testWidgets('desligar $chave manda só essa chave ao servidor', (t) async {
        final pedidos = <String>[];
        await _abrir(t, configurar: (c, v) async {
          pedidos.add('$c=$v');
          return _resumo(
            viva: c != 'feature_inicio_vivo',
            tempo: c != 'inicio_vivo_tempo',
            eventos: c != 'inicio_vivo_eventos',
            paraTi: c != 'inicio_vivo_para_ti',
          );
        });
        await t.tap(find.byKey(Key('inicio_vivo_sw_$chave')));
        await t.pumpAndSettle();
        expect(pedidos, ['$chave=false']);
        expect(_ligado(t, chave), isFalse);
        for (final outra in ['feature_inicio_vivo', 'inicio_vivo_tempo', 'inicio_vivo_eventos', 'inicio_vivo_para_ti']) {
          if (outra != chave) expect(_ligado(t, outra), isTrue, reason: outra);
        }
      });
    }

    testWidgets('o servidor recusa: o erro fica na tela, só com a frase', (t) async {
      await _abrir(t,
          configurar: (_, __) async => throw const PostgrestException(
              message: 'admin_required: sessão sem permissão de admin'));
      await t.tap(find.byKey(const Key('inicio_vivo_sw_inicio_vivo_tempo')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('inicio_vivo_erro_interruptor')), findsOneWidget);
      expect(find.text('Não deu para desligar: sessão sem permissão de admin'), findsOneWidget);
      expect(_ligado(t, 'inicio_vivo_tempo'), isTrue, reason: 'nada mudou');
    });

    testWidgets('não carregou: mostra o motivo e deixa tentar de novo', (t) async {
      var vezes = 0;
      await _abrir(t, carregar: () async {
        vezes++;
        if (vezes == 1) throw TimeoutException('lento');
        return _resumo();
      });
      expect(find.textContaining('Não deu para carregar: o servidor demorou demais'), findsOneWidget);
      await t.tap(find.text('Tentar de novo'));
      await t.pumpAndSettle();
      expect(vezes, 2);
      expect(find.byKey(const Key('inicio_vivo_sw_feature_inicio_vivo')), findsOneWidget);
    });
  });

  group('tempo na Guarda', () {
    testWidgets('mostra o que o servidor leu e como conta', (t) async {
      await _abrir(t);
      final linha = t.widget<Text>(find.byKey(const Key('inicio_vivo_tempo_agora'))).data!;
      expect(linha, startsWith('4.3 °C, chovendo. Lido em 05/12 13:07 (hora de Lisboa).'));
      expect(t.widget<Text>(find.byKey(const Key('inicio_vivo_tempo_conta_como'))).data,
          'Conta como chuva e frio: puxa sopas e pratos quentes.');
    });

    testWidgets('leitura velha: avisa que a página não usa', (t) async {
      await _abrir(t, carregar: () async => _resumo(tempoLido: {..._chuvaEFrio, 'fresco': false}));
      expect(t.widget<Text>(find.byKey(const Key('inicio_vivo_tempo_agora'))).data,
          contains('leitura com mais de 3 horas, a página não usa'));
      expect(t.widget<Text>(find.byKey(const Key('inicio_vivo_tempo_conta_como'))).data,
          contains('sem leitura que valha'));
      expect(find.textContaining('Sugestão do tempo'), findsNothing);
    });

    testWidgets('sem nenhuma leitura ainda', (t) async {
      await _abrir(t, carregar: () async => _resumo(tempoLido: null));
      expect(find.text('Ainda não há nenhuma leitura do tempo.'), findsOneWidget);
    });

    testWidgets('"Atualizar agora" pede uma leitura nova ao servidor', (t) async {
      var pedidos = 0;
      await _abrir(t, pedirTempo: () async {
        pedidos++;
        return {'ok': true, 'pedido': true};
      });
      await t.tap(find.byKey(const Key('inicio_vivo_atualizar_tempo')));
      await t.pumpAndSettle();
      expect(pedidos, 1);
      expect(find.textContaining('Pedido enviado'), findsOneWidget);
    });

    testWidgets('"Atualizar agora" com o tempo desligado diz porquê', (t) async {
      await _abrir(t, pedirTempo: () async => {'ok': true, 'pedido': false, 'motivo': 'desligado'});
      await t.tap(find.byKey(const Key('inicio_vivo_atualizar_tempo')));
      await t.pumpAndSettle();
      expect(find.text('Não pedi: a página viva ou o tempo estão desligados.'), findsOneWidget);
    });

    testWidgets('mudar o limite do frio manda o número ao servidor', (t) async {
      final pedidos = <String>[];
      await _abrir(t, configurar: (c, v) async {
        pedidos.add('$c=$v');
        return _resumo(frio: 8);
      });
      expect(t.widget<TextField>(find.byKey(const Key('inicio_vivo_campo_inicio_vivo_frio_ate_graus'))).controller!.text, '10');
      await t.enterText(find.byKey(const Key('inicio_vivo_campo_inicio_vivo_frio_ate_graus')), '8');
      await t.tap(find.byKey(const Key('inicio_vivo_salvar_inicio_vivo_frio_ate_graus')));
      await t.pumpAndSettle();
      expect(pedidos, ['inicio_vivo_frio_ate_graus=8']);
      expect(find.byKey(const Key('inicio_vivo_erro_limites')), findsNothing);
    });

    testWidgets('graus que não são número: avisa e não chama o servidor', (t) async {
      var pedidos = 0;
      await _abrir(t, configurar: (_, __) async {
        pedidos++;
        return _resumo();
      });
      await t.enterText(find.byKey(const Key('inicio_vivo_campo_inicio_vivo_calor_desde_graus')), 'quente');
      await t.tap(find.byKey(const Key('inicio_vivo_salvar_inicio_vivo_calor_desde_graus')));
      await t.pumpAndSettle();
      expect(pedidos, 0);
      expect(find.text('Escreva os graus em número (exemplo: 10).'), findsOneWidget);
    });

    testWidgets('o servidor recusa o limite (frio acima do calor): mostra a frase', (t) async {
      await _abrir(t,
          configurar: (_, __) async => throw const PostgrestException(
              message: 'valor_invalido: o frio (até 30 °C) tem de ficar abaixo do calor (a partir de 25 °C)'));
      await t.enterText(find.byKey(const Key('inicio_vivo_campo_inicio_vivo_frio_ate_graus')), '30');
      await t.tap(find.byKey(const Key('inicio_vivo_salvar_inicio_vivo_frio_ate_graus')));
      await t.pumpAndSettle();
      expect(find.text('Não deu para salvar: o frio (até 30 °C) tem de ficar abaixo do calor (a partir de 25 °C)'), findsOneWidget);
    });
  });

  group('o que a página mostra em cada horário', () {
    testWidgets('cinco horários, cinco ordens diferentes, e o de agora marcado', (t) async {
      await _abrir(t, hora: 13);
      final ordens = {
        for (final f in ['pequenoAlmoco', 'almoco', 'lanche', 'jantar', 'noite']) _ordem(t, f).join('|'),
      };
      expect(ordens, hasLength(5));
      expect(find.byKey(const Key('inicio_vivo_faixa_agora')), findsOneWidget);
      expect(
        find.descendant(
            of: find.byKey(const Key('inicio_vivo_faixa_almoco')),
            matching: find.byKey(const Key('inicio_vivo_faixa_agora'))),
        findsOneWidget,
      );
      expect(find.text('Destaque: "Hora do almoço"'), findsOneWidget);
      expect(find.text('Destaque: "Jantar em casa"'), findsOneWidget);
    });

    testWidgets('com chuva e frio e um feriado municipal hoje: evento primeiro, depois habituais e o tempo', (t) async {
      await _abrir(t);
      expect(_ordem(t, 'almoco'), [
        '1. Faixa do evento do dia',
        '2. Os meus habituais (pedidos repetidos em um toque)',
        '3. Sugestão do tempo',
        '4. Destaque do horário',
        '5. Categorias',
        '6. "Para ti" (pratos e lojas do próprio cliente)',
        '7. Check-in diário (presença)',
        '8. Faixas (banners: as imagens que passam sozinhas)',
        '9. Receita do dia',
        '10. Lojas (pede outra vez, mais pedidos, todas as lojas)',
      ]);
    });

    testWidgets('ver como visitante: sem habituais e sem "Para ti"', (t) async {
      await _abrir(t);
      await t.tap(find.text('Visitante ou cliente novo'));
      await t.pumpAndSettle();
      final almoco = _ordem(t, 'almoco');
      expect(almoco.first, '1. Faixa do evento do dia');
      expect(almoco.any((l) => l.contains('habituais')), isFalse);
      expect(almoco.any((l) => l.contains('Para ti')), isFalse);
      expect(almoco, hasLength(8));
    });

    testWidgets('tempo, eventos e "Para ti" desligados saem da ordem', (t) async {
      await _abrir(t, carregar: () async => _resumo(tempo: false, eventos: false, paraTi: false));
      final jantar = _ordem(t, 'jantar');
      expect(jantar.any((l) => l.contains('Sugestão do tempo')), isFalse);
      expect(jantar.any((l) => l.contains('evento')), isFalse);
      expect(jantar.any((l) => l.contains('Para ti')), isFalse);
      expect(jantar.first, '1. Os meus habituais (pedidos repetidos em um toque)');
    });

    testWidgets('evento de hoje desligado não conta', (t) async {
      await _abrir(t, carregar: () async => _resumo(lista: [{..._feriadoMunicipalHoje, 'ativo': false}, _feriado]));
      expect(_ordem(t, 'almoco').first, '1. Os meus habituais (pedidos repetidos em um toque)');
    });

    testWidgets('página viva desligada: avisa e mostra a ordem de antes, igual em todos os horários', (t) async {
      await _abrir(t, carregar: () async => _resumo(viva: false));
      expect(find.byKey(const Key('inicio_vivo_aviso_desligada')), findsOneWidget);
      const deAntes = [
        '1. Os meus habituais (pedidos repetidos em um toque)',
        '2. Check-in diário (presença)',
        '3. Categorias',
        '4. Receita do dia',
        '5. Faixas (banners: as imagens que passam sozinhas)',
        '6. Lojas (pede outra vez, mais pedidos, todas as lojas)',
      ];
      for (final f in ['pequenoAlmoco', 'almoco', 'lanche', 'jantar', 'noite']) {
        expect(_ordem(t, f), deAntes, reason: f);
      }
      expect(find.textContaining('Destaque: "'), findsNothing);
    });
  });

  group('eventos', () {
    testWidgets('lista com dia, tipo e para onde leva', (t) async {
      await _abrir(t);
      expect(find.text('08/12/2026 · Imaculada Conceição'), findsOneWidget);
      expect(find.textContaining('Feriado nacional · Hoje é feriado'), findsOneWidget);
      expect(find.textContaining('Ao tocar, abre a categoria Restaurantes.'), findsOneWidget);
      expect(find.text('05/12/2026 · Feriado municipal'), findsOneWidget);
      expect(find.textContaining('Ao tocar, abre o tipo de comida "pizza".'), findsOneWidget);
    });

    testWidgets('sem eventos: diz que não há', (t) async {
      await _abrir(t, carregar: () async => _resumo(lista: const []));
      expect(find.text('Nenhum evento da última semana para a frente.'), findsOneWidget);
    });

    testWidgets('desligar um evento manda o evento inteiro com ativo=false', (t) async {
      final pedidos = <Map<String, dynamic>>[];
      await _abrir(t, guardarEvento: (e) async {
        pedidos.add(e);
        return _resumo(lista: [_feriadoMunicipalHoje, {..._feriado, 'ativo': false}]);
      });
      await t.tap(find.byKey(const Key('inicio_vivo_evento_ativo_ev-1')));
      await t.pumpAndSettle();
      expect(pedidos.single, {
        'p_id': 'ev-1',
        'p_dia': '2026-12-08',
        'p_tipo': 'feriado_nacional',
        'p_titulo': 'Imaculada Conceição',
        'p_subtitulo': 'Hoje é feriado: pede sem saíres de casa.',
        'p_tipo_destino': 'categoria',
        'p_destino': 'restaurantes',
        'p_ativo': false,
        'p_titulo_en': 'Immaculate Conception',
        'p_subtitulo_en': 'It\'s a public holiday: order without leaving home.',
      });
      expect(t.widget<Switch>(find.byKey(const Key('inicio_vivo_evento_ativo_ev-1'))).value, isFalse);
    });

    testWidgets('desligar falha: o erro fica na tela', (t) async {
      await _abrir(t, guardarEvento: (_) async => throw TimeoutException('lento'));
      await t.tap(find.byKey(const Key('inicio_vivo_evento_ativo_ev-1')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('inicio_vivo_erro_evento')), findsOneWidget);
      expect(find.textContaining('Não deu para desligar o evento: o servidor demorou demais'), findsOneWidget);
    });

    testWidgets('adicionar: um dia especial que leva aos restaurantes', (t) async {
      final pedidos = <Map<String, dynamic>>[];
      const novo = <String, dynamic>{
        'id': 'ev-3', 'dia': '2027-11-27', 'tipo': 'outro', 'titulo': 'Dia da Cidade da Guarda',
        'subtitulo': 'Hoje é feriado na Guarda.', 'tipo_destino': 'categoria',
        'destino': 'restaurantes', 'ativo': true,
      };
      await _abrir(t, guardarEvento: (e) async {
        pedidos.add(e);
        return _resumo(lista: [_feriadoMunicipalHoje, _feriado, novo]);
      });
      await t.tap(find.byKey(const Key('inicio_vivo_evento_novo')));
      await t.pumpAndSettle();
      expect(find.text('Adicionar evento'), findsWidgets);
      // o dia já vem com o de hoje (dia de Lisboa do servidor)
      expect(t.widget<TextField>(find.byKey(const Key('evento_campo_dia'))).controller!.text, '05/12/2026');
      await t.enterText(find.byKey(const Key('evento_campo_dia')), '27/11/2027');
      await t.enterText(find.byKey(const Key('evento_campo_titulo')), ' Dia da Cidade da Guarda ');
      await t.enterText(find.byKey(const Key('evento_campo_subtitulo')), 'Hoje é feriado na Guarda.');
      await t.tap(find.byKey(const Key('evento_salvar')));
      await t.pumpAndSettle();
      expect(pedidos.single, {
        'p_id': null,
        'p_dia': '2027-11-27',
        'p_tipo': 'outro',
        'p_titulo': 'Dia da Cidade da Guarda',
        'p_subtitulo': 'Hoje é feriado na Guarda.',
        'p_tipo_destino': 'categoria',
        'p_destino': 'restaurantes',
        'p_ativo': true,
        'p_titulo_en': '',
        'p_subtitulo_en': '',
      });
      // a ficha fechou e a lista já traz o evento novo
      expect(find.byKey(const Key('evento_salvar')), findsNothing);
      expect(find.text('27/11/2027 · Dia da Cidade da Guarda'), findsOneWidget);
    });

    testWidgets('adicionar: evento que abre a busca com uma palavra', (t) async {
      final pedidos = <Map<String, dynamic>>[];
      await _abrir(t, guardarEvento: (e) async {
        pedidos.add(e);
        return _resumo();
      });
      await t.tap(find.byKey(const Key('inicio_vivo_evento_novo')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('evento_campo_titulo')), 'Feira de São Martinho');
      await t.tap(find.byKey(const Key('evento_tipo')));
      await t.pumpAndSettle();
      await t.tap(find.text('Outro').last);
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('evento_tipo_destino')));
      await t.pumpAndSettle();
      await t.tap(find.text('A busca, já com uma palavra').last);
      await t.pumpAndSettle();
      expect(find.byKey(const Key('evento_categoria')), findsNothing);
      await t.enterText(find.byKey(const Key('evento_campo_destino')), 'castanhas');
      await t.tap(find.byKey(const Key('evento_salvar')));
      await t.pumpAndSettle();
      expect(pedidos.single['p_tipo'], 'outro');
      expect(pedidos.single['p_tipo_destino'], 'pesquisa');
      expect(pedidos.single['p_destino'], 'castanhas');
    });

    testWidgets('dia que não existe, sem título ou sem destino: avisa e não chama o servidor', (t) async {
      var pedidos = 0;
      await _abrir(t, guardarEvento: (_) async {
        pedidos++;
        return _resumo();
      });
      await t.tap(find.byKey(const Key('inicio_vivo_evento_novo')));
      await t.pumpAndSettle();

      await t.enterText(find.byKey(const Key('evento_campo_dia')), '31/02/2026');
      await t.enterText(find.byKey(const Key('evento_campo_titulo')), 'Dia especial');
      await t.tap(find.byKey(const Key('evento_salvar')));
      await t.pumpAndSettle();
      expect(find.text('Escreva o dia assim: 25/12/2026.'), findsOneWidget);

      await t.enterText(find.byKey(const Key('evento_campo_dia')), '20/12/2026');
      await t.enterText(find.byKey(const Key('evento_campo_titulo')), '   ');
      await t.tap(find.byKey(const Key('evento_salvar')));
      await t.pumpAndSettle();
      expect(find.text('Escreva o título do evento.'), findsOneWidget);

      await t.enterText(find.byKey(const Key('evento_campo_titulo')), 'Dia especial');
      await t.tap(find.byKey(const Key('evento_tipo_destino')));
      await t.pumpAndSettle();
      await t.tap(find.text('Uma loja (pelo código)').last);
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('evento_salvar')));
      await t.pumpAndSettle();
      expect(find.textContaining('sem destino o evento não aparece'), findsOneWidget);
      expect(pedidos, 0);
      expect(find.byKey(const Key('evento_salvar')), findsOneWidget, reason: 'a ficha continua aberta');
    });

    testWidgets('o servidor recusa (evento repetido): a frase aparece na ficha e ela não fecha', (t) async {
      await _abrir(t,
          guardarEvento: (_) async => throw const PostgrestException(
              message: 'evento_repetido: já existe um evento com esse título nesse dia'));
      await t.tap(find.byKey(const Key('inicio_vivo_evento_novo')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('evento_campo_titulo')), 'Feriado municipal');
      await t.tap(find.byKey(const Key('evento_salvar')));
      await t.pumpAndSettle();
      expect(find.text('Não deu para salvar: já existe um evento com esse título nesse dia'), findsOneWidget);
      expect(find.byKey(const Key('evento_salvar')), findsOneWidget);
    });

    testWidgets('mudar: a ficha abre preenchida e guarda com o mesmo código', (t) async {
      final pedidos = <Map<String, dynamic>>[];
      await _abrir(t, guardarEvento: (e) async {
        pedidos.add(e);
        return _resumo(lista: [{..._feriadoMunicipalHoje, 'titulo': 'Feriado municipal da Guarda'}, _feriado]);
      });
      await t.tap(find.byKey(const Key('inicio_vivo_evento_mudar_ev-2')));
      await t.pumpAndSettle();
      expect(find.text('Mudar evento'), findsOneWidget);
      expect(t.widget<TextField>(find.byKey(const Key('evento_campo_titulo'))).controller!.text, 'Feriado municipal');
      expect(t.widget<TextField>(find.byKey(const Key('evento_campo_destino'))).controller!.text, 'pizza');
      await t.enterText(find.byKey(const Key('evento_campo_titulo')), 'Feriado municipal da Guarda');
      await t.tap(find.byKey(const Key('evento_salvar')));
      await t.pumpAndSettle();
      expect(pedidos.single['p_id'], 'ev-2');
      expect(pedidos.single['p_titulo'], 'Feriado municipal da Guarda');
      expect(pedidos.single['p_tipo'], 'feriado_municipal');
      expect(pedidos.single['p_tipo_destino'], 'cozinha');
      expect(pedidos.single['p_destino'], 'pizza');
      expect(pedidos.single['p_dia'], '2026-12-05');
      expect(find.text('05/12/2026 · Feriado municipal da Guarda'), findsOneWidget);
    });

    testWidgets('cancelar a ficha não chama o servidor', (t) async {
      var pedidos = 0;
      await _abrir(t, guardarEvento: (_) async {
        pedidos++;
        return _resumo();
      });
      await t.tap(find.byKey(const Key('inicio_vivo_evento_novo')));
      await t.pumpAndSettle();
      await t.tap(find.text('Cancelar'));
      await t.pumpAndSettle();
      expect(pedidos, 0);
      expect(find.byKey(const Key('evento_salvar')), findsNothing);
    });
  });

  group('menu do painel', () {
    test('está na secção Clientes e abre a tela', () {
      final clientes = adminMenuSections().firstWhere((s) => s.id == 'clientes');
      final item = clientes.items.firstWhere((i) => i.id == 'clientes_inicio_vivo');
      expect(item.title, 'Página inicial viva');
      expect(item.builder(), isA<AdminInicioVivoScreen>());
      for (final busca in ['pagina inicial', 'tempo', 'eventos', 'feriados', 'para ti', 'dia especial']) {
        expect(item.matches(busca), isTrue, reason: busca);
      }
    });
  });
}
