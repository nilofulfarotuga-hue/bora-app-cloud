import 'package:bora_app/widgets/admin/encomendas_telefone_aguardar_card.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('contagemAteChamar', () {
    final agora = DateTime.utc(2026, 11, 17, 20, 0, 0);

    test('mostra minutos e segundos que faltam', () {
      expect(contagemAteChamar(agora.add(const Duration(minutes: 14, seconds: 5)), agora), '14:05');
      expect(contagemAteChamar(agora.add(const Duration(seconds: 9)), agora), '00:09');
    });

    test('depois da hora diz que está a chamar', () {
      expect(contagemAteChamar(agora, agora), 'a chamar…');
      expect(contagemAteChamar(agora.subtract(const Duration(minutes: 1)), agora), 'a chamar…');
    });

    test('sem hora mostra traço', () {
      expect(contagemAteChamar(null, agora), '—');
    });
  });

  test('lista antiga: só fica o que ainda espera pelo entregador', () {
    final lista = EncomendaAguardar.daListaAntiga([
      {'order_id': 'a', 'loja': 'Jyosmi', 'estado_pedido': 'preparing', 'libertado_em': null, 'cancelado_em': null,
        'chama_estafeta_as': '2026-11-17T20:15:00Z'},
      {'order_id': 'b', 'loja': 'Jyosmi', 'estado_pedido': 'callingDriver', 'libertado_em': '2026-11-17T20:00:00Z',
        'cancelado_em': null},
      {'order_id': 'c', 'loja': 'Fuku', 'estado_pedido': 'preparing', 'libertado_em': null,
        'cancelado_em': '2026-11-17T20:00:00Z'},
      {'order_id': 'd', 'loja': 'Fuku', 'estado_pedido': 'cancelled', 'libertado_em': null, 'cancelado_em': null},
    ]);
    expect(lista.map((p) => p.orderId), ['a']);
    expect(lista.single.loja, 'Jyosmi');
    expect(lista.single.chamaEstafetaAs, DateTime.utc(2026, 11, 17, 20, 15));
  });

  test('resposta da função nova traz o cliente', () {
    final p = EncomendaAguardar.fromMap(const {
      'order_id': 'x1',
      'loja': 'Pôr do Sol',
      'cliente': 'Maria',
      'criado_em': '2026-11-17T19:50:00Z',
      'encomendado_em': null,
      'chama_estafeta_as': '2026-11-17T20:05:00Z',
    });
    expect(p.cliente, 'Maria');
    expect(p.encomendadoEm, isNull);
    expect(p.chamadaAdiada, isFalse);
    expect(p.agendadoPara, isNull);
  });

  // 29/11/2026: botões para adiar a chamada automática do estafeta.
  group('adiar chamada', () {
    test('lê hora mudada à mão e entrega marcada', () {
      final p = EncomendaAguardar.fromMap(const {
        'order_id': 'x2',
        'loja': 'Jyosmi Sushi',
        'chama_estafeta_as': '2026-11-29T19:40:00Z',
        'chamada_adiada': true,
        'agendado_para': '2026-11-29T20:00:00Z',
      });
      expect(p.chamadaAdiada, isTrue);
      expect(p.agendadoPara, DateTime.utc(2026, 11, 29, 20));
      final n = p.comHoraAdiada(DateTime.utc(2026, 11, 29, 19, 50));
      expect(n.chamaEstafetaAs, DateTime.utc(2026, 11, 29, 19, 50));
      expect(n.chamadaAdiada, isTrue);
      expect(n.agendadoPara, p.agendadoPara);
      expect(n.loja, 'Jyosmi Sushi');
    });

    test('motivos em português simples', () {
      for (final k in [
        'falta_minutos_ou_hora',
        'nao_e_encomenda_por_telefone',
        'encomenda_cancelada',
        'estafeta_ja_chamado',
        'pedido_nao_esta_em_preparacao',
        'hora_no_passado_use_chamar_ja',
        'hora_demasiado_longe',
      ]) {
        expect(motivosAdiarChamada.containsKey(k), isTrue, reason: k);
        expect(motivoAdiarChamada(k).contains('_'), isFalse, reason: k);
      }
      expect(motivoAdiarChamada('outro'), contains('outro'));
    });

    test('hora escolhida é a de Lisboa (inverno = UTC)', () {
      final agora = DateTime.utc(2026, 11, 29, 19, 12);
      expect(instanteDaHoraEscolhida(19, 40, agora), DateTime.utc(2026, 11, 29, 19, 40));
    });

    test('hora escolhida no verão desconta uma hora', () {
      final agora = DateTime.utc(2026, 7, 10, 18, 0); // 19:00 em Lisboa
      expect(instanteDaHoraEscolhida(19, 30, agora), DateTime.utc(2026, 7, 10, 18, 30));
    });

    test('passar da meia-noite vai para amanhã; hora que passou há pouco fica hoje', () {
      final agora = DateTime.utc(2026, 11, 29, 23, 50);
      expect(instanteDaHoraEscolhida(0, 10, agora), DateTime.utc(2026, 11, 30, 0, 10));
      expect(instanteDaHoraEscolhida(23, 30, agora), DateTime.utc(2026, 11, 29, 23, 30));
    });
  });
}
