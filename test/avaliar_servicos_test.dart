// Avaliar Lavagem, Limpeza e Casa (missão avaliar-gorjeta-servicos-2026-12-25).
//
// Cicatriz: a 25/12/2026 uma cliente real, com o carro entregue, escreveu "N
// sei onde dá estrela". As estrelas só existiam dentro da caixa de "fechar
// pedido", no fundo do ecrã, e com o pedido fechado já não havia caminho.
import 'package:bora_app/models/carwash_models.dart';
import 'package:bora_app/models/casa_models.dart';
import 'package:bora_app/models/order_model.dart';
import 'package:bora_app/models/servico_acabado.dart';
import 'package:bora_app/screens/client/avaliar_servico_screen.dart';
import 'package:bora_app/screens/client/carwash/carwash_tracking_screen.dart';
import 'package:bora_app/screens/orders_screen.dart';
import 'package:bora_app/services/tip_service.dart';
import 'package:bora_app/stores/carwash_store.dart';
import 'package:bora_app/stores/servicos_acabados_store.dart';
import 'package:bora_app/utils/minhas_reservas.dart';
import 'package:bora_app/widgets/servicos_acabados.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> _linha(String categoria, String id,
        {String estado = 'concluido',
        int? nota,
        String quando = '2026-12-24T18:34:00Z'}) =>
    {
      'categoria': categoria,
      'id': id,
      'titulo': categoria == 'casa' ? 'Montar estante' : null,
      'profissional': 'Rui',
      'estado': estado,
      'quando': quando,
      'total_cents': 2500,
      'payment_method': 'cash',
      'nota': nota,
      'comentario': null,
      'pode_avaliar': nota == null && estado != 'cancelado',
      'gorjeta_cents': null,
    };

/// Servidor de brincar com as regras do `servico_avaliar`: só acabados, uma
/// nota por pedido, e avaliar fecha o que estava por confirmar.
class _Servidor {
  _Servidor(this.linhas);
  final List<Map<String, dynamic>> linhas;
  final chamadas = <(String, Map<String, dynamic>)>[];
  bool semRede = false;

  Future<dynamic> rpc(String fn, Map<String, dynamic> p) async {
    chamadas.add((fn, p));
    if (semRede) throw Exception('sem rede');
    if (fn == 'cliente_servicos_acabados') {
      return [for (final l in linhas) Map<String, dynamic>.from(l)];
    }
    final l = linhas.firstWhere((l) => l['id'] == p['p_id'],
        orElse: () => throw Exception('sem_permissao'));
    if (l['estado'] == 'cancelado') throw Exception('estado_invalido');
    if (l['nota'] != null) throw Exception('ja_avaliado');
    l['nota'] = p['p_nota'];
    l['comentario'] = p['p_comentario'];
    l['estado'] = 'concluido';
    l['pode_avaliar'] = false;
    return {'ok': true};
  }

  int get avaliacoes => chamadas.where((c) => c.$1 == 'servico_avaliar').length;
}

class _Lavagens extends CarwashStore {
  _Lavagens(this._b);
  final CarwashBooking _b;
  @override
  CarwashBooking? get tracked => _b;
  @override
  Future<void> refreshTracked() async {}
}

CarwashBooking _lavagem(String status,
        {int? rating, String when = 'now', String pagamento = 'held'}) =>
    CarwashBooking.fromSupabase({
      'id': 'l1',
      'client_user_id': 'cli',
      'service_type': 'exterior',
      'status': status,
      'when_mode': when,
      'scheduled_at': '2026-12-28T10:00:00Z',
      'payment_method': 'mbway',
      'payment_status': pagamento,
      'address_street': 'Rua Teste',
      'total_cents': 2500,
      'rating': rating,
      'created_at': '2026-12-24T10:00:00Z',
    });

Future<ServicosAcabadosStore> _store(_Servidor srv) async {
  final s = ServicosAcabadosStore(rpc: srv.rpc, uid: () => 'cli');
  await s.carregar();
  return s;
}

