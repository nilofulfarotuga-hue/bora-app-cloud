// nota-90 B21 (06/12/2026) — horários especiais e feriados.
//
// Pronto: o dia 25/12 de teste aparece FECHADO (loja, carrinho, agendamento),
// os outros dias seguem o horário de sempre, e o aviso ao cliente só aparece
// com o interruptor `feature_horarios_especiais` ligado.

import 'package:bora_app/models/restaurant_model.dart';
import 'package:bora_app/screens/admin/admin_horarios_especiais_screen.dart';
import 'package:bora_app/screens/admin/admin_platform_settings_screen.dart'
    show kInterruptoresApp;
import 'package:bora_app/services/agendar_pedido.dart';
import 'package:bora_app/services/horarios_especiais.dart';
import 'package:bora_app/services/interruptores_app.dart';
import 'package:bora_app/widgets/bora/aviso_dia_especial.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _semana = DayHours(open: '10:00', close: '22:00');

Map<String, dynamic> _json() => {
      for (final k in ['mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun'])
        k: {'open': '10:00', 'close': '22:00', 'closed': false},
      'special_dates': [
        {'date': '2026-12-25', 'closed': true, 'nome': 'Natal'},
        {
          'date': '2026-12-31',
          'closed': false,
          'open': '10:00',
          'close': '16:00',
          'break_start': null,
          'break_end': null,
          'nome': 'Passagem de ano',
        },
      ],
    };

RestaurantModel _loja(BusinessHours h) => RestaurantModel(
      id: 'loja-b21',
      name: 'Loja B21',
      phone: '',
      address: '',
      email: '',
      photoUrl: '',
      cuisineType: '',
      isPartner: true,
      category: BusinessCategory.restaurant,
      businessHours: h,
    );

// Inverno: Lisboa = UTC.
DateTime _lisboa(int m, int d, int h) => DateTime.utc(2026, m, d, h);

