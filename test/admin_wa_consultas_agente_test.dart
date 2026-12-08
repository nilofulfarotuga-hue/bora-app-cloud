// 08/12/2026 (missão robos-sabem-tudo, adendo 1, escada c): paridade do painel para a fila wa_consultas_agente.
import 'dart:io';

import 'package:bora_app/screens/admin/admin_wa_consultas_agente_screen.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('o ecrã está no menu do painel', () {
    final menu = File('lib/screens/admin/admin_menu_registry.dart').readAsStringSync();
    expect(menu, contains("id: 'clientes_wa_consultas_agente'"));
    expect(menu, contains('builder: () => const AdminWaConsultasAgenteScreen()'));
  });

  test('usa só as RPCs de admin da migração (ver, responder, devolver, ligar)', () {
    final fonte = File('lib/screens/admin/admin_wa_consultas_agente_screen.dart').readAsStringSync();
    for (final rpc in const [
      'admin_wa_consultas_agente',
      'admin_wa_consulta_responder',
      'admin_wa_consulta_devolver',
      'admin_wa_consultar_agente_ligar',
    ]) {
      expect(fonte, contains("'$rpc'"));
    }
    final mig = File('supabase/migrations/20261208184121_wa_consultas_agente_admin_2026_12_08.sql').readAsStringSync();
    expect(mig, contains('is_admin()'));
    expect(mig, contains("'wa_consultar_agente_ligado', 'false'::jsonb"));
  });

  test('cada estado da fila tem nome em português', () {
    for (final e in const ['pendente', 'a_tratar', 'respondida', 'enviada', 'expirada', 'erro']) {
      expect(rotuloEstadoConsulta(e), isNot(e));
    }
  });
}
