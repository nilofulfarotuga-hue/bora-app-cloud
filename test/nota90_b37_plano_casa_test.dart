// nota-90 B37 (06/12/2026) — Casa no automático: modelo, estado, ecrã do
// cliente e painel. O SQL prova-se à parte, num Postgres de deitar fora
// (.claude/.ai/provas/nota-90-2026-12-05/b37/, 74 verificações).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bora_app/models/plano_casa.dart';
import 'package:bora_app/screens/admin/admin_menu_registry.dart';
import 'package:bora_app/screens/admin/admin_plano_casa_screen.dart';
import 'package:bora_app/screens/admin/admin_platform_settings_screen.dart';
import 'package:bora_app/screens/client/plano_casa_screen.dart';
import 'package:bora_app/services/interruptores_app.dart';
import 'package:bora_app/services/notification_service.dart'
    show abrirPlanoCasaDoAviso, ehAvisoPlanoCasa;
import 'package:bora_app/services/plano_casa_service.dart';
import 'package:bora_app/stores/plano_casa_store.dart';

/// Hoje = quinta-feira 10/12/2026 (o cabaz de sexta está na véspera).
final hoje = DateTime(2026, 12, 10);

List<Map<String, dynamic>> calendarioDeTeste() => [
      {
        'tipo': 'cabaz', 'data': '2026-12-11', 'hora': null,
        'nome': 'Continente', 'ref_id': 'cab-1', 'itens': 12,
        'estado': 'por_confirmar', 'precisa_confirmar': true,
        'confirmado': false,
      },
      {
        'tipo': 'limpeza', 'data': '2026-12-15', 'hora': '10:00',
        'nome': null, 'ref_id': 'plano-1', 'estado': 'scheduled',
        'precisa_confirmar': false, 'confirmado': true,
      },
      {
        'tipo': 'farmacia', 'data': '2026-12-15', 'hora': null,
        'nome': 'Farmácia Central', 'ref_id': 'lem-1', 'estado': 'lembrete',
      },
      {
        'tipo': 'cabaz', 'data': '2026-12-18', 'nome': 'Continente',
        'ref_id': 'cab-1', 'itens': 12, 'estado': 'agendado',
        'precisa_confirmar': false, 'confirmado': false,
      },
      {'tipo': 'tvde', 'data': '2026-12-12'}, // tipo desconhecido: fica de fora
    ];

Map<String, dynamic> cabazDeTeste() => {
      'id': 'cab-1', 'nome': 'Cabaz da semana', 'order_id': 'pedido-42',
      'loja': 'Continente', 'dia_semana': 5, 'ativo': true,
      'proxima_entrega': '2026-12-11', 'confirmado_para': null,
      'itens': [
        {'nome': 'Leite', 'quantidade': 6},
        {'nome': 'Pão', 'quantidade': 2},
        {'nome': 'Fruta', 'quantidade': 1.5},
        {'nome': 'Ovos', 'quantidade': 12},
      ],
    };

class ApiFalsa implements PlanoCasaApi {
  ApiFalsa({this.falharConfirmar = false});
  final bool falharConfirmar;
  final chamadas = <String>[];
  bool resumo = true;
  List<Map<String, dynamic>> eventos = calendarioDeTeste();
  List<Map<String, dynamic>> listaCabazes = [cabazDeTeste()];

  @override
  Future<List<EventoCasa>> calendario({int dias = 14}) async =>
      EventoCasa.daLista(eventos);
  @override
  Future<List<CabazCasa>> cabazes() async =>
      [for (final c in listaCabazes) CabazCasa.deMapa(c)!];
  @override
  Future<bool> resumoLigado() async => resumo;
  @override
  Future<void> definirResumo(bool ligado) async {
    chamadas.add('resumo:$ligado');
    resumo = ligado;
  }

  @override
  Future<String> criarCabaz(
      {required String orderId, required int diaSemana, String? nome}) async {
    chamadas.add('criar:$orderId:$diaSemana');
    return 'novo';
  }

  @override
  Future<void> mudarDia(String cabazId, int diaSemana) async =>
      chamadas.add('dia:$cabazId:$diaSemana');
  @override
  Future<void> desligar(String cabazId) async =>
      chamadas.add('desligar:$cabazId');
  @override
  Future<String> confirmar(String cabazId) async {
    chamadas.add('confirmar:$cabazId');
    if (falharConfirmar) {
      throw PlanoCasaErro.deTexto(
          'FORA_DE_TEMPO: Só pode confirmar na véspera ou no próprio dia.');
    }
    return 'pedido-42';
  }

