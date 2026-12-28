// Missão vigias-painel-2026-12-23 (bloco 3): o painel de empresa grande a 360 e a 1280 px com fonte falsa (sem rede),
// os casos, a ficha, e a prova de que NENHUMA entrada antiga do menu se perde (todas continuam a abrir pela pesquisa).
// Capturas em .claude/.ai/missoes/painel-polir-2026-12-24/capturas/ quando PREDIO_CAPTURAS=1 (polimento de 24/12: tema
// da Bora em vez do tema por omissão, ficha da loja com dados, 360 e 1280 px de cada ecrã).
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:bora_app/config/bora_tema.dart';
import 'package:bora_app/models/painel_novo_model.dart';
import 'package:bora_app/screens/admin/admin_casos_screen.dart';
import 'package:bora_app/screens/admin/admin_extrato_dono_screen.dart';
import 'package:bora_app/screens/admin/admin_ficha_screen.dart';
import 'package:bora_app/screens/admin/admin_menu_registry.dart';
import 'package:bora_app/screens/admin/admin_painel_novo_screen.dart';
import 'package:bora_app/stores/painel_novo_store.dart';
import 'package:bora_app/widgets/admin/encomendas_telefone_aguardar_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

final _agora = DateTime.utc(2026, 12, 23, 20, 0);

Map<String, dynamic> _hojeJson() => {
      'lido_em': _agora.toIso8601String(),
      'hoje': {'label': '23/12'},
      'semana': {'label': '21/12 a 27/12'},
      'dinheiro': {'receita_hoje': {'total_cents': 1234}, 'receita_semana': {'total_cents': 39600}},
      'precisa_de_ti': [
        {'chave': 'casos_p0', 'titulo': 'Casos P0 (dinheiro ou pedido em risco)', 'quantos': 2, 'rota': '/admin/casos'},
        {'chave': 'acertos', 'titulo': 'Acertos da semana por pagar', 'quantos': 0},
      ],
      'pedidos_ao_vivo': [
        {'id': 'abc12345-0000', 'status': 'callingDriver', 'minutos': 7, 'loja': 'Jyosmi Sushi', 'tipo': 'partnerRestaurant'},
      ],
      'agora': {'estafetas_ligados': 3, 'lojas_abertas': 5, 'lojas_parceiras': 9},
      'casos_por_area': {'estafeta': 4, 'loja': 1},
      'graficos': {
        'pedidos_por_dia': [for (var i = 0; i < 30; i++) {'dia': '2026-11-${(24 + i).clamp(1, 30).toString().padLeft(2, '0')}', 'entregues': i % 5, 'cancelados': i % 3 == 0 ? 1 : 0}],
        'receita_por_semana': [for (var i = 0; i < 12; i++) {'semana': '${(1 + i).toString().padLeft(2, '0')}/10', 'cents': 1000 * i}],
        'tempo_por_semana': [for (var i = 0; i < 12; i++) {'semana': '${(1 + i).toString().padLeft(2, '0')}/10', 'minutos': 20 + i, 'entregas': 3}],
      },
    };

Map<String, dynamic> _casosJson() => {
      'lido_em': _agora.toIso8601String(),
      'totais': {'abertos': 3, 'p0': 1, 'p1': 1, 'com_a_claude': 1, 'espera_danilo': 1, 'fechados_7d': 4},
      'por_area': {'estafeta': 2, 'dinheiro': 1},
      'casos': [
        {'id': 11, 'area': 'estafeta', 'prioridade': 'P0', 'titulo': 'Pedido parado: pronto e sem estafeta', 'estado': 'com-o-chefe', 'vezes': 5, 'chefe': 'torre', 'ultima_vez': _agora.toIso8601String(), 'despacho_id': 3001, 'tarefa_estado': 'executando', 'historia': [{'id': 1, 'quando': _agora.toIso8601String(), 'titulo': 'Pedido parado: pronto e sem estafeta (12 min)'}], 'dados': {'order_id': 'x1'}},
        {'id': 12, 'area': 'dinheiro', 'prioridade': 'P1', 'titulo': 'Pagamento estranho: achado da reconciliação', 'estado': 'com-a-claude', 'vezes': 1, 'chefe': 'financeiro', 'espera_danilo': true, 'ultima_vez': _agora.toIso8601String()},
        {'id': 13, 'area': 'estafeta', 'prioridade': 'P2', 'titulo': 'A app fecha sozinha', 'estado': 'fechado', 'vezes': 40, 'chefe': 'torre', 'ultima_vez': _agora.toIso8601String()},
      ],
    };

