import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bora_app/l10n/bora_lang.dart';
import 'package:bora_app/models/plano_casa.dart';
import 'package:bora_app/screens/admin/admin_plano_casa_screen.dart';
import 'package:bora_app/screens/client/plano_casa_screen.dart';
import 'package:bora_app/services/plano_casa_service.dart';
import 'package:bora_app/stores/plano_casa_store.dart';

import 'fabrica_de_fotos.dart';

/// nota-90 B37 · fotos do "Pronto" do bloco: um plano de teste com as três
/// coisas no calendário (limpeza do plano, cabaz semanal por confirmar na
/// véspera, lembrete da farmácia) e o painel do admin. Sem servidor: os dados
/// são os que o plano_casa_calendario devolve (formato provado na prova local
/// do SQL).
final _hoje = DateTime(2026, 12, 10); // quinta-feira

class _Api implements PlanoCasaApi {
  @override
  Future<List<EventoCasa>> calendario({int dias = 14}) async =>
      EventoCasa.daLista([
        {'tipo': 'cabaz', 'data': '2026-12-11', 'nome': 'Continente',
         'ref_id': 'cab-1', 'itens': 12, 'estado': 'por_confirmar',
         'precisa_confirmar': true},
        {'tipo': 'limpeza', 'data': '2026-12-15', 'hora': '10:00',
         'ref_id': 'plano-1', 'estado': 'scheduled', 'confirmado': true},
        {'tipo': 'farmacia', 'data': '2026-12-15',
         'nome': 'Farmácia Central', 'ref_id': 'lem-1', 'estado': 'lembrete'},
        {'tipo': 'cabaz', 'data': '2026-12-18', 'nome': 'Continente',
         'ref_id': 'cab-1', 'itens': 12, 'estado': 'agendado'},
        {'tipo': 'limpeza', 'data': '2026-12-22', 'hora': '10:00',
         'ref_id': 'plano-1', 'estado': 'plano', 'confirmado': true},
      ]);
  @override
  Future<List<CabazCasa>> cabazes() async => [
        CabazCasa.deMapa({
          'id': 'cab-1', 'nome': 'Cabaz da semana', 'order_id': 'p-42',
          'loja': 'Continente', 'dia_semana': 5,
          'proxima_entrega': '2026-12-11',
          'itens': [
            {'nome': 'Leite meio-gordo', 'quantidade': 6},
            {'nome': 'Pão de forma', 'quantidade': 2},
            {'nome': 'Bananas', 'quantidade': 1},
            {'nome': 'Ovos', 'quantidade': 12},
          ],
        })!,
      ];
  @override
  Future<bool> resumoLigado() async => true;
  @override
  Future<void> definirResumo(bool ligado) async {}
  @override
  Future<String> criarCabaz(
          {required String orderId, required int diaSemana, String? nome}) async =>
      'x';
  @override
  Future<void> mudarDia(String cabazId, int diaSemana) async {}
  @override
  Future<void> desligar(String cabazId) async {}
  @override
  Future<String> confirmar(String cabazId) async => 'p-42';
  @override
  Future<void> saltar(String cabazId) async {}
}

class _AdminApi implements PlanoCasaAdminApi {
  @override
  Future<PlanoCasaResumoAdmin> resumo() async => PlanoCasaResumoAdmin.deMapa({
        'ligado': false, 'vespera_hora': 18, 'resumo_hora': 19,
        'max_cabazes': 3, 'cabazes_ativos': 1, 'clientes_com_cabaz': 1,
        'clientes_resumo': 1, 'confirmados_30d': 1, 'saltados_30d': 0,
        'avisos_30d': 1, 'resumos_30d': 1,
      });
  @override
  Future<List<PlanoCasaCabazAdmin>> cabazes() async => [
        PlanoCasaCabazAdmin.deMapa({
          'id': 'c1', 'nome': 'Cabaz da semana', 'loja': 'Continente',
          'itens': 12, 'dia_semana': 5, 'ativo': true,
          'proxima_entrega': '2026-12-11', 'cliente': 'ab12cd34',
          'confirmados': 1, 'saltados': 0,
        }),
      ];
  @override
  Future<void> gravarDefinicao(String chave, Object valor) async {}
  @override
  Future<void> desligarCabaz(String cabazId) async {}
}

void main() {
  setUpAll(() async {
    await carregaFonteInter();
    await carregaFontesSdk();
  });
  tearDown(() => BoraLang.notifier.value = AppLang.pt);

  for (final tamanho in [kTamanhos.first, kTamanhos[1]]) {
    testWidgets('B37 · calendário da casa com as três coisas (${tamanho.$1})',
        (tester) async {
      BoraLang.notifier.value = AppLang.pt;
      await fotografaTela(
        tester,
        nome: 'nota90_b37_casa_no_automatico',
        tamanho: tamanho,
        tela: PlanoCasaScreen(
          store: PlanoCasaStore(api: _Api()),
          hoje: _hoje,
          pedidosParaCabaz: const [],
          aoConfirmar: (_) {},
        ),
      );
      expect(find.text('Limpeza'), findsWidgets);
      expect(find.text('Lembrete da farmácia'), findsOneWidget);
      expect(find.text('Confirmar e ir ao carrinho'), findsOneWidget);
    });
  }

  testWidgets('B37 · o mesmo calendário em inglês', (tester) async {
    BoraLang.notifier.value = AppLang.en;
    await fotografaTela(
      tester,
      nome: 'nota90_b37_casa_no_automatico_en',
      tamanho: kTamanhos[1],
      tela: PlanoCasaScreen(
        store: PlanoCasaStore(api: _Api()),
        hoje: _hoje,
        pedidosParaCabaz: const [],
        aoConfirmar: (_) {},
      ),
    );
    expect(find.text('Pharmacy reminder'), findsOneWidget);
  });

  testWidgets('B37 · painel do admin (PT-BR)', (tester) async {
    await fotografaTela(
      tester,
      nome: 'nota90_b37_painel_casa_no_automatico',
      tamanho: ('painel', const Size(900, 1100)),
      tela: AdminPlanoCasaScreen(api: _AdminApi()),
    );
    expect(find.text('Exportar CSV'), findsOneWidget);
  });
}