Future<void> _montar(
    WidgetTester tester, ServicosAcabadosStore store, Widget corpo,
    {CarwashStore? lavagens}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MultiProvider(
    providers: [
      ChangeNotifierProvider<ServicosAcabadosStore>.value(value: store),
      if (lavagens != null)
        ChangeNotifierProvider<CarwashStore>.value(value: lavagens),
    ],
    child: MaterialApp(home: corpo),
  ));
  await tester.pump();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('Store dos serviços acabados', () {
    for (final (estado, nome) in [
      ('por_confirmar', 'acabado por confirmar'),
      ('concluido', 'já fechado (à mão ou sozinho)'),
    ]) {
      for (final cat in ['lavagem', 'limpeza', 'casa']) {
        test('$cat $nome: avalia-se uma vez', () async {
          final srv = _Servidor([_linha(cat, 'x', estado: estado)]);
          final store = await _store(srv);
          expect(store.porAvaliar.single.id, 'x');
          await store.avaliar(cat, 'x', 4, comentario: 'bom');
          expect(store.porAvaliar, isEmpty);
          expect(store.procurar(cat, 'x')!.nota, 4);
          expect(srv.chamadas.last.$2, {
            'p_categoria': cat,
            'p_id': 'x',
            'p_nota': 4,
            'p_comentario': 'bom',
          });
          await expectLater(
              store.avaliar(cat, 'x', 5), throwsA(predicate(erroJaAvaliado)));
          expect(store.procurar(cat, 'x')!.nota, 4);
        });
      }
    }

    test('"Agora não" esconde o cartão, sobrevive ao reinício e deixa avaliar',
        () async {
      final srv = _Servidor([_linha('lavagem', 'x')]);
      final store = await _store(srv);
      await store.agoraNao('lavagem', 'x');
      expect(store.porAvaliar, isEmpty);
      final outra = await _store(srv);
      expect(outra.porAvaliar, isEmpty);
      expect(outra.lista.single.podeAvaliar, isTrue);
    });

    test('falha de rede não apaga o histórico; outra conta não o vê', () async {
      final srv = _Servidor([_linha('casa', 'x')]);
      String? uid = 'cli';
      final store = ServicosAcabadosStore(rpc: srv.rpc, uid: () => uid);
      await store.carregar();
      srv.semRede = true;
      await store.carregar();
      expect(store.lista, hasLength(1));
      uid = 'outro';
      expect(store.lista, isEmpty);
    });

    test('os erros dizem-se por palavras', () {
      expect(
          textoErroAvaliar(Exception('ja_avaliado')), contains('Já avaliaste'));
      expect(
          textoErroAvaliar(Exception('estado_invalido')), contains('acabar'));
      expect(textoErroAvaliar(Exception('x')), contains('tenta outra vez'));
    });
  });

  group('Ecrã de avaliação', () {
    testWidgets('envia as estrelas e o comentário, e fecha', (tester) async {
      final srv = _Servidor([_linha('lavagem', 'x', estado: 'por_confirmar')]);
      final store = await _store(srv);
      await _montar(
          tester,
          store,
          // Como na app: a página de baixo tem Scaffold, é lá que fica o "Obrigado".
          Scaffold(
              body: Builder(
                  builder: (c) => TextButton(
                      onPressed: () => AvaliarServicoScreen.abrir(c,
                          categoria: 'lavagem', id: 'x', porConfirmar: true),
                      child: const Text('abrir')))));
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
      expect(find.text('Como correu a lavagem?'), findsOneWidget);
      expect(find.textContaining('o pedido fica fechado'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('avaliar-estrela-3')));
      await tester.enterText(find.byType(TextField), 'demorou');
      await tester.tap(find.byKey(const Key('avaliar_enviar')));
      await tester.pumpAndSettle();
      final p = srv.chamadas.firstWhere((c) => c.$1 == 'servico_avaliar').$2;
      expect((p['p_nota'], p['p_comentario']), (3, 'demorou'));
      expect(find.text('Obrigado pela avaliação!'), findsOneWidget);
      expect(find.byType(AvaliarServicoScreen), findsNothing);
    });

    testWidgets('sem rede: di-lo e deixa tentar outra vez', (tester) async {
      final srv = _Servidor([_linha('casa', 'x')]);
      final store = await _store(srv);
      srv.semRede = true;
      await _montar(tester, store,
          const AvaliarServicoScreen(categoria: 'casa', id: 'x'));
      await tester.tap(find.byKey(const Key('avaliar_enviar')));
      await tester.pump();
      await tester.pump();
      expect(find.textContaining('tenta outra vez'), findsOneWidget);
      srv.semRede = false;
      await tester.tap(find.byKey(const Key('avaliar_enviar')));
      await tester.pump();
      expect(srv.avaliacoes, 2);
      await tester.pumpAndSettle();
    });
  });

  group('Gorjeta no ecrã de avaliação', () {
    Future<(_Servidor, List<(int, String)>)> abrir(WidgetTester tester,
        {List<bool> respostas = const [true], String pago = 'cash'}) async {
      final srv =
          _Servidor([_linha('limpeza', 'x')..['payment_method'] = pago]);
      final cobradas = <(int, String)>[];
      final store = await _store(srv);
      await _montar(
          tester,
          store,
          Builder(
              builder: (c) => TextButton(
                  onPressed: () => Navigator.of(c).push(MaterialPageRoute<bool>(
                      builder: (_) => AvaliarServicoScreen(
                            categoria: 'limpeza',
                            id: 'x',
                            gorjetaLigada: () async => true,
                            cobrar: (cents, metodo) async {
                              cobradas.add((cents, metodo));
                              return TipResult(
                                  respostas[cobradas.length - 1], 'resposta');
                            },
                          ))),
                  child: const Text('abrir'))));
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
      return (srv, cobradas);
    }

    Future<void> tocar(WidgetTester tester, Finder f) async {
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    testWidgets('serviço pago em dinheiro: escolhe cartão ou MB WAY',
        (tester) async {
      final (srv, cobradas) = await abrir(tester);
      expect(find.byKey(const Key('gorjeta_metodo')), findsNothing);
      await tocar(tester, find.text('€2'));
      await tocar(tester, find.text('Cartão'));
      await tocar(tester, find.byKey(const Key('avaliar_enviar')));
      expect(srv.avaliacoes, 1);
      expect(cobradas, [(200, 'card')]);
      expect(find.byType(AvaliarServicoScreen), findsNothing);
    });

    testWidgets('nota já gravada (resposta perdida): a gorjeta segue na mesma',
        (tester) async {
      final (srv, cobradas) = await abrir(tester);
      srv.linhas.single['nota'] = 5;
      await tocar(tester, find.text('€2'));
      await tocar(tester, find.byKey(const Key('avaliar_enviar')));
      expect(cobradas, [(200, 'mbway')]);
      expect(find.byType(AvaliarServicoScreen), findsNothing);
    });

    testWidgets('sem gorjeta não cobra nada', (tester) async {
      final (srv, cobradas) = await abrir(tester);
      await tocar(tester, find.byKey(const Key('avaliar_enviar')));
      expect((srv.avaliacoes, cobradas.length), (1, 0));
    });

    testWidgets('cobrança falhada: a nota fica e tenta-se só a gorjeta',
        (tester) async {
      final (srv, cobradas) =
          await abrir(tester, respostas: [false, true], pago: 'card');
      await tocar(tester, find.text('€1'));
      await tocar(tester, find.byKey(const Key('avaliar_enviar')));
      expect(find.text('A tua avaliação já ficou guardada.'), findsOneWidget);
      expect(find.text('Enviar gorjeta'), findsOneWidget);
      await tocar(tester, find.byKey(const Key('avaliar_enviar')));
      expect(srv.avaliacoes, 1, reason: 'a nota não se manda outra vez');
      expect(cobradas, [(100, 'card'), (100, 'card')]);
      expect(find.byType(AvaliarServicoScreen), findsNothing);
    });
  });

  group('Lavagem: "Avaliar" vê-se sem descer a página', () {
    for (final estado in ['delivered', 'completed']) {
      testWidgets(estado, (tester) async {
        final store = await _store(_Servidor([]));
        await _montar(tester, store, const CarwashTrackingScreen(),
            lavagens: _Lavagens(_lavagem(estado)));
        final botao = find.byKey(const Key('avaliar_topo'));
        expect(botao, findsOneWidget);
        expect(tester.getRect(botao).bottom, lessThan(844 / 2));
      });
    }

    testWidgets('já avaliada mostra a nota; em curso não pede', (tester) async {
      final store = await _store(_Servidor([]));
      await _montar(tester, store, const CarwashTrackingScreen(),
          lavagens: _Lavagens(_lavagem('completed', rating: 4)));
      expect(find.byKey(const Key('avaliar_topo')), findsNothing);
      expect(find.text('A tua avaliação: 4 de 5'), findsOneWidget);
      await _montar(tester, store, const CarwashTrackingScreen(),
          lavagens: _Lavagens(_lavagem('in_progress')));
      expect(find.byKey(const Key('avaliar_topo')), findsNothing);
    });
  });

  testWidgets('cartões "Por avaliar" e histórico', (tester) async {
    final srv = _Servidor([
      _linha('lavagem', 'a'),
      _linha('limpeza', 'b', nota: 5),
      _linha('casa', 'c', estado: 'cancelado'),
    ]);
    final store = await _store(srv);
    await _montar(
        tester,
        store,
        Scaffold(
          body: Consumer<ServicosAcabadosStore>(
            builder: (_, s, __) => ListView(children: [
              if (s.porAvaliar.isNotEmpty)
                CartoesPorAvaliar(servicos: s.porAvaliar),
              for (final x in s.lista) ServicoAcabadoCartao(servico: x),
            ]),
          ),
        ));
    expect(find.byKey(const ValueKey('por-avaliar-a')), findsOneWidget);
    expect(find.text('Montar estante'), findsOneWidget);
    expect(find.text('5 de 5'), findsOneWidget);
    // Cartão + histórico da lavagem; os outros dois não pedem nota.
    expect(find.text('Avaliar'), findsNWidgets(2));
    await tester.tap(find.text('Agora não'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('por-avaliar-a')), findsNothing);
    expect(find.text('Avaliar'), findsOneWidget);
  });

  test('pedidos e serviços numa lista só, por data', () {
    OrderModel pedido(String id, String em) => OrderModel.fromSupabase({
          'id': id,
          'status': 'delivered',
          'created_at': em,
        });
    final servicos = [
      ServicoAcabado.fromMap(
          _linha('casa', 's1', quando: '2026-12-23T12:00:00Z'))!,
      ServicoAcabado.fromMap(
          _linha('lavagem', 's2', quando: '2026-12-25T12:00:00Z'))!,
    ];
    final linhas = juntarPedidosEServicos([
      pedido('p1', '2026-12-24T12:00:00Z'),
      pedido('p2', '2026-12-22T12:00:00Z'),
    ], servicos);
    expect(linhas.map((l) => l is OrderModel ? l.id : (l as ServicoAcabado).id),
        ['s2', 'p1', 's1', 'p2']);
  });

  test('Reservas: lavagem e Casa com hora marcada', () {
    final r = juntarReservas(
      agora: DateTime.utc(2026, 12, 25),
      lavagens: [_lavagem('accepted', when: 'later'), _lavagem('accepted')],
      casas: [
        CasaPedido.fromJson(const {
          'id': 'c1',
          'estado': 'confirmado',
          'servico_nome': 'Montar estante',
          'scheduled_at': '2026-12-24T10:00:00Z',
          'payment_method': 'cash',
        }),
      ],
    );
    expect(r.proximas.single.tipo, TipoReserva.lavagem);
    expect(r.proximas.single.pagamento, PagamentoReserva.pago);
    expect(r.passadas.single.tipo, TipoReserva.casa);
    expect(r.passadas.single.estado, EstadoReserva.concluida);
  });
}
