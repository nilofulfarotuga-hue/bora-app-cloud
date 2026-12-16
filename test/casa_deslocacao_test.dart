// casa-deslocacao (15/12/2026): pedidos de Casa com taxa de deslocação,
// o mesmo esquema da limpeza (0 até 10 km de estrada, 8 € até 15 km, depois
// 15 € + 1 €/km; acima de 32 km não se faz). Caso real: Rochoso, 23,8 km = 24 €.
//
// Sem rede: o modelo lê a deslocação do servidor, o cliente vê-a no resumo e
// nos orçamentos (orçamento + deslocação), o profissional vê que é toda dele,
// o painel mostra-a na ficha e deixa editar as chaves casa_travel_*. A conta
// em si vive no servidor (PROPOSTA-casa-deslocacao.sql, provada com PGlite).
import 'dart:io';

import 'package:bora_app/models/casa_models.dart';
import 'package:bora_app/screens/admin/admin_casa_definicoes_tab.dart';
import 'package:bora_app/screens/admin/admin_casa_pedidos_tab.dart';
import 'package:bora_app/screens/client/casa/casa_pedido_screen.dart';
import 'package:bora_app/screens/client/casa/casa_pedido_wizard_screen.dart';
import 'package:bora_app/screens/client/casa/casa_regras.dart';
import 'package:bora_app/screens/handyman/casa_profissional_ui.dart';
import 'package:bora_app/screens/handyman/handyman_home_screen.dart'
    show CasaOfertaCartao;
import 'package:bora_app/stores/casa_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart' as ll;
import 'package:provider/provider.dart';

const _rochosoJson = {
  'distance_km': 23.8,
  'travel_fee_cents': 2400,
  'out_of_area': false,
  'max_distance_km': 32,
  'distance_mode': 'estrada',
};

CasaPedido _pedido(Map<String, dynamic> extra) => CasaPedido.fromJson({
      'id': 'p1',
      'servico_id': 's1',
      'servico_nome': 'Montagem grande ou cozinha',
      'oficio': 'montagem',
      'oficio_nome': 'Montagem de móveis',
      'modo': 'orcamento',
      'quantidade': 1,
      'estado': 'orcamentos',
      'payment_method': 'cash',
      'payment_status': 'unpaid',
      'scheduled_at': '2026-12-19T12:31:00Z',
      'created_at': '2026-12-15T20:30:00Z',
      'morada': {'street': 'R. da Procissão 11', 'city': 'Rochoso', 'lat': 40.5145329, 'lng': -7.0915131},
      'deslocacao_cents': 2400,
      'deslocacao_km': 23.8,
      'total_cents': 2400,
      'orcamentos': const [],
      ...extra,
    });

CasaOferta _oferta({required bool convite, int? ganho}) => CasaOferta.fromJson({
      'pedido_id': 'p1',
      'tipo': convite ? 'convite_orcamento' : 'oferta',
      'oficio': 'canalizacao',
      'oficio_nome': 'Canalização',
      'servico_nome': 'Trocar torneira',
      'modo': convite ? 'orcamento' : 'fixo',
      'localidade': 'Rochoso',
      'distancia_km': 21.4,
      'scheduled_at': '2026-12-19T12:31:00Z',
      'duracao_min': 60,
      'ganho_cents': ganho,
      'total_cents': convite ? 0 : 6400,
      'deslocacao_cents': 2400,
      'deslocacao_km': 23.8,
      'expira_em': DateTime.now().add(const Duration(minutes: 10)).toUtc().toIso8601String(),
      'orcamentos_recebidos': 0,
    });

class _Rpc {
  _Rpc(this.respostas);
  final Map<String, dynamic> respostas;
  Future<dynamic> call(String fn, Map<String, dynamic> params) async =>
      respostas[fn];
}

