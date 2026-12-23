// Missão predio-bora-2026-12-23 (bloco 3): o prédio no painel, a 360 e a 1280 px, com fonte falsa (sem rede).
// Guarda capturas em .claude/.ai/missoes/predio-bora-2026-12-23/capturas/ quando PREDIO_CAPTURAS=1.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:bora_app/models/predio_bora_model.dart';
import 'package:bora_app/screens/admin/admin_predio_screen.dart';
import 'package:bora_app/stores/predio_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

final _agora = DateTime.utc(2026, 12, 23, 16, 0);

/// A luz "a trabalhar" pisca sem parar: pumpAndSettle nunca assenta. Avança o relógio um bocado.
Future<void> _assentar(WidgetTester t) async {
  for (var i = 0; i < 6; i++) {
    await t.pump(const Duration(milliseconds: 150));
  }
}

class _Fonte implements PredioFonte {
  _Fonte({this.rpcInstalada = true});
  final bool rpcInstalada;
  final acoes = <String>[];

  Map<String, dynamic> _lugar(String agente, String estado, int andar, {String? chefe, bool acesa = true, Map<String, dynamic>? tarefa}) => {
        'agente': agente, 'nome': agente, 'chefe': chefe, 'papel': 'Faz coisas de $agente', 'fase': 'contratado', 'estado': estado,
        'sala_acesa': acesa, 'ultimo_sinal': _agora.subtract(const Duration(minutes: 20)).toIso8601String(), 'fonte_sinal': 'corridas',
        'ligado': true, 'computador': 'vps', 'substituto': 'alguem', 'teto_dia_eur': 0.2, 'corridas_7d': 3, 'falhas_7d': 1,
        'chumbos_fiscal_7d': 0, 'na_fila': 1, 'custo_7d_eur': 0.12, 'custo_7d_usd': 0, 'sinais_24h': 2, 'tarefa': tarefa,
      };

  @override
  Future<Object?> estado() async {
    if (!rpcInstalada) throw const PostgrestException(message: 'Could not find the function public.admin_predio_estado', code: 'PGRST202');
    return {
      'lido_em': _agora.toIso8601String(),
      'totais': {'lugares': 6, 'a_trabalhar': 1, 'acesas_24h': 4, 'sem_sinal': 1, 'desligados': 0, 'vagas': 1, 'em_entrevista': 0, 'em_estagio': 0},
      'andares': [
        {'andar': 10, 'nome': 'Direção', 'acesa': true, 'a_trabalhar': false, 'lugares': [_lugar('claude-ai', 'a-espera', 10), _lugar('emerson', 'acabou-ha-pouco', 10, chefe: 'claude-ai')]},
        {'andar': 4, 'nome': 'Entregas e serviços', 'acesa': true, 'a_trabalhar': true, 'lugares': [
          _lugar('torre', 'a-trabalhar', 4, chefe: 'emerson', tarefa: {'id': 2966, 'titulo': 'Pedido sem estafeta', 'estado': 'executando', 'origem': 'evento', 'inicio': _agora.toIso8601String()}),
          _lugar('apoio-estafeta', 'parado', 4, chefe: 'torre', acesa: false),
        ]},
        {'andar': 1, 'nome': 'RH e estágio', 'acesa': false, 'a_trabalhar': false, 'lugares': [{..._lugar('contratador', 'vaga', 1, acesa: false), 'fase': 'vaga'}]},
        {'andar': 0, 'nome': 'Casa das máquinas', 'acesa': false, 'a_trabalhar': false, 'lugares': [{..._lugar('vps', 'sem-sinal', 0, acesa: false), 'fonte_sinal': 'maquina', 'ultimo_sinal': null}]},
      ],
    };
  }

  @override
  Future<Object?> caminho(int despachoId) async => {
        'despacho': {'id': despachoId, 'origem': 'claude-ai', 'para': 'emerson', 'titulo': 'Pedido sem estafeta', 'estado': 'feita', 'auditada': true, 'resultado': 'Estafeta chamado', 'prova': 'agentes_corridas: torre, 1200 ms'},
        'passos': [
          {'n': 1, 'agente': 'emerson', 'quando': _agora.toIso8601String(), 'ok': true, 'ms': 300, 'resultado': 'repartiu para a torre'},
          {'n': 2, 'agente': 'torre', 'quando': _agora.toIso8601String(), 'ok': true, 'ms': 1200, 'resultado': 'chamou o estafeta'},
        ],
      };