class _Fonte implements PainelNovoFonte {
  _Fonte({this.rpcs = true});
  final bool rpcs;
  final acoes = <String>[];
  Never _semRpc() => throw const PostgrestException(message: 'Could not find the function public.admin_painel_hoje', code: 'PGRST202');

  @override
  Future<Object?> hoje() async => rpcs ? _hojeJson() : _semRpc();
  @override
  Future<Object?> metricsV2() async => {'hoje': {'label': '23/12'}, 'semana': {'label': '21/12 a 27/12'}, 'alertas': {'acertos_pendentes': '1'}, 'dinheiro': {'receita_hoje': {'total_cents': 0}, 'receita_semana': {'total_cents': 396}}, 'entregas': {'em_curso': 1}, 'daily_orders': [{'date': '2026-12-22', 'count': 3}]};
  @override
  Future<Object?> casos(String? area, String estado) async => _casosJson();
  @override
  Future<Object?> casoAcao(int id, String acao, String? motivo) async {
    acoes.add('$acao:$id:${motivo ?? ''}');
    return {'ok': true, 'despacho_id': 777};
  }
  @override
  Future<Object?> fichaEstafeta(String userId) async => {'id': userId, 'nome': 'Rui Teste', 'tipo': 'estafeta', 'avaliacao': 4.5, 'avaliacoes': 2, 'semanas': [for (var i = 0; i < 12; i++) {'semana': '${i + 1}/10', 'quantos': i == 11 ? 3 : 0, 'tempo_min': 25, 'dinheiro_cents': 1500, 'cancelados': 0, 'recusas': 1}], 'cancelamentos': [], 'acertos': [{'semana': '14/12', 'saldo_cents': 6136, 'direcao': 'a pagar', 'estado': 'pendente'}], 'documentos': {'documento': true, 'iban': false}, 'casos': []};
  @override
  Future<Object?> fichaLoja(String restaurantId) async => {'id': restaurantId, 'nome': 'Jyosmi Sushi', 'tipo': 'loja', 'subtitulo': 'Sushi · parceira · aberta', 'avaliacao': 4.8, 'avaliacoes': 12,
        'semanas': [for (var i = 0; i < 12; i++) {'semana': '${i + 1}/10', 'quantos': [3, 5, 0, 4, 6, 2, 0, 7, 5, 4, 6, 8][i], 'tempo_min': [4, 3, 0, 5, 3, 6, 0, 2, 3, 4, 3, 2][i], 'dinheiro_cents': 2200 * [3, 5, 0, 4, 6, 2, 0, 7, 5, 4, 6, 8][i], 'cancelados': i == 5 ? 1 : 0, 'recusas': 0}],
        'cancelamentos': [{'id': 'p1', 'quando': _agora.toIso8601String(), 'motivo': 'Loja fechou mais cedo', 'quem': 'loja'}],
        'acertos': [{'semana': '14/12', 'saldo_cents': 18240, 'direcao': 'a pagar à loja', 'estado': 'pendente'}],
        'documentos': {'dono': true, 'atividade': true, 'iban': true, 'nif': true, 'estado': 'approved', 'horario': true}, 'casos': [],
        'extra': {'produtos_ativos': 41, 'produtos_sem_preco': 0, 'coming_soon': false}};
  @override
  Future<Object?> roboPerguntar(String agente, String pergunta) async => {'sabe': true, 'resposta': 'ok'};
  @override
  Future<Object?> roboQuota() async => {'pode_ia': false};
  @override
  Future<String> roboIa(String agente, String contexto, String pergunta) async => 'ia';
}

/// O servidor passa do tempo nas primeiras [falhas] leituras.
class _FonteLenta extends _Fonte {
  _FonteLenta(this.falhas);
  final int falhas;
  int leituras = 0;
  @override
  Future<Object?> hoje() async {
    leituras++;
    if (leituras <= falhas) throw const PostgrestException(message: 'canceling statement due to statement timeout', code: '57014');
    return _hojeJson();
  }
}

/// Os números só chegam quando o teste manda.
class _FonteEspera extends _Fonte {
  final porta = Completer<void>();
  @override
  Future<Object?> hoje() async {
    await porta.future;
    return _hojeJson();
  }
}

