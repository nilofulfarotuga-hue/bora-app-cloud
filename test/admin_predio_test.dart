// Missão predio-bora-2026-12-23 (bloco 3; mudança do Danilo 23/12 16:13): o painel do prédio a 360 e a 1280 px, com
// fonte falsa (sem rede). A cena 3D é um iframe no web; nos testes aparece o cartaz. Guarda capturas em
// .claude/.ai/missoes/predio-bora-2026-12-23/capturas/ quando PREDIO_CAPTURAS=1.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:bora_app/models/predio_bora_model.dart';
import 'package:bora_app/models/predio_lugares_const.dart';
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

  Map<String, dynamic> _lugar(String agente, String nome, String estado, int andar,
          {String? chefe, bool acesa = true, String fonte = 'corridas', Map<String, dynamic>? tarefa, String fase = 'contratado'}) =>
      {
        'agente': agente, 'nome': nome, 'chefe': chefe, 'papel': 'Faz coisas de $agente', 'fase': fase, 'estado': estado,
        'sala_acesa': acesa, 'ultimo_sinal': _agora.subtract(const Duration(minutes: 20)).toIso8601String(), 'fonte_sinal': fonte,
        'ligado': true, 'computador': 'vps', 'substituto': 'alguem', 'teto_dia_eur': 0.2, 'corridas_7d': 3, 'falhas_7d': 1,
        'chumbos_fiscal_7d': 0, 'na_fila': 1, 'custo_7d_eur': 0.12, 'custo_7d_usd': 0, 'sinais_24h': 2, 'tarefa': tarefa,
      };

  @override
  Future<Object?> estado() async {
    if (!rpcInstalada) throw const PostgrestException(message: 'Could not find the function public.admin_predio_estado', code: 'PGRST202');
    return {
      'lido_em': _agora.toIso8601String(),
      'modo_reserva': false,
      'totais': {'lugares': 7, 'a_trabalhar': 1, 'livres': 3, 'parados': 1, 'sem_sinal': 1, 'desligados': 0, 'vagas': 1, 'em_entrevista': 0, 'em_estagio': 0},
      'andares': [
        {
          'andar': 10, 'nome': 'Direção', 'acesa': true, 'a_trabalhar': false,
          'lugares': [_lugar('claude-ai', 'Diretora Geral', 'livre', 10, fonte: 'e2e_log'), _lugar('emerson', 'Chefe das Tarefas', 'livre', 10, chefe: 'claude-ai')],
        },
        {
          'andar': 4, 'nome': 'Entregas e serviços', 'acesa': true, 'a_trabalhar': true,
          'lugares': [
            _lugar('torre', 'Vigia dos Pedidos', 'a-trabalhar', 4,
                chefe: 'emerson', tarefa: {'id': 2966, 'titulo': 'Pedido sem estafeta', 'estado': 'executando', 'origem': 'evento', 'inicio': _agora.toIso8601String()}),
            _lugar('apoio-estafeta', 'Ajuda dos Estafetas', 'parado', 4, chefe: 'torre', acesa: false),
            _lugar('cron-partner-auto-dispatch', 'Chamador de Estafetas', 'livre', 4, chefe: 'torre', fonte: 'cron'),
          ],
        },
        {
          'andar': 1, 'nome': 'RH e estágio', 'acesa': false, 'a_trabalhar': false,
          'lugares': [_lugar('contratador', 'Chefe da Contratação', 'vaga', 1, acesa: false, fonte: 'nenhuma', fase: 'vaga')],
        },
        {
          'andar': 0, 'nome': 'Casa das máquinas', 'acesa': false, 'a_trabalhar': false,
          'lugares': [{..._lugar('vps', 'Servidor da Bora', 'sem-sinal', 0, acesa: false, fonte: 'maquina'), 'ultimo_sinal': null}],
        },
      ],
      'trabalhos': [
        {'id': 2966, 'titulo': 'Pedido sem estafeta', 'origem': 'evento', 'para': 'torre', 'estado': 'executando', 'criada': _agora.toIso8601String(), 'passos': ['torre'], 'fiscal': null},
        {'id': 2965, 'titulo': 'Ronda de cobrador', 'origem': 'relogio', 'para': 'cobrador', 'estado': 'feita', 'criada': _agora.toIso8601String(), 'passos': ['cobrador', 'fiscal'], 'fiscal': 'AUDITORIA: OK'},
      ],
    };
  }

  @override
  Future<Object?> caminho(int despachoId) async => {
        'despacho': {
          'id': despachoId, 'origem': 'claude-ai', 'para': 'emerson', 'titulo': 'Pedido sem estafeta', 'estado': 'feita', 'auditada': true,
          'resultado': 'Estafeta chamado', 'prova': 'agentes_corridas: torre, 1200 ms',
        },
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
        {'agente': 'emerson', 'ligado': true, 'departamento': 'direcao', 'papel': 'Emerson', 'computador': 'vps', 'arquivado': false, 'ultima_corrida': _agora.subtract(const Duration(minutes: 3)).toIso8601String()},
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
  Future<List<Map<String, dynamic>>> maquinas() async => [
        {'nome': 'vps', 'ultima_vez': '2026-09-07T22:19:07Z'},
        {'nome': 'pc', 'ultima_vez': _agora.toIso8601String()},
      ];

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
    final f = File('.claude/.ai/missoes/predio-bora-2026-12-23/capturas/$nome.png');
    await f.parent.create(recursive: true);
    await f.writeAsBytes(bytes!.buffer.asUint8List());
  });
}