  @override
  Future<List<Map<String, dynamic>>> agentes() async => [
        {'agente': 'torre', 'ligado': true, 'departamento': 'operacao', 'papel': 'Torre', 'computador': 'vps', 'arquivado': false, 'ultima_corrida': _agora.subtract(const Duration(hours: 2)).toIso8601String()},
        {'agente': 'fiscal', 'ligado': true, 'departamento': 'operacao', 'papel': 'Fiscal', 'computador': 'vps', 'arquivado': false, 'ultima_corrida': _agora.subtract(const Duration(days: 9)).toIso8601String()},
        {'agente': 'agenda', 'ligado': false, 'departamento': 'administracao', 'papel': 'Agenda', 'computador': 'vps', 'arquivado': true},
      ];

  @override
  Future<List<Map<String, dynamic>>> corridas7d() async => [
        {'agente': 'torre', 'ok': null, 'quando': _agora.subtract(const Duration(minutes: 3)).toIso8601String(), 'custo_eur': 0.01},
        {'agente': 'torre', 'ok': true, 'quando': _agora.subtract(const Duration(hours: 2)).toIso8601String(), 'custo_eur': 0.02},
      ];

  @override
  Future<List<Map<String, dynamic>>> despachos30d() async => [
        {'id': 1, 'para': 'torre', 'origem': 'evento', 'titulo': 'Pedido parado', 'estado': 'executando', 'iniciada_em': _agora.toIso8601String(), 'created_at': _agora.toIso8601String()},
      ];

  @override
  Future<List<Map<String, dynamic>>> maquinas() async => [{'nome': 'vps', 'ultima_vez': '2026-09-07T22:19:07Z'}, {'nome': 'pc', 'ultima_vez': _agora.toIso8601String()}];

  @override
  Future<List<Map<String, dynamic>>> despachoComCorridas(int despachoId) async => [];

  @override
  Future<void> ligar(String agente, bool ligado, String motivo) async => acoes.add('ligar:$agente:$ligado:$motivo');

  @override
  Future<int> darTarefa(String agente, String titulo, String tarefa) async {
    acoes.add('tarefa:$agente:$titulo');
    return 77;
  }

  @override
  Future<void> gravarAgente(String agente, Map<String, dynamic> campos) async => acoes.add('gravar:$agente:$campos');
}

Future<void> _carregarInter() async {
  try {
    final loader = FontLoader('Inter')..addFont(rootBundle.load('assets/fonts/Inter-VariableFont.ttf'));
    await loader.load();
  } catch (_) {
    // sem a fonte, o teste continua (as capturas ficam com a fonte de teste)
  }
  // Ícones do Material (só para as capturas ficarem legíveis; sem eles aparecem quadrados)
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
    final f = File('.claude/.ai/missoes/predio-bora-2026-12-23/capturas/$nome.png');
    await f.parent.create(recursive: true);
    await f.writeAsBytes(bytes!.buffer.asUint8List());
  });
}

Widget _app(PredioStore store) => RepaintBoundary(
      child: MaterialApp(
        theme: ThemeData(fontFamily: 'Inter', useMaterial3: true),
        home: AdminPredioScreen(store: store),
      ),
    );

/// Carrega num botão da folha (rolável) pelo onPressed: o centro do botão pode estar fora do ecrã a 360 px.
void _carregar(WidgetTester tester, String rotulo) {
  final b = tester.widget<ButtonStyleButton>(find.ancestor(of: find.text(rotulo), matching: find.byWidgetPredicate((w) => w is ButtonStyleButton)).first);
  b.onPressed!();
}

