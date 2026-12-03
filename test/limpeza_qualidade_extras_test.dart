// Missão limpeza-extras-2026-11-30: fotos antes/depois, extras por tempo, garantia de 48 h e
// «Precisa de mais tempo?». Testes sem rede: o servidor é um falso (LimpezaQualidadeApi).
import 'dart:typed_data';

import 'package:bora_app/models/cleaning_qualidade_models.dart';
import 'package:bora_app/services/limpeza_qualidade_service.dart';
import 'package:bora_app/widgets/limpeza_qualidade/escolha_extras_limpeza.dart';
import 'package:bora_app/widgets/limpeza_qualidade/fotos_e_garantia_cliente.dart';
import 'package:bora_app/widgets/limpeza_qualidade/fotos_limpeza_profissional.dart';
import 'package:bora_app/widgets/limpeza_qualidade/tempo_extra_cliente.dart';
import 'package:bora_app/widgets/limpeza_qualidade/tempo_extra_profissional.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _ServidorFalso implements LimpezaQualidadeApi {
  _ServidorFalso({this.defs = QualidadeDefs.desligado, this.tempo = TempoExtraEstado.nada});

  QualidadeDefs defs;
  TempoExtraEstado tempo;
  List<CleaningPhoto> fotosGuardadas = [];
  GarantiaEstado garantiaEstado = GarantiaEstado.nada;
  final chamadas = <String>[];

  @override
  Future<QualidadeDefs> definicoes() async => defs;
  @override
  Future<List<CleaningPhoto>> fotos(String bookingId) async => fotosGuardadas;
  @override
  Future<String?> urlFoto(String path) async => null;
  @override
  Future<void> enviarFoto(String bookingId, String kind, Uint8List bytes, {String extensao = 'jpg'}) async {
    chamadas.add('foto:$kind:${bytes.length}');
    fotosGuardadas = [
      ...fotosGuardadas,
      CleaningPhoto(id: 'f${fotosGuardadas.length}', bookingId: bookingId, kind: kind, path: '$bookingId/$kind/x.jpg', role: 'cleaner'),
    ];
  }

  @override
  Future<List<CleaningExtra>> catalogoExtras() async => const [];
  @override
  Future<int> centsPorHora() async => 1200;
  @override
  Future<Map<String, dynamic>?> juntarExtras(String bookingId, List<String> codigos) async => null;
  @override
  Future<TempoExtraEstado> tempoExtra(String bookingId) async => tempo;
  @override
  Future<TempoExtraPedido> pedirTempoExtra(String bookingId, int horas, String metodo, String chave) async {
    chamadas.add('pedir:$horas:$metodo');
    return TempoExtraPedido(id: 'p1', horas: horas, cents: horas * 1200, proCents: horas * 1020, metodo: metodo, estado: 'pedido');
  }

  /// O que o servidor responde quando a profissional aceita (por omissão: dinheiro, pago logo).
  TempoExtraPedido? respostaAoAceitar;

  @override
  Future<TempoExtraPedido> responderTempoExtra(String pedidoId, bool aceitar) async {
    chamadas.add('responder:$pedidoId:$aceitar');
    if (aceitar && respostaAoAceitar != null) return respostaAoAceitar!;
    return TempoExtraPedido(id: pedidoId, horas: 1, cents: 1200, proCents: 1020, metodo: 'cash', estado: aceitar ? 'pago' : 'recusado');
  }

  @override
  Future<String> autenticarTempoExtra(String pedidoId) async {
    chamadas.add('autenticar:$pedidoId');
    return 'pago';
  }

  @override
  Future<String> cobrarTempoExtra(String pedidoId, {String? telefone}) async {
    chamadas.add('cobrar:$pedidoId:${telefone ?? '-'}');
    return 'a_cobrar';
  }

  @override
  Future<String> confirmarTempoExtra(String pedidoId) async => 'a_cobrar';
  @override
  Future<GarantiaEstado> garantia(String bookingId) async => garantiaEstado;
  @override
  Future<void> pedirGarantia(String bookingId, String motivo, DateTime quando) async => chamadas.add('garantia:$motivo');
}

Widget _app(Widget filho) => MaterialApp(home: Scaffold(body: SingleChildScrollView(child: filho)));

const _ligado = QualidadeDefs(disponivel: true, tempoExtraLigado: true, garantiaLigada: true, extrasLigados: true);