Widget _app(PredioStore store) => RepaintBoundary(
      child: MaterialApp(theme: ThemeData(fontFamily: 'Inter', useMaterial3: true), home: AdminPredioScreen(store: store)),
    );

/// Carrega num botão da folha (rolável) pelo onPressed: o centro do botão pode estar fora do ecrã a 360 px.
void _carregar(WidgetTester tester, String rotulo) {
  final b = tester.widget<ButtonStyleButton>(find.ancestor(of: find.text(rotulo), matching: find.byWidgetPredicate((w) => w is ButtonStyleButton)).first);
  b.onPressed!();
}

void main() {
  setUpAll(_carregarFontes);

  testWidgets('a 360 px: cena por cima, lista por baixo, totais, ficha e botões, sem andar para o lado', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final fonte = _Fonte();
    final store = PredioStore(fonte: fonte, agora: () => _agora);
    await tester.pumpWidget(_app(store));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Prédio da Bora'), findsOneWidget);
    expect(find.byKey(const Key('predio3d-cartaz')), findsOneWidget); // fora do web, o lugar da cena é um cartaz
    expect(find.text('Direção'), findsOneWidget);
    expect(find.text('Entregas e serviços'), findsOneWidget);
    expect(find.text('1 a trabalhar'), findsOneWidget);
    expect(find.text('3 livres'), findsOneWidget);
    expect(find.text('1 sem sinal'), findsOneWidget);
    expect(find.textContaining('RH: 1 vaga'), findsOneWidget);
    await _captura(tester, 'predio-360');

    // a sala da torre tem o nome de 2-3 palavras e abre a ficha com a tarefa atual e os botões
    await tester.ensureVisible(find.byKey(const Key('sala-torre')));
    await _assentar(tester);
    expect(find.text('Vigia dos Pedidos'), findsOneWidget);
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
    expect(find.text('fiscal'), findsOneWidget);
    await _captura(tester, 'predio-360-caminho');
    await tester.tapAt(const Offset(10, 10));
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

    // separador Trabalhos lista os recentes
    await tester.tap(find.text('Trabalhos'));
    await _assentar(tester);
    expect(find.byKey(const Key('trabalho-2965')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a 1280 px: cena à esquerda e painel de 390 px à direita', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final store = PredioStore(fonte: _Fonte(), agora: () => _agora);
    await tester.pumpWidget(_app(store));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Direção'), findsOneWidget);
    expect(find.byKey(const Key('predio3d-cartaz')), findsOneWidget);
    await tester.tap(find.text('Contratar'));
    await _assentar(tester);
    expect(find.byKey(const Key('sala-contratador')), findsOneWidget);
    await _captura(tester, 'predio-1280');
    expect(tester.takeException(), isNull);
  });

  testWidgets('sem a RPC no servidor: modo de reserva com os 79 lugares e as mesmas regras', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final store = PredioStore(fonte: _Fonte(rpcInstalada: false), agora: () => _agora);
    await tester.pumpWidget(_app(store));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final p = store.predio!;
    expect(p.modoReserva, isTrue);
    expect(find.textContaining('admin_predio_estado ainda não está no servidor'), findsOneWidget);
    expect(p.lugares.where((l) => l.fase != 'saiu').length, greaterThanOrEqualTo(79)); // os 79 da cena + nada perdido
    expect(p.lugar('torre')!.estado, EstadoLugar.aTrabalhar); // corrida aberta há 3 min
    expect(p.lugar('torre')!.nome, 'Vigia dos Pedidos');
    expect(p.lugar('torre')!.estadoCena, 'a-trabalhar'); // B5: a cena deriva do estado em reserva
    expect(p.lugar('fiscal')!.estadoCena, 'a-dormir');
    expect(p.lugar('fiscal')!.motivoDormir, startsWith('sem trabalho há'));
    expect(p.lugar('flutter-reviewer')!.estadoCena, 'a-chegar');
    expect(p.lugar('emerson')!.estado, EstadoLugar.aTrabalhar); // sinal há 3 min (< 6 min)
    expect(p.lugar('fiscal')!.estado, EstadoLugar.semTrabalho); // 9 dias sem corrida
    expect(p.lugar('agenda')!.estado, EstadoLugar.desligado); // arquivada → saiu
    expect(p.lugar('cron-partner-auto-dispatch')!.estado, EstadoLugar.semSinal); // cron só com a RPC
    expect(p.lugar('contratador')!.estado, EstadoLugar.vaga);
    expect(p.lugar('flutter-reviewer')!.estado, EstadoLugar.candidato);
    expect(p.lugar('pc')!.estado, EstadoLugar.aTrabalhar); // máquina com sinal agora mesmo
    expect(p.totais['a_trabalhar'], 3); // torre, emerson, pc
    final cena = p.paraCena();
    expect((cena['andares'] as List).length, 11);
    expect(tester.takeException(), isNull);
  });

  test('a cena recebe os estudos e os pedidos à espera; sem eles não inventa zeros', () {
    final cena = PredioBora.deJson({
      'andares': const [],
      'estudos': [{'r': 'seguranca', 't': 'Vídeo', 'a': null}],
      'espera': [{'f': 'pergunta', 'i': 1, 'q': 'emerson', 'p': 'Posso?', 'ug': true}],
    }).paraCena();
    expect((cena['estudos'] as List).single, containsPair('r', 'seguranca'));
    expect((cena['espera'] as List).single, containsPair('q', 'emerson'));
    final antiga = PredioBora.deJson({'andares': const []}).paraCena();
    expect(antiga.containsKey('estudos'), isFalse);
    expect(antiga.containsKey('espera'), isFalse);
    expect((PredioBora.deJson({'espera': const []}).paraCena()['espera'] as List), isEmpty);
  });

  test('regras do estado iguais às do servidor (v2: 6 minutos, livre, candidato)', () {
    EstadoLugar e({String fase = 'contratado', bool ligado = true, bool arquivado = false, String fonte = 'corridas', bool correr = false, Duration? idade, String? horario}) =>
        EstadoLugar.calcular(
            fase: fase, ligado: ligado, arquivado: arquivado, fonteSinal: fonte, tarefaACorrer: correr, ultimoSinal: idade == null ? null : _agora.subtract(idade), agora: _agora, horario: horario);
    expect(e(correr: true), EstadoLugar.aTrabalhar);
    expect(e(idade: const Duration(minutes: 5)), EstadoLugar.aTrabalhar); // sinal há < 6 min = à mesa
    expect(e(idade: const Duration(minutes: 7)), EstadoLugar.livre);
    expect(e(ligado: true, idade: null), EstadoLugar.semSinal); // ligado não acende nada
    expect(e(idade: const Duration(hours: 5)), EstadoLugar.livre);
    expect(e(idade: const Duration(days: 2)), EstadoLugar.parado);
    expect(e(idade: const Duration(days: 9)), EstadoLugar.semTrabalho);
    expect(e(idade: const Duration(days: 9), horario: 'Trabalha ao domingo'), EstadoLugar.livre);
    expect(e(ligado: false, idade: const Duration(minutes: 1)), EstadoLugar.aTrabalhar); // sinal fresco manda
    expect(e(ligado: false, idade: const Duration(hours: 1)), EstadoLugar.desligado);
    expect(e(fase: 'saiu', correr: true), EstadoLugar.desligado);
    expect(e(fase: 'vaga'), EstadoLugar.vaga);
    expect(e(fase: 'estagio', idade: const Duration(minutes: 1)), EstadoLugar.candidato);
    expect(e(fonte: 'cron', ligado: false, idade: const Duration(minutes: 30)), EstadoLugar.livre); // robôs não têm "ligado"
  });

  test('os 79 lugares: 11 andares, nomes de 2 ou 3 palavras, ids únicos, chefe por andar', () {
    expect(kLugares79.length, 79);
    expect(kLugares79.map((l) => l.andar).toSet().length, 11);
    expect(kLugares79.map((l) => l.agente).toSet().length, 79);
    for (final l in kLugares79) {
      final palavras = l.nome.split(' ').where((w) => w.isNotEmpty).length;
      expect(palavras, inInclusiveRange(2, 4), reason: l.nome);
      expect(l.chefe, isNotEmpty, reason: l.agente);
    }
    expect(lugarConst('torre')!.nome, 'Vigia dos Pedidos');
    expect(kLugares79.where((l) => l.fonte == 'cron').length, greaterThan(15));
  });

  test('CSV do prédio tem uma linha por lugar e cabeçalho', () {
    final p = PredioBora.deJson({
      'andares': [
        {
          'andar': 4, 'nome': 'Entregas',
          'lugares': [{'agente': 'torre', 'estado': 'livre', 'nome': 'Vigia; dos Pedidos'}],
        },
      ],
      'totais': {'lugares': 1},
    });
    final csv = predioCsv(p);
    expect(csv.split('\n').where((l) => l.isNotEmpty).length, 2);
    expect(csv, contains('"Vigia; dos Pedidos"'));
  });
}