void main() {
  setUpAll(_carregarInter);

  testWidgets('a 360 px: andares, elevador, salas e totais, sem andar para o lado', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final fonte = _Fonte();
    final store = PredioStore(fonte: fonte, agora: () => _agora);
    await tester.pumpWidget(_app(store));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Prédio da Bora'), findsOneWidget);
    expect(find.text('Direção'), findsOneWidget);
    expect(find.text('Entregas e serviços'), findsOneWidget);
    expect(find.byKey(const Key('sala-torre')), findsOneWidget);
    expect(find.byKey(const Key('elevador-10')), findsOneWidget);
    expect(find.text('1 a trabalhar'), findsOneWidget);
    expect(find.text('4 acesos 24 h'), findsOneWidget);
    expect(find.text('1 sem sinal'), findsOneWidget);
    expect(find.textContaining('RH: 1 vaga'), findsOneWidget);
    await _captura(tester, 'predio-360');

    // elevador leva ao andar 0
    await tester.tap(find.byKey(const Key('elevador-0')));
    await _assentar(tester);
    expect(find.text('Casa das máquinas'), findsOneWidget);

    // tocar na sala da torre abre a ficha com a tarefa atual e os botões
    await tester.tap(find.byKey(const Key('sala-torre')));
    await _assentar(tester);
    expect(find.textContaining('Tarefa atual', findRichText: true), findsOneWidget);
    expect(find.textContaining('#2966', findRichText: true), findsOneWidget);
    expect(find.text('Desligar'), findsOneWidget);
    expect(find.text('Dar tarefa'), findsOneWidget);
    expect(find.text('Trocar substituto'), findsOneWidget);
    expect(find.text('Mandar para estágio'), findsOneWidget);
    await _captura(tester, 'predio-360-sala-torre');

    // seguir este trabalho → caminho com as estações
    _carregar(tester, 'Seguir este trabalho');
    await _assentar(tester);
    expect(find.textContaining('Trabalho #2966'), findsOneWidget);
    expect(find.text('claude-ai'), findsWidgets);
    expect(find.text('fiscal'), findsOneWidget);
    await _captura(tester, 'predio-360-caminho');
    await tester.tapAt(const Offset(10, 10)); // fecha a folha
    await _assentar(tester);

    // desligar com motivo chama a RPC
    await tester.tap(find.byKey(const Key('sala-torre')));
    await _assentar(tester);
    _carregar(tester, 'Desligar');
    await _assentar(tester);
    await tester.enterText(find.byType(TextField), 'teste do prédio');
    await tester.tap(find.text('Guardar'));
    await _assentar(tester);
    expect(fonte.acoes, contains('ligar:torre:false:teste do prédio'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a 1280 px: o mesmo prédio, largo', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final store = PredioStore(fonte: _Fonte(), agora: () => _agora);
    await tester.pumpWidget(_app(store));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Direção'), findsOneWidget);
    expect(find.byKey(const Key('sala-contratador')), findsOneWidget);
    await _captura(tester, 'predio-1280');
    expect(tester.takeException(), isNull);
  });

  testWidgets('sem a RPC no servidor: modo de reserva com as mesmas regras (torre a trabalhar por corrida aberta)', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final store = PredioStore(fonte: _Fonte(rpcInstalada: false), agora: () => _agora);
    await tester.pumpWidget(_app(store));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(store.predio!.modoReserva, isTrue);
    expect(find.textContaining('admin_predio_estado ainda não está no servidor'), findsOneWidget);
    final torre = store.predio!.lugar('torre')!;
    expect(torre.estado, EstadoLugar.aTrabalhar);
    expect(torre.andar, 4);
    expect(store.predio!.lugar('fiscal')!.estado, EstadoLugar.semTrabalho); // 9 dias sem corrida
    expect(store.predio!.lugar('agenda')!.estado, EstadoLugar.desligado); // arquivada → saiu
    expect(store.predio!.totais['a_trabalhar'], 1);
    expect(tester.takeException(), isNull);
  });

  test('regras do estado iguais às do servidor', () {
    EstadoLugar e({String fase = 'contratado', bool ligado = true, bool arquivado = false, String fonte = 'corridas', bool agora = false, Duration? idade}) =>
        EstadoLugar.calcular(fase: fase, ligado: ligado, arquivado: arquivado, fonteSinal: fonte, aTrabalharAgora: agora,
            ultimoSinal: idade == null ? null : _agora.subtract(idade), agora: _agora);
    expect(e(agora: true), EstadoLugar.aTrabalhar);
    expect(e(ligado: true, idade: null), EstadoLugar.semSinal); // ligado não acende nada
    expect(e(idade: const Duration(minutes: 5)), EstadoLugar.acabouHaPouco);
    expect(e(idade: const Duration(hours: 5)), EstadoLugar.aEspera);
    expect(e(idade: const Duration(days: 2)), EstadoLugar.parado);
    expect(e(idade: const Duration(days: 9)), EstadoLugar.semTrabalho);
    expect(e(ligado: false, idade: const Duration(minutes: 1)), EstadoLugar.desligado);
    expect(e(fase: 'saiu', agora: true), EstadoLugar.desligado);
    expect(e(fase: 'vaga'), EstadoLugar.vaga);
    expect(e(fonte: 'maquina', ligado: false, idade: const Duration(minutes: 1)), EstadoLugar.acabouHaPouco); // máquinas não têm "ligado"
  });

  test('CSV do prédio tem uma linha por lugar e cabeçalho', () {
    final p = PredioBora.deJson({
      'andares': [
        {'andar': 4, 'nome': 'Entregas', 'lugares': [{'agente': 'torre', 'estado': 'a-espera', 'nome': 'Torre; chefe'}]},
      ],
      'totais': {'lugares': 1},
    });
    final csv = predioCsv(p);
    expect(csv.split('\n').where((l) => l.isNotEmpty).length, 2);
    expect(csv, contains('"Torre; chefe"'));
  });
}
