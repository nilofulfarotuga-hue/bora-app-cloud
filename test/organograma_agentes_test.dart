// Missão organograma-agentes-2026-12-15 (bloco 6): métricas por agente e modo substituto do painel.
import 'package:bora_app/models/organograma_agentes_model.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('corridas, falhas e gasto de hoje (dia de Lisboa) por agente', () {
    final agora = DateTime.utc(2026, 12, 15, 16, 0);
    final m = metricasDasCorridas([
      {'agente': 'torre', 'ok': true, 'quando': '2026-12-15T10:00:00Z', 'custo_eur': 0.02},
      {'agente': 'torre', 'ok': false, 'quando': '2026-12-15T11:00:00Z', 'custo_eur': 0.03},
      {'agente': 'torre', 'ok': true, 'quando': '2026-12-12T11:00:00Z', 'custo_eur': 0.50},
      {'agente': 'cobrador', 'ok': true, 'quando': '2026-12-14T23:30:00Z', 'custo_eur': 0.10},
    ], agora);
    expect(m['torre']!.corridas7d, 3);
    expect(m['torre']!.falhas7d, 1);
    expect(m['torre']!.gastoHojeEur, closeTo(0.05, 1e-9));
    expect(m['torre']!.taxaConclusao, 67);
    expect(m['cobrador']!.gastoHojeEur, 0); // 14/12 23:30 UTC ainda é 14/12 em Lisboa (inverno)
    expect(const MetricasAgente().taxaConclusao, isNull);
  });

  test('modo substituto pela última linha do e2e_log; simulações não contam', () {
    expect(ModoSubstituto.daLinha(null).ligado, isFalse);
    expect(ModoSubstituto.daLinha({'passo': 'ligou', 'detalhe': 'Sem ronda', 'created_at': '2026-12-15T16:00:00Z'}).ligado, isTrue);
    expect(ModoSubstituto.daLinha({'passo': 'desligou', 'detalhe': 'Ronda encontrada'}).ligado, isFalse);
    expect(ModoSubstituto.daLinha({'passo': 'ligou', 'detalhe': 'x [SIMULACAO sem-ronda]'}).ligado, isFalse);
  });

  test('organograma cobre os 26 agentes (25 da missão + financeiro de 17/12) e nenhum motor é Opus por defeito', () {
    expect(kOrganograma.length, 26);
    expect(kOrganograma.containsKey('financeiro'), isTrue);
    expect(kOrganograma['fiscal']!.chefe, 'Claude.ai');
    expect(kOrganograma.values.any((c) => c.motor.toLowerCase().contains('opus')), isFalse);
  });
}