void main() {
  group('modelos', () {
    test('definições: sem servidor fica tudo desligado; ler converte tipos', () {
      expect(QualidadeDefs.desligado.disponivel, isFalse);
      final d = QualidadeDefs.fromJson({
        'fotos_obrigatorias': true,
        'fotos_min_antes': 2,
        'fotos_min_depois': '1',
        'tempo_extra_max_horas': 3,
        'extras_ligados': false,
      });
      expect(d.disponivel, isTrue);
      expect(d.fotosObrigatorias, isTrue);
      expect(d.fotosMinAntes, 2);
      expect(d.fotosMinDepois, 1);
      expect(d.extrasLigados, isFalse);
      expect(d.tempoExtraLigado, isFalse, reason: 'chave em falta = desligado');
    });

    test('fotos em falta só contam com «obrigatórias» ligado', () {
      const off = QualidadeDefs(disponivel: true, fotosObrigatorias: false);
      expect(off.fotosEmFalta(antes: 0, depois: 0), (antes: 0, depois: 0));
      const on = QualidadeDefs(disponivel: true, fotosObrigatorias: true, fotosMinAntes: 2, fotosMinDepois: 1);
      expect(on.fotosEmFalta(antes: 1, depois: 0), (antes: 1, depois: 1));
      expect(on.fotosEmFalta(antes: 3, depois: 2), (antes: 0, depois: 0));
    });

    test('extras: tempo ao preço/h, arredondado ao cêntimo como o servidor', () {
      const forno = CleaningExtra(codigo: 'forno', nome: 'Forno por dentro', minutos: 30);
      const engomar = CleaningExtra(codigo: 'engomar', nome: 'Engomar roupa', minutos: 60);
      expect(forno.cents(1200), 600);
      expect(forno.cents(1100), 550);
      const vinte = CleaningExtra(codigo: 'x_y', nome: 'x', minutos: 20);
      expect(vinte.cents(1100), 367, reason: '20 min a 11 €/h = 3,666… → 3,67 €');
      final s = somaExtras([forno, engomar], 1200);
      expect(s.minutos, 90);
      expect(s.cents, 1800);
      expect(duracaoCurta(90), '1 h 30');
      expect(duracaoCurta(30), '30 min');
      expect(duracaoCurta(60), '1 h');
      expect(euros(1800), '18,00 €');
    });

    test('tempo extra: opções sem passar do máximo, cartão só com cartão guardado', () {
      final e = TempoExtraEstado.fromJson({
        'ligado': true,
        'em_curso': true,
        'horas_restantes': 1,
        'cents_por_hora': 1200,
        'cartao_last4': null,
        'metodo_reserva': 'mbway',
        'pedidos': [
          {'id': 'a', 'horas': 2, 'cents': 2400, 'pro_cents': 2040, 'metodo': 'cash', 'estado': 'pago'},
        ],
      });
      expect(e.opcoesHoras, [1]);
      expect(e.horasPagas, 2);
      expect(e.metodos, ['mbway', 'cash']);
      expect(e.podePedir, isTrue);
      final comCartao = TempoExtraEstado.fromJson({'ligado': true, 'em_curso': true, 'horas_restantes': 3, 'cartao_last4': '4242'});
      expect(comCartao.metodos.first, 'card');
      expect(comCartao.opcoesHoras, [1, 2]);
      final equipa = TempoExtraEstado.fromJson({'ligado': true, 'em_curso': true, 'equipa': true, 'horas_restantes': 3});
      expect(equipa.podePedir, isFalse);
      final cheio = TempoExtraEstado.fromJson({'ligado': true, 'em_curso': true, 'horas_restantes': 0});
      expect(cheio.podePedir, isFalse);
    });

    test('tempo extra: um pedido em aberto bloqueia outro e conta os segundos', () {
      final agora = DateTime(2026, 11, 30, 10);
      final p = TempoExtraPedido(
          id: 'p', horas: 1, cents: 1200, proCents: 1020, metodo: 'cash', estado: 'pedido',
          responderAte: agora.add(const Duration(minutes: 4, seconds: 30)));
      expect(p.aberto, isTrue);
      expect(p.segundosParaResponder(agora), 270);
      expect(p.segundosParaResponder(agora.add(const Duration(minutes: 10))), 0);
      final e = TempoExtraEstado(ligado: true, emCurso: true, horasRestantes: 3, pedidos: [p]);
      expect(e.pedidoAberto?.id, 'p');
      expect(e.podePedir, isFalse);
    });

    test('garantia: frase do estado e mensagens do servidor em PT-PT', () {
      final g = GarantiaEstado.fromJson({'ligada': true, 'pode_pedir': false, 'garantia': {'estado': 'outra_profissional'}});
      expect(g.frase, 'Garantia marcada. Voltamos sem custo.');
      expect(mensagemQualidade(Exception('P0001: faltam_fotos: antes 0/1')), 'Faltam as fotos antes e depois para concluir.');
      expect(mensagemQualidade(Exception('maximo_de_horas: 3')), contains('máximo de horas'));
      expect(mensagemQualidade(Exception('coisa nova')), 'Não foi possível. Tenta de novo.');
    });

    test('caminho da foto no bucket', () {
      expect(CleaningPhoto.caminho('b1', 'antes', '1.jpg'), 'b1/antes/1.jpg');
    });
  });

  group('ecrãs', () {
    testWidgets('sem o servidor novo, nada aparece (app pode ir às lojas antes)', (t) async {
      final s = _ServidorFalso();
      await t.pumpWidget(_app(Column(children: [
        TempoExtraCliente(bookingId: 'b', api: s, intervalo: Duration.zero),
        FotosLimpezaProfissional(bookingId: 'b', podeAntes: true, podeDepois: true, api: s),
        FotosEGarantiaCliente(bookingId: 'b', api: s, mostrarImagens: false),
        PedidoTempoExtraProfissional(bookingId: 'b', api: s, intervalo: Duration.zero),
      ])));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('limpeza_tempo_extra_botao')), findsNothing);
      expect(find.byKey(const Key('limpeza_fotos_profissional')), findsNothing);
      expect(find.byKey(const Key('limpeza_fotos_garantia_cliente')), findsNothing);
      expect(find.byKey(const Key('limpeza_tempo_extra_pedido_pro')), findsNothing);
    });

    testWidgets('cliente pede +2 h em dinheiro: preço do servidor e pedido à profissional', (t) async {
      final s = _ServidorFalso(
          defs: _ligado,
          tempo: const TempoExtraEstado(ligado: true, emCurso: true, horasRestantes: 3, centsPorHora: 1100, metodoReserva: 'cash'));
      await t.pumpWidget(_app(TempoExtraCliente(bookingId: 'b', api: s, intervalo: Duration.zero)));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('limpeza_tempo_extra_botao')));
      await t.pumpAndSettle();
      expect(find.text('+1 h · 11,00 €'), findsOneWidget);
      await t.tap(find.byKey(const Key('limpeza_tempo_extra_h2')));
      await t.pumpAndSettle();
      expect(find.text('Total: 22,00 € (11,00 € por hora)'), findsOneWidget);
      expect(find.byKey(const Key('limpeza_tempo_extra_m_card')), findsNothing, reason: 'sem cartão guardado');
      await t.tap(find.byKey(const Key('limpeza_tempo_extra_pedir')));
      await t.pumpAndSettle();
      expect(s.chamadas, contains('pedir:2:cash'));
    });

    testWidgets('cliente vê a espera pela profissional e não pode pedir outra vez', (t) async {
      final agora = DateTime(2026, 11, 30, 10);
      final s = _ServidorFalso(
          defs: _ligado,
          tempo: TempoExtraEstado(ligado: true, emCurso: true, horasRestantes: 3, centsPorHora: 1200, pedidos: [
            TempoExtraPedido(id: 'p', horas: 1, cents: 1200, proCents: 1020, metodo: 'cash', estado: 'pedido',
                responderAte: agora.add(const Duration(minutes: 5))),
          ]));
      await t.pumpWidget(_app(TempoExtraCliente(bookingId: 'b', api: s, intervalo: Duration.zero, agora: () => agora)));
      // o círculo de espera gira sempre: pump() em vez de pumpAndSettle()
      await t.pump();
      await t.pump();
      expect(find.byKey(const Key('limpeza_tempo_extra_a_espera')), findsOneWidget);
      expect(find.textContaining('5:00'), findsOneWidget);
      expect(find.byKey(const Key('limpeza_tempo_extra_botao')), findsNothing);
    });

    testWidgets('aceite com cartão guardado: cobra UMA vez', (t) async {
      final s = _ServidorFalso(
          defs: _ligado,
          tempo: const TempoExtraEstado(ligado: true, emCurso: true, horasRestantes: 2, cartaoLast4: '4242', pedidos: [
            TempoExtraPedido(id: 'p9', horas: 1, cents: 1000, proCents: 918, metodo: 'card', estado: 'a_cobrar'),
          ]));
      final k = GlobalKey();
      await t.pumpWidget(_app(TempoExtraCliente(key: k, bookingId: 'b', api: s, intervalo: Duration.zero)));
      await t.pumpAndSettle();
      expect(s.chamadas.where((c) => c.startsWith('cobrar:p9')).length, 1);
      expect(find.byKey(const Key('limpeza_tempo_extra_a_cobrar')), findsOneWidget);
    });

    testWidgets('aceite com MB Way: pede o número e cobra com ele', (t) async {
      final s = _ServidorFalso(
          defs: _ligado,
          tempo: const TempoExtraEstado(ligado: true, emCurso: true, horasRestantes: 2, pedidos: [
            TempoExtraPedido(id: 'm1', horas: 1, cents: 1200, proCents: 1020, metodo: 'mbway', estado: 'a_cobrar'),
          ]));
      await t.pumpWidget(_app(TempoExtraCliente(bookingId: 'b', api: s, intervalo: Duration.zero)));
      await t.pumpAndSettle();
      expect(s.chamadas.where((c) => c.startsWith('cobrar')), isEmpty, reason: 'MB Way só com o número');
      await t.enterText(find.byKey(const Key('limpeza_tempo_extra_tel')), '912345678');
      await t.tap(find.byKey(const Key('limpeza_tempo_extra_pagar_mbway')));
      await t.pumpAndSettle();
      expect(s.chamadas, contains('cobrar:m1:912345678'));
    });

    testWidgets('profissional: ganho em número grande, relógio e Aceito', (t) async {
      final agora = DateTime(2026, 11, 30, 10);
      final s = _ServidorFalso(
          defs: _ligado,
          tempo: TempoExtraEstado(ligado: true, emCurso: true, horasRestantes: 3, pedidos: [
            TempoExtraPedido(id: 'p1', horas: 1, cents: 1200, proCents: 1020, metodo: 'cash', estado: 'pedido',
                responderAte: agora.add(const Duration(minutes: 3, seconds: 5))),
          ]));
      await t.pumpWidget(_app(PedidoTempoExtraProfissional(bookingId: 'b', api: s, intervalo: Duration.zero, agora: () => agora)));
      await t.pumpAndSettle();
      final ganho = t.widget<Text>(find.byKey(const Key('limpeza_tempo_extra_ganho')));
      expect(ganho.data, '+10,20 €');
      expect(ganho.style?.fontSize, greaterThanOrEqualTo(32));
      expect(find.text('Responde em 3:05'), findsOneWidget);
      await t.tap(find.byKey(const Key('limpeza_tempo_extra_aceitar')));
      await t.pumpAndSettle();
      expect(s.chamadas, contains('responder:p1:true'));
    });

    testWidgets('profissional: fotos obrigatórias dizem o que falta e a foto antes é enviada', (t) async {
      final s = _ServidorFalso(defs: const QualidadeDefs(disponivel: true, fotosObrigatorias: true));
      await t.pumpWidget(_app(FotosLimpezaProfissional(
        bookingId: 'b',
        podeAntes: true,
        podeDepois: true,
        api: s,
        escolherFoto: () async => (bytes: Uint8List.fromList([1, 2, 3]), ext: 'jpg'),
      )));
      await t.pumpAndSettle();
      expect(find.text('Fotos antes e depois (obrigatórias)'), findsOneWidget);
      expect(find.text('Para concluir faltam: 1 antes e 1 depois.'), findsOneWidget);
      await t.tap(find.byKey(const Key('limpeza_foto_antes')));
      await t.pumpAndSettle();
      expect(s.chamadas, contains('foto:antes:3'));
      expect(find.text('Antes: 1 · Depois: 0'), findsOneWidget);
      expect(find.text('Para concluir faltam: 1 depois.'), findsOneWidget);
    });

    testWidgets('cliente: botão da garantia e pedido com motivo', (t) async {
      final s = _ServidorFalso(defs: _ligado)
        ..garantiaEstado = GarantiaEstado(ligada: true, podePedir: true, ate: DateTime.utc(2026, 12, 2, 10));
      await t.pumpWidget(_app(FotosEGarantiaCliente(bookingId: 'b', api: s, mostrarImagens: false)));
      await t.pumpAndSettle();
      expect(find.text('Não ficou bem? Voltamos em 48 h sem custo'), findsOneWidget);
      expect(find.text('Podes pedir até 02/12 10:00.'), findsOneWidget);
      await t.tap(find.byKey(const Key('limpeza_garantia_botao')));
      await t.pumpAndSettle();
      final pedir = t.widget<FilledButton>(find.byKey(const Key('limpeza_garantia_pedir')));
      expect(pedir.onPressed, isNull, reason: 'sem motivo nem hora não se pede');
    });

    testWidgets('extras: escolher soma tempo e preço', (t) async {
      var escolhidos = <String>{};
      const cat = [
        CleaningExtra(codigo: 'forno', nome: 'Forno por dentro', minutos: 30),
        CleaningExtra(codigo: 'engomar', nome: 'Engomar roupa', minutos: 60),
      ];
      await t.pumpWidget(MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (_, set) => EscolhaExtrasLimpeza(
              catalogo: cat,
              escolhidos: escolhidos,
              centsPorHora: 1200,
              onChanged: (v) => set(() => escolhidos = v),
            ),
          ),
        ),
      ));
      expect(find.text('Forno por dentro · +30 min · +6,00 €'), findsOneWidget);
      expect(find.byKey(const Key('limpeza_extras_soma')), findsNothing);
      await t.tap(find.byKey(const Key('limpeza_extra_forno')));
      await t.pump();
      await t.tap(find.byKey(const Key('limpeza_extra_engomar')));
      await t.pump();
      expect(escolhidos, {'forno', 'engomar'});
      expect(find.text('Extras: +1 h 30 · +18,00 € (somados ao total)'), findsOneWidget);
    });
  });

  // 01/12/2026 — acertos do adendo «mais tempo» (PROPOSTA-6): equipa, conflito, janela, 3D Secure.
  group('mais tempo — acertos', () {
    final fim = DateTime(2026, 12, 1, 14, 0);

    test('equipa com o servidor novo: pode pedir, preço × profissionais, sem dinheiro', () {
      final e = TempoExtraEstado.fromJson({
        'ligado': true, 'em_curso': true, 'equipa': true, 'profissionais': 2, 'horas_restantes': 2,
        'cents_por_hora': 1000, 'cartao_last4': '4242', 'aceita_dinheiro': false,
        'acaba_as': fim.toUtc().toIso8601String(), 'dentro_da_janela': true, 'booking_id': 'slot1',
      });
      expect(e.servidorNovo, isTrue);
      expect(e.podePedir, isTrue);
      expect(e.centsPorHoraTotal, 2000);
      expect(e.metodos, ['card', 'mbway']);
      expect(e.bookingIdPedido, 'slot1');
    });

    test('fora da janela (15 min depois do fim) já não se pede; conflito sem tempo nenhum', () {
      final fora = TempoExtraEstado.fromJson({
        'ligado': true, 'em_curso': true, 'horas_restantes': 2,
        'acaba_as': fim.toIso8601String(), 'dentro_da_janela': false,
      });
      expect(fora.podePedir, isFalse);
      final conflito = TempoExtraEstado.fromJson({
        'ligado': true, 'em_curso': true, 'horas_restantes': 0, 'limite_motivo': 'outra_limpeza',
        'acaba_as': fim.toIso8601String(), 'dentro_da_janela': true,
      });
      expect(conflito.podePedir, isFalse);
      expect(conflito.semTempoPorOutraLimpeza, isTrue);
    });

    test('pedido de equipa: conta as que aceitaram e a resposta de cada vaga', () {
      final p = TempoExtraPedido.fromJson({
        'id': 'p', 'horas': 1, 'cents': 2000, 'pro_cents': 850, 'metodo': 'card', 'estado': 'pedido',
        'requer_autenticacao': false,
        'vagas': [
          {'booking_id': 'b1', 'resposta': 'aceite'},
          {'booking_id': 'b2', 'resposta': null},
        ],
      });
      expect(p.profissionais, 2);
      expect(p.aceites, 1);
      expect(p.respostaDe('b1'), 'aceite');
      expect(p.respostaDe('b2'), isNull);
    });

    testWidgets('cliente: «A limpeza acaba às 14:00», limite pela limpeza seguinte, Trocar e botão com preço', (t) async {
      final s = _ServidorFalso(
          defs: _ligado,
          tempo: TempoExtraEstado(
              ligado: true, emCurso: true, horasRestantes: 1, centsPorHora: 1200, cartaoLast4: '4242',
              metodoReserva: 'card', acabaAs: fim, limiteMotivo: 'outra_limpeza',
              proximaAs: DateTime(2026, 12, 1, 15, 45)));
      await t.pumpWidget(_app(TempoExtraCliente(bookingId: 'b', api: s, intervalo: Duration.zero)));
      await t.pumpAndSettle();
      expect(find.text('A limpeza acaba às 14:00'), findsOneWidget);
      await t.tap(find.byKey(const Key('limpeza_tempo_extra_botao')));
      await t.pumpAndSettle();
      expect(find.text('A profissional tem outra limpeza às 15:45: dá no máximo +1 h.'), findsOneWidget);
      expect(find.byKey(const Key('limpeza_tempo_extra_h2')), findsNothing, reason: 'só dá 1 h');
      expect(find.text('Pagas com: Cartão •••• 4242'), findsOneWidget);
      expect(find.byKey(const Key('limpeza_tempo_extra_m_mbway')), findsNothing, reason: 'lista só abre no Trocar');
      await t.tap(find.byKey(const Key('limpeza_tempo_extra_trocar')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('limpeza_tempo_extra_m_mbway')));
      await t.pumpAndSettle();
      expect(find.text('Pagas com: MB Way'), findsOneWidget);
      expect(find.text('Pedir mais 1 hora — 12,00 €'), findsOneWidget);
      await t.tap(find.byKey(const Key('limpeza_tempo_extra_pedir')));
      await t.pumpAndSettle();
      expect(s.chamadas, contains('pedir:1:mbway'));
    });

    testWidgets('cliente: equipa de 2 paga o dobro e não vê dinheiro', (t) async {
      final s = _ServidorFalso(
          defs: _ligado,
          tempo: TempoExtraEstado(
              ligado: true, emCurso: true, equipa: true, profissionais: 2, horasRestantes: 2, centsPorHora: 1000,
              cartaoLast4: '4242', metodoReserva: 'mbway', acabaAs: fim, aceitaDinheiro: false,
              bookingIdPedido: 'slot1'));
      await t.pumpWidget(_app(TempoExtraCliente(bookingId: 'slot2', api: s, intervalo: Duration.zero)));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('limpeza_tempo_extra_botao')));
      await t.pumpAndSettle();
      expect(find.text('+1 h · 20,00 €'), findsOneWidget);
      // Com cartão guardado há o que trocar: a lista abre e não traz dinheiro.
      await t.tap(find.byKey(const Key('limpeza_tempo_extra_trocar')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('limpeza_tempo_extra_m_card')), findsOneWidget);
      expect(find.byKey(const Key('limpeza_tempo_extra_m_mbway')), findsOneWidget);
      expect(find.byKey(const Key('limpeza_tempo_extra_m_cash')), findsNothing);
      await t.tap(find.byKey(const Key('limpeza_tempo_extra_m_mbway')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('limpeza_tempo_extra_pedir')));
      await t.pumpAndSettle();
      expect(s.chamadas, contains('pedir:1:mbway'));
    });

    testWidgets('cliente: equipa só com MB Way (sem cartão nem dinheiro) não tem «Trocar»', (t) async {
      final s = _ServidorFalso(
          defs: _ligado,
          tempo: TempoExtraEstado(
              ligado: true, emCurso: true, equipa: true, profissionais: 2, horasRestantes: 2, centsPorHora: 1000,
              metodoReserva: 'mbway', acabaAs: fim, aceitaDinheiro: false, bookingIdPedido: 'slot1'));
      await t.pumpWidget(_app(TempoExtraCliente(bookingId: 'slot2', api: s, intervalo: Duration.zero)));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('limpeza_tempo_extra_botao')));
      await t.pumpAndSettle();
      expect(find.text('Pagas com: MB Way'), findsOneWidget);
      expect(find.byKey(const Key('limpeza_tempo_extra_trocar')), findsNothing);
      expect(find.byKey(const Key('limpeza_tempo_extra_m_cash')), findsNothing);
      await t.tap(find.byKey(const Key('limpeza_tempo_extra_pedir')));
      await t.pumpAndSettle();
      expect(s.chamadas, contains('pedir:1:mbway'));
    });

    testWidgets('cliente: a limpeza seguinte não deixa tempo nenhum → diz porquê, sem botão', (t) async {
      final s = _ServidorFalso(
          defs: _ligado,
          tempo: TempoExtraEstado(ligado: true, emCurso: true, horasRestantes: 0, acabaAs: fim, limiteMotivo: 'outra_limpeza'));
      await t.pumpWidget(_app(TempoExtraCliente(bookingId: 'b', api: s, intervalo: Duration.zero)));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('limpeza_tempo_extra_botao')), findsNothing);
      expect(find.byKey(const Key('limpeza_tempo_extra_sem_tempo')), findsOneWidget);
    });

    testWidgets('cliente: o banco pede confirmação (3D Secure) → botão Confirmar pagamento', (t) async {
      final s = _ServidorFalso(
          defs: _ligado,
          tempo: const TempoExtraEstado(ligado: true, emCurso: true, horasRestantes: 2, cartaoLast4: '4242', pedidos: [
            TempoExtraPedido(id: 'p3', horas: 1, cents: 1200, proCents: 1020, metodo: 'card', estado: 'a_cobrar',
                requerAutenticacao: true),
          ]));
      await t.pumpWidget(_app(TempoExtraCliente(bookingId: 'b', api: s, intervalo: Duration.zero)));
      await t.pumpAndSettle();
      expect(find.text('O teu banco pede confirmação para pagar 12,00 €.'), findsOneWidget);
      await t.tap(find.byKey(const Key('limpeza_tempo_extra_confirmar_banco')));
      await t.pumpAndSettle();
      expect(s.chamadas, contains('autenticar:p3'));
    });

    testWidgets('profissional: aceitar no cartão manda cobrar logo (não espera pelo cliente)', (t) async {
      final agora = DateTime(2026, 12, 1, 13, 50);
      final s = _ServidorFalso(
          defs: _ligado,
          tempo: TempoExtraEstado(ligado: true, emCurso: true, horasRestantes: 2, acabaAs: fim, pedidos: [
            TempoExtraPedido(id: 'c1', horas: 1, cents: 1200, proCents: 1020, metodo: 'card', estado: 'pedido',
                responderAte: agora.add(const Duration(minutes: 5))),
          ]))
        ..respostaAoAceitar =
            const TempoExtraPedido(id: 'c1', horas: 1, cents: 1200, proCents: 1020, metodo: 'card', estado: 'a_cobrar');
      await t.pumpWidget(_app(PedidoTempoExtraProfissional(bookingId: 'b', api: s, intervalo: Duration.zero, agora: () => agora)));
      await t.pumpAndSettle();
      expect(find.text('O cliente pede mais 1 h (até às 15:00)'), findsOneWidget);
      await t.tap(find.byKey(const Key('limpeza_tempo_extra_aceitar')));
      await t.pumpAndSettle();
      expect(s.chamadas, containsAllInOrder(['responder:c1:true', 'cobrar:c1:-']));
    });

    testWidgets('profissional da equipa que já aceitou: espera pelas outras, sem botões', (t) async {
      final agora = DateTime(2026, 12, 1, 13, 50);
      final s = _ServidorFalso(
          defs: _ligado,
          tempo: TempoExtraEstado(ligado: true, emCurso: true, horasRestantes: 2, acabaAs: fim, pedidos: [
            TempoExtraPedido(id: 'e1', horas: 1, cents: 2400, proCents: 1020, metodo: 'card', estado: 'pedido',
                responderAte: agora.add(const Duration(minutes: 4)),
                vagas: const [(bookingId: 'b1', resposta: 'aceite'), (bookingId: 'b2', resposta: null)]),
          ]));
      await t.pumpWidget(_app(PedidoTempoExtraProfissional(bookingId: 'b1', api: s, intervalo: Duration.zero, agora: () => agora)));
      await t.pumpAndSettle();
      expect(find.text('Aceitaste. À espera das outras profissionais (1 de 2).'), findsOneWidget);
      expect(find.byKey(const Key('limpeza_tempo_extra_aceitar')), findsNothing);
    });
  });
}