void main() {
  final horas = BusinessHours.fromJson(_json());
  final loja = _loja(horas);

  group('modelo — o 25/12 de teste aparece fechado', () {
    test('lê os dias especiais e os nomes', () {
      expect(horas.specialDates['2026-12-25']!.closed, isTrue);
      expect(horas.nomesDiasEspeciais['2026-12-25'], 'Natal');
      expect(horas.specialDates['2026-12-31']!.open, '10:00');
      expect(horas.nomesDiasEspeciais['2026-12-31'], 'Passagem de ano');
    });

    test('25/12 ao meio-dia: FECHADA para o cliente; 24/12 e 26/12 abertas', () {
      expect(loja.isOpenNow(_lisboa(12, 25, 12)), isFalse);
      expect(loja.fechadaParaClienteEm(_lisboa(12, 25, 12)), isTrue);
      expect(loja.statusLabel(_lisboa(12, 25, 12)), startsWith('Fechada hoje'));
      expect(loja.isOpenNow(_lisboa(12, 24, 12)), isTrue);
      expect(loja.isOpenNow(_lisboa(12, 26, 12)), isTrue);
    });

    test('31/12 com horário diferente: aberta às 12h, fechada às 18h', () {
      expect(loja.isOpenNow(_lisboa(12, 31, 12)), isTrue);
      expect(loja.isOpenNow(_lisboa(12, 31, 18)), isFalse);
      expect(loja.isOpenNow(_lisboa(12, 30, 18)), isTrue);
    });

    test('sem dias especiais o comportamento é o de sempre', () {
      const semEspeciais = BusinessHours(
          mon: _semana, tue: _semana, wed: _semana, thu: _semana,
          fri: _semana, sat: _semana, sun: _semana);
      final l = _loja(semEspeciais);
      expect(l.isOpenNow(_lisboa(12, 25, 12)), isTrue);
      expect(proximoDiaEspecial(semEspeciais, _lisboa(12, 20, 9)), isNull);
    });

    test('o nome volta no toJson e no copyWithDay', () {
      final volta = BusinessHours.fromJson(horas.toJson());
      expect(volta, horas);
      expect(volta.nomesDiasEspeciais['2026-12-25'], 'Natal');
      final mudado = horas.copyWithDay(DateTime.monday, _semana);
      expect(mudado.nomesDiasEspeciais, horas.nomesDiasEspeciais);
    });
  });

  group('agendamento', () {
    test('o 25/12 não tem janelas; o 24/12 tem', () {
      final agora = _lisboa(12, 20, 9);
      expect(
          janelasDoDia(horas: horas, dia: DateTime.utc(2026, 12, 25), agora: agora),
          isEmpty);
      expect(
          janelasDoDia(horas: horas, dia: DateTime.utc(2026, 12, 24), agora: agora),
          isNotEmpty);
    });

    test('31/12: janelas só entre as 10h00 e as 16h00', () {
      final js = janelasDoDia(
          horas: horas,
          dia: DateTime.utc(2026, 12, 31),
          agora: _lisboa(12, 28, 9));
      expect(js.first.horas, '10:00–10:30');
      expect(js.last.horas, '15:30–16:00');
    });
  });

  group('serviço', () {
    test('próximo dia especial e a frase do cliente', () {
      final d = proximoDiaEspecial(horas, _lisboa(12, 20, 9))!;
      expect(d.chave, '2026-12-25');
      expect(d.fechado, isTrue);
      expect(textoDiaEspecialCliente(d, _lisboa(12, 20, 9)), 'Fechada sex 25/12 (Natal)');
      expect(textoDiaEspecialCliente(d, _lisboa(12, 25, 9)), 'Fechada hoje (Natal)');
      expect(textoDiaEspecialCliente(d, _lisboa(12, 24, 9)), 'Fechada amanhã (Natal)');
      final ano = proximoDiaEspecial(horas, _lisboa(12, 27, 9))!;
      expect(textoDiaEspecialCliente(ano, _lisboa(12, 27, 9)),
          'Horário especial qui 31/12: 10h00–16h00 (Passagem de ano)');
      expect(textoDiaEspecialPainel(ano), 'qui 31/12 · 10h00–16h00');
    });

    test('mais de 7 dias à frente não aparece ao cliente', () {
      expect(proximoDiaEspecial(horas, _lisboa(12, 10, 9)), isNull);
      expect(diasEspeciaisDesde(horas, _lisboa(12, 10, 9)).length, 2);
      expect(diasEspeciaisDesde(horas, DateTime.utc(2027, 1, 2)), isEmpty);
    });

    test('feriados sugeridos: Natal, passagem de ano e 27/11 da Guarda', () {
      final f = feriadosSugeridos(_lisboa(12, 6, 9));
      String? nome(int a, int m, int d) =>
          f.where((x) => x.data == DateTime.utc(a, m, d)).firstOrNull?.nome;
      expect(nome(2026, 12, 25), 'Natal');
      expect(nome(2026, 12, 31), 'Passagem de ano');
      expect(nome(2026, 12, 24), 'Véspera de Natal');
      expect(nome(2027, 1, 1), 'Ano Novo');
      expect(nome(2027, 11, 27), 'Dia da Cidade da Guarda');
      expect(nome(2027, 3, 26), 'Sexta-feira Santa'); // Páscoa 2027: 28/03
      expect(nome(2026, 11, 27), isNull, reason: 'já passou');
      for (var i = 1; i < f.length; i++) {
        expect(f[i].data.isBefore(f[i - 1].data), isFalse);
      }
    });

    test('validação do horário especial e erros do servidor', () {
      expect(erroHorarioEspecial(fechado: true), isNull);
      expect(erroHorarioEspecial(fechado: false, abre: '10:00', fecha: '16:00'), isNull);
      expect(erroHorarioEspecial(fechado: false, abre: '25:00', fecha: '16:00'), isNotNull);
      expect(erroHorarioEspecial(fechado: false, abre: '10:00', fecha: '10:00'), isNotNull);
      expect(erroServidorDiaEspecial('desligado'), contains('ainda não'));
      expect(erroServidorDiaEspecial('qualquer'), contains('Tenta de novo'));
    });
  });

  group('interruptor', () {
    tearDown(() => InterruptoresApp.instance.esquecer());

    test('nasce desligado e está na lista do painel', () {
      InterruptoresApp.instance.esquecer();
      expect(InterruptoresApp.horariosEspeciais, 'feature_horarios_especiais');
      expect(
          InterruptoresApp.instance
              .ligadoAgora(InterruptoresApp.horariosEspeciais),
          isFalse);
      expect(kInterruptoresApp, contains('feature_horarios_especiais'));
    });

    testWidgets('ligado: o aviso diz "Fechada sex 25/12 (Natal)"', (t) async {
      InterruptoresApp.instance
          .definirParaTeste({InterruptoresApp.horariosEspeciais: true});
      await t.pumpWidget(MaterialApp(
          home: Scaffold(body: AvisoDiaEspecial(loja: loja, agora: _lisboa(12, 20, 9)))));
      await t.pump();
      expect(find.byKey(const Key('aviso-dia-especial')), findsOneWidget);
      expect(find.text('Fechada sex 25/12 (Natal)'), findsOneWidget);
    });

    testWidgets('desligado: nada aparece', (t) async {
      InterruptoresApp.instance
          .definirParaTeste({InterruptoresApp.horariosEspeciais: false});
      await t.pumpWidget(MaterialApp(
          home: Scaffold(body: AvisoDiaEspecial(loja: loja, agora: _lisboa(12, 20, 9)))));
      await t.pump();
      expect(find.byKey(const Key('aviso-dia-especial')), findsNothing);
    });
  });

  group('painel admin', () {
    test('lê a linha da RPC e exporta CSV', () {
      final l = DiaEspecialLoja.deMapa({
        'restaurant_id': 'loja-b21',
        'loja': 'Loja "B21"',
        'data': '2026-12-25',
        'fechado': true,
        'abre': null,
        'fecha': null,
        'nome': 'Natal',
      })!;
      expect(l.horario, 'Fechado o dia todo');
      final csv = csvDiasEspeciais([l]);
      expect(csv.split('\n').first, 'data;loja;id_loja;fechado;abre;fecha;nome');
      expect(csv, contains('2026-12-25;"Loja ""B21""";"loja-b21";sim;;;"Natal"'));
      expect(DiaEspecialLoja.deMapa({'data': 'x'}), isNull);
    });

    // Revisão: '10h' ou '25:00' iam para o servidor tal e qual; o
    // _parse_hhmm_to_minutes de produção devolve NULL e o is_partner_open
    // deixava a loja ABERTA o dia inteiro ('unparseable_hours').
    test('diálogo: só grava horas HH:MM que o servidor lê', () {
      expect(normalizarHoraPainel('10:00'), '10:00');
      expect(normalizarHoraPainel('10h'), '10:00');
      expect(normalizarHoraPainel('16h00'), '16:00');
      expect(normalizarHoraPainel(' 9:30 '), '09:30');
      expect(normalizarHoraPainel('10.30'), '10:30');
      expect(normalizarHoraPainel('10'), '10:00');
      for (final mau in ['25:00', '10:60', '', 'dez', '10:5', '1000', '-1:00']) {
        expect(normalizarHoraPainel(mau), isNull, reason: mau);
      }
      final re = RegExp(r'^([01][0-9]|2[0-3]):[0-5][0-9]$');
      for (final t in ['10h', '16h00', '9:30', '23:59', '0']) {
        expect(re.hasMatch(normalizarHoraPainel(t)!), isTrue, reason: t);
      }

      expect(erroHorarioPainel(fechado: true, abre: 'x', fecha: 'y'), isNull);
      expect(erroHorarioPainel(fechado: false, abre: '10h', fecha: '16h00'), isNull);
      expect(erroHorarioPainel(fechado: false, abre: '25:00', fecha: '16:00'),
          contains('Hora inválida'));
      expect(erroHorarioPainel(fechado: false, abre: '10:00', fecha: ''),
          contains('Hora inválida'));
      expect(erroHorarioPainel(fechado: false, abre: '10h', fecha: '10:00'),
          contains('diferente'));
    });
  });

  group('revisão: nome do feriado sugerido', () {
    test('grava a chave PT e não a tradução do aparelho', () {
      expect(
          nomeDiaParaGravar('Christmas',
              sugerido: 'Natal', sugeridoTraduzido: 'Christmas'),
          'Natal');
      expect(
          nomeDiaParaGravar(' Natal ',
              sugerido: 'Natal', sugeridoTraduzido: 'Christmas'),
          'Natal');
      expect(
          nomeDiaParaGravar('Festa da loja',
              sugerido: 'Natal', sugeridoTraduzido: 'Christmas'),
          'Festa da loja');
      expect(nomeDiaParaGravar('  '), isNull);
      expect(nomeDiaParaGravar('Férias'), 'Férias');
    });
  });
}
