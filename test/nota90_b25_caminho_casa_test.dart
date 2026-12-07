// nota-90 B25 (06/12/2026) — A caminho de casa.
// App do estafeta (marcar / parar / limite do dia), painel admin (ver, ligar, editar,
// exportar) e as PROPOSTAs SQL (nascem desligadas, não apagam nada, o despacho só ganha
// um critério de ORDEM e os filtros ficam iguais aos de hoje).
import 'dart:io';

import 'package:bora_app/screens/admin/admin_caminho_casa_screen.dart';
import 'package:bora_app/screens/driver/caminho_casa_screen.dart';
import 'package:bora_app/services/caminho_casa_service.dart';
import 'package:bora_app/services/interruptores_app.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _p1 = 'supabase/migrations/PROPOSTA_20261206_nota90_b25_parte1_caminho_casa.sql';
const _p2 = 'supabase/migrations/PROPOSTA_20261206_nota90_b25_parte2_despacho.sql';
const _base = 'docs/propostas/nota-90-2026-12-05/b25/00_base_local.sql';

/// RPC falsa: guarda as chamadas e responde pelo mapa.
class _Rpc {
  _Rpc(this.respostas);
  final Map<String, Object? Function(Map<String, dynamic>)> respostas;
  final chamadas = <(String, Map<String, dynamic>)>[];

  Future<Object?> call(String f, Map<String, dynamic> p) async {
    chamadas.add((f, p));
    final r = respostas[f];
    if (r == null) throw StateError('sem resposta para $f');
    return r(p);
  }
}

Map<String, dynamic> _estado({bool ativo = false, int usadas = 0, bool ultimo = false}) => {
      'ok': true,
      'ligado': true,
      'vezes_dia': 2,
      'usadas_hoje': usadas,
      'restam_hoje': 2 - usadas,
      'validade_min': 90,
      'ativo': ativo
          ? {
              'id': 'x',
              'destino_nome': 'Casa',
              'lat': 40.58,
              'lng': -7.268,
              'valido_ate': '2026-12-06T21:30:00Z',
              'faltam_min': 42,
            }
          : null,
      'ultimo_destino': ultimo ? {'nome': 'Casa', 'lat': 40.58, 'lng': -7.268} : null,
    };

Widget _app(Widget w) => MaterialApp(home: w);

/// Linhas de código (sem comentários de linha inteira), em minúsculas.
List<String> _codigo(String caminho) => File(caminho)
    .readAsLinesSync()
    .map((l) => l.trim().toLowerCase())
    .where((l) => l.isNotEmpty && !l.startsWith('--'))
    .toList();

String _funcaoOnline(String caminho) {
  final s = File(caminho).readAsStringSync();
  final i = s.indexOf('CREATE OR REPLACE FUNCTION public._dispatch_candidatos_online');
  final f = s.indexOf(r'$function$;', i);
  expect(i, greaterThanOrEqualTo(0), reason: 'função em falta em $caminho');
  return s.substring(i, f);
}

String _entre(String s, String a, String b) {
  final i = s.indexOf(a);
  final f = s.indexOf(b, i);
  expect(i >= 0 && f > i, isTrue, reason: 'não encontrei "$a" … "$b"');
  return s.substring(i, f);
}