void _ecraGrande(WidgetTester tester, {double altura = 4000}) {
  tester.view.physicalSize = Size(1000, altura);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

void main() {
  group('modelo e textos', () {
    test('a deslocação do servidor (Rochoso) lê-se como veio', () {
      final d = CasaDeslocacao.fromJson(_rochosoJson);
      expect(d.feeCents, 2400);
      expect(d.distanciaKm, 23.8);
      expect(d.maxKm, 32);
      expect(d.foraDaArea, isFalse);
      final fora = CasaDeslocacao.fromJson(const {
        'distance_km': 40.0, 'travel_fee_cents': 0, 'out_of_area': true, 'max_distance_km': 32,
      });
      expect(fora.foraDaArea, isTrue);
      expect(fora.feeCents, 0);
      expect(CasaDeslocacao.zero.feeCents, 0);
    });

    test('km e rótulos em PT-PT, o número sempre do servidor', () {
      expect(casaKmTexto(23.8), '23,8');
      expect(casaKmTexto(32), '32');
      expect(casaDeslocacaoRotulo(23.8), 'Deslocação (23,8 km de estrada)');
      expect(casaDeslocacaoRotulo(null), 'Deslocação');
      expect(casaForaDaAreaTexto(32),
          'Ainda não fazemos serviços de Casa a mais de 32 km da Guarda.');
      expect(casaForaDaAreaTexto(null),
          'Ainda não fazemos serviços de Casa tão longe da Guarda.');
      expect(casaIncluiDeslocacaoTexto(2400), 'inclui 24,00 € de deslocação');
      expect(casaIncluiDeslocacaoTexto(0), '');
      expect(casaDeslocacaoDoOrcamentoTexto(2400, 23.8),
          startsWith('Deslocação do cliente: 24,00 € (23,8 km de estrada).'));
    });

    test('pedido e oferta trazem a deslocação; pedidos antigos ficam a 0', () {
      final p = _pedido({});
      expect(p.deslocacaoCents, 2400);
      expect(p.deslocacaoKm, 23.8);
      final antigo = CasaPedido.fromJson({'id': 'a', 'total_cents': 8000});
      expect(antigo.deslocacaoCents, 0);
      expect(antigo.deslocacaoKm, isNull);
      expect(_oferta(convite: true).deslocacaoCents, 2400);
      expect(_oferta(convite: false, ganho: 5800).ganhoCents, 5800);
    });

    test('o erro do servidor "fora_da_area" tem frase PT-PT', () {
      expect(casaMensagemDeErro(Exception('fora_da_area')),
          'Ainda não fazemos serviços de Casa tão longe da Guarda.');
    });

    test('no painel, as chaves casa_travel_* têm secção própria', () {
      expect(casaGrupoDefinicao('casa_travel_free_km'), 'deslocacao');
      expect(casaGrupoDefinicao('casa_travel_max_km'), 'deslocacao');
      expect(casaGrupoDefinicao('casa_offer_timeout_min'), 'tempos');
      expect(casaGrupoDefinicao('casa_bora_pct'), 'proposta');
    });

    test('a proposta de servidor: chaves separadas da limpeza, conta igual, fora da área recusa', () {
      final sql = File(
              '.claude/.ai/missoes/casa-deslocacao-2026-12-15/PROPOSTA-casa-deslocacao.sql')
          .readAsStringSync();
      for (final chave in [
        'casa_travel_free_km', 'casa_travel_tier1_max_km', 'casa_travel_tier1_cents',
        'casa_travel_tier2_base_cents', 'casa_travel_per_km_cents', 'casa_travel_max_km',
      ]) {
        expect(sql, contains("('$chave'"), reason: chave);
      }
      // Nada se escreve nas chaves da limpeza.
      expect(sql.contains("('cleaning_travel"), isFalse);
      expect(sql, contains('FUNCTION public.casa_travel_fee('));
      expect(sql, contains("RAISE EXCEPTION 'fora_da_area'"));
      expect(sql, contains('deslocacao_cents integer NOT NULL DEFAULT 0'));
      // A comissão é só sobre o trabalho: total - deslocação.
      expect(sql, contains('round((p.total_cents - p.deslocacao_cents) * v_pct / 100.0)'));
      // A prova em Postgres de memória passou toda.
      final saida = File('docs/missoes/casa-deslocacao-2026-12-15/prova_pglite_saida.txt')
          .readAsStringSync();
      expect(saida.contains('FAIL'), isFalse);
      expect(saida, contains('Rochoso 23,8 km → 24,00 €'));
      expect(saida, contains('verificações passaram'));
    });
  });

  group('cliente', () {
    testWidgets('à espera de orçamentos: a deslocação aparece e cada orçamento mostra o total com ela',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 3600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final p = _pedido({
        'orcamentos': [
          {
            'id': 'q1', 'preco_cents': 15000, 'inclui': 'Montar a cozinha toda',
            'estado': 'enviado',
            'expira_em': DateTime.now().add(const Duration(days: 2)).toUtc().toIso8601String(),
            'profissional': {'id': 'pro1', 'nome': 'Danilo'},
          },
        ],
      });
      await tester.pumpWidget(ChangeNotifierProvider<CasaStore>.value(
        value: CasaStore.semRede(pedidos: [p]),
        child: MaterialApp(home: CasaPedidoScreen(pedido: p)),
      ));
      await tester.pump();
      // O valor grande do orçamento é o que a cliente paga: 150 + 24.
      expect(find.text('174,00 €'), findsOneWidget);
      expect(
          tester.widget<Text>(find.byKey(const Key('casa_orcamento_deslocacao'))).data,
          '150,00 € do trabalho + 24,00 € de deslocação');
      // Nos detalhes, a deslocação já está explicada antes de escolher.
      expect(find.byKey(const Key('casa_pedido_deslocacao')), findsOneWidget);
      expect(find.text('Deslocação (23,8 km de estrada)'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('pedido aceite: preço + deslocação = total', (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 3600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final p = _pedido({
        'modo': 'fixo',
        'servico_nome': 'Trocar torneira',
        'estado': 'aceite',
        'preco_cents': 4000,
        'total_cents': 6400,
        'profissional': {'id': 'pro1', 'nome': 'Danilo'},
        'pode_contactar': true,
      });
      await tester.pumpWidget(ChangeNotifierProvider<CasaStore>.value(
        value: CasaStore.semRede(pedidos: [p]),
        child: MaterialApp(home: CasaPedidoScreen(pedido: p)),
      ));
      await tester.pump();
      expect(find.text('40,00 €'), findsOneWidget);
      expect(find.text('+ 24,00 €'), findsOneWidget);
      expect(find.text('64,00 €'), findsOneWidget);
      expect(find.text('Deslocação (23,8 km de estrada)'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('pedido antigo (sem deslocação): nada muda no ecrã', (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 3600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final p = _pedido({
        'modo': 'fixo', 'estado': 'aceite', 'preco_cents': 4000, 'total_cents': 4000,
        'deslocacao_cents': 0, 'deslocacao_km': null,
        'profissional': {'id': 'pro1', 'nome': 'Danilo'},
      });
      await tester.pumpWidget(ChangeNotifierProvider<CasaStore>.value(
        value: CasaStore.semRede(pedidos: [p]),
        child: MaterialApp(home: CasaPedidoScreen(pedido: p)),
      ));
      await tester.pump();
      expect(find.byKey(const Key('casa_pedido_deslocacao')), findsNothing);
      expect(find.textContaining('deslocação'), findsNothing);
    });

    testWidgets('assistente de pedido: pede a deslocação ao servidor com as coordenadas e não rebenta',
        (tester) async {
      _ecraGrande(tester, altura: 2400);
      final servico = CasaServico.fromJson({
        'id': 's1', 'oficio': 'canalizacao', 'nome': 'Trocar torneira', 'modo': 'fixo',
        'preco_cents': 4000, 'unidade': 'tarefa', 'min_quantidade': 1, 'max_quantidade': 1,
      });
      final store = CasaStore.semRede(
        config: CasaConfig.fromJson({
          'visivel': true, 'enabled': true, 'valores_autorizados': true,
          'max_cash_cents': 4000, 'servicos': [], 'oficios': [],
        }),
        deslocacao: CasaDeslocacao.fromJson(_rochosoJson),
      );
      await tester.pumpWidget(ChangeNotifierProvider<CasaStore>.value(
        value: store,
        child: MaterialApp(
            home: CasaPedidoWizardScreen(
                servico: servico,
                coordsIniciais: const ll.LatLng(40.5145329, -7.0915131))),
      ));
      await tester.pump();
      // Deixa acabar o que a morada automática deixou a correr (sem GPS no teste).
      await tester.pump(const Duration(seconds: 30));
      await tester.pump(const Duration(seconds: 30));
      expect(find.text('Trocar torneira'), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  });

  group('profissional', () {
    testWidgets('oferta de preço fixo: o ganho em grande já inclui a deslocação, e diz-se',
        (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: CasaOfertaCartao(oferta: _oferta(convite: false, ganho: 5800)),
          ),
        ),
      ));
      expect(tester.widget<Text>(find.byKey(const Key('casa_ganho_grande'))).data, '58,00 €');
      expect(tester.widget<Text>(find.byKey(const Key('casa_oferta_deslocacao'))).data,
          'inclui 24,00 € de deslocação');
      // O total do cliente (64 €) continua fora do cartão.
      expect(find.text('64,00 €'), findsNothing);
    });

    testWidgets('convite a orçar: a deslocação do cliente soma-se ao orçamento', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: CasaOfertaCartao(oferta: _oferta(convite: true)),
          ),
        ),
      ));
      expect(find.byKey(const Key('casa_oferta_convite')), findsOneWidget);
      expect(tester.widget<Text>(find.byKey(const Key('casa_oferta_convite_deslocacao'))).data,
          'Deslocação do cliente: 24,00 € — soma-se ao teu orçamento e é toda tua.');
    });
  });

  group('painel admin (PT-BR)', () {
    testWidgets('ficha do pedido mostra a deslocação em separado', (tester) async {
      _ecraGrande(tester);
      final rpc = _Rpc({
        'admin_casa_pedido': {
          'id': 'x1',
          'estado': 'aceite',
          'servico_nome': 'Montagem grande ou cozinha',
          'oficio': 'montagem',
          'modo': 'orcamento',
          'preco_cents': 15000,
          'deslocacao_cents': 2400,
          'deslocacao_km': 23.8,
          'extras_cents': 0,
          'total_cents': 17400,
          'payment_method': 'card',
          'payment_status': 'held',
          'morada': {'street': 'R. da Procissão 11', 'city': 'Rochoso', 'postal': '6300-000'},
          'cliente': {'nome': 'Franceliane'},
          'profissional': {'id': 'p1', 'name': 'Danilo'},
          'eventos': <Map<String, dynamic>>[],
          'mensagens': <Map<String, dynamic>>[],
          'ofertas': <Map<String, dynamic>>[],
          'orcamentos': <Map<String, dynamic>>[],
          'extras': <Map<String, dynamic>>[],
          'fotos': <Map<String, dynamic>>[],
        },
      });
      await tester.pumpWidget(
          MaterialApp(home: AdminCasaPedidoScreen(id: 'x1', rpc: rpc.call)));
      await tester.pumpAndSettle();
      expect(find.text('Deslocação (23,8 km de estrada, vai inteira ao profissional)'),
          findsOneWidget);
      expect(find.textContaining('24,00'), findsWidgets);
      expect(find.textContaining('174,00'), findsWidgets);
    });

    testWidgets('configurações: as chaves casa_travel_* na secção da deslocação', (tester) async {
      _ecraGrande(tester);
      final rpc = _Rpc({
        'admin_casa_definicoes': [
          {'key': 'casa_enabled', 'value': true, 'description': 'Casa ligada'},
          {'key': 'casa_travel_free_km', 'value': 10, 'description': 'Casa: até estes km de ESTRADA do centro da Guarda não há taxa de deslocação'},
          {'key': 'casa_travel_max_km', 'value': 32, 'description': 'Casa: distância máxima PELA ESTRADA ao centro da Guarda (acima disto não se aceita o pedido)'},
          {'key': 'casa_offer_timeout_min', 'value': 15, 'description': 'Minutos da oferta'},
        ],
        'admin_casa_resumo': {
          'enabled': true,
          'valores_autorizados': {'autorizado': true},
        },
      });
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(body: AdminCasaDefinicoesTab(rpc: rpc.call))));
      await tester.pumpAndSettle();
      expect(find.text('Deslocação (mesmo esquema da limpeza)'), findsOneWidget);
      expect(find.text('casa_travel_free_km'), findsOneWidget);
      expect(find.text('casa_travel_max_km'), findsOneWidget);
      expect(find.text('32'), findsOneWidget);
    });
  });
}
