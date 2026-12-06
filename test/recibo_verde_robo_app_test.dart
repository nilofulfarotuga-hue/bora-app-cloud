// 04/12/2026 · missão acerto-sem-teste-2026-12-04, bloco 3: o recibo verde em
// "A minha conta" é tocável, sobe e o robô responde; o painel vê o veredito.
import 'package:flutter_test/flutter_test.dart';
import 'package:bora_app/screens/admin/admin_recibos_verdes_section.dart';
import 'package:bora_app/services/minha_conta.dart';
import 'package:bora_app/services/recibo_verde_service.dart';

void main() {
  group('estadoDoRecibo (semáforo da "A minha conta")', () {
    test('por passar: vermelho e diz para tocar', () {
      final (e, d) = estadoDoRecibo({'recibo_passado': false});
      expect(e, EstadoItemConta.falta);
      expect(d, contains('Toca aqui'));
    });

    test('enviado e o robô a ler: amarelo', () {
      final (e, d) = estadoDoRecibo({
        'recibo_passado': true,
        'robo': {'estado': 'a_ler'},
      });
      expect(e, EstadoItemConta.emAnalise);
      expect(d, contains('robô está a ler'));
    });

    test('recusado: volta a vermelho com o motivo do robô', () {
      final (e, d) = estadoDoRecibo({
        'recibo_passado': true,
        'robo': {
          'estado': 'recusado',
          'motivo_pt': 'O recibo não foi passado com o teu NIF. Passa um recibo novo e envia outra vez.',
        },
      });
      expect(e, EstadoItemConta.falta);
      expect(d, contains('teu NIF'));
    });

    test('aprovado: verde', () {
      final (e, d) = estadoDoRecibo({
        'recibo_passado': true,
        'robo': {'estado': 'aprovado'},
      });
      expect(e, EstadoItemConta.ok);
      expect(d, isNull);
    });

    test('dúvida: amarelo com a explicação', () {
      final (e, d) = estadoDoRecibo({
        'recibo_passado': true,
        'robo': {'estado': 'duvida', 'motivo_pt': 'A nossa equipa vai ver à mão.'},
      });
      expect(e, EstadoItemConta.emAnalise);
      expect(d, 'A nossa equipa vai ver à mão.');
    });

    test('servidor sem o robô: como antes (marcado = verde)', () {
      final (e, _) = estadoDoRecibo({'recibo_passado': true});
      expect(e, EstadoItemConta.ok);
    });
  });

  group('textoVerificacaoRecibo (painel, PT-BR)', () {
    test('sem veredito: ainda lendo', () {
      expect(textoVerificacaoRecibo(null), contains('ainda lendo'));
    });
    test('aprovado pelo robô', () {
      expect(textoVerificacaoRecibo({'estado': 'aprovado', 'por': 'robo'}),
          startsWith('Robô: recibo confirmado'));
    });
    test('recusado pela equipe mostra o problema', () {
      expect(
          textoVerificacaoRecibo({
            'estado': 'recusado',
            'por': 'admin',
            'problemas': ['Valor errado.'],
          }),
          'Equipe: recusado — Valor errado.');
    });
    test('formato antigo {ok:false} conta como recusado', () {
      expect(textoVerificacaoRecibo({'ok': false, 'problemas': ['x']}),
          contains('recusado'));
    });
  });

  group('ReciboVerdeService.esperarVeredito', () {
    test('espera enquanto está a ler e devolve o veredito', () async {
      final respostas = [
        {'ok': true, 'estado': 'a_ler'},
        {'ok': true, 'estado': 'a_ler'},
        {'ok': true, 'estado': 'aprovado', 'motivo_pt': 'ok'},
      ];
      var i = 0;
      final v = await ReciboVerdeService.esperarVeredito(2026, 11,
          intervalo: Duration.zero, ler: () async => respostas[i++]);
      expect(v?['estado'], 'aprovado');
      expect(i, 3);
    });

    test('tempo esgotado: devolve "a_ler"', () async {
      final v = await ReciboVerdeService.esperarVeredito(2026, 11,
          limite: Duration.zero,
          intervalo: Duration.zero,
          ler: () async => {'ok': true, 'estado': 'a_ler'});
      expect(v?['estado'], 'a_ler');
    });
  });
}