void main() {
  group('serviço', () {
    test('estado: desligado, ativo e último destino', () async {
      final desl = await CaminhoCasaService(chamar: _Rpc({
        'estafeta_caminho_casa_estado': (_) => {'ok': true, 'ligado': false},
      }).call).estado();
      expect(desl.ok, isTrue);
      expect(desl.ligado, isFalse);

      final e = EstadoCaminhoCasa.fromMap(_estado(ativo: true, usadas: 1, ultimo: true));
      expect(e.estaAtivo, isTrue);
      expect(e.ativo!.nome, 'Casa');
      expect(e.faltamMin, 42);
      expect(e.restamHoje, 1);
      expect(e.ultimoDestino!.lat, 40.58);
      expect(EstadoCaminhoCasa.fromMap(null).ok, isFalse);
      expect(EstadoCaminhoCasa.fromMap(const {'ok': false, 'error': 'unauthorized'}).erro, 'unauthorized');
    });

    test('marcar manda lat, lng e nome; erro de rede não rebenta', () async {
      final rpc = _Rpc({'estafeta_caminho_casa_marcar': (_) => {'ok': true, 'restam_hoje': 1}});
      final r = await CaminhoCasaService(chamar: rpc.call)
          .marcar(const DestinoCaminhoCasa(lat: 40.58, lng: -7.268, nome: 'Casa'));
      expect(r.ok, isTrue);
      expect(rpc.chamadas.single.$2, {'p_lat': 40.58, 'p_lng': -7.268, 'p_nome': 'Casa'});

      final falha = await CaminhoCasaService(chamar: (_, __) async => throw Exception('sem rede'))
          .marcar(const DestinoCaminhoCasa(lat: 1, lng: 1));
      expect(falha.ok, isFalse);
      expect(falha.erro, 'rede');
    });

    test('mensagens em PT-PT para cada recusa do servidor', () {
      expect(ResultadoCaminhoCasa.fromMap(const {'ok': false, 'error': 'limite_do_dia', 'vezes_dia': 2}).mensagem,
          'Já usaste as 2 vezes de hoje. Amanhã há mais.');
      expect(ResultadoCaminhoCasa.fromMap(const {'ok': true, 'trocou_destino': true}).mensagem,
          'Destino trocado. Continuas a caminho de casa.');
      expect(ResultadoCaminhoCasa.fromMap(const {'ok': false, 'error': 'desligado'}).mensagem,
          contains('desligado'));
      expect(ResultadoCaminhoCasa.fromMap(const {'ok': false, 'error': 'xpto'}).mensagem,
          'Não foi possível guardar agora. Tenta outra vez.');
    });
  });

  group('ecrã do estafeta', () {
    testWidgets('desligado no servidor: só o aviso, sem campo', (t) async {
      final rpc = _Rpc({'estafeta_caminho_casa_estado': (_) => {'ok': true, 'ligado': false}});
      await t.pumpWidget(_app(CaminhoCasaScreen(service: CaminhoCasaService(chamar: rpc.call))));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('caminho_casa_desligado')), findsOneWidget);
      expect(find.byKey(const Key('caminho_casa_campo')), findsNothing);
    });

    testWidgets('escreve o destino, procura e liga', (t) async {
      var ativo = false;
      final rpc = _Rpc({
        'estafeta_caminho_casa_estado': (_) => _estado(ativo: ativo, usadas: ativo ? 1 : 0),
        'estafeta_caminho_casa_marcar': (_) {
          ativo = true;
          return {'ok': true, 'restam_hoje': 1};
        },
      });
      String? procurado;
      await t.pumpWidget(_app(CaminhoCasaScreen(
        service: CaminhoCasaService(chamar: rpc.call),
        procurar: (texto) async {
          procurado = texto;
          return DestinoCaminhoCasa(lat: 40.58, lng: -7.268, nome: texto);
        },
      )));
      await t.pumpAndSettle();
      expect(find.text('Hoje ainda podes usar 2 de 2 vezes.'), findsOneWidget);
      expect(find.text('Ligar por 90 min'), findsOneWidget);

      await t.enterText(find.byKey(const Key('caminho_casa_campo')), 'Rua da Casa 1, Guarda');
      await t.tap(find.byKey(const Key('caminho_casa_ligar')));
      await t.pumpAndSettle();

      expect(procurado, 'Rua da Casa 1, Guarda');
      final marcar = rpc.chamadas.where((c) => c.$1 == 'estafeta_caminho_casa_marcar').single.$2;
      expect(marcar['p_lat'], 40.58);
      expect(marcar['p_nome'], 'Rua da Casa 1, Guarda');
      expect(find.text('Ligado! Recebes primeiro os pedidos nesse sentido.'), findsOneWidget);
      expect(find.byKey(const Key('caminho_casa_ativo')), findsOneWidget);
      expect(find.textContaining('faltam 42 min'), findsOneWidget);
    });

    testWidgets('destino que não se encontra não chama o servidor', (t) async {
      final rpc = _Rpc({'estafeta_caminho_casa_estado': (_) => _estado()});
      await t.pumpWidget(_app(CaminhoCasaScreen(
        service: CaminhoCasaService(chamar: rpc.call),
        procurar: (_) async => null,
      )));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('caminho_casa_campo')), 'xyzxyz');
      await t.tap(find.byKey(const Key('caminho_casa_ligar')));
      await t.pumpAndSettle();
      expect(find.text('Não encontrámos esse destino. Escreve a morada de outra forma.'), findsOneWidget);
      expect(rpc.chamadas.any((c) => c.$1 == 'estafeta_caminho_casa_marcar'), isFalse);
    });

    testWidgets('último destino num toque, sem procurar', (t) async {
      final rpc = _Rpc({
        'estafeta_caminho_casa_estado': (_) => _estado(ultimo: true),
        'estafeta_caminho_casa_marcar': (_) => {'ok': true},
      });
      await t.pumpWidget(_app(CaminhoCasaScreen(
        service: CaminhoCasaService(chamar: rpc.call),
        procurar: (_) async => fail('não devia procurar'),
      )));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('caminho_casa_ultimo')));
      await t.pumpAndSettle();
      final marcar = rpc.chamadas.where((c) => c.$1 == 'estafeta_caminho_casa_marcar').single.$2;
      expect(marcar, {'p_lat': 40.58, 'p_lng': -7.268, 'p_nome': 'Casa'});
    });

    testWidgets('ligado: mostra até quando e o Parar desliga', (t) async {
      var ativo = true;
      final rpc = _Rpc({
        'estafeta_caminho_casa_estado': (_) => _estado(ativo: ativo, usadas: 1),
        'estafeta_caminho_casa_parar': (_) {
          ativo = false;
          return {'ok': true, 'parou': true};
        },
      });
      await t.pumpWidget(_app(CaminhoCasaScreen(service: CaminhoCasaService(chamar: rpc.call))));
      await t.pumpAndSettle();
      expect(find.text('Casa'), findsOneWidget);
      await t.tap(find.byKey(const Key('caminho_casa_parar')));
      await t.pumpAndSettle();
      expect(find.text('Desligado. Voltas a receber os pedidos pela ordem normal.'), findsOneWidget);
      expect(find.byKey(const Key('caminho_casa_campo')), findsOneWidget);
      expect(find.text('Hoje ainda podes usar 1 de 2 vezes.'), findsOneWidget);
    });

    testWidgets('gastou as duas vezes: sem campo nem botão', (t) async {
      final rpc = _Rpc({'estafeta_caminho_casa_estado': (_) => _estado(usadas: 2, ultimo: true)});
      await t.pumpWidget(_app(CaminhoCasaScreen(service: CaminhoCasaService(chamar: rpc.call))));
      await t.pumpAndSettle();
      expect(find.text('Já usaste as 2 vezes de hoje. Amanhã há mais.'), findsOneWidget);
      expect(find.byKey(const Key('caminho_casa_campo')), findsNothing);
      expect(find.byKey(const Key('caminho_casa_ligar')), findsNothing);
      expect(find.byKey(const Key('caminho_casa_ultimo')), findsNothing);
    });

    testWidgets('atalho do ecrã de casa some com o interruptor desligado', (t) async {
      InterruptoresApp.instance.definirParaTeste({InterruptoresApp.caminhoCasa: false});
      await t.pumpWidget(_app(const Scaffold(body: BotaoCaminhoCasa())));
      await t.pump();
      expect(find.byKey(const Key('btn_caminho_casa')), findsNothing);

      InterruptoresApp.instance.definirParaTeste({InterruptoresApp.caminhoCasa: true});
      await t.pumpWidget(_app(const Scaffold(body: BotaoCaminhoCasa(key: ValueKey('ligado')))));
      await t.pump();
      expect(find.byKey(const Key('btn_caminho_casa')), findsOneWidget);
      expect(find.text('A caminho de casa'), findsOneWidget);
    });
  });

  group('painel admin (PT-BR)', () {
    final painel = {
      'ligado': false,
      'vezes_dia': 2,
      'validade_min': 90,
      'avanco_min_km': 1,
      'desvio_max_km': 3,
      'dias': 7,
      'ativos_agora': 1,
      'totais': {'ativacoes': 3, 'estafetas': 2, 'pedidos_na_janela': 4},
      'ultimas': [
        {'quando': '06/12 19:10', 'estafeta': 'Estafeta B', 'destino': 'Casa; "Sé"', 'minutos': 35, 'fim': 'estafeta', 'pedidos': 2},
      ],
    };

    testWidgets('vê, liga e edita com validação', (t) async {
      t.view.physicalSize = const Size(2400, 6000);
      addTearDown(t.view.reset);
      final gravados = <Map<String, dynamic>>[];
      await t.pumpWidget(_app(AdminCaminhoCasaScreen(
        ler: (_) async => painel,
        configurar: (p) async {
          gravados.add(p);
          return {'ok': true};
        },
      )));
      await t.pumpAndSettle();
      expect(find.text('Ligados agora: 1'), findsOneWidget);
      expect(find.textContaining('Ativações: 3 · entregadores: 2 · pedidos pegos durante o modo: 4'), findsOneWidget);
      expect(find.textContaining('desligado pelo entregador'), findsOneWidget);

      await t.tap(find.byKey(const Key('admin_caminho_casa_interruptor')));
      await t.pumpAndSettle();
      expect(gravados.last, {'p_ligado': true});

      await t.tap(find.byKey(const Key('admin_caminho_casa_vezes_dia')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('admin_caminho_casa_campo_vezes_dia')), '9');
      await t.tap(find.byKey(const Key('admin_caminho_casa_salvar')));
      await t.pumpAndSettle();
      expect(gravados.length, 1, reason: '9 vezes está fora de 1 a 5: não grava');

      await t.tap(find.byKey(const Key('admin_caminho_casa_desvio_max_km')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('admin_caminho_casa_campo_desvio_max_km')), '2,5');
      await t.tap(find.byKey(const Key('admin_caminho_casa_salvar')));
      await t.pumpAndSettle();
      expect(gravados.last, {'p_desvio_max_km': 2.5});
    });

    testWidgets('recusa do servidor aparece em PT-BR, nunca o código cru', (t) async {
      t.view.physicalSize = const Size(2400, 6000);
      addTearDown(t.view.reset);
      await t.pumpWidget(_app(AdminCaminhoCasaScreen(
        ler: (_) async => painel,
        configurar: (_) async => {'ok': false, 'error': 'vezes_fora_de_1_a_5'},
      )));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('admin_caminho_casa_totais_nota')), findsOneWidget);
      await t.tap(find.byKey(const Key('admin_caminho_casa_interruptor')));
      await t.pumpAndSettle();
      expect(find.text('Não foi salvo: vezes por dia tem de ser de 1 a 5'), findsOneWidget);
      expect(find.textContaining('vezes_fora_de_1_a_5'), findsNothing);
    });

    test('erroCaminhoCasa: cada recusa do SQL tem texto PT-BR', () {
      final sql = File(_p1).readAsStringSync();
      final codigos = RegExp(r"'error', '([a-z0-9_]+)'").allMatches(sql).map((m) => m.group(1)!).toSet()
        ..removeAll({'desligado', 'nao_e_estafeta', 'destino_invalido', 'limite_do_dia'}); // do estafeta, não do admin
      expect(codigos, isNotEmpty);
      for (final c in codigos) {
        expect(kErroCaminhoCasa.containsKey(c), isTrue, reason: c);
      }
      expect(erroCaminhoCasa('xyz'), 'erro desconhecido (xyz)');
    });

    test('CSV com separador ; e aspas escapadas', () {
      final csv = csvCaminhoCasa([
        for (final u in painel['ultimas']! as List) Map<String, dynamic>.from(u as Map),
      ]);
      final linhas = csv.trim().split('\n');
      expect(linhas.first, 'quando_lisboa;estafeta;destino;minutos;fim;pedidos_na_janela');
      expect(linhas[1], '"06/12 19:10";"Estafeta B";"Casa; ""Sé""";"35";"desligado pelo entregador";"2"');
    });
  });

  group('PROPOSTAs SQL', () {
    test('as duas existem, não apagam nem retiram nada', () {
      for (final f in [_p1, _p2]) {
        final maus = _codigo(f).where((l) =>
            l.startsWith('drop') ||
            l.startsWith('revoke') ||
            l.startsWith('truncate') ||
            l.startsWith('alter function') ||
            l.contains('drop constraint') ||
            l.startsWith('delete'));
        expect(maus, isEmpty, reason: f);
      }
    });

    test('o interruptor nasce false e entra no painel e na app', () {
      final p1 = File(_p1).readAsStringSync();
      expect(p1, contains("('feature_caminho_casa', 'false'::jsonb"));
      expect(p1, contains('ON CONFLICT (key) DO NOTHING'));
      expect(p1, contains('ENABLE ROW LEVEL SECURITY'));
      expect(InterruptoresApp.caminhoCasa, 'feature_caminho_casa');
      // Parte 1 não toca no despacho.
      final codigo = _codigo(_p1).join('\n');
      expect(codigo, isNot(contains('_dispatch_candidatos_online')));
      expect(codigo, isNot(contains('dispatch_candidatos_entrega')));
    });

    test('parte 2: só um critério de ORDEM a mais; filtros iguais aos de hoje', () {
      final hoje = _funcaoOnline(_base);
      final nova = _funcaoOnline(_p2);
      // Os filtros (quem entra na lista) são exatamente os de hoje.
      expect(_entre(nova, 'WITH base AS', '), carga AS'), _entre(hoje, 'WITH base AS', '), carga AS'));
      expect(_entre(nova, '), carga AS', '), dist AS'), _entre(hoje, '), carga AS', '), dist AS'));
      expect(_entre(nova, '   WHERE NOT x.oferta_ocupada', 'ORDER BY'),
          _entre(hoje, '   WHERE NOT x.oferta_ocupada', 'ORDER BY').replaceFirst(
              '   -- mesma loja continua acima de tudo; a prioridade só desempata antes da distância\n',
              '   -- mesma loja continua acima de tudo; depois a prioridade paga com tokens; depois quem vai\n'
                  '   -- a caminho de casa nesse sentido (B25, decisão do Danilo 07/12/2026); por fim a distância\n'));
      // A ordem (Danilo 07/12/2026): mesma loja > prioridade com tokens > a caminho de casa > distância.
      expect(nova, contains('ORDER BY x.leva_mesma_loja DESC, x.d_prio DESC, x.no_sentido DESC, x.km ASC NULLS LAST;'));
      expect(hoje, contains('ORDER BY x.leva_mesma_loja DESC, x.d_prio DESC, x.km ASC NULLS LAST;'));
      // Desligado = coluna sempre false (nunca chama a função nova).
      expect(nova, contains("CASE WHEN v_casa THEN public._caminho_casa_no_sentido(c.d_uid, c.d_lat, c.d_lng, o.id)"));
      // A guarda para tudo se a parte 1 não estiver aplicada.
      expect(File(_p2).readAsStringSync(), contains("to_regprocedure('public._caminho_casa_no_sentido("));
    });

    test('a regra "no sentido" nunca dá erro (falha = sem preferência)', () {
      final p1 = File(_p1).readAsStringSync();
      final fn = _entre(p1, 'FUNCTION public._caminho_casa_no_sentido', r'$$;');
      expect(fn, contains('EXCEPTION WHEN OTHERS THEN'));
      expect(fn, contains('RETURN false;'));
    });

    test('a regra "no sentido" é SECURITY INVOKER (cliente não descobre a casa)', () {
      final p1 = File(_p1).readAsStringSync();
      final fn = _entre(p1, 'FUNCTION public._caminho_casa_no_sentido', r'$$;');
      expect(fn, contains('LANGUAGE plpgsql STABLE SECURITY INVOKER'));
      expect(fn, isNot(contains('SECURITY DEFINER')));
      // A impressão digital no RESUMO e na prova é a do ficheiro de agora.
      final resumo = File('docs/propostas/nota-90-2026-12-05/b25/RESUMO.md').readAsStringSync();
      final saida = File('docs/propostas/nota-90-2026-12-05/b25/saida_prova.txt').readAsStringSync();
      const sha = 'd5ab48cf944bfa7389914a0b2a46d59f4e88f685251664d55d632206ee1e9515';
      expect(resumo, contains(sha));
      expect(saida, contains(sha));
    });

    test('a prova local foi corrida e passou', () {
      final saida = File('docs/propostas/nota-90-2026-12-05/b25/saida_prova.txt').readAsStringSync();
      expect(saida, contains('PRONTO B25: T0-T12 passaram'));
      expect(saida, contains('T11 RLS: leitura direta = 0 linhas, escrita direta recusada'));
      // T12: um cliente que varre posições nunca vê true (a casa do estafeta é privada).
      expect(saida, contains('T12 cliente varreu 31 posições: true = 0 | pelo despacho o 1.º continua a ser B'));
      expect(saida, contains('T3 N = Estafeta B > Estafeta A | oferta N = Estafeta B | B recusa -> Estafeta A'));
      // Danilo 07/12/2026: a prioridade paga com tokens fica à frente do "a caminho de casa".
      expect(saida, contains('T3 A com prioridade paga e B a caminho de casa: N = Estafeta A > Estafeta B | oferta = Estafeta A'));
      // A cópia do despacho de hoje é a da produção (md5 lido a 06/12/2026 por SELECT).
      expect(saida, contains('5d8b0f65be3ae5c028b66c30970289d9'));
    });
  });
}
