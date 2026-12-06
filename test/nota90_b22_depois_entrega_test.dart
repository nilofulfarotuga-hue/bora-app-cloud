// nota-90 B22 (06/12/2026): "Depois da entrega" — agradecer ao cliente e
// cupões pagos pela loja. Modelo, serviço, ecrã do parceiro, linha no
// separador Loja, ecrã do painel admin e a PROPOSTA (dinheiro: aditiva).
import 'dart:io';

import 'package:bora_app/config/app_colors.dart';
import 'package:bora_app/models/depois_entrega.dart';
import 'package:bora_app/screens/admin/admin_depois_entrega_screen.dart';
import 'package:bora_app/screens/admin/admin_menu_registry.dart';
import 'package:bora_app/screens/partner/depois_entrega/partner_depois_entrega_screen.dart';
import 'package:bora_app/screens/partner_dashboard_screen.dart';
import 'package:bora_app/services/depois_entrega_service.dart';
import 'package:bora_app/services/interruptores_app.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// RPC de brincar: guarda as chamadas e responde do mapa.
class _RpcFalsa {
  final chamadas = <(String, Map<String, dynamic>)>[];
  final respostas = <String, dynamic>{};

  Future<dynamic> call(String f, Map<String, dynamic> p) async {
    chamadas.add((f, p));
    final r = respostas[f];
    if (r is Exception) throw r;
    return r;
  }

  List<String> get nomes => [for (final c in chamadas) c.$1];
}

Widget _app(Widget filho) => MaterialApp(home: filho);

const _cupaoMapa = <String, dynamic>{
  'id': 'cup-1',
  'titulo': 'Obrigado por voltar',
  'tipo': 'valor',
  'valor_cents': 250,
  'pct': null,
  'min_pedido_cents': 1000,
  'publico_dias': 30,
  'valido_ate': '2099-12-20T23:59:59+00:00',
  'ativo': true,
  'enviados': 2,
  'usados': 1,
  'descontado_cents': 250,
};

