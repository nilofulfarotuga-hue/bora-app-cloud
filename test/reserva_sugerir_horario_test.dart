// Reserva grátis — "Sugerir outro horário" (missão reserva-sugerir-horario,
// 02/12/2026). O parceiro sugere outra hora (e mesa); o cliente aceita ou
// recusa; sem resposta caduca (servidor). Aqui: o ecrã do parceiro, o painel
// de escolha da hora, o cartão do cliente, a lista do cliente e o admin.
import 'package:bora_app/models/client_restaurant_profile.dart';
import 'package:bora_app/models/reservation_model.dart';
import 'package:bora_app/screens/admin/admin_reservations_screen.dart';
import 'package:bora_app/screens/partner/reservations/partner_reservations_screen.dart';
import 'package:bora_app/screens/partner/reservations/sugerir_horario_sheet.dart';
import 'package:bora_app/services/admin_area_parceiro_service.dart';
import 'package:bora_app/stores/partner_reservas_store.dart';
import 'package:bora_app/stores/reservation_store.dart';
import 'package:bora_app/utils/minhas_reservas.dart';
import 'package:bora_app/widgets/bora/proposta_hora_cartao.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

SupabaseClient _semRede() => SupabaseClient('http://localhost:9', 'teste',
    authOptions: const AuthClientOptions(autoRefreshToken: false));

ReservationModel _reserva({
  String id = 'r1',
  String status = ReservationStatus.pending,
  int sinal = 0,
  DateTime? para,
  DateTime? sugerida,
  DateTime? prazo,
  String? outcome,
}) =>
    ReservationModel(
      id: id,
      restaurantId: 'jyosmi-sushi-guarda',
      clientUserId: 'c1',
      clientName: 'Ana Teste',
      clientPhone: '+351900000000',
      people: 4,
      reservedFor: para ?? DateTime.utc(2026, 12, 3, 20),
      status: status,
      prepaymentCents: sinal,
      meal: 'dinner',
      proposedFor: sugerida,
      proposalOriginalFor:
          sugerida == null ? null : DateTime.utc(2026, 12, 3, 20),
      proposalExpiresAt: prazo,
      proposalOutcome: outcome,
      restaurantName: 'Jyosmi Sushi',
    );

// Em dezembro Lisboa está em UTC+0.
final _opcoes = OpcoesSugestao(
  data: DateTime(2026, 12, 3),
  horaAtual: '20:00',
  mesaAtual: 'B2',
  mesaAtualId: 'm-b2',
  pessoas: 4,
  turnos: const [
    TurnoSugestao(meal: 'dinner', inicio: '19:00', fim: '22:30', mesas: [
      MesaSugestao(id: 'm-b1', numero: 'B1', capacity: 4),
      MesaSugestao(id: 'm-b2', numero: 'B2', capacity: 4, atual: true),
      MesaSugestao(id: 'm-b3', numero: 'B3', capacity: 4),
    ]),
  ],
);

class _ParceiroFalso extends PartnerReservasStore {
  _ParceiroFalso(this.lista) : super(supabase: _semRede());
  final List<ReservationModel> lista;
  final sugestoes = <Map<String, String?>>[];

  @override
  Future<List<ReservationModel>> fetchRestaurantReservations({
    required String restaurantId,
    String filter = 'today',
  }) async =>
      filter == 'pending' ? lista : const [];

  @override
  Future<List<ClientRestaurantProfile>> fetchClientProfiles(
          String restaurantId) async =>
      const [];

  @override
  Future<OpcoesSugestao> fetchSuggestionOptions(String reservationId) async =>
      _opcoes;

  @override
  Future<Map<String, dynamic>> suggestOtherTime({
    required String reservationId,
    required String hora,
    String? tableId,
    String? note,
  }) async {
    sugestoes.add({'id': reservationId, 'hora': hora, 'mesa': tableId});
    return {'success': true, 'expires_at': '2026-12-02T22:30:00Z'};
  }
}