  @override
  Future<void> saltar(String cabazId) async => chamadas.add('saltar:$cabazId');
}

class AdminApiFalsa implements PlanoCasaAdminApi {
  final gravados = <String, Object>{};
  final desligados = <String>[];
  bool ligado = false;

  @override
  Future<PlanoCasaResumoAdmin> resumo() async => PlanoCasaResumoAdmin.deMapa({
        'ligado': ligado, 'vespera_hora': 18, 'resumo_hora': 19,
        'max_cabazes': 3, 'cabazes_ativos': 4, 'clientes_com_cabaz': 3,
        'clientes_resumo': 5, 'confirmados_30d': 7, 'saltados_30d': 2,
        'avisos_30d': 9, 'resumos_30d': 6,
      });
  @override
  Future<List<PlanoCasaCabazAdmin>> cabazes() async => [
        PlanoCasaCabazAdmin.deMapa({
          'id': 'c1', 'nome': 'Cabaz da semana', 'loja': 'Continente; Guarda',
          'itens': 12, 'dia_semana': 5, 'ativo': !desligados.contains('c1'),
          'proxima_entrega': '2026-12-11', 'cliente': 'ab12cd34',
          'confirmados': 3, 'saltados': 1, 'criado_em': '2026-12-01',
        }),
      ];
  @override
  Future<void> gravarDefinicao(String chave, Object valor) async {
    gravados[chave] = valor;
    if (chave == kPlanoCasaChave) ligado = valor == true;
  }

  @override
  Future<void> desligarCabaz(String cabazId) async => desligados.add(cabazId);
}

Future<PlanoCasaStore> storePronto(ApiFalsa api) async {
  final s = PlanoCasaStore(api: api);
  await s.carregar();
  return s;
}

