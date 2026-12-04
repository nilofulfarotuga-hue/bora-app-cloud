import 'package:bora_app/models/racao_claude_model.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('lê o jsonb de admin_credito_claude_hoje (ração automática)', () {
    final r = RacaoClaude.fromJson({
      'saldo_usd': 108.3653,
      'racao_hoje_usd': 3.6216,
      'racao_automatica_usd': 3.6216,
      'racao_fixa_usd': null,
      'reserva_clientes_pct': 50,
      'emerson_teto_dia_usd': 0.5,
      'gasto_hoje_usd': 0.0170,
      'dias_ate_proximo': 30,
      'proximo_credito': '2026-12-29',
      'por_robo_hoje': [
        {'robo': 'claude-cliente', 'classe': 'pessoas', 'usd': 0.017, 'chamadas': 1},
      ],
    });
    expect(r.automatica, isTrue);
    expect(r.diasAteProximo, 30);
    expect(r.limiteJaiUsd, closeTo(1.8108, 0.0001));
    expect(r.sobraHojeUsd, closeTo(3.6046, 0.0001));
    expect(r.proximoCredito, DateTime(2026, 12, 29));
    expect(r.porRoboHoje.single.classe, 'pessoas');
  });

  test('ração fixa e resposta vazia não rebentam', () {
    expect(RacaoClaude.fromJson({'racao_fixa_usd': '2.5'}).racaoFixaUsd, 2.5);
    final vazio = RacaoClaude.fromJson(null);
    expect(vazio.porRoboHoje, isEmpty);
    expect(vazio.reservaClientesPct, 50);
    expect(GastoRoboHoje.rotuloClasse('qualquer'), contains('interno'));
  });

  test('04/12: o gasto por robô traz o modelo e marca o interno fora do Haiku', () {
    final r = RacaoClaude.fromJson({
      'por_robo_hoje': [
        {'robo': 'claude-so-ronda', 'classe': 'interno', 'modelo': 'claude-haiku-5-5', 'usd': 0.02, 'chamadas': 9},
        {'robo': 'claude-agente', 'classe': 'interno', 'modelo': 'claude-sonnet-5-5', 'usd': 0.05, 'chamadas': 1},
        {'robo': 'claude-cliente', 'classe': 'pessoas', 'usd': 0.01, 'chamadas': 1},
      ],
    });
    expect(r.porRoboHoje.first.modelo, 'claude-haiku-5-5');
    expect(GastoRoboHoje.rotuloModelo(r.porRoboHoje.first.modelo), 'Haiku');
    expect(r.porRoboHoje.first.internoForaDoHaiku, isFalse);
    expect(r.porRoboHoje[1].internoForaDoHaiku, isTrue);
    expect(r.porRoboHoje[2].modelo, isNull);
    expect(GastoRoboHoje.rotuloModelo(null), 'modelo ?');
    expect(GastoRoboHoje.rotuloClasse('interno'), contains('Haiku'));
  });
}