Future<void> _carregarFontes() async {
  try {
    final loader = FontLoader('Inter')..addFont(rootBundle.load('assets/fonts/Inter-VariableFont.ttf'));
    await loader.load();
  } catch (_) {}
  try {
    final sdk = Platform.environment['FLUTTER_ROOT'] ?? '';
    final f = File('$sdk/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
    if (sdk.isNotEmpty && f.existsSync()) {
      final bytes = f.readAsBytesSync();
      final loader = FontLoader('MaterialIcons')..addFont(Future.value(ByteData.view(bytes.buffer)));
      await loader.load();
    }
  } catch (_) {}
}

Future<void> _captura(WidgetTester tester, String nome) async {
  if (Platform.environment['PREDIO_CAPTURAS'] != '1') return;
  final boundary = tester.renderObject<RenderRepaintBoundary>(find.byType(RepaintBoundary).first);
  await tester.runAsync(() async {
    final img = await boundary.toImage(pixelRatio: 1);
    final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
    final f = File('.claude/.ai/missoes/painel-polir-2026-12-24/capturas/$nome.png');
    await f.parent.create(recursive: true);
    await f.writeAsBytes(bytes!.buffer.asUint8List());
  });
}

// O tema da Bora (verde, laranja, cinzentos), como na app: o tema por omissão punha roxos nas barras e nos chips.
Widget _app(Widget home) => RepaintBoundary(child: MaterialApp(debugShowCheckedModeBanner: false, theme: temaDados(BoraTema.v2Claro), home: home, routes: {'/admin/casos': (_) => const Scaffold(body: Text('rota casos'))}));

Future<void> _assentar(WidgetTester t) async {
  for (var i = 0; i < 5; i++) {
    await t.pump(const Duration(milliseconds: 120));
  }
}

void main() {
  test('Hoje: se a primeira leitura passar do tempo, tenta mais uma vez e mostra os números', () async {
    final f = _FonteLenta(1);
    final s = PainelNovoStore(fonte: f);
    await s.carregarHoje();
    expect(f.leituras, 2);
    expect(s.erro, isNull);
    expect(s.hoje, isNotNull);
  });

  test('Hoje: se falhar duas vezes, para e mostra o erro', () async {
    final f = _FonteLenta(5);
    final s = PainelNovoStore(fonte: f);
    await s.carregarHoje();
    expect(f.leituras, 2);
    expect(s.erro, isNotNull);
  });

  setUpAll(_carregarFontes);

  test('nenhuma entrada antiga se perde: todas as do registo estão no painel novo e a pesquisa acha cada uma pelo nome', () {
    final secoes = adminMenuSections();
    final todasAntigas = <AdminMenuItem>[for (final s in secoes) for (final i in s.items) ...[i, ...i.filhos]];
    final novas = painelNovoTodasAsEntradas(secoes);
    final idsNovas = novas.map((i) => i.id).toSet();
    expect(todasAntigas.length, greaterThan(200)); // o menu tinha 224 entradas a 23/12
    for (final i in todasAntigas) {
      expect(idsNovas, contains(i.id), reason: 'entrada ${i.id} perdeu-se no painel novo');
      expect(novas.where((n) => n.matches(i.title)).map((n) => n.id), contains(i.id), reason: 'a pesquisa "${i.title}" não acha ${i.id}');
    }
    final porArea = painelNovoPorArea(secoes);
    expect(porArea.keys.length, 6);
    for (final a in porArea.keys) {
      expect(entradasDaFrente(a, porArea[a]!).length, lessThanOrEqualTo(8), reason: 'área $a com mais de 8 à frente');
    }
    expect(porArea[kAreaPessoasLojas]!.map((i) => i.id), contains('clientes_enviar_notificacao')); // marketing entra em Pessoas e Lojas
    expect(entradasDaFrente(kAreaRobos, porArea[kAreaRobos]!).map((i) => i.id), contains('robos_casos_do_vigia'));
  });

  testWidgets('a 360 px: barra em baixo, Hoje com as 6 partes e os números do JSON; Pedidos com até 8 entradas e Ver tudo', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final store = PainelNovoStore(fonte: _Fonte());
    await tester.pumpWidget(_app(AdminPainelNovoScreen(store: store, secoes: adminMenuSections(), urgentes: const [])));
    await _assentar(tester);
    expect(find.byKey(const Key('painel-barra-baixo')), findsOneWidget);
    expect(find.byKey(const Key('painel-barra-lateral')), findsNothing);
    expect(find.byKey(const Key('hoje-precisa-casos_p0')), findsOneWidget);
    expect(find.text('2'), findsWidgets); // os 2 casos P0 do JSON
    expect(find.byKey(const Key('hoje-precisa-acertos')), findsNothing); // zero não aparece em "Precisa de você"
    expect(find.text('1 · Precisa de você'), findsOneWidget);
    expect(find.text('2 · Gráficos'), findsOneWidget); // os gráficos vêm logo a seguir
    expect(find.text('Ajustes'), findsOneWidget); // cabe numa linha na barra de baixo
    expect(find.text('Definições'), findsNothing);
    expect(find.text('Falar com o painel'), findsNothing); // botão redondo, só ícone
    await _captura(tester, 'painel-360-hoje');
    // O resto do Hoje fica abaixo dos gráficos: rolar até lá (a lista só constrói o que está à vista).
    final lista = find.byType(ListView).first;
    await tester.dragUntilVisible(find.textContaining('Jyosmi Sushi · a chamar estafeta'), lista, const Offset(0, -300));
    await _assentar(tester);
    expect(find.textContaining('há 7 min'), findsOneWidget);
    await tester.dragUntilVisible(find.text('12,34 €'), lista, const Offset(0, -300));
    await _assentar(tester);
    expect(find.text('3'), findsWidgets); // entregadores ligados
    expect(find.text('12,34 €'), findsOneWidget); // receita de hoje = 1234 cents
    expect(find.text('396,00 €'), findsOneWidget); // receita da semana
    await tester.dragUntilVisible(find.byKey(const Key('hoje-caso-area-estafeta')), lista, const Offset(0, -300));
    await _assentar(tester);
    expect(find.byKey(const Key('hoje-caso-area-estafeta')), findsOneWidget);

    await tester.tap(find.text('Pedidos'));
    await _assentar(tester);
    expect(find.byType(Card).evaluate().length, lessThanOrEqualTo(8));
    await tester.dragUntilVisible(find.byKey(const Key('area-ver-tudo-pedidos')), find.byType(ListView).first, const Offset(0, -250));
    await _assentar(tester);
    expect(find.byKey(const Key('area-ver-tudo-pedidos')), findsOneWidget);
    await _captura(tester, 'painel-360-pedidos');
    expect(tester.takeException(), isNull);
  });

  testWidgets('27/12: no Hoje, pedido ao vivo, contadores e dinheiro são tocáveis e vão para o sítio certo', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final idas = <String>[];
    await tester.pumpWidget(MaterialApp(
      theme: temaDados(BoraTema.v2Claro),
      home: AdminPainelNovoScreen(store: PainelNovoStore(fonte: _Fonte()), secoes: adminMenuSections(), urgentes: const []),
      onGenerateRoute: (r) {
        idas.add(r.name!);
        return MaterialPageRoute<void>(settings: r, builder: (_) => const Scaffold(body: Text('destino')));
      },
    ));
    await _assentar(tester);

    Future<void> tocar(Finder alvo, String rota) async {
      await tester.dragUntilVisible(alvo, find.byType(ListView).first, const Offset(0, -200));
      await tester.ensureVisible(alvo);
      await _assentar(tester);
      await tester.tap(alvo);
      await _assentar(tester);
      expect(idas.last, rota);
      tester.state<NavigatorState>(find.byType(Navigator).first).pop();
      await _assentar(tester);
    }

    await tocar(find.byKey(const Key('hoje-grafico-pedidos')), '/admin/orders');
    await tocar(find.byKey(const Key('hoje-grafico-tempo')), '/admin/orders');
    await tocar(find.textContaining('Jyosmi Sushi · a chamar estafeta'), '/admin/orders/abc12345-0000');
    await tocar(find.byKey(const Key('hoje-numero-Entregadores ligados')), '/admin/drivers');
    await tocar(find.byKey(const Key('hoje-numero-Lojas abertas')), '/admin/parceiros');
    // Dinheiro abre as Contas claras (a 27/12 abria a Receita do Dia, de cozinha).
    for (final chave in ['hoje-numero-Hoje', 'hoje-numero-Esta semana', 'hoje-grafico-receita']) {
      final alvo = find.byKey(Key(chave));
      final sobe = chave == 'hoje-grafico-receita';
      await tester.dragUntilVisible(alvo, find.byType(ListView).first, Offset(0, sobe ? 200 : -200));
      await tester.ensureVisible(alvo);
      await _assentar(tester);
      await tester.tap(alvo);
      await _assentar(tester);
      expect(find.byType(AdminExtratoDonoScreen), findsOneWidget, reason: chave);
      tester.state<NavigatorState>(find.byType(Navigator).first).pop();
      await _assentar(tester);
    }
  });

  testWidgets('a 1280 px: barra lateral; Robôs traz os casos embutidos; Definições tem o botão de voltar', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var voltou = false;
    final store = PainelNovoStore(fonte: _Fonte());
    await tester.pumpWidget(_app(AdminPainelNovoScreen(store: store, secoes: adminMenuSections(), urgentes: const [], aoVoltarAoPainelDeSempre: () => voltou = true)));
    await _assentar(tester);
    expect(find.byKey(const Key('painel-barra-lateral')), findsOneWidget);
    expect(find.byKey(const Key('painel-dono-conversa')), findsOneWidget);
    await _captura(tester, 'painel-1280-hoje');
    await tester.tap(find.text('Pedidos'));
    await _assentar(tester);
    await _captura(tester, 'painel-1280-pedidos');
    await tester.tap(find.text('Robôs'));
    await _assentar(tester);
    expect(find.byKey(const ValueKey('caso-11')), findsOneWidget);
    await _captura(tester, 'painel-1280-robos-casos');
    await tester.tap(find.text('Ajustes'));
    await _assentar(tester);
    await tester.ensureVisible(find.byKey(const Key('painel-voltar-ao-de-sempre')));
    await tester.tap(find.byKey(const Key('painel-voltar-ao-de-sempre')));
    expect(voltou, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('26/12: encomenda por telefone no topo do Hoje, mesmo a carregar, e chama o estafeta dali', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    expect(kCartoesUrgentesPainel.whereType<EncomendasTelefoneAguardarCard>(), hasLength(1));
    final chamadas = <String>[];
    final agora = DateTime.now().toUtc();
    final cartao = EncomendasTelefoneAguardarCard(
      som: () {},
      rpc: (f, p) async {
        chamadas.add(f);
        if (f == 'admin_chamar_estafeta_ja') return {'ok': true, 'chamado_as': '18:39'};
        return {
          'agora': agora.toIso8601String(),
          'pedidos': [
            if (!chamadas.contains('admin_chamar_estafeta_ja'))
              {'order_id': 'fuku-1', 'loja': 'Fuku Sushi', 'cliente': 'Ana', 'criado_em': agora.toIso8601String(), 'chama_estafeta_as': agora.add(const Duration(minutes: 15)).toIso8601String()},
          ],
        };
      },
    );
    final fonte = _FonteEspera();
    final store = PainelNovoStore(fonte: fonte);
    addTearDown(store.dispose);
    await tester.pumpWidget(_app(AdminPainelNovoScreen(store: store, secoes: adminMenuSections(), urgentes: [cartao])));
    await tester.pump();
    // Os números ainda não chegaram e o cartão já lá está.
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('Fuku Sushi'), findsOneWidget);
    fonte.porta.complete();
    await tester.pump();
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('Fuku Sushi'), findsOneWidget);
    expect(find.text('Encomendei à loja').hitTestable(), findsOneWidget);
    expect(tester.getTopLeft(find.byType(EncomendasTelefoneAguardarCard)).dy, lessThan(100));
    await tester.tap(find.text('Chamar estafeta já'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Chamar já'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(chamadas.where((c) => c == 'admin_chamar_estafeta_ja'), hasLength(1));
    expect(find.text('Fuku Sushi'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('sem a função admin_painel_hoje no servidor: modo de reserva com o que o painel de sempre dá', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final store = PainelNovoStore(fonte: _Fonte(rpcs: false));
    await tester.pumpWidget(_app(AdminPainelNovoScreen(store: store, secoes: adminMenuSections(), urgentes: const [])));
    await _assentar(tester);
    expect(store.hoje!.modoReserva, isTrue);
    expect(find.textContaining('admin_painel_hoje ainda não está no servidor'), findsOneWidget);
    expect(find.byKey(const Key('hoje-precisa-acertos')), findsOneWidget);
    await tester.dragUntilVisible(find.text('3,96 €'), find.byType(ListView).first, const Offset(0, -300));
    await _assentar(tester);
    expect(find.text('3,96 €'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('casos: lista por prioridade, ficha com história, manda consertar e ignorar com motivo chamam a função', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final fonte = _Fonte();
    final store = PainelNovoStore(fonte: fonte);
    await tester.pumpWidget(_app(AdminCasosScreen(store: store)));
    await _assentar(tester);
    expect(find.byKey(const ValueKey('caso-11')), findsOneWidget);
    expect(find.text('Urgente'), findsWidgets); // sem códigos P0/P1 para quem lê
    expect(find.text('P0'), findsNothing);
    expect(find.textContaining('à sua espera'), findsWidgets);
    await _captura(tester, 'casos-360');
    await tester.tap(find.byKey(const ValueKey('caso-11')));
    await _assentar(tester);
    expect(find.textContaining('Pedido parado: pronto e sem estafeta (12 min)'), findsOneWidget); // história
    await _captura(tester, 'casos-360-ficha');
    await tester.tap(find.byKey(const Key('caso-consertar')));
    await _assentar(tester);
    await tester.enterText(find.byType(TextField).last, 'vai lá');
    await tester.tap(find.text('Salvar'));
    await _assentar(tester);
    expect(fonte.acoes, contains('consertar:11:vai lá'));
    await tester.tap(find.byKey(const ValueKey('caso-12')));
    await _assentar(tester);
    await tester.tap(find.byKey(const Key('caso-ignorar')));
    await _assentar(tester);
    await tester.enterText(find.byType(TextField).last, 'falso alarme');
    await tester.tap(find.text('Salvar'));
    await _assentar(tester);
    expect(fonte.acoes, contains('ignorar:12:falso alarme'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('ficha do estafeta com poucos dados: números sem percentagens, 12 semanas, acertos só leitura', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final ficha = Ficha.deJson(await _Fonte().fichaEstafeta('u1'), tipo: 'estafeta');
    expect(ficha.semanas.length, 12);
    expect(ficha.totalPeriodo, 3);
    expect(ficha.poucosDados, isTrue);
    await tester.pumpWidget(_app(Scaffold(body: FichaCorpo(ficha: ficha))));
    await _assentar(tester);
    expect(find.byKey(const Key('ficha-poucos-dados')), findsOneWidget);
    expect(find.textContaining('%'), findsNothing); // sem percentagens com poucos dados
    expect(find.text('Rui Teste'), findsOneWidget);
    expect(find.textContaining('61,36 €'), findsOneWidget);
    await _captura(tester, 'ficha-estafeta-360');
    expect(tester.takeException(), isNull);
  });

  testWidgets('ficha da loja com 12 semanas: semanas sem pedidos não têm ponto na linha de tempo; capturas a 360 e 1280', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final ficha = Ficha.deJson(await _Fonte().fichaLoja('r1'), tipo: 'loja');
    expect(ficha.semanas.length, 12);
    expect(ficha.semanas.where((s) => s.quantos == 0).length, 2);
    expect(ficha.poucosDados, isFalse);
    await tester.pumpWidget(_app(Scaffold(body: FichaCorpo(ficha: ficha))));
    await _assentar(tester);
    expect(find.text('Jyosmi Sushi'), findsOneWidget);
    expect(find.text('Semanas sem entregas ficam em branco.'), findsOneWidget);
    await _captura(tester, 'ficha-loja-360');
    tester.view.physicalSize = const Size(1280, 800);
    await _assentar(tester);
    await _captura(tester, 'ficha-loja-1280');
    expect(tester.takeException(), isNull);
  });

  testWidgets('a 1280 px: ficha do estafeta e casos (capturas)', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final ficha = Ficha.deJson(await _Fonte().fichaEstafeta('u1'), tipo: 'estafeta');
    await tester.pumpWidget(_app(Scaffold(body: FichaCorpo(ficha: ficha))));
    await _assentar(tester);
    await _captura(tester, 'ficha-estafeta-1280');
    final store = PainelNovoStore(fonte: _Fonte());
    await tester.pumpWidget(_app(AdminCasosScreen(store: store)));
    await _assentar(tester);
    expect(find.text('Importante'), findsWidgets);
    await _captura(tester, 'casos-1280');
    expect(tester.takeException(), isNull);
  });

  test('o Hoje lê os números tal e qual o JSON (prova de igualdade com o SELECT)', () {
    final h = PainelHoje.deJson(_hojeJson());
    expect(h.receitaHojeCents, 1234);
    expect(h.receitaSemanaCents, 39600);
    expect(h.estafetasLigados, 3);
    expect(h.lojasAbertas, 5);
    expect(h.casosAbertos, 5);
    expect(h.precisaDeTi.length, 1); // o de zero sai
    expect(h.precisaDeTi.first.titulo, 'Casos urgentes (dinheiro ou pedido em risco)'); // PT-BR, sem P0
    expect(h.tempoPorSemana.first.semDados, isFalse);
    expect(h.pedidosPorDia.length, 30);
    expect(h.receitaPorSemana.length, 12);
    expect(h.tempoPorSemana.last.valor, 31);
  });
}