void main() {
  group('modelo', () {
    test('lê o calendário e deixa de fora o que não percebe', () {
      final ev = EventoCasa.daLista(calendarioDeTeste());
      expect(ev, hasLength(4));
      expect(ev.first.tipo, TipoEventoCasa.cabaz);
      expect(ev.first.cabazPorConfirmar, isTrue);
      expect(ev[1].hora, '10:00');
      expect(ev[2].nome, 'Farmácia Central');
      expect(EventoCasa.daLista('lixo'), isEmpty);
    });

    test('agrupa por dia, pela ordem do calendário', () {
      final dias = agruparPorDia(EventoCasa.daLista(calendarioDeTeste()));
      expect(dias.map((d) => d.key.day), [11, 15, 18]);
      expect(dias[1].value.map((e) => e.tipo),
          [TipoEventoCasa.limpeza, TipoEventoCasa.farmacia]);
      expect(contarPorTipo(EventoCasa.daLista(calendarioDeTeste())), {
        TipoEventoCasa.limpeza: 1,
        TipoEventoCasa.cabaz: 2,
        TipoEventoCasa.farmacia: 1,
      });
    });

    test('rótulos dos dias em PT-PT', () {
      expect(rotuloDia(DateTime(2026, 12, 10), hoje), 'Hoje');
      expect(rotuloDia(DateTime(2026, 12, 11), hoje), 'Amanhã');
      expect(rotuloDia(DateTime(2026, 12, 15), hoje), 'Terça-feira, 15/12');
      expect(nomeDiaSemana(7), 'Domingo');
    });

    test('rótulos dos dias certos na mudança da hora (dia de 23 h)', () {
      // 28/03/2027: a hora de verão começa em Portugal.
      expect(rotuloDia(DateTime(2027, 3, 28), DateTime(2027, 3, 28, 23)), 'Hoje');
      expect(rotuloDia(DateTime(2027, 3, 29), DateTime(2027, 3, 28)), 'Amanhã');
      expect(rotuloDia(DateTime(2027, 3, 29), DateTime(2027, 3, 28, 23, 30)),
          'Amanhã');
      expect(rotuloDia(DateTime(2027, 10, 31), DateTime(2027, 10, 30)), 'Amanhã');
    });

    test('cabaz: só se confirma na véspera ou no dia, e uma vez', () {
      final c = CabazCasa.deMapa(cabazDeTeste())!;
      expect(c.resumo(), '6× Leite, 2× Pão, 1.5× Fruta +1');
      expect(c.podeConfirmar(DateTime(2026, 12, 9)), isFalse);
      expect(c.podeConfirmar(hoje), isTrue);
      expect(c.podeConfirmar(DateTime(2026, 12, 11, 20)), isTrue);
      expect(c.podeConfirmar(DateTime(2026, 12, 12)), isFalse);
      final conf = CabazCasa.deMapa(
          {...cabazDeTeste(), 'confirmado_para': '2026-12-11'})!;
      expect(conf.confirmado, isTrue);
      expect(conf.podeConfirmar(hoje), isFalse);
      expect(CabazCasa.deMapa({...cabazDeTeste(), 'dia_semana': 9}), isNull);
    });

    test('erro do servidor vira frase para o cliente (por tu, com .tr)', () {
      final e = PlanoCasaErro.deTexto(
          'FORA_DE_TEMPO: Só pode confirmar na véspera ou no próprio dia.');
      expect(e.codigo, 'FORA_DE_TEMPO');
      expect(e.mensagem, 'Só podes confirmar na véspera ou no próprio dia.');
      expect(PlanoCasaErro.deTexto('SEM_SESSAO: Tem de entrar na sua conta.')
          .mensagem, 'Tens de entrar na tua conta.');
      expect(
          PlanoCasaErro.deTexto(
                  'DEMASIADOS_CABAZES: Já tem o máximo de cabazes ligados.')
              .mensagem,
          'Já tens o máximo de cabazes ligados.');
      for (final c in [
        'SEM_SESSAO', 'DESLIGADO', 'DIA_INVALIDO', 'NAO_ENCONTRADO',
        'PEDIDO_INVALIDO', 'DEMASIADOS_CABAZES', 'FORA_DE_TEMPO',
      ]) {
        expect(PlanoCasaErro.fraseDoCodigo(c), isNotNull, reason: c);
      }
      // Código que a app não conhece: fica a frase do servidor.
      expect(PlanoCasaErro.deTexto('NOVO_CODIGO: Frase nova.').mensagem,
          'Frase nova.');
      expect(PlanoCasaErro.deTexto('rede caiu').codigo, 'ERRO');
    });
  });

  group('estado', () {
    test('confirmar devolve o pedido antigo; o erro chega como frase',
        () async {
      final s = await storePronto(ApiFalsa());
      expect(s.estado, EstadoPlanoCasa.pronto);
      expect(s.cabazes.single.orderId, 'pedido-42');
      final r = await s.confirmar('cab-1');
      expect(r.orderId, 'pedido-42');
      expect(r.erro, isNull);

      final s2 = await storePronto(ApiFalsa(falharConfirmar: true));
      final r2 = await s2.confirmar('cab-1');
      expect(r2.erro, 'Só podes confirmar na véspera ou no próprio dia.');
    });

    test('resumo de domingo volta atrás se o servidor falhar', () async {
      final api = _ApiQueFalhaResumo();
      final s = PlanoCasaStore(api: api);
      await s.carregar();
      expect(s.resumoDomingo, isTrue);
      final erro = await s.definirResumo(false);
      expect(erro, isNotNull);
      expect(s.resumoDomingo, isTrue);
    });
  });

  group('ecrã do cliente', () {
    testWidgets('as três coisas no calendário e o cabaz por confirmar',
        (t) async {
      final api = ApiFalsa();
      String? confirmado;
      await t.pumpWidget(MaterialApp(
        home: PlanoCasaScreen(
          store: PlanoCasaStore(api: api),
          hoje: hoje,
          pedidosParaCabaz: const [],
          aoConfirmar: (id) => confirmado = id,
        ),
      ));
      await t.pumpAndSettle();
      expect(find.text('Casa no automático'), findsOneWidget);
      expect(find.text('Amanhã'), findsOneWidget);
      expect(find.text('Terça-feira, 15/12'), findsOneWidget);
      expect(find.text('Limpeza'), findsOneWidget);
      expect(find.text('Lembrete da farmácia'), findsOneWidget);
      expect(find.text('Cabaz da semana'), findsNWidgets(2));
      expect(find.textContaining('Falta confirmar'), findsOneWidget);
      expect(find.textContaining('Hora de repetir o pedido'), findsOneWidget);
      // Ainda por confirmar: não há "Ir ao carrinho".
      expect(find.byKey(const Key('plano_casa_ir_carrinho')), findsNothing);
      // Só o cabaz da véspera tem os botões.
      expect(find.byKey(const Key('plano_casa_confirmar')), findsOneWidget);

      await t.tap(find.byKey(const Key('plano_casa_confirmar')));
      await t.pumpAndSettle();
      expect(api.chamadas, contains('confirmar:cab-1'));
      expect(confirmado, 'pedido-42');

      await t.tap(find.byKey(const Key('plano_casa_saltar')));
      await t.pumpAndSettle();
      expect(api.chamadas, contains('saltar:cab-1'));
      expect(find.text('Esta semana fica sem cabaz. Volta na semana seguinte.'),
          findsOneWidget);
    });

    testWidgets('fora de tempo: diz porquê e não abre o carrinho', (t) async {
      String? confirmado;
      await t.pumpWidget(MaterialApp(
        home: PlanoCasaScreen(
          store: PlanoCasaStore(api: ApiFalsa(falharConfirmar: true)),
          hoje: hoje,
          pedidosParaCabaz: const [],
          aoConfirmar: (id) => confirmado = id,
        ),
      ));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('plano_casa_confirmar')));
      await t.pumpAndSettle();
      expect(confirmado, isNull);
      expect(find.text('Só podes confirmar na véspera ou no próprio dia.'),
          findsOneWidget);
    });

    testWidgets(
        'cabaz já confirmado: "Ir ao carrinho" volta a encher o carrinho',
        (t) async {
      final api = ApiFalsa()
        ..eventos = [
          {
            ...calendarioDeTeste().first,
            'estado': 'confirmado',
            'confirmado': true,
          },
          calendarioDeTeste()[3],
        ]
        ..listaCabazes = [
          {...cabazDeTeste(), 'confirmado_para': '2026-12-11'},
        ];
      final abertos = <String>[];
      await t.pumpWidget(MaterialApp(
        home: PlanoCasaScreen(
          store: PlanoCasaStore(api: api),
          hoje: hoje,
          pedidosParaCabaz: const [],
          aoConfirmar: abertos.add,
        ),
      ));
      await t.pumpAndSettle();
      expect(find.textContaining('Confirmado'), findsOneWidget);
      expect(find.byKey(const Key('plano_casa_confirmar')), findsNothing);
      // Só o cabaz desta semana (o da semana seguinte não tem botão).
      expect(find.byKey(const Key('plano_casa_ir_carrinho')), findsOneWidget);
      await t.tap(find.byKey(const Key('plano_casa_ir_carrinho')));
      await t.pumpAndSettle();
      expect(api.chamadas, contains('confirmar:cab-1'));
      expect(abertos, ['pedido-42']);
    });

    testWidgets('mudar o dia, desligar, resumo e calendário vazio', (t) async {
      final api = ApiFalsa()
        ..eventos = []
        ..resumo = false;
      await t.pumpWidget(MaterialApp(
        home: PlanoCasaScreen(
          store: PlanoCasaStore(api: api),
          hoje: hoje,
          pedidosParaCabaz: const [],
        ),
      ));
      await t.pumpAndSettle();
      expect(find.textContaining('Ainda não há nada no teu calendário'),
          findsOneWidget);
      expect(find.textContaining('Todas as semanas: Sexta-feira'),
          findsOneWidget);

      await t.tap(find.byKey(const Key('plano_casa_menu_cab-1')));
      await t.pumpAndSettle();
      await t.tap(find.text('Mudar o dia'));
      await t.pumpAndSettle();
      // O dia é o de encomendar: não agenda a entrega.
      expect(find.text('Em que dia queres encomendar o cabaz?'), findsOneWidget);
      expect(find.textContaining('o pedido segue logo para a loja'),
          findsOneWidget);
      await t.tap(find.byKey(const Key('plano_casa_dia_2')));
      await t.pumpAndSettle();
      expect(api.chamadas, contains('dia:cab-1:2'));

      await t.tap(find.byKey(const Key('plano_casa_menu_cab-1')));
      await t.pumpAndSettle();
      await t.tap(find.text('Desligar o cabaz'));
      await t.pumpAndSettle();
      expect(api.chamadas, contains('desligar:cab-1'));

      await t.scrollUntilVisible(
          find.byKey(const Key('plano_casa_resumo')), 200);
      await t.tap(find.byKey(const Key('plano_casa_resumo')));
      await t.pumpAndSettle();
      expect(api.chamadas, contains('resumo:true'));

      // Sem pedidos entregues para repetir: diz o que fazer.
      await t.tap(find.byKey(const Key('plano_casa_juntar_cabaz')));
      await t.pumpAndSettle();
      expect(
          find.text(
              'Ainda não tens pedidos entregues de mercado ou restaurante para repetir.'),
          findsOneWidget);
    });
  });

  group('avisos da Casa no automático', () {
    test('o toque nos avisos plano_casa_* abre o calendário da casa', () {
      expect(ehAvisoPlanoCasa('plano_casa_vespera'), isTrue);
      expect(ehAvisoPlanoCasa('plano_casa_resumo'), isTrue);
      expect(ehAvisoPlanoCasa('chat'), isFalse);
      expect(ehAvisoPlanoCasa(null), isFalse);
      // Outros tipos seguem para os outros handlers.
      expect(abrirPlanoCasaDoAviso('farmacia_lembrete_mensal'), isFalse);
      expect(abrirPlanoCasaDoAviso(null), isFalse);
    });
  });

  group('interruptor e painel (PT-BR)', () {
    test('nasce desligado na app e entra nos interruptores do painel', () {
      InterruptoresApp.instance.esquecer();
      expect(InterruptoresApp.instance.ligadoAgora(InterruptoresApp.planoCasa),
          isFalse);
      expect(kInterruptoresApp, contains('feature_plano_casa'));
    });

    test('o painel tem a entrada "Casa no automático" e a pesquisa acha-a', () {
      final itens = [for (final s in adminMenuSections()) ...s.items];
      final item = itens.where((i) => i.id == 'clientes_plano_casa').single;
      expect(item.title, 'Casa no automático');
      expect(item.keywords, containsAll(['cabaz', 'farmácia', 'limpeza']));
    });

    test('CSV com ; e aspas no campo que tem ;', () {
      final csv = csvCabazesPlanoCasa([
        PlanoCasaCabazAdmin.deMapa({
          'id': 'c1', 'nome': 'Cabaz', 'loja': 'Continente; Guarda',
          'itens': 3, 'dia_semana': 6, 'ativo': false, 'cliente': 'ab12cd34',
          'confirmados': 1, 'saltados': 2,
        }),
      ]);
      final linhas = csv.split('\n');
      expect(linhas.first, startsWith('cabaz;loja;artigos;dia;ativo'));
      expect(linhas[1], 'Cabaz;"Continente; Guarda";3;Sábado;não;;;ab12cd34;1;2;');
    });

    testWidgets('ver, ligar, mudar a hora e exportar', (t) async {
      t.view.physicalSize = const Size(900, 1800);
      t.view.devicePixelRatio = 1.0;
      addTearDown(t.view.reset);
      final api = AdminApiFalsa();
      String? csv;
      await t.pumpWidget(MaterialApp(
        home: AdminPlanoCasaScreen(api: api, exportar: (c) async => csv = c),
      ));
      await t.pumpAndSettle();
      expect(find.text('Desligado'), findsOneWidget);
      expect(find.text('cabazes ativos'), findsOneWidget);
      expect(find.text('9'), findsOneWidget); // avisos da véspera

      await t.tap(find.byKey(const Key('plano-casa-ligar')));
      await t.pumpAndSettle();
      expect(api.gravados[kPlanoCasaChave], true);
      expect(find.text('Ligado'), findsOneWidget);

      await t.tap(find.byKey(const Key('plano-casa-plano_casa_vespera_hora')));
      await t.pumpAndSettle();
      await t.tap(find.text('20h').last);
      await t.pumpAndSettle();
      expect(api.gravados[kPlanoCasaVesperaHora], 20);

      // deixa sair o aviso "Salvo" de baixo do ecrã
      await t.pump(const Duration(seconds: 6));
      await t.pumpAndSettle();
      await t.scrollUntilVisible(
          find.byKey(const Key('plano-casa-exportar')), 200);
      await t.tap(find.byKey(const Key('plano-casa-exportar')));
      await t.pumpAndSettle();
      expect(csv, contains('Cabaz da semana'));
    });

    testWidgets('desligar o cabaz de um cliente (com confirmação)', (t) async {
      t.view.physicalSize = const Size(900, 1800);
      t.view.devicePixelRatio = 1.0;
      addTearDown(t.view.reset);
      final api = AdminApiFalsa();
      await t.pumpWidget(MaterialApp(home: AdminPlanoCasaScreen(api: api)));
      await t.pumpAndSettle();
      await t.scrollUntilVisible(
          find.byKey(const Key('plano-casa-desligar-c1')), 200);
      await t.tap(find.byKey(const Key('plano-casa-desligar-c1')));
      await t.pumpAndSettle();
      expect(find.text('Desligar este cabaz?'), findsOneWidget);
      await t.tap(find.text('Cancelar'));
      await t.pumpAndSettle();
      expect(api.desligados, isEmpty);

      await t.tap(find.byKey(const Key('plano-casa-desligar-c1')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('plano-casa-desligar-confirmar')));
      await t.pumpAndSettle();
      expect(api.desligados, ['c1']);
      expect(find.textContaining('DESLIGADO'), findsOneWidget);
      expect(find.byKey(const Key('plano-casa-desligar-c1')), findsNothing);
    });
  });
}

class _ApiQueFalhaResumo extends ApiFalsa {
  @override
  Future<void> definirResumo(bool ligado) async =>
      throw PlanoCasaErro('ERRO', 'falhou');
}