void main() {
  group('modelo', () {
    test('CupaoLoja lê o que a função devolve', () {
      final c = CupaoLoja.fromMap(_cupaoMapa);
      expect(c.tipo, TipoCupaoLoja.valor);
      expect(c.valorTexto, '2,50 €');
      expect(c.minPedidoCents, 1000);
      expect(c.enviados, 2);
      expect(c.usados, 1);
      expect(c.descontadoCents, 250);
      expect(c.valeAgora(), isTrue);
      final pct = CupaoLoja.fromMap(
          {'id': 'x', 'tipo': 'pct', 'pct': 15, 'ativo': false, 'titulo': '  '});
      expect(pct.valorTexto, '15 %');
      expect(pct.titulo, isNull);
      expect(pct.valeAgora(), isFalse);
      final expirado = CupaoLoja.fromMap(
          {'id': 'y', 'tipo': 'valor', 'valor_cents': 100, 'valido_ate': '2000-01-01T00:00:00Z'});
      expect(expirado.valeAgora(), isFalse);
    });

    test('PedidoParaAgradecer só com o primeiro nome', () {
      final p = PedidoParaAgradecer.fromMap({
        'order_id': 'o1',
        'cliente': 'Ana',
        'total': 15,
        'entregue_em': '2026-12-05T12:00:00Z',
        'agradecido': false,
      });
      expect(p.cliente, 'Ana');
      expect(p.total, 15.0);
      expect(p.agradecido, isFalse);
      expect(PedidoParaAgradecer.fromMap({'order_id': 'o2', 'cliente': ''}).cliente,
          isNull);
    });

    test('validarCupaoLoja usa os mesmos motivos do servidor', () {
      expect(validarCupaoLoja(tipo: TipoCupaoLoja.valor, valorCents: 250, validadeDias: 14), isNull);
      expect(validarCupaoLoja(tipo: TipoCupaoLoja.valor, valorCents: 20, validadeDias: 14),
          'valor_invalido');
      expect(validarCupaoLoja(tipo: TipoCupaoLoja.valor, valorCents: 2000, validadeDias: 14),
          'valor_invalido');
      expect(validarCupaoLoja(tipo: TipoCupaoLoja.pct, pct: 50, validadeDias: 14),
          'valor_invalido');
      expect(validarCupaoLoja(tipo: TipoCupaoLoja.pct, pct: 10, validadeDias: 14), isNull);
      expect(validarCupaoLoja(tipo: TipoCupaoLoja.pct, pct: 10, validadeDias: 0),
          'dados_invalidos');
      expect(
          validarCupaoLoja(
              tipo: TipoCupaoLoja.valor, valorCents: 250, minPedidoCents: -1, validadeDias: 7),
          'dados_invalidos');
    });

    test('texto do agradecimento: 2 a 300 letras; sugestão com nome e loja', () {
      expect(textoAgradecimentoValido(' a '), isFalse);
      expect(textoAgradecimentoValido('Obrigado!'), isTrue);
      expect(textoAgradecimentoValido('x' * 301), isFalse);
      final s = agradecimentoSugerido(cliente: 'Ana', loja: 'Tasca');
      expect(s, contains('Ana'));
      expect(s, contains('Tasca'));
      expect(textoAgradecimentoValido(s), isTrue);
      expect(agradecimentoSugerido(loja: 'Tasca'), isNot(contains(', ,')));
    });

    test('cada motivo tem frase e nunca mostra a chave técnica', () {
      for (final m in [
        'desligado', 'sem_permissao', 'texto_invalido', 'ja_agradecido',
        'fora_de_prazo', 'nao_entregue', 'limite_diario', 'valor_invalido',
        'dados_invalidos', 'demasiados_ativos', 'sem_clientes',
        'pagamento_desligado', 'qualquer',
      ]) {
        final f = fraseMotivoDepoisEntrega(m);
        expect(f, isNot(contains('_')), reason: m);
        expect(f.length, greaterThan(10));
      }
    });

    test('CSV do painel tem cabeçalho e uma linha por cupão', () {
      final csv = csvCupoesLoja([
        CupaoLoja.fromMap({..._cupaoMapa, 'loja': 'Tasca; da Prova'}),
      ]);
      final linhas = csv.split('\n');
      expect(linhas, hasLength(2));
      expect(linhas.first, startsWith('id;loja;titulo;tipo;valor'));
      expect(linhas[1], contains('"Tasca; da Prova"'));
      expect(linhas[1], contains(';250;'));
    });
  });

  group('serviço', () {
    test('agradecer manda o texto limpo; texto curto nem chega à base', () async {
      final rpc = _RpcFalsa()..respostas['parceiro_agradecer_cliente'] = {'ok': true};
      final s = DepoisEntregaService(rpc: rpc.call);
      final r = await s.agradecer('o1', '  Obrigado!  ');
      expect(r.ok, isTrue);
      expect(rpc.chamadas.single.$2, {'p_order_id': 'o1', 'p_texto': 'Obrigado!'});
      final mau = await s.agradecer('o1', 'x');
      expect(mau.ok, isFalse);
      expect(mau.motivo, 'texto_invalido');
      expect(rpc.chamadas, hasLength(1));
    });

    test('criarCupao manda só o campo do tipo escolhido', () async {
      final rpc = _RpcFalsa()
        ..respostas['parceiro_criar_cupao'] = {'ok': true, 'destinatarios': 2};
      final s = DepoisEntregaService(rpc: rpc.call);
      final r = await s.criarCupao(
        restaurantId: 'loja-1',
        tipo: TipoCupaoLoja.valor,
        valorCents: 250,
        pct: 99,
        minPedidoCents: 1000,
        diasPublico: 30,
        validadeDias: 14,
        titulo: '  ',
      );
      expect(r.ok, isTrue);
      expect(r.destinatarios, 2);
      final p = rpc.chamadas.single.$2;
      expect(p['p_tipo'], 'valor');
      expect(p['p_valor_cents'], 250);
      expect(p['p_pct'], isNull);
      expect(p['p_titulo'], isNull);
      expect(p['p_dias_publico'], 30);
    });

    test('recusa do servidor chega com o motivo; erro de rede não rebenta', () async {
      final rpc = _RpcFalsa()
        ..respostas['parceiro_criar_cupao'] = {'ok': false, 'motivo': 'desligado'}
        ..respostas['parceiro_pedidos_para_agradecer'] = Exception('sem rede')
        ..respostas['parceiro_cupoes_da_loja'] = Exception('sem rede');
      final s = DepoisEntregaService(rpc: rpc.call);
      final r = await s.criarCupao(
          restaurantId: 'loja-1',
          tipo: TipoCupaoLoja.pct,
          pct: 10,
          diasPublico: 90,
          validadeDias: 7);
      expect(r.motivo, 'desligado');
      expect(await s.pedidosParaAgradecer('loja-1'), isEmpty);
      expect((await s.cupoesDaLoja('loja-1')).cupoes, isEmpty);
    });

    test('cupoesDaLoja lê lista e interruptores', () async {
      final rpc = _RpcFalsa()
        ..respostas['parceiro_cupoes_da_loja'] = {
          'ok': true,
          'ligado': true,
          'no_pagamento': false,
          'cupoes': [_cupaoMapa],
        }
        ..respostas['parceiro_cupao_previsto'] = {'ok': true, 'clientes': 7};
      final s = DepoisEntregaService(rpc: rpc.call);
      final c = await s.cupoesDaLoja('loja-1');
      expect(c.ok, isTrue);
      expect(c.noPagamento, isFalse);
      expect(c.cupoes.single.id, 'cup-1');
      expect(await s.clientesPrevistos('loja-1', 90), 7);
    });
  });

  group('ecrã do parceiro (PT-PT)', () {
    _RpcFalsa rpcBase({bool noPagamento = false}) => _RpcFalsa()
      ..respostas['parceiro_pedidos_para_agradecer'] = {
        'ok': true,
        'pedidos': [
          {'order_id': 'o1', 'cliente': 'Ana', 'total': 15, 'agradecido': false},
          {'order_id': 'o2', 'cliente': 'Bruno', 'total': 24, 'agradecido': true},
        ],
      }
      ..respostas['parceiro_cupoes_da_loja'] = {
        'ok': true,
        'ligado': true,
        'no_pagamento': noPagamento,
        'cupoes': [_cupaoMapa],
      }
      ..respostas['parceiro_cupao_previsto'] = {'ok': true, 'clientes': 2}
      ..respostas['parceiro_agradecer_cliente'] = {'ok': true}
      ..respostas['parceiro_criar_cupao'] = {'ok': true, 'destinatarios': 2}
      ..respostas['parceiro_desligar_cupao'] = {'ok': true};

    Future<_RpcFalsa> abrir(WidgetTester tester,
        {bool agradecer = true, bool cupoes = true, bool noPagamento = false}) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      final rpc = rpcBase(noPagamento: noPagamento);
      await tester.pumpWidget(_app(PartnerDepoisEntregaScreen(
        restaurantId: 'loja-1',
        restaurantName: 'Tasca da Prova',
        agradecer: agradecer,
        cupoes: cupoes,
        service: DepoisEntregaService(rpc: rpc.call),
      )));
      await tester.pumpAndSettle();
      return rpc;
    }

    testWidgets('agradece um pedido entregue com a mensagem já escrita', (tester) async {
      final rpc = await abrir(tester);
      expect(find.text('Ana'), findsOneWidget);
      expect(find.byKey(const Key('agradecer_o2')), findsNothing); // já agradecido
      expect(find.text('Agradecido'), findsOneWidget);

      await tester.tap(find.byKey(const Key('agradecer_o1')));
      await tester.pumpAndSettle();
      final campo = tester.widget<TextField>(find.byKey(const Key('agradecer_texto')));
      expect(campo.controller!.text, contains('Ana'));
      expect(campo.controller!.text, contains('Tasca da Prova'));
      await tester.tap(find.byKey(const Key('agradecer_enviar')));
      await tester.pumpAndSettle();
      final envio = rpc.chamadas.firstWhere((c) => c.$1 == 'parceiro_agradecer_cliente');
      expect(envio.$2['p_order_id'], 'o1');
      expect(find.text('Mensagem enviada ao cliente.'), findsOneWidget);
    });

    testWidgets('sem desconto no pagamento o "Criar cupão" fica parado e nada vai à base', (tester) async {
      // Revisão 06/12: nunca prometer ao cliente um desconto que o checkout não dá.
      final rpc = await abrir(tester);
      expect(find.byKey(const Key('cupoes_aviso_pagamento')), findsOneWidget);
      expect(find.textContaining('Os cupões abrem quando o desconto no pagamento'), findsOneWidget);
      final botao = tester.widget<ButtonStyleButton>(find.byKey(const Key('cupao_criar')));
      expect(botao.onPressed, isNull);
      await tester.tap(find.byKey(const Key('cupao_criar')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('cupao_valor')), findsNothing);
      expect(rpc.nomes, isNot(contains('parceiro_criar_cupao')));
    });

    testWidgets('cria um cupão de 3 € para quem comprou nos últimos 30 dias', (tester) async {
      final rpc = await abrir(tester, noPagamento: true);
      expect(find.byKey(const Key('cupoes_aviso_pagamento')), findsNothing);
      expect(find.textContaining('enviado a 2 · usado 1'), findsOneWidget);

      await tester.tap(find.byKey(const Key('cupao_criar')));
      await tester.pumpAndSettle();
      expect(find.text('Vai para 2 clientes.'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('cupao_valor')), '3,00');
      await tester.enterText(find.byKey(const Key('cupao_minimo')), '12');
      await tester.tap(find.byKey(const Key('cupao_publico_30')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('cupao_enviar')));
      await tester.pumpAndSettle();
      final envio = rpc.chamadas.firstWhere((c) => c.$1 == 'parceiro_criar_cupao').$2;
      expect(envio['p_valor_cents'], 300);
      expect(envio['p_min_pedido_cents'], 1200);
      expect(envio['p_dias_publico'], 30);
      expect(envio['p_validade_dias'], 14);
      expect(find.text('Cupão enviado a 2 clientes.'), findsOneWidget);
    });

    testWidgets('valor errado fica na folha com a frase, sem ir à base', (tester) async {
      final rpc = await abrir(tester, noPagamento: true);
      await tester.tap(find.byKey(const Key('cupao_criar')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('cupao_valor')), 'abc');
      await tester.tap(find.byKey(const Key('cupao_enviar')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('cupao_erro')), findsOneWidget);
      expect(rpc.nomes, isNot(contains('parceiro_criar_cupao')));
    });

    testWidgets('desligar um cupão pede confirmação', (tester) async {
      final rpc = await abrir(tester);
      await tester.tap(find.byKey(const Key('cupao_desligar_cup-1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('cupao_desligar_confirmar')));
      await tester.pumpAndSettle();
      expect(rpc.chamadas.firstWhere((c) => c.$1 == 'parceiro_desligar_cupao').$2,
          {'p_cupao_id': 'cup-1'});
    });

    testWidgets('só a parte ligada aparece; um único laranja', (tester) async {
      final rpc = await abrir(tester, agradecer: false);
      expect(find.text('Agradecer aos clientes'), findsNothing);
      expect(rpc.nomes, isNot(contains('parceiro_pedidos_para_agradecer')));
      expect(find.text('Cupões da loja'), findsOneWidget);
      final laranjas = tester
          .widgetList<FilledButton>(find.byType(FilledButton))
          .where((b) =>
              b.style?.backgroundColor?.resolve(<WidgetState>{}) == AppColors.accent)
          .length;
      expect(laranjas, 1);
    });
  });

  test('centimosDeTexto aceita vírgula, ponto e o símbolo', () {
    expect(centimosDeTexto('2,50'), 250);
    expect(centimosDeTexto('2.5 €'), 250);
    expect(centimosDeTexto('3'), 300);
    expect(centimosDeTexto(''), isNull);
    expect(centimosDeTexto('-1'), isNull);
  });

  group('separador Loja', () {
    List<String> chaves({required bool depois}) => ligacoesDaLojaParceiro(
          reservasPro: false,
          agendaMarcacoes: false,
          aoAbrirHorarios: () {},
          aoAbrirReservasPro: () {},
          aoAbrirAgenda: () {},
          aoAbrirConta: () {},
          aoMudarModo: () {},
          depoisEntrega: depois,
          aoAbrirDepoisEntrega: () {},
        ).map((l) => l.chave).toList();

    test('linha "Depois da entrega" só com um interruptor ligado', () {
      expect(chaves(depois: false), isNot(contains('depois_entrega')));
      expect(chaves(depois: true), contains('depois_entrega'));
    });
  });

  group('interruptores e PROPOSTA', () {
    setUp(() => InterruptoresApp.instance.esquecer());

    test('nascem DESLIGADOS na app', () {
      expect(InterruptoresApp.agradecerCliente, 'feature_agradecer_cliente');
      expect(InterruptoresApp.cupoesLoja, 'feature_cupoes_loja');
      expect(InterruptoresApp.instance.ligadoAgora(InterruptoresApp.agradecerCliente),
          isFalse);
      expect(InterruptoresApp.instance.ligadoAgora(InterruptoresApp.cupoesLoja), isFalse);
    });

    final sql = File(
            'supabase/migrations/PROPOSTA_20261206_nota90_b22_depois_da_entrega.sql')
        .readAsStringSync();

    test('nasce DESLIGADA, com RLS e fechada a anon', () {
      for (final k in [
        'feature_agradecer_cliente',
        'feature_cupoes_loja',
        'cupoes_loja_desconto_no_pagamento',
      ]) {
        expect(sql, contains("('$k', 'false'::jsonb"), reason: k);
      }
      for (final t in ['parceiro_agradecimentos', 'cupoes_loja', 'cupoes_loja_clientes']) {
        expect(sql, contains('alter table public.$t enable row level security'), reason: t);
      }
      for (final f in [
        'parceiro_pedidos_para_agradecer',
        'parceiro_agradecer_cliente',
        'parceiro_cupao_previsto',
        'parceiro_criar_cupao',
        'parceiro_cupoes_da_loja',
        'parceiro_desligar_cupao',
        'admin_cupoes_loja_resumo',
      ]) {
        expect(RegExp('revoke all on function public\\.$f\\(.*from public, anon;')
                .hasMatch(sql),
            isTrue,
            reason: f);
      }
      expect(
          RegExp(r'revoke all on function public\.cupao_loja_usar_no_pedido\(.*from public, anon, authenticated;')
              .hasMatch(sql),
          isTrue);
    });

    test('dinheiro: razão só de acrescentar e nada nas zonas protegidas', () {
      final codigo = sql
          .split('\n')
          .where((l) => !l.trimLeft().startsWith('--'))
          .join('\n')
          .toLowerCase();
      expect(codigo, isNot(contains('update public.ledger_entries')));
      expect(codigo, isNot(contains('delete from public.ledger_entries')));
      expect(codigo, isNot(contains('post_order_to_ledger')));
      expect(codigo, isNot(contains('apply_order_financial_split')));
      expect(codigo, isNot(contains('_create_order_core')));
      expect(codigo, isNot(contains('quote_order_pricing')));
      expect(codigo, isNot(contains('finalize')));
      expect(codigo, isNot(contains('bora_tokens')));
      // Versão sem DROP (06/12/2026 21:15): o razão do cupão é a tabela nova cupoes_loja_razao
      // (só se acrescenta); o ledger_entries e a sua restrição de tipos não são tocados.
      expect(codigo, isNot(contains('insert into public.ledger_entries')));
      expect(codigo, isNot(contains('alter table public.ledger_entries')));
      expect(codigo, contains('insert into public.cupoes_loja_razao'));
      expect(codigo, contains('on conflict (order_id) do nothing'));
      expect(codigo, isNot(contains('update public.cupoes_loja_razao')));
      expect(codigo, isNot(contains('delete from public.cupoes_loja_razao')));
      expect(codigo, contains('cupoes_loja_total'));
    });

    test('tetos contados com tranca por loja (sem corrida)', () {
      expect(sql, contains("pg_advisory_xact_lock(hashtext('b22_agradecer'), hashtext(v_o.restaurant_id))"));
      expect(sql, contains("pg_advisory_xact_lock(hashtext('b22_cupao'), hashtext(p_restaurant_id))"));
      // A tranca vem ANTES da contagem do teto.
      expect(sql.indexOf("hashtext('b22_agradecer')"),
          lessThan(sql.indexOf('from public.parceiro_agradecimentos a\n       where a.restaurant_id')));
      expect(sql.indexOf("hashtext('b22_cupao')"),
          lessThan(sql.indexOf('from public.cupoes_loja c\n       where c.restaurant_id')));
    });

    test('a prova local passou (saida_prova.txt)', () {
      final saida = File('docs/propostas/nota-90-2026-12-05/b22/saida_prova.txt')
          .readAsStringSync();
      expect(saida, contains('OK 9 PRONTO RESULT'));
      expect(saida, contains('"cupoes_loja_total": -2.50'));
      expect(saida.trimRight(), endsWith('== TUDO OK'));
      // O reverter volta ao acerto de produção e o PRONTO diz que o cobrado é posto à mão.
      expect(saida, contains('OK reverter: igual ao de antes da PROPOSTA'));
      expect(saida, contains('acerto md5 cb2ccd124d2f9c090d017e8cc5ee2d36'));
      expect(saida, contains('"cobrado_posto_a_mao": 14.50'));
      expect(File('docs/propostas/nota-90-2026-12-05/b22/reverter_b22.sql').existsSync(),
          isTrue);
    });

    test('entrada no menu do painel admin', () {
      final item = adminMenuAllItems().firstWhere((i) => i.id == 'parceiros_depois_entrega');
      expect(item.builder(), isA<AdminDepoisEntregaScreen>());
    });
  });

  group('painel admin (PT-BR)', () {
    testWidgets('ver, ligar, configurar, desligar e exportar', (tester) async {
      tester.view.physicalSize = const Size(1080, 3000);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      final gravados = <String, Object>{};
      final desligados = <String>[];
      String? copiado;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copiado = (call.arguments as Map)['text'] as String?;
        }
        return null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null));

      await tester.pumpWidget(_app(AdminDepoisEntregaScreen(
        ler: () async => DadosDepoisEntregaAdmin(
          definicoes: const {
            'feature_agradecer_cliente': 'false',
            'feature_cupoes_loja': 'false',
            'cupoes_loja_desconto_no_pagamento': 'false',
            'cupoes_loja_max_valor_cents': '1000',
          },
          agradecimentos30d: 4,
          cupoes: [CupaoLoja.fromMap({..._cupaoMapa, 'loja': 'Tasca da Prova'})],
        ),
        gravar: (k, v) async => gravados[k] = v,
        desligar: (id) async {
          desligados.add(id);
          return true;
        },
      )));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('admin_depois_entrega_resumo')), findsOneWidget);
      expect(find.textContaining('Agradecimentos nos últimos 30 dias: 4'), findsOneWidget);
      expect(find.textContaining('Tasca da Prova · 2,50 €'), findsOneWidget);
      expect(find.textContaining('DESLIGADO'), findsOneWidget);
      // Painel em PT-BR: cupom/cupons, nunca cupão/cupões.
      expect(find.text('Cupons de todas as lojas'), findsOneWidget);
      expect(find.textContaining('cupão'), findsNothing);
      expect(find.textContaining('Cupões'), findsNothing);

      await tester.tap(find.byKey(const Key('admin_agradecer_interruptor')));
      await tester.pumpAndSettle();
      expect(gravados['feature_agradecer_cliente'], isTrue);

      await tester.enterText(
          find.byKey(const Key('admin_limite_cupoes_loja_max_valor_cents')), '500');
      await tester.tap(find.text('Gravar').first);
      await tester.pumpAndSettle();
      expect(gravados['cupoes_loja_max_valor_cents'], 500);

      await tester.tap(find.byKey(const Key('admin_cupao_desligar_cup-1')));
      await tester.pumpAndSettle();
      expect(desligados, ['cup-1']);

      await tester.tap(find.byKey(const Key('admin_depois_entrega_exportar')));
      await tester.pumpAndSettle();
      expect(copiado, startsWith('id;loja;titulo'));
      expect(copiado, contains('Tasca da Prova'));
    });
  });
}