class _ClienteFalso extends ReservationStore {
  _ClienteFalso(this.resposta) : super(supabase: _semRede());
  final RespostaSugestao resposta;
  final respostas = <bool>[];
  @override
  Future<RespostaSugestao> respondTimeProposal(String reservationId,
      {required bool aceitar}) async {
    respostas.add(aceitar);
    return resposta;
  }
}

Future<void> _ecraGrande(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

// A folha é uma lista que só constrói o que está perto do ecrã: rola até ver.
Future<void> _verNaFolha(WidgetTester tester, Finder f, {double passo = 200}) async {
  await tester.scrollUntilVisible(f, passo,
      scrollable: find
          .descendant(
              of: find.byType(SugerirHorarioSheet),
              matching: find.byType(Scrollable))
          .first);
}

void main() {
  group('horas que o parceiro pode sugerir', () {
    test('de 15 em 15 min dentro do turno, sem a hora pedida', () {
      final h = _opcoes.horasDoTurno(_opcoes.turnos.first);
      expect(h.first, '19:00');
      expect(h.last, '22:30');
      expect(h, isNot(contains('20:00')));
      expect(h, contains('21:00'));
      expect(h.length, 14);
    });

    test('nada antes do mínimo do servidor (1h15 a partir de agora)', () {
      final o = OpcoesSugestao(
        data: DateTime(2026, 12, 3),
        horaAtual: '20:00',
        turnos: _opcoes.turnos,
        minimo: DateTime(2026, 12, 3, 21, 10),
      );
      expect(o.horasDoTurno(o.turnos.first).first, '21:15');
    });

    test('lê a resposta do servidor', () {
      final o = OpcoesSugestao.fromJson({
        'ok': true,
        'data': '2026-12-03',
        'hora_atual': '20:00',
        'mesa_atual': 'B2',
        'mesa_atual_id': 'm-b2',
        'grupo': false,
        'pessoas': 4,
        'minimo': '2026-12-02T23:15',
        'turnos': [
          {
            'meal': 'dinner',
            'inicio': '19:00',
            'fim': '22:30',
            'mesas': [
              {'id': 'm-b3', 'numero': 'B3', 'capacity': 4, 'atual': false},
            ],
          },
        ],
      });
      expect(o.mesaAtual, 'B2');
      expect(o.turnos.single.mesas.single.numero, 'B3');
      expect(o.minimo, DateTime(2026, 12, 2, 23, 15));
    });
  });

  group('ecrã do parceiro', () {
    testWidgets(
        'reserva grátis pendente: Aceitar, Rejeitar e Sugerir outro horário; '
        'a sugestão segue com a hora e a mesa escolhidas', (tester) async {
      await _ecraGrande(tester);
      final store = _ParceiroFalso([_reserva()]);
      await tester.pumpWidget(ChangeNotifierProvider<PartnerReservasStore>.value(
        value: store,
        child: const MaterialApp(
          home: PartnerReservationsScreen(
              restaurantId: 'jyosmi-sushi-guarda', restaurantName: 'Jyosmi'),
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Aceitar'), findsOneWidget);
      expect(find.text('Rejeitar'), findsOneWidget);
      expect(find.byKey(const ValueKey('sugerir-outro-horario')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('sugerir-outro-horario')));
      await tester.pumpAndSettle();
      expect(find.text('Sugerir outro horário'), findsWidgets);

      // Sem hora escolhida não se envia.
      final enviar = find.byKey(const ValueKey('enviar-sugestao'));
      await _verNaFolha(tester, enviar);
      expect(tester.widget<FilledButton>(enviar).onPressed, isNull);

      await _verNaFolha(tester, find.byKey(const ValueKey('hora-21:00')),
          passo: -200);
      await tester.tap(find.byKey(const ValueKey('hora-21:00')));
      await tester.pumpAndSettle();
      // A mesa pedida vem escolhida; o parceiro troca para a B3.
      await _verNaFolha(tester, find.text('B2 (a pedida)'));
      expect(find.text('B2 (a pedida)'), findsOneWidget);
      await _verNaFolha(tester, find.byKey(const ValueKey('mesa-B3')));
      await tester.tap(find.byKey(const ValueKey('mesa-B3')));
      await tester.pumpAndSettle();
      await _verNaFolha(tester, enviar);
      await tester.tap(enviar);
      await tester.pumpAndSettle();

      expect(store.sugestoes, [
        {'id': 'r1', 'hora': '21:00', 'mesa': 'm-b3'},
      ]);
      expect(find.textContaining('Sugestão enviada'), findsOneWidget);
    });

    testWidgets('reserva paga (sinal de 3 €) não tem "Sugerir outro horário"',
        (tester) async {
      await _ecraGrande(tester);
      await tester.pumpWidget(ChangeNotifierProvider<PartnerReservasStore>.value(
        value: _ParceiroFalso([_reserva(sinal: 300)]),
        child: const MaterialApp(
          home: PartnerReservationsScreen(
              restaurantId: 'jyosmi-sushi-guarda', restaurantName: 'Jyosmi'),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Aceitar'), findsOneWidget);
      expect(find.byKey(const ValueKey('sugerir-outro-horario')), findsNothing);
    });

    testWidgets('com hora sugerida: sem botões, mostra a espera e o prazo',
        (tester) async {
      await _ecraGrande(tester);
      await tester.pumpWidget(ChangeNotifierProvider<PartnerReservasStore>.value(
        value: _ParceiroFalso([
          _reserva(
            status: ReservationStatus.suggestedOtherTime,
            sugerida: DateTime.utc(2026, 12, 3, 21),
            prazo: DateTime.utc(2026, 12, 2, 22, 30),
          ),
        ]),
        child: const MaterialApp(
          home: PartnerReservationsScreen(
              restaurantId: 'jyosmi-sushi-guarda', restaurantName: 'Jyosmi'),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Aceitar'), findsNothing);
      expect(find.byKey(const ValueKey('sugerir-outro-horario')), findsNothing);
      expect(find.text('Hora sugerida'), findsOneWidget);
      expect(
          find.text('Sugeriste as 21:00. À espera da resposta do cliente até às 22:30.'),
          findsOneWidget);
    });
  });

  group('cartão do cliente', () {
    final sugerida = _reserva(
      status: ReservationStatus.suggestedOtherTime,
      sugerida: DateTime.utc(2026, 12, 3, 21),
      prazo: DateTime.utc(2026, 12, 2, 22, 30),
    );

    testWidgets('diz a hora pedida, a sugerida, a mesa e o prazo',
        (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: PropostaHoraCartao(
            reservation: sugerida,
            mesa: 'B3',
            onAceitar: () {},
            onRecusar: () {},
          ),
        ),
      ));
      expect(
          find.text(
              'Jyosmi Sushi não tem mesa às 20:00 e propõe as 21:00 (mesa B3). Aceitas?'),
          findsOneWidget);
      expect(find.text('Responde até às 22:30. Sem resposta, a reserva é cancelada.'),
          findsOneWidget);
    });

    testWidgets('Aceitar responde sim e confirma a hora nova', (tester) async {
      final store = _ClienteFalso(RespostaSugestao.aceite);
      await tester.pumpWidget(ChangeNotifierProvider<ReservationStore>.value(
        value: store,
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => PropostaHoraCartao(
                reservation: sugerida,
                onAceitar: () =>
                    responderSugestaoDeHora(ctx, sugerida, aceitar: true),
                onRecusar: () =>
                    responderSugestaoDeHora(ctx, sugerida, aceitar: false),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.byKey(const ValueKey('aceitar-sugestao')));
      await tester.pumpAndSettle();
      expect(store.respostas, [true]);
      expect(find.text('Reserva confirmada às 21:00. Até já!'), findsOneWidget);
    });

    testWidgets('Recusar pergunta antes e só depois responde não',
        (tester) async {
      final store = _ClienteFalso(RespostaSugestao.recusada);
      await tester.pumpWidget(ChangeNotifierProvider<ReservationStore>.value(
        value: store,
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => PropostaHoraCartao(
                reservation: sugerida,
                onAceitar: () =>
                    responderSugestaoDeHora(ctx, sugerida, aceitar: true),
                onRecusar: () =>
                    responderSugestaoDeHora(ctx, sugerida, aceitar: false),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.byKey(const ValueKey('recusar-sugestao')));
      await tester.pumpAndSettle();
      expect(find.text('Recusar a hora sugerida?'), findsOneWidget);
      expect(store.respostas, isEmpty);
      await tester.tap(find.widgetWithText(FilledButton, 'Recusar'));
      await tester.pumpAndSettle();
      expect(store.respostas, [false]);
      expect(find.text('Reserva cancelada. Podes escolher outra hora.'),
          findsOneWidget);
    });

    test('na lista do cliente fica nas Próximas com "Hora sugerida"', () {
      final dados = juntarReservas(
        mesas: [sugerida],
        agora: DateTime.utc(2026, 12, 2, 22),
      );
      expect(dados.proximas.single.estado, EstadoReserva.horaSugerida);
    });

    test('o modelo lê as colunas novas da base', () {
      final r = ReservationModel.fromSupabase({
        'id': 'x',
        'restaurant_id': 'jyosmi-sushi-guarda',
        'reserved_for': '2026-12-03T20:00:00+00:00',
        'status': 'suggested_other_time',
        'proposed_for': '2026-12-03T21:00:00+00:00',
        'proposed_meal': 'dinner',
        'proposal_expires_at': '2026-12-02T22:30:00+00:00',
        'proposal_original_for': '2026-12-03T20:00:00+00:00',
        'proposal_note': 'Às 20h está cheio',
      });
      expect(r.isSuggestedOtherTime, isTrue);
      expect(r.isPending, isFalse);
      expect(r.proposedFor, DateTime.utc(2026, 12, 3, 21));
      expect(r.proposalNote, 'Às 20h está cheio');
    });
  });

  group('painel admin (PT-BR)', () {
    test('estado novo com nome e filtro próprios', () {
      expect(estadoReservaPtBr('suggested_other_time'),
          'hora sugerida, à espera do cliente');
      expect(kFiltrosReservasAdmin['suggested_other_time'],
          'Hora sugerida, à espera do cliente');
      final lista = [
        _reserva(id: 'a'),
        _reserva(
            id: 'b',
            status: ReservationStatus.suggestedOtherTime,
            sugerida: DateTime.utc(2026, 12, 3, 21)),
        _reserva(id: 'c', status: ReservationStatus.approved),
      ];
      expect(filtrarReservasAdmin(lista, 'suggested_other_time').map((r) => r.id),
          ['b']);
      expect(filtrarReservasAdmin(lista, 'pending').map((r) => r.id), ['a']);
      expect(filtrarReservasAdmin(lista, 'todas').length, 3);
    });

    test('linha da sugestão e do resultado', () {
      expect(
          linhaSugestaoAdmin(_reserva(
              status: ReservationStatus.suggestedOtherTime,
              sugerida: DateTime.utc(2026, 12, 3, 21),
              prazo: DateTime.utc(2026, 12, 2, 22, 30))),
          'Loja sugeriu 03/12 21:00 · cliente responde até 22:30');
      expect(linhaSugestaoAdmin(_reserva(status: 'cancelled', outcome: 'expired')),
          'Sugestão de hora caducou sem resposta');
      expect(linhaSugestaoAdmin(_reserva()), isNull);
    });
  });
}
