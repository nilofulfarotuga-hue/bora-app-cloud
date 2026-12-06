// nota-90 · B14 (05/12/2026) — PRESENTE E CARTÃO-PRESENTE (DINHEIRO).
//
// O que estes testes guardam:
//  (A) "É um presente" no checkout: nasce desligado, só em restaurantes e
//      lojas, avisa ANTES de cobrar se faltar um dado, grava só depois de o
//      pedido ter id e NUNCA perde o pedido se o servidor falhar;
//  (B) cartão-presente: comprar (valores e limites vêm do servidor, erros
//      dentro do ecrã), partilhar o link e resgatar (uma vez; recusas claras);
//  (C) o painel admin (PT-BR) e o registo no menu;
//  (D) a PROPOSTA e as duas Edge Functions respeitam as regras da casa
//      (interruptores desligados, nada aberto a anon sem motivo, carteira só
//      pela função oficial, stripe-webhook intocado).
import 'dart:io';

import 'package:bora_app/l10n/bora_lang.dart';
import 'package:bora_app/models/cartao_presente.dart';
import 'package:bora_app/models/order_model.dart';
import 'package:bora_app/screens/admin/admin_cartoes_presente_screen.dart';
import 'package:bora_app/screens/admin/admin_menu_registry.dart';
import 'package:bora_app/screens/cartao_presente/cartao_presente_comprar_screen.dart';
import 'package:bora_app/screens/cartao_presente/cartao_presente_partilhar_screen.dart';
import 'package:bora_app/screens/cartao_presente/cartao_presente_resgatar_screen.dart';
import 'package:bora_app/screens/cartao_presente/cartao_presente_screen.dart';
import 'package:bora_app/services/cartao_presente_service.dart';
import 'package:bora_app/services/interruptores_app.dart';
import 'package:bora_app/services/presente_service.dart';
import 'package:bora_app/widgets/presente_pedido.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const String _proposta =
    'supabase/migrations/PROPOSTA_20261205_nota90_b14_presente_cartao.sql';

/// As chamadas ao servidor de um teste (função + parâmetros).
typedef _Chamadas = List<Map<String, dynamic>>;

class _FonteAdmin extends AdminCartoesPresenteFonte {
  _FonteAdmin();

  final List<String> feito = <String>[];
  Map<String, dynamic> ficha = <String, dynamic>{
    'id': 'c1',
    'codigo_fim': 'WXYZ',
    'valor_cents': 2000,
    'estado': 'pago',
    'metodo': 'card',
    'comprador': 'Ana',
    'payment_intent_id': 'pi_1',
    'stripe_account': 'empresa',
  };

  @override
  Future<Map<String, dynamic>> resumo() async => <String, dynamic>{
        'total': <String, dynamic>{
          'por_resgatar_n': 2,
          'por_resgatar_cents': 3000,
          'vendidos_n': 6,
          'vendidos_cents': 11500,
          'resgatados_n': 3,
          'resgatados_cents': 4500,
          'expirados_n': 1,
          'expirados_cents': 1000,
          'reembolsados_n': 0,
          'reembolsados_cents': 0,
          'reembolsos_por_aprovar_n': 1,
        },
        'meses': <Map<String, dynamic>>[
          <String, dynamic>{
            'mes': '2026-12',
            'vendidos_n': 6,
            'vendidos_cents': 11500,
            'resgatados_n': 3,
            'resgatados_cents': 4500,
            'por_resgatar_n': 2,
            'por_resgatar_cents': 3000,
            'expirados_n': 1,
            'expirados_cents': 1000,
            'reembolsados_n': 0,
            'reembolsados_cents': 0,
          },
        ],
      };

  @override
  Future<List<Map<String, dynamic>>> cartoes(String? estado) async =>
      <Map<String, dynamic>>[
        <String, dynamic>{
          'id': 'c1',
          'codigo_fim': 'WXYZ',
          'valor_cents': 2000,
          'estado': 'pago',
          'comprador': 'Ana',
          'criado_em': '2026-12-05T10:00:00Z',
        },
      ];

  @override
  Future<Map<String, dynamic>> cartao(String id) async => ficha;

  @override
  Future<Map<String, dynamic>> pedirReembolso(String id, String motivo) async {
    feito.add('pedir:$id:$motivo');
    ficha = <String, dynamic>{
      ...ficha,
      'reembolso_pedido_em': '2026-12-05T11:00:00Z',
      'reembolso_motivo': motivo,
    };
    return <String, dynamic>{'ok': true};
  }

  @override
  Future<List<Map<String, dynamic>>> presentes() async =>
      <Map<String, dynamic>>[
        <String, dynamic>{
          'order_id': 'ped-1',
          'loja': 'Pastelaria Central',
          'estado_pedido': 'delivered',
          'comprador': 'Ana',
          'destinatario': 'Rui',
          'telefone': '•••• 678',
          'tem_mensagem': true,
        },
      ];

  @override
  Future<void> apagarPresente(String orderId) async =>
      feito.add('apagar:$orderId');

  @override
  Future<Map<String, dynamic>> definicoes(List<String> chaves) async =>
      <String, dynamic>{
        'feature_enviar_presente': false,
        'feature_cartao_presente': false,
        'cartao_presente_resgate_proprio': true,
        'cartao_presente_valores_cents': <int>[1000, 2000, 5000],
        'cartao_presente_min_cents': 500,
        'cartao_presente_max_cents': 15000,
        'cartao_presente_validade_meses': 24,
        'cartao_presente_compras_dia': 3,
        'cartao_presente_teto_dia_cents': 50000,
        'cartao_presente_tentativas_hora': 5,
        'presente_apagar_dias': 7,
      };

  @override
  Future<void> gravarDefinicao(String chave, Object valor) async =>
      feito.add('cfg:$chave=$valor');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(() => BoraLang.notifier.value = AppLang.pt);

  // ══ INTERRUPTORES ════════════════════════════════════════════════════════
  group('interruptores', () {
    test('os dois nascem DESLIGADOS na app quando o servidor não responde', () {
      InterruptoresApp.instance.esquecer();
      expect(InterruptoresApp.enviarPresente, 'feature_enviar_presente');
      expect(InterruptoresApp.cartaoPresente, 'feature_cartao_presente');
      expect(
          InterruptoresApp.instance.ligadoAgora(InterruptoresApp.enviarPresente),
          isFalse);
      expect(
          InterruptoresApp.instance.ligadoAgora(InterruptoresApp.cartaoPresente),
          isFalse);
    });
  });

  // ══ (A) ENVIAR COMO PRESENTE ═════════════════════════════════════════════
  PresenteService presente({
    bool ligado = true,
    _Chamadas? chamadas,
    Object? Function(String funcao, Map<String, dynamic> p)? responder,
  }) =>
      PresenteService(
        espera: Duration.zero,
        lerInterruptor: () async => ligado,
        rpc: (funcao, p) async {
          chamadas?.add(<String, dynamic>{'funcao': funcao, ...p});
          final r = responder?.call(funcao, p);
          if (r is Exception) throw r;
          return r ??
              <String, dynamic>{
                'ok': true,
                'url': 'https://app.boraguarda.com/presente.html?c=abc'
              };
        },
      );

  group('DadosPresente', () {
    test('telemóvel português fica sempre no formato +351', () {
      expect(DadosPresente.telefoneNormalizado('912 345 678'), '+351912345678');
      expect(DadosPresente.telefoneNormalizado('+351912345678'),
          '+351912345678');
      expect(DadosPresente.telefoneNormalizado('00351 912345678'),
          '+351912345678');
      expect(DadosPresente.telefoneNormalizado('+34600111222'), '+34600111222');
      expect(DadosPresente.telefoneNormalizado('12345'), isNull);
      expect(DadosPresente.telefoneNormalizado('512345678'), isNull);
      expect(DadosPresente.telefoneNormalizado(''), isNull);
    });

    test('diz o que falta: nome, telemóvel, mensagem comprida', () {
      expect(const DadosPresente(nome: '', telefone: '912345678').erro,
          contains('nome'));
      expect(const DadosPresente(nome: 'Rui', telefone: '123').erro,
          contains('telemóvel'));
      expect(
          DadosPresente(
                  nome: 'Rui', telefone: '912345678', mensagem: 'a' * 201)
              .erro,
          contains('200'));
      expect(
          const DadosPresente(
                  nome: 'Rui', telefone: '912345678', mensagem: 'Parabéns!')
              .erro,
          isNull);
    });
  });

  group('PresenteService', () {
    // Quem "é dono" do que está marcado (no app é o cartão do checkout).
    final dono = Object();

    test('só se aplica a restaurantes e lojas', () {
      expect(PresenteService.aplica(OrderServiceType.restaurant), isTrue);
      expect(PresenteService.aplica(OrderServiceType.storeShopping), isTrue);
      expect(PresenteService.aplica(OrderServiceType.errand), isFalse);
      expect(PresenteService.aplica(OrderServiceType.sendPackage), isFalse);
      expect(PresenteService.aplica(OrderServiceType.takeaway), isFalse);
    });

    test('sem "É um presente" marcado não há aviso nem chamada', () async {
      final chamadas = <Map<String, dynamic>>[];
      final s = presente(chamadas: chamadas);
      s.definirPendente(dono, marcado: false);
      expect(s.erroPendente, isNull);
      s.gravarPendenteEmSegundoPlano('ped-1');
      await Future<void>.delayed(Duration.zero);
      expect(chamadas, isEmpty);
    });

    test('marcado com dados em falta: avisa ANTES de cobrar', () {
      final s = presente();
      s.definirPendente(dono,
          marcado: true,
          dados: const DadosPresente(nome: 'Rui', telefone: '12'));
      expect(s.erroPendente, isNotNull);
      s.definirPendente(dono,
          marcado: true,
          dados: const DadosPresente(nome: 'Rui', telefone: '912345678'));
      expect(s.erroPendente, isNull);
    });

    test('grava UMA vez, só com id real, com o telemóvel normalizado',
        () async {
      final chamadas = <Map<String, dynamic>>[];
      final s = presente(chamadas: chamadas);
      s.definirPendente(dono,
          marcado: true,
          dados: const DadosPresente(
              nome: ' Rui ', telefone: '912 345 678', mensagem: 'Parabéns!'));
      s.gravarPendenteEmSegundoPlano(null);
      await Future<void>.delayed(Duration.zero);
      expect(chamadas, isEmpty, reason: 'sem id de pedido não se grava nada');

      s.gravarPendenteEmSegundoPlano('ped-1');
      s.gravarPendenteEmSegundoPlano('ped-1');
      await Future<void>.delayed(Duration.zero);
      expect(chamadas, hasLength(1));
      expect(chamadas.single, <String, dynamic>{
        'funcao': 'presente_gravar',
        'p_order_id': 'ped-1',
        'p_nome': 'Rui',
        'p_telefone': '+351912345678',
        'p_mensagem': 'Parabéns!',
      });
      expect(s.porGravarDe('ped-1'), isNull);
    });

    test('sem rede: 3 tentativas, o pedido segue e fica "tentar de novo"',
        () async {
      var falhar = true;
      final chamadas = <Map<String, dynamic>>[];
      final s = presente(
        chamadas: chamadas,
        responder: (f, p) => falhar ? Exception('sem rede') : null,
      );
      const dados = DadosPresente(nome: 'Rui', telefone: '912345678');
      expect(await s.gravar('ped-2', dados), isNull);
      expect(chamadas, hasLength(3));
      expect(s.porGravarDe('ped-2')?.podeRepetir, isTrue);

      falhar = false;
      expect(await s.tentarDeNovo('ped-2'), isTrue);
      expect(s.porGravarDe('ped-2'), isNull);
    });

    test('recusa do servidor não se repete (e não é para tentar de novo)',
        () async {
      final chamadas = <Map<String, dynamic>>[];
      final s = presente(
        chamadas: chamadas,
        responder: (f, p) =>
            <String, dynamic>{'ok': false, 'erro': 'pedido_terminado'},
      );
      expect(
          await s.gravar('ped-3',
              const DadosPresente(nome: 'Rui', telefone: '912345678')),
          isNull);
      expect(chamadas, hasLength(1));
      expect(s.porGravarDe('ped-3')?.erro, 'pedido_terminado');
      expect(s.porGravarDe('ped-3')?.podeRepetir, isFalse);
    });

    test('o servidor demorar não rebenta: conta como falha de rede', () async {
      final s = PresenteService(
        espera: Duration.zero,
        tentativas: 1,
        limite: const Duration(milliseconds: 20),
        lerInterruptor: () async => true,
        rpc: (f, p) => Future<dynamic>.delayed(
            const Duration(milliseconds: 200), () => <String, dynamic>{}),
      );
      expect(
          await s.gravar('ped-4',
              const DadosPresente(nome: 'Rui', telefone: '912345678')),
          isNull);
      expect(s.porGravarDe('ped-4')?.erro, 'rede');
      await Future<void>.delayed(const Duration(milliseconds: 250));
    });
  });

  group('checkout: "É um presente"', () {
    Widget app(PresenteService s,
            {OrderServiceType tipo = OrderServiceType.restaurant}) =>
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: PresenteCheckoutCartao(
                  serviceType: tipo, servico: s, diasAteApagar: 7),
            ),
          ),
        );

    testWidgets('interruptor desligado: não desenha nada', (t) async {
      await t.pumpWidget(app(presente(ligado: false)));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('presente_cartao')), findsNothing);
    });

    testWidgets('pedido que não é de restaurante nem loja: não desenha nada',
        (t) async {
      await t.pumpWidget(app(presente(), tipo: OrderServiceType.errand));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('presente_cartao')), findsNothing);
    });

    testWidgets('ligado: aparece desmarcado e sem campos', (t) async {
      final s = presente();
      await t.pumpWidget(app(s));
      await t.pumpAndSettle();
      expect(find.text('É um presente'), findsOneWidget);
      expect(find.byKey(const Key('presente_nome')), findsNothing);
      expect(s.erroPendente, isNull);
    });

    testWidgets('marcar presente: pede nome, telemóvel e mensagem', (t) async {
      final chamadas = <Map<String, dynamic>>[];
      final s = presente(chamadas: chamadas);
      await t.pumpWidget(app(s));
      await t.pumpAndSettle();

      await t.tap(find.byKey(const Key('presente_interruptor')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('presente_nome')), findsOneWidget);
      expect(find.byKey(const Key('presente_telefone')), findsOneWidget);
      expect(find.byKey(const Key('presente_mensagem')), findsOneWidget);
      expect(find.textContaining('7 dias depois da entrega'), findsOneWidget,
          reason: 'o cliente vê quando o telemóvel é apagado (RGPD)');
      expect(s.erroPendente, isNotNull,
          reason: 'marcado e vazio: o pagamento avisa antes de cobrar');

      await t.enterText(find.byKey(const Key('presente_nome')), 'Rui');
      await t.enterText(find.byKey(const Key('presente_telefone')), '91234');
      await t.pumpAndSettle();
      expect(find.textContaining('Confere o número'), findsOneWidget);
      expect(s.erroPendente, isNotNull);

      await t.enterText(
          find.byKey(const Key('presente_telefone')), '912345678');
      await t.enterText(
          find.byKey(const Key('presente_mensagem')), 'Feliz aniversário!');
      await t.pumpAndSettle();
      expect(find.textContaining('Confere o número'), findsNothing);
      expect(s.erroPendente, isNull);

      // O pedido ganhou id: os dados seguem para o servidor.
      s.gravarPendenteEmSegundoPlano('ped-9');
      await t.pumpAndSettle();
      expect(chamadas.single['funcao'], 'presente_gravar');
      expect(chamadas.single['p_order_id'], 'ped-9');
      expect(chamadas.single['p_nome'], 'Rui');
      expect(chamadas.single['p_telefone'], '+351912345678');
      expect(chamadas.single['p_mensagem'], 'Feliz aniversário!');
    });

    testWidgets('desmarcar volta a deixar pagar sem aviso', (t) async {
      final s = presente();
      await t.pumpWidget(app(s));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('presente_interruptor')));
      await t.pumpAndSettle();
      expect(s.erroPendente, isNotNull);
      await t.tap(find.byKey(const Key('presente_interruptor')));
      await t.pumpAndSettle();
      expect(s.erroPendente, isNull);
    });

    testWidgets('sair do ecrã larga o que estava marcado', (t) async {
      final s = presente();
      await t.pumpWidget(app(s));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('presente_interruptor')));
      await t.pumpAndSettle();
      await t.pumpWidget(const MaterialApp(home: Scaffold(body: SizedBox())));
      expect(s.erroPendente, isNull);
    });

    testWidgets('em inglês o cartão não mostra português', (t) async {
      BoraLang.notifier.value = AppLang.en;
      await t.pumpWidget(app(presente()));
      await t.pumpAndSettle();
      expect(find.text("It's a gift"), findsOneWidget);
      expect(find.text('É um presente'), findsNothing);
    });
  });

  group('seguimento do comprador', () {
    OrderModel pedido([OrderStatus st = OrderStatus.preparing]) => OrderModel(
          id: 'ped-1',
          total: 10,
          serviceType: OrderServiceType.restaurant,
          status: st,
        );

    Map<String, dynamic> meu() => <String, dynamic>{
          'ok': true,
          'existe': true,
          'apagado': false,
          'nome': 'Rui',
          'telefone': '+351912345678',
          'mensagem': 'Parabéns!',
          'url': 'https://app.boraguarda.com/presente.html?c=abc123',
        };

    testWidgets('é presente: botão de partilhar leva o link', (t) async {
      final partilhado = <String>[];
      final s = presente(
          responder: (f, p) => f == 'presente_meu' ? meu() : null);
      await t.pumpWidget(MaterialApp(
        home: Scaffold(
          body: PresenteDoPedidoCartao(
            order: pedido(),
            servico: s,
            partilhar: (texto) async => partilhado.add(texto),
          ),
        ),
      ));
      await t.pumpAndSettle();
      expect(find.text('Presente para Rui'), findsOneWidget);
      await t.tap(find.byKey(const Key('presente_partilhar')));
      await t.pumpAndSettle();
      expect(partilhado.single,
          contains('https://app.boraguarda.com/presente.html?c=abc123'));
      expect(partilhado.single, isNot(contains('912345678')),
          reason: 'o texto partilhado não leva o telemóvel');
    });

    testWidgets('pedido que não é presente: não desenha nada', (t) async {
      final s = presente(
          responder: (f, p) =>
              <String, dynamic>{'ok': true, 'existe': false});
      await t.pumpWidget(MaterialApp(
          home: Scaffold(
              body: PresenteDoPedidoCartao(order: pedido(), servico: s))));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('presente_do_pedido')), findsNothing);
    });

    testWidgets('interruptor desligado: nem pergunta ao servidor', (t) async {
      final chamadas = <Map<String, dynamic>>[];
      final s = presente(ligado: false, chamadas: chamadas);
      await t.pumpWidget(MaterialApp(
          home: Scaffold(
              body: PresenteDoPedidoCartao(order: pedido(), servico: s))));
      await t.pumpAndSettle();
      expect(chamadas, isEmpty);
    });

    testWidgets('os dados não ficaram guardados: "Tentar de novo" resolve',
        (t) async {
      var falhar = true;
      final s = presente(responder: (f, p) {
        if (f == 'presente_meu') {
          return falhar ? <String, dynamic>{'ok': true, 'existe': false} : meu();
        }
        return falhar ? Exception('sem rede') : null;
      });
      await t.runAsync(() => s.gravar(
          'ped-1', const DadosPresente(nome: 'Rui', telefone: '912345678')));
      await t.pumpWidget(MaterialApp(
          home: Scaffold(
              body: PresenteDoPedidoCartao(order: pedido(), servico: s))));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('presente_por_gravar')), findsOneWidget);
      expect(find.textContaining('O teu pedido segue normalmente'),
          findsOneWidget);

      falhar = false;
      await t.tap(find.byKey(const Key('presente_tentar_de_novo')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('presente_por_gravar')), findsNothing);
      expect(find.text('Presente para Rui'), findsOneWidget);
    });
  });

  group('estafeta', () {
    testWidgets('vê a quem entregar e liga com um toque', (t) async {
      final ligou = <String>[];
      final s = presente(
          responder: (f, p) => <String, dynamic>{
                'ok': true,
                'e_presente': true,
                'nome': 'Rui Silva',
                'telefone': '+351912345678',
              });
      await t.pumpWidget(MaterialApp(
        home: Scaffold(
          body: PresenteLinhaEstafeta(
            orderId: 'ped-1',
            status: OrderStatus.onTheWay,
            servico: s,
            ligar: (tel) async => ligou.add(tel),
          ),
        ),
      ));
      await t.pumpAndSettle();
      expect(find.textContaining('Entrega a Rui Silva'), findsOneWidget);
      await t.tap(find.byKey(const Key('presente_ligar')));
      expect(ligou.single, '+351912345678');
    });

    testWidgets('o servidor não responde ao estafeta errado: não desenha nada',
        (t) async {
      final s = presente(
          responder: (f, p) =>
              <String, dynamic>{'ok': true, 'e_presente': false});
      await t.pumpWidget(MaterialApp(
          home: Scaffold(
              body: PresenteLinhaEstafeta(
                  orderId: 'ped-1',
                  status: OrderStatus.onTheWay,
                  servico: s))));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('presente_linha_estafeta')), findsNothing);
    });
  });

  // ══ (B) CARTÃO-PRESENTE ══════════════════════════════════════════════════
  const compraOk = <String, dynamic>{
    'cartao_id': 'c1',
    'codigo': 'ABCDEFGH23456789JKLM',
    'url': 'https://app.boraguarda.com/#/cartao/ABCDEFGH23456789JKLM',
    'valor_cents': 2000,
    'validade_meses': 24,
    'mode': 'card',
    'clientSecret': 'pi_1_secret',
    'paymentIntentId': 'pi_1',
    'publishable_key': 'pk_x',
  };

  CartaoPresenteService cartao({
    _Chamadas? chamadas,
    Object? Function(String funcao, Map<String, dynamic> p)? rpc,
    Object? Function(String funcao, Map<String, dynamic> corpo)? edge,
    bool pagamentoPassa = true,
    Map<String, dynamic> definicoes = const <String, dynamic>{},
  }) =>
      CartaoPresenteService(
        lerInterruptor: () async => true,
        lerDefinicoes: (_) async => definicoes,
        rpc: (funcao, p) async {
          chamadas?.add(<String, dynamic>{'funcao': funcao, ...p});
          final r = rpc?.call(funcao, p);
          if (r is Exception) throw r;
          return r;
        },
        edge: (funcao, corpo) async {
          chamadas?.add(<String, dynamic>{'funcao': funcao, ...corpo});
          final r = edge?.call(funcao, corpo);
          if (r is Exception) throw r;
          if (r is Map<String, dynamic>) return r;
          return funcao == 'cartao-presente-pagamento'
              ? compraOk
              : <String, dynamic>{'status': 'pago'};
        },
        pagar: (c) async {
          chamadas?.add(<String, dynamic>{'funcao': 'folha', 'id': c.cartaoId});
          if (!pagamentoPassa) throw Exception('cancelado');
        },
      );

  group('CartaoPresenteConfig', () {
    test('sem resposta do servidor: 10, 20 e 50 €, entre 5 e 150 €, 24 meses',
        () {
      const c = CartaoPresenteConfig();
      expect(c.valoresCents, <int>[1000, 2000, 5000]);
      expect(c.minCents, 500);
      expect(c.maxCents, 15000);
      expect(c.validadeMeses, 24);
      expect(c.valorValido(499), isFalse);
      expect(c.valorValido(500), isTrue);
      expect(c.valorValido(15000), isTrue);
      expect(c.valorValido(15001), isFalse);
    });

    test('o que o admin configurar manda (e valores fora dos limites saem)',
        () {
      final c = CartaoPresenteConfig.deDefinicoes(const <String, dynamic>{
        'cartao_presente_valores_cents': <dynamic>[2500, 100, 7500, 99999],
        'cartao_presente_min_cents': '1000',
        'cartao_presente_max_cents': 10000,
        'cartao_presente_validade_meses': 36,
      });
      expect(c.valoresCents, <int>[2500, 7500]);
      expect(c.minCents, 1000);
      expect(c.maxCents, 10000);
      expect(c.validadeMeses, 36);
    });
  });

  group('CartaoPresenteService', () {
    test('lê o código de um link colado ou escrito à mão', () {
      expect(
          CartaoPresenteService.codigoDe(
              'https://app.boraguarda.com/#/cartao/ABCDEFGH23456789JKLM'),
          'ABCDEFGH23456789JKLM');
      expect(CartaoPresenteService.codigoDe(' abcd-efgh 2345 '), 'ABCDEFGH2345');
      expect(
          CartaoPresenteService.codigoDe('/cartao/ABCD2345?utm=x'), 'ABCD2345');
      expect(CartaoPresenteService.codigoLegivel('ABCDEFGH23456789JKLM'),
          'ABCD-EFGH-2345-6789-JKLM');
    });

    test('cada recusa do servidor tem uma frase clara e diferente', () {
      const motivos = <String>[
        'rede',
        'desligado',
        'sem_sessao',
        'conta_convidado',
        'valor_invalido',
        'limite_diario',
        'limite_global',
        'codigo_invalido',
        'bloqueado',
        'ja_resgatado',
        'expirado',
        'nao_pago',
        'reembolsado',
        'em_revisao',
        'proprio_nao_permitido',
        'por_rever',
      ];
      final frases =
          motivos.map((m) => CartaoPresenteService.mensagemDeErro(m)).toSet();
      expect(frases.length, motivos.length);
      for (final f in frases) {
        expect(f, isNot(contains('_')), reason: 'nunca um código técnico: $f');
      }
      // Conta de demonstração (as das lojas de apps): o servidor recusa a
      // compra e o resgate; o cliente lê a mesma frase da conta de convidado,
      // nunca o código técnico nem a frase genérica.
      expect(CartaoPresenteService.mensagemDeErro('conta_demonstracao'),
          CartaoPresenteService.mensagemDeErro('conta_convidado'));
      expect(CartaoPresenteService.mensagemDeErro('conta_demonstracao'),
          isNot(CartaoPresenteService.mensagemDeErro('um_motivo_que_nao_existe')));
      expect(
          CartaoPresenteService.mensagemDeErro('valor_invalido',
              <String, dynamic>{'min_cents': 500, 'max_cents': 15000}),
          contains('5,00 €'));
      expect(
          CartaoPresenteService.mensagemDeErro('codigo_invalido',
              <String, dynamic>{'tentativas_restantes': 2}),
          contains('2'));
    });

    test('comprar manda o valor, o método e a bandeira das duas contas',
        () async {
      final chamadas = <Map<String, dynamic>>[];
      final s = cartao(chamadas: chamadas);
      final c = await s.iniciarCompra(
          valorCents: 2000,
          metodo: 'mbway',
          telefoneMbway: '912345678',
          paraNome: ' Rui ',
          mensagem: '');
      expect(c.cartaoId, 'c1');
      expect(c.codigo, 'ABCDEFGH23456789JKLM');
      expect(chamadas.single, <String, dynamic>{
        'funcao': 'cartao-presente-pagamento',
        'valor_cents': 2000,
        'payment_method': 'mbway',
        'stripe_contas_v2': true,
        'mbway_phone': '+351912345678',
        'para_nome': 'Rui',
      });
    });

    test('a recusa do servidor chega com o motivo', () async {
      final s = cartao(
          edge: (f, c) => const CartaoPresenteErro(
              'limite_diario', <String, dynamic>{'limite': 3}));
      await expectLater(
          s.iniciarCompra(valorCents: 2000, metodo: 'card'),
          throwsA(isA<CartaoPresenteErro>()
              .having((e) => e.codigo, 'codigo', 'limite_diario')));
    });

    test('esperar pelo pagamento: pergunta até deixar de estar por pagar',
        () async {
      var n = 0;
      final s = cartao(
          edge: (f, c) =>
              <String, dynamic>{'status': ++n < 3 ? 'por_pagar' : 'pago'});
      expect(
          await s.esperarPagamento('c1',
              tentativas: 5, intervalo: Duration.zero),
          'pago');
      expect(n, 3);
    });

    test('esperar pelo pagamento: sem rede a meio não desiste', () async {
      var n = 0;
      final s = cartao(
          edge: (f, c) => ++n < 2
              ? Exception('sem rede')
              : <String, dynamic>{'status': 'pago'});
      expect(
          await s.esperarPagamento('c1',
              tentativas: 4, intervalo: Duration.zero),
          'pago');
    });

    test('resgatar devolve o valor; recusado lança com o motivo', () async {
      final s = cartao(
          rpc: (f, p) => p['p_codigo'] == 'BOM'
              ? <String, dynamic>{
                  'ok': true,
                  'valor_cents': 2000,
                  'saldo_cents': 2000
                }
              : <String, dynamic>{
                  'ok': false,
                  'erro': 'ja_resgatado',
                  'resgatado_por_mim': false
                });
      expect(await s.resgatar('BOM'), 2000);
      await expectLater(
          s.resgatar('USADO'),
          throwsA(isA<CartaoPresenteErro>()
              .having((e) => e.codigo, 'codigo', 'ja_resgatado')));
    });
  });

  group('ecrã: comprar', () {
    Future<void> abrir(WidgetTester t, CartaoPresenteService s) async {
      await t.binding.setSurfaceSize(const Size(420, 1400));
      addTearDown(() => t.binding.setSurfaceSize(null));
      await t.pumpWidget(MaterialApp(
          home: CartaoPresenteComprarScreen(
              servico: s, intervaloEspera: Duration.zero)));
      await t.pumpAndSettle();
    }

    testWidgets('mostra 10, 20 e 50 €, "Outro valor" e as condições',
        (t) async {
      await abrir(t, cartao());
      expect(find.text('10,00 €'), findsOneWidget);
      expect(find.text('20,00 €'), findsOneWidget);
      expect(find.text('50,00 €'), findsOneWidget);
      expect(find.text('Outro valor'), findsOneWidget);
      expect(find.textContaining('Válido por 24 meses'), findsOneWidget,
          reason: 'a validade tem de estar à vista ANTES de pagar');
      expect(find.textContaining('Não dá para levantar em dinheiro'),
          findsOneWidget);
      expect(find.text('Pagar 10,00 €'), findsOneWidget);
    });

    testWidgets('outro valor fora dos limites: erro no ecrã, nada cobrado',
        (t) async {
      final chamadas = <Map<String, dynamic>>[];
      await abrir(t, cartao(chamadas: chamadas));
      await t.tap(find.byKey(const Key('cartao_valor_outro')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('cartao_outro_valor')), '3');
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('cartao_pagar')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('cartao_erro')), findsOneWidget);
      expect(find.textContaining('entre 5,00 € e 150,00 €'), findsWidgets);
      expect(chamadas, isEmpty);

      await t.enterText(find.byKey(const Key('cartao_outro_valor')), '200');
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('cartao_pagar')));
      await t.pumpAndSettle();
      expect(chamadas, isEmpty);

      await t.enterText(find.byKey(const Key('cartao_outro_valor')), '12,50');
      await t.pumpAndSettle();
      expect(find.text('Pagar 12,50 €'), findsOneWidget);
    });

    testWidgets('pagar com cartão: cria, paga, confirma e abre a partilha',
        (t) async {
      final chamadas = <Map<String, dynamic>>[];
      await abrir(t, cartao(chamadas: chamadas));
      await t.tap(find.byKey(const Key('cartao_valor_2000')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('cartao_para')), 'Rui');
      await t.tap(find.byKey(const Key('cartao_pagar')));
      await t.pumpAndSettle();

      expect(chamadas.map((c) => c['funcao']).toList(), <String>[
        'cartao-presente-pagamento',
        'folha',
        'cartao-presente-confirmar',
      ]);
      expect(chamadas.first['valor_cents'], 2000);
      expect(chamadas.first['payment_method'], 'card');
      expect(find.byType(CartaoPresentePartilharScreen), findsOneWidget);
      expect(find.text('20,00 €'), findsOneWidget);
      expect(find.text('Cartão-presente para Rui'), findsOneWidget);
    });

    testWidgets('o servidor recusa (limite do dia): erro dentro do ecrã',
        (t) async {
      final chamadas = <Map<String, dynamic>>[];
      await abrir(
          t,
          cartao(
              chamadas: chamadas,
              edge: (f, c) => const CartaoPresenteErro('limite_diario')));
      await t.tap(find.byKey(const Key('cartao_pagar')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('cartao_erro')), findsOneWidget);
      expect(find.textContaining('número máximo de cartões-presente'),
          findsOneWidget);
      expect(chamadas.where((c) => c['funcao'] == 'folha'), isEmpty,
          reason: 'sem cartão criado não se abre pagamento nenhum');
      expect(find.byType(CartaoPresentePartilharScreen), findsNothing);
    });

    testWidgets('fechar a folha do cartão: desiste e diz que não cobrou',
        (t) async {
      final chamadas = <Map<String, dynamic>>[];
      await abrir(
          t,
          cartao(
              chamadas: chamadas,
              pagamentoPassa: false,
              edge: (f, c) => f == 'cartao-presente-confirmar'
                  ? <String, dynamic>{'status': 'cancelado'}
                  : null));
      await t.tap(find.byKey(const Key('cartao_pagar')));
      await t.pumpAndSettle();
      expect(chamadas.last['funcao'], 'cartao-presente-confirmar');
      expect(chamadas.last['action'], 'desistir');
      expect(find.textContaining('Não te cobrámos nada'), findsOneWidget);
      expect(find.byType(CartaoPresentePartilharScreen), findsNothing);
    });

    testWidgets('MB WAY: pede o número e só avança depois de pago', (t) async {
      final chamadas = <Map<String, dynamic>>[];
      var perguntas = 0;
      await abrir(
          t,
          cartao(
              chamadas: chamadas,
              edge: (f, c) => f == 'cartao-presente-confirmar'
                  ? <String, dynamic>{
                      'status': ++perguntas < 3 ? 'por_pagar' : 'pago'
                    }
                  : <String, dynamic>{...compraOk, 'mode': 'mbway'}));
      await t.tap(find.byKey(const Key('cartao_metodo_mbway')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('cartao_pagar')));
      await t.pumpAndSettle();
      expect(find.textContaining('número MB WAY com 9 dígitos'), findsOneWidget);
      expect(chamadas, isEmpty);

      await t.enterText(
          find.byKey(const Key('cartao_telefone_mbway')), '912345678');
      await t.tap(find.byKey(const Key('cartao_pagar')));
      await t.pumpAndSettle();
      expect(chamadas.first['mbway_phone'], '+351912345678');
      expect(chamadas.where((c) => c['funcao'] == 'folha'), isEmpty,
          reason: 'MB WAY não abre a folha do cartão');
      expect(perguntas, 3);
      expect(find.byType(CartaoPresentePartilharScreen), findsOneWidget);
    });
  });

  group('ecrã: partilhar', () {
    testWidgets('mostra o valor e partilha o link (sem expor mais nada)',
        (t) async {
      final partilhado = <String>[];
      await t.pumpWidget(MaterialApp(
        home: CartaoPresentePartilharScreen(
          valorCents: 5000,
          codigo: 'ABCDEFGH23456789JKLM',
          url: 'https://app.boraguarda.com/#/cartao/ABCDEFGH23456789JKLM',
          validadeMeses: 24,
          partilhar: (texto) async => partilhado.add(texto),
        ),
      ));
      await t.pumpAndSettle();
      expect(find.text('50,00 €'), findsOneWidget);
      expect(find.text('ABCD-EFGH-2345-6789-JKLM'), findsOneWidget);
      expect(find.textContaining('válido por 24 meses'), findsOneWidget);
      await t.tap(find.byKey(const Key('cartao_partilhar')));
      await t.pumpAndSettle();
      expect(partilhado.single, contains('50,00 €'));
      expect(partilhado.single,
          contains('https://app.boraguarda.com/#/cartao/ABCDEFGH23456789JKLM'));
    });

    testWidgets('a partilha falhar não rebenta: manda copiar o link',
        (t) async {
      await t.pumpWidget(MaterialApp(
        home: CartaoPresentePartilharScreen(
          valorCents: 1000,
          codigo: 'ABCD',
          url: 'https://x/#/cartao/ABCD',
          validadeMeses: 24,
          partilhar: (_) async => throw Exception('sem folha'),
        ),
      ));
      await t.tap(find.byKey(const Key('cartao_partilhar')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('cartao_partilhar_aviso')), findsOneWidget);
    });
  });

  group('ecrã: resgatar', () {
    Map<String, dynamic> visto({bool pode = true, String? motivo}) =>
        <String, dynamic>{
          'ok': true,
          'pode_resgatar': pode,
          'motivo': motivo,
          'resgatado_por_mim': false,
          'valor_cents': 2000,
          'de': 'Ana',
          'para': 'Rui',
          'mensagem': 'Parabéns!',
          'expira_em': '2028-12-05T12:00:00Z',
          'e_meu': false,
        };

    Future<void> abrir(WidgetTester t, CartaoPresenteService s,
        {String? codigo = 'ABCDEFGH23456789JKLM',
        bool Function()? temConta,
        Future<bool> Function()? entrar}) async {
      await t.binding.setSurfaceSize(const Size(420, 1000));
      addTearDown(() => t.binding.setSurfaceSize(null));
      await t.pumpWidget(MaterialApp(
          home: CartaoPresenteResgatarScreen(
        codigoInicial: codigo,
        servico: s,
        temConta: temConta ?? () => true,
        entrar: entrar,
      )));
      await t.pumpAndSettle();
    }

    testWidgets('sem conta: pede para entrar e não chama o servidor',
        (t) async {
      final chamadas = <Map<String, dynamic>>[];
      await abrir(t, cartao(chamadas: chamadas), temConta: () => false);
      expect(find.byKey(const Key('cartao_sem_conta')), findsOneWidget);
      expect(find.byKey(const Key('cartao_entrar')), findsOneWidget);
      expect(chamadas, isEmpty);
    });

    testWidgets('com o link: mostra o cartão e credita UMA vez', (t) async {
      final chamadas = <Map<String, dynamic>>[];
      final s = cartao(
          chamadas: chamadas,
          rpc: (f, p) => f == 'cartao_presente_ver'
              ? visto()
              : <String, dynamic>{
                  'ok': true,
                  'valor_cents': 2000,
                  'saldo_cents': 2000
                });
      await abrir(t, s);
      expect(find.text('Cartão-presente de Ana'), findsOneWidget);
      expect(find.text('20,00 €'), findsOneWidget);
      expect(find.text('Parabéns!'), findsOneWidget);
      expect(find.text('Válido até 05/12/2028'), findsOneWidget);

      await t.tap(find.byKey(const Key('cartao_resgatar')));
      await t.pumpAndSettle();
      expect(find.text('20,00 € na tua Carteira Bora'), findsOneWidget);
      expect(find.byKey(const Key('cartao_resgatar')), findsNothing,
          reason: 'depois de creditado não há botão para repetir');
      expect(
          chamadas.where((c) => c['funcao'] == 'cartao_presente_resgatar'),
          hasLength(1));
      expect(chamadas.last['p_codigo'], 'ABCDEFGH23456789JKLM');
    });

    testWidgets('cartão já usado: diz porquê e não mostra botão', (t) async {
      await abrir(
          t,
          cartao(
              rpc: (f, p) => visto(pode: false, motivo: 'ja_resgatado')));
      expect(find.byKey(const Key('cartao_nao_pode')), findsOneWidget);
      expect(find.text('Este cartão-presente já foi usado.'), findsOneWidget);
      expect(find.byKey(const Key('cartao_resgatar')), findsNothing);
    });

    testWidgets('cartão fora do prazo: recusa clara', (t) async {
      await abrir(
          t, cartao(rpc: (f, p) => visto(pode: false, motivo: 'expirado')));
      expect(find.textContaining('prazo de validade'), findsOneWidget);
      expect(find.byKey(const Key('cartao_resgatar')), findsNothing);
    });

    testWidgets('o servidor recusa no último segundo: erro dentro do ecrã',
        (t) async {
      final s = cartao(
          rpc: (f, p) => f == 'cartao_presente_ver'
              ? visto()
              : <String, dynamic>{
                  'ok': false,
                  'erro': 'ja_resgatado',
                  'resgatado_por_mim': false
                });
      await abrir(t, s);
      await t.tap(find.byKey(const Key('cartao_resgatar')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('cartao_resgatar_erro')), findsOneWidget);
      expect(find.byKey(const Key('cartao_resgatado')), findsNothing);
    });

    testWidgets('código errado: diz quantas tentativas restam; depois bloqueia',
        (t) async {
      var n = 0;
      final s = cartao(
          rpc: (f, p) => ++n == 1
              ? <String, dynamic>{
                  'ok': false,
                  'erro': 'codigo_invalido',
                  'tentativas_restantes': 4
                }
              : <String, dynamic>{'ok': false, 'erro': 'bloqueado'});
      await abrir(t, s, codigo: null);
      await t.enterText(find.byKey(const Key('cartao_codigo')), 'ERRADO123');
      await t.tap(find.byKey(const Key('cartao_ver')));
      await t.pumpAndSettle();
      expect(find.textContaining('Tentativas que te restam: 4'),
          findsOneWidget);

      await t.tap(find.byKey(const Key('cartao_ver')));
      await t.pumpAndSettle();
      expect(find.textContaining('Demasiadas tentativas'), findsOneWidget);
    });

    testWidgets('sem código escrito: pede o código e não chama o servidor',
        (t) async {
      final chamadas = <Map<String, dynamic>>[];
      await abrir(t, cartao(chamadas: chamadas), codigo: null);
      await t.tap(find.byKey(const Key('cartao_ver')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('cartao_resgatar_erro')), findsOneWidget);
      expect(chamadas, isEmpty);
    });
  });

  group('ecrã: os meus cartões-presente', () {
    testWidgets('lista o que ofereci e só oferece "Novo link" ao que dá',
        (t) async {
      final s = cartao(
          rpc: (f, p) => f == 'cartoes_presente_meus'
              ? <Map<String, dynamic>>[
                  <String, dynamic>{
                    'id': 'a',
                    'valor_cents': 2000,
                    'estado': 'pago',
                    'codigo_fim': 'JKLM',
                    'para_nome': 'Rui',
                    'expira_em': '2028-12-05T12:00:00Z',
                    'em_revisao': false,
                  },
                  <String, dynamic>{
                    'id': 'b',
                    'valor_cents': 1000,
                    'estado': 'resgatado',
                    'codigo_fim': 'AAAA',
                    'resgatado_em': '2026-12-06T12:00:00Z',
                    'em_revisao': false,
                  },
                ]
              : null);
      await t.pumpWidget(MaterialApp(home: CartaoPresenteScreen(servico: s)));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('cartao_oferecer')), findsOneWidget);
      expect(find.byKey(const Key('cartao_tenho_codigo')), findsOneWidget);
      expect(find.text('20,00 € · para Rui'), findsOneWidget);
      expect(find.text('Por usar · válido até 05/12/2028'), findsOneWidget);
      expect(find.text('Usado a 06/12/2026'), findsOneWidget);
      expect(find.byKey(const Key('cartao_novo_link_a')), findsOneWidget);
      expect(find.byKey(const Key('cartao_novo_link_b')), findsNothing);
    });

    testWidgets('sem rede: o erro aparece no ecrã', (t) async {
      final s = cartao(rpc: (f, p) => Exception('sem rede'));
      await t.pumpWidget(MaterialApp(home: CartaoPresenteScreen(servico: s)));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('cartao_lista_erro')), findsOneWidget);
    });
  });

  // ══ (C) PAINEL ADMIN ═════════════════════════════════════════════════════
  group('painel admin', () {
    test('está registado no menu, na secção Clientes', () {
      final item = adminMenuAllItems()
          .where((i) => i.id == 'clientes_presentes_cartoes_presente');
      expect(item, hasLength(1));
      expect(item.single.builder(), isA<AdminCartoesPresenteScreen>());
      final clientes =
          adminMenuSections().firstWhere((s) => s.id == 'clientes');
      expect(clientes.items.map((i) => i.id),
          contains('clientes_presentes_cartoes_presente'));
    });

    Future<_FonteAdmin> abrir(WidgetTester t) async {
      await t.binding.setSurfaceSize(const Size(900, 1600));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final fonte = _FonteAdmin();
      await t.pumpWidget(
          MaterialApp(home: AdminCartoesPresenteScreen(fonte: fonte)));
      await t.pumpAndSettle();
      return fonte;
    }

    testWidgets('resumo: por resgatar, vendidos, resgatados e expirados',
        (t) async {
      await abrir(t);
      expect(find.text('Por resgatar (dinheiro de clientes)'), findsOneWidget);
      expect(find.text('30,00 €'), findsOneWidget);
      expect(find.text('115,00 €'), findsOneWidget);
      expect(find.text('45,00 €'), findsOneWidget);
      expect(find.textContaining('passivo'), findsOneWidget);
      expect(find.byKey(const Key('admin_cartoes_meses')), findsOneWidget);
      expect(find.text('2026-12'), findsOneWidget);
      expect(find.text('115,00 € (6)'), findsOneWidget);
    });

    testWidgets('anular um cartão regista o pedido e NÃO devolve sozinho',
        (t) async {
      final fonte = await abrir(t);
      await t.tap(find.text('Cartões'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('admin_cartao_c1')));
      await t.pumpAndSettle();
      expect(find.textContaining('O painel NÃO devolve o dinheiro sozinho'),
          findsOneWidget);
      await t.enterText(
          find.byKey(const Key('admin_cartao_motivo')), 'comprou por engano');
      await t.tap(find.byKey(const Key('admin_cartao_pedir_reembolso')));
      await t.pumpAndSettle();
      expect(fonte.feito, <String>['pedir:c1:comprou por engano']);
      expect(find.byKey(const Key('admin_cartao_fechar_reembolso')),
          findsOneWidget,
          reason: 'fica à espera da referência da devolução feita na Stripe');
    });

    testWidgets(
        'devolvido direto na Stripe: a ficha avisa e NÃO deixa destravar',
        (t) async {
      final fonte = await abrir(t);
      fonte.ficha = <String, dynamic>{
        ...fonte.ficha,
        'reembolso_pedido_em': '2026-12-06T10:00:00Z',
        'reembolso_motivo': 'Stripe: reembolso de 20.00 € feito fora do painel',
        'stripe_devolvido_em': '2026-12-06T10:00:00Z',
        'stripe_devolvido_cents': 2000,
        'stripe_devolvido_motivo': 'reembolso',
      };
      await t.tap(find.text('Cartões'));
      await t.pumpAndSettle();
      expect(find.text('Devolvido na Stripe', skipOffstage: false), findsOneWidget,
          reason: 'filtro para achar os cartões que a ronda travou');
      await t.tap(find.byKey(const Key('admin_cartao_c1')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('admin_cartao_visto_na_stripe')),
          findsOneWidget);
      expect(find.textContaining('Dinheiro devolvido na Stripe: 20,00 €'),
          findsOneWidget);
      expect(find.textContaining('O cartão foi travado'), findsOneWidget);
      expect(find.byKey(const Key('admin_cartao_destravar')), findsNothing,
          reason: 'destravar depois de a Stripe devolver pagava duas vezes');
      expect(find.byKey(const Key('admin_cartao_fechar_reembolso')),
          findsOneWidget);
    });

    testWidgets('contestação depois de resgatado: avisa que o saldo já saiu',
        (t) async {
      final fonte = await abrir(t);
      fonte.ficha = <String, dynamic>{
        ...fonte.ficha,
        'estado': 'resgatado',
        'resgatado_por': 'Rui',
        'stripe_devolvido_em': '2026-12-06T10:00:00Z',
        'stripe_devolvido_cents': 2000,
        'stripe_devolvido_motivo': 'contestacao',
      };
      await t.tap(find.text('Cartões'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('admin_cartao_c1')));
      await t.pumpAndSettle();
      expect(find.textContaining('O banco CONTESTOU o pagamento'),
          findsOneWidget);
      expect(find.textContaining('tirar saldo é decisão do dono'),
          findsOneWidget);
    });

    testWidgets('presentes: lista e apaga os dados de quem recebeu', (t) async {
      final fonte = await abrir(t);
      await t.tap(find.text('Presentes'));
      await t.pumpAndSettle();
      expect(find.textContaining('Recebe: Rui · •••• 678'), findsOneWidget);
      await t.tap(find.byKey(const Key('admin_presente_apagar_ped-1')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('admin_presente_apagar_sim')));
      await t.pumpAndSettle();
      expect(fonte.feito, <String>['apagar:ped-1']);
    });

    testWidgets('configurar: liga/desliga e grava valores em cêntimos',
        (t) async {
      final fonte = await abrir(t);
      await t.tap(find.text('Configurar'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('admin_cfg_feature_enviar_presente')));
      await t.pumpAndSettle();
      expect(fonte.feito, <String>['cfg:feature_enviar_presente=true']);

      await t.enterText(find.byKey(const Key('admin_cfg_valores')), '15; 30');
      await t.tap(find.byKey(const Key('admin_cfg_valores_gravar')));
      await t.pumpAndSettle();
      expect(fonte.feito.last, 'cfg:cartao_presente_valores_cents=[1500, 3000]');

      await t.enterText(
          find.byKey(const Key('admin_cfg_cartao_presente_max_cents')), '100');
      await t.ensureVisible(
          find.byKey(const Key('admin_cfg_gravar_cartao_presente_max_cents')));
      await t.tap(
          find.byKey(const Key('admin_cfg_gravar_cartao_presente_max_cents')));
      await t.pumpAndSettle();
      expect(fonte.feito.last, 'cfg:cartao_presente_max_cents=10000');
    });
  });

  // ══ (D) SERVIDOR: A PROPOSTA E AS EDGE FUNCTIONS ═════════════════════════
  group('PROPOSTA do bloco', () {
    late String sql;
    late String codigo;

    setUpAll(() {
      sql = File(_proposta).readAsStringSync();
      codigo = sql
          .split('\n')
          .where((l) => !l.trimLeft().startsWith('--'))
          .join('\n');
    });

    test('avisa no topo que mexe em dinheiro e traz como reverter', () {
      final topo = sql.split('\n').take(120).join('\n');
      expect(topo, contains('ISTO MEXE EM PAGAMENTO/DINHEIRO'));
      expect(topo, contains('COMO SE REVERTE'));
      expect(topo, contains("admin_update_setting('feature_cartao_presente', 'false'::jsonb)"));
    });

    test('os dois interruptores nascem DESLIGADOS e não pisam o que existe',
        () {
      expect(
          RegExp(r"\('feature_enviar_presente',\s*'false'::jsonb")
              .hasMatch(codigo),
          isTrue);
      expect(
          RegExp(r"\('feature_cartao_presente',\s*'false'::jsonb")
              .hasMatch(codigo),
          isTrue);
      expect(codigo, contains('on conflict (key) do nothing'));
    });

    test('valores do bloco: 10/20/50 €, 5 a 150 €, 24 meses, apagar em 7 dias',
        () {
      expect(
          RegExp(r"'cartao_presente_valores_cents',\s*'\[1000, 2000, 5000\]'::jsonb")
              .hasMatch(codigo),
          isTrue);
      expect(
          RegExp(r"'cartao_presente_min_cents',\s*'500'").hasMatch(codigo),
          isTrue);
      expect(
          RegExp(r"'cartao_presente_max_cents',\s*'15000'").hasMatch(codigo),
          isTrue);
      expect(
          RegExp(r"'cartao_presente_validade_meses',\s*'24'").hasMatch(codigo),
          isTrue);
      expect(RegExp(r"'presente_apagar_dias',\s*'7'").hasMatch(codigo), isTrue);
    });

    test('nunca escreve direto nas tabelas de dinheiro nem nos pedidos', () {
      // A única exceção é o corpo da própria função oficial da Carteira
      // (wallet_credit_generic), que a PROPOSTA repõe igual ao de produção com
      // o tipo novo e a chave única: é ela que escreve, mais ninguém.
      final inicio =
          codigo.indexOf('create or replace function public.wallet_credit_generic(');
      expect(inicio, greaterThan(0));
      final fim = codigo.indexOf('\n\$\$;', inicio);
      expect(fim, greaterThan(inicio));
      final oficial = codigo.substring(inicio, fim);
      final resto = codigo.substring(0, inicio) + codigo.substring(fim);
      final proibido = RegExp(
          r'\b(insert\s+into|update|delete\s+from)\s+(public\.)?'
          r'(client_wallets|wallet_transactions|bora_tokens|ledger_entries|orders|drivers|wallets|payouts|driver_balances)\b',
          caseSensitive: false);
      expect(proibido.allMatches(resto).map((m) => m.group(0)).toList(),
          isEmpty);
      expect(
          proibido
              .allMatches(oficial)
              .map((m) => m.group(0)!.toLowerCase())
              .toList(),
          <String>[
            'insert into public.client_wallets',
            'insert into public.wallet_transactions',
          ]);
    });

    test('o crédito do resgate passa pela função oficial, com chave única',
        () {
      expect(codigo, contains('public.wallet_credit_generic('));
      expect(codigo, contains("'gift_card:' ||"));
      expect(codigo, contains('for update'));
    });

    test('nada de current_user, nem "exception when others then null"', () {
      expect(codigo.toLowerCase(), isNot(contains('current_user')));
      expect(
          RegExp(r'when\s+others\s+then\s+null', caseSensitive: false)
              .hasMatch(codigo),
          isFalse);
    });

    test('só a página pública do presente fica aberta a quem não tem sessão',
        () {
      final abertas = RegExp(
              r'grant\s+execute\s+on\s+function\s+public\.(\w+)\([^)]*\)\s+to\s+([^;]+);',
              caseSensitive: false)
          .allMatches(codigo)
          .where((m) => RegExp(r'\banon\b').hasMatch(m.group(2)!))
          .map((m) => m.group(1))
          .toList();
      expect(abertas, <String>['presente_ver']);
    });

    test('as funções de dinheiro do servidor não se chamam com sessão de cliente',
        () {
      for (final f in <String>[
        'cartao_presente_criar',
        'cartao_presente_ligar_pagamento',
        'cartao_presente_marcar_pago',
        'cartao_presente_marcar_cancelado',
        'wallet_credit_generic',
      ]) {
        final grants = RegExp(
                'grant\\s+execute\\s+on\\s+function\\s+public\\.$f\\([^)]*\\)\\s+to\\s+([^;]+);',
                caseSensitive: false)
            .allMatches(codigo)
            .map((m) => m.group(1)!.trim())
            .toList();
        expect(grants, <String>['service_role'], reason: f);
      }
    });

    test('tabelas novas têm RLS ligada', () {
      for (final t in <String>[
        'pedido_presentes',
        'cartoes_presente',
        'cartao_presente_tentativas'
      ]) {
        expect(codigo,
            contains('alter table public.$t enable row level security'),
            reason: t);
      }
    });

    test('não toca nas zonas protegidas do dinheiro dos pedidos', () {
      for (final f in <String>[
        'post_order_to_ledger',
        'apply_order_financial_split',
        '_create_order_core',
        'quote_order_pricing',
      ]) {
        expect(codigo, isNot(contains(f)), reason: f);
      }
    });

    test('termina com o bloco de prova em rollback, comentado', () {
      // O bloco fica no FIM: depois dele não há nenhuma linha que não seja comentário.
      final inicio = sql.indexOf(r'-- do $prova$');
      expect(inicio, greaterThan(0));
      final fim = sql.substring(inicio);
      expect(
          fim.split('\n').where((l) => l.trim().isNotEmpty).every((l) => l.trimLeft().startsWith('--')),
          isTrue,
          reason: 'nada corre depois do bloco de prova');
      expect(fim, contains(r'do $prova$'));
      expect(fim, contains("raise exception 'RESULT"));
      expect(
          fim
              .split('\n')
              .where((l) => l.contains(r'$prova$'))
              .every((l) => l.trimLeft().startsWith('--')),
          isTrue,
          reason: 'o bloco de prova fica comentado: nunca corre ao aplicar');
    });

    // ── acrescentado pelo revisor de dinheiro ────────────────────────────────
    String corpoDe(String funcao) {
      final inicio =
          codigo.indexOf('create or replace function public.$funcao(');
      expect(inicio, greaterThan(0), reason: funcao);
      final fim = codigo.indexOf('\n\$\$;', inicio);
      expect(fim, greaterThan(inicio), reason: funcao);
      return codigo.substring(inicio, fim);
    }

    test('contas de demonstração não compram nem resgatam (função oficial)',
        () {
      // Regra do dinheiro: nunca crédito a contas de demonstração. A conta de
      // convidado sozinha não chega: as contas das lojas de apps são outras.
      expect(corpoDe('cartao_presente_criar'),
          contains('public.is_demo_user(p_comprador)'));
      expect(corpoDe('cartao_presente_resgatar'),
          contains('public.is_demo_user(v_uid)'));
      // A recusa vem ANTES de se tocar no cartão ou na carteira.
      final resgatar = corpoDe('cartao_presente_resgatar');
      expect(resgatar.indexOf('public.is_demo_user(v_uid)'),
          lessThan(resgatar.indexOf('public.wallet_credit_generic(')));
      expect(resgatar.indexOf('public.is_demo_user(v_uid)'),
          lessThan(resgatar.indexOf('for update')));
    });

    // ── correções de 06/12/2026 ──────────────────────────────────────────────
    test(
        'devolução feita direto na Stripe: a ronda trava o cartão sem tocar no stripe-webhook',
        () {
      final ronda = corpoDe('cartao_presente_stripe_devolvido');
      // Só o servidor que leu a Stripe a chama.
      expect(
          codigo,
          contains(
              'revoke all on function public.cartao_presente_stripe_devolvido(uuid, text, integer, text) from public, anon, authenticated;'));
      expect(
          codigo,
          contains(
              'grant execute on function public.cartao_presente_stripe_devolvido(uuid, text, integer, text) to service_role;'));
      // Confere o pagamento e trava o cartão por resgatar; não mexe em dinheiro.
      expect(ronda, contains('payment_intent_id is distinct from p_payment_intent_id'));
      expect(ronda, contains('reembolso_pedido_em = now()'));
      expect(ronda, isNot(contains('wallet_')));
      expect(ronda, isNot(contains('ledger')));
      // O resgate recusa e "Destravar" é recusado depois de a Stripe devolver.
      expect(corpoDe('_cartao_presente_recusa'),
          contains('p_c.stripe_devolvido_em is not null'));
      expect(corpoDe('admin_cartao_presente_cancelar_reembolso'),
          contains("'devolvido_na_stripe'"));
      // A ronda corre de hora a hora e sai na reversão.
      expect(codigo, contains("cron.schedule('cartao-presente-devolucoes-stripe'"));
      final reverter = File(
              'docs/propostas/nota-90-2026-12-05/b14/reverter_b14.sql')
          .readAsStringSync();
      expect(reverter,
          contains('drop function if exists public.cartao_presente_stripe_devolvido(uuid, text, integer, text);'));
      expect(reverter,
          contains('drop function if exists public.cartao_presente_cron_devolucoes();'));
      expect(reverter, contains("'cartao-presente-devolucoes-stripe'"));
    });

    test('quem comprou pode resgatar o próprio cartão: nasce true (decisão do dono)',
        () {
      expect(
          RegExp(r"\('cartao_presente_resgate_proprio',\s*'true'::jsonb")
              .hasMatch(codigo),
          isTrue);
      expect(corpoDe('_cartao_presente_recusa'),
          contains("_b14_cfg_bool('cartao_presente_resgate_proprio', true)"));
    });

    test('as tabelas novas não herdam escrita para quem tem sessão', () {
      // Em produção, tabela nova em public nasce com TUDO para authenticated
      // (privilégios por omissão). A RLS segura, mas não se deixa a porta aberta.
      for (final t in <String>[
        'pedido_presentes',
        'cartoes_presente',
        'cartao_presente_tentativas'
      ]) {
        expect(
            RegExp('revoke\\s+all\\s+on\\s+public\\.$t\\s+from\\s+public,\\s*anon,\\s*authenticated;')
                .hasMatch(codigo),
            isTrue,
            reason: t);
        expect(
            RegExp('grant\\s+(insert|update|delete|all)[^;]*on\\s+public\\.$t\\s+to[^;]*authenticated',
                    caseSensitive: false)
                .hasMatch(codigo),
            isFalse,
            reason: t);
      }
    });

    test('a reversão nunca abre a função de crédito a quem tem sessão', () {
      final reverter = File(
              'docs/propostas/nota-90-2026-12-05/b14/reverter_b14.sql')
          .readAsStringSync();
      final semComentarios = reverter
          .split('\n')
          .where((l) => !l.trimLeft().startsWith('--'))
          .join('\n');
      // Trava: não corre com dinheiro de clientes por resgatar.
      expect(semComentarios, contains("where estado = 'pago'"));
      expect(semComentarios, contains('REVERTER B14 RECUSADO'));
      // A função antiga volta com as permissões de produção: só o servidor.
      final grants = RegExp(
              r'grant\s+[^;]*on\s+function\s+public\.wallet_credit_generic\([^)]*\)\s+to\s+([^;]+);',
              caseSensitive: false)
          .allMatches(semComentarios)
          .map((m) => m.group(1)!.trim())
          .toList();
      expect(grants, <String>['service_role']);
      expect(
          semComentarios,
          contains(
              'revoke all on function public.wallet_credit_generic(uuid, integer, text, text, text) from public, anon, authenticated;'));
      // O livro da carteira é só de acrescentar: nunca apaga linhas.
      expect(
          RegExp(r'delete\s+from\s+public\.(wallet_transactions|client_wallets)',
                  caseSensitive: false)
              .hasMatch(semComentarios),
          isFalse);
      // A auxiliar que usa o tipo da linha sai antes da tabela.
      expect(semComentarios.indexOf('_cartao_presente_recusa'),
          lessThan(semComentarios.indexOf('drop table if exists public.cartoes_presente')));
      // E a PROPOSTA manda para este ficheiro, avisando do ficheiro antigo.
      final topo = sql.split('\n').take(120).join('\n');
      expect(topo, contains('reverter_b14.sql'));
      expect(topo, contains('NÃO recriar a função antiga'));
    });

    test('toda a função criada na PROPOSTA sai na reversão (menos a da carteira)',
        () {
      final reverter = File(
              'docs/propostas/nota-90-2026-12-05/b14/reverter_b14.sql')
          .readAsStringSync();
      final criadas = RegExp(r'create or replace function public\.(\w+)\(')
          .allMatches(codigo)
          .map((m) => m.group(1)!)
          .toSet();
      // 35 do bloco + 2 da correção de 06/12 (cartao_presente_stripe_devolvido e
      // cartao_presente_cron_devolucoes, a ronda das devoluções feitas na Stripe).
      expect(criadas.length, 37);
      for (final f in criadas) {
        expect(reverter, contains('drop function if exists public.$f('),
            reason: f);
      }
    });
  });

  group('Edge Functions do cartão-presente', () {
    late String pagamento;
    late String confirmar;

    setUpAll(() {
      pagamento =
          File('supabase/functions/cartao-presente-pagamento/index.ts')
              .readAsStringSync();
      confirmar =
          File('supabase/functions/cartao-presente-confirmar/index.ts')
              .readAsStringSync();
    });

    test('reaproveitam os ajudantes partilhados e não trazem chaves', () {
      for (final f in <String>[pagamento, confirmar]) {
        expect(f, contains("from '../_shared/stripe_contas.ts'"));
        expect(f, contains("from '../_shared/keys.ts'"));
        expect(RegExp(r'sk_(live|test)_|whsec_|eyJhbGci').hasMatch(f), isFalse);
      }
    });

    test('criar o pagamento: os limites são da base e a chave é por cartão',
        () {
      expect(pagamento, contains("rpc('cartao_presente_criar'"));
      expect(pagamento, contains(r'idempotencyKey: `giftcard-${cartaoId}`'));
      expect(pagamento, contains("kind: 'gift_card'"));
      expect(pagamento, isNot(contains('debt_settle')),
          reason: 'o stripe-webhook liquidaria dívida com este metadado');
      expect(pagamento, isNot(contains('cartao_presente_marcar_pago')),
          reason: 'criar o pagamento nunca marca como pago');
    });

    test('confirmar: só marca pago com o estado lido na Stripe', () {
      expect(confirmar, contains('paymentIntents.retrieve'));
      expect(confirmar, contains("pi.status === 'succeeded'"));
      expect(confirmar, contains('pi.amount_received'));
      expect(confirmar, contains("pi.currency === 'eur'"));
      expect(confirmar, contains('cartao_presente_id === c.id'));
      expect(confirmar, contains('comprador_id !== user.id'));
      expect(confirmar, contains('chamadaDoServidor'));
    });

    test(
        'confirmar, modo devolucoes: só LÊ a Stripe (devolução ou contestação) e trava pela base',
        () {
      expect(confirmar, contains("corpo?.modo === 'devolucoes'"));
      expect(confirmar, contains("expand: ['latest_charge']"));
      expect(confirmar, contains('charge.disputed'));
      expect(confirmar, contains('charge.amount_refunded'));
      expect(confirmar, contains("rpc('cartao_presente_stripe_devolvido'"));
      expect(confirmar, contains("cartao_presente_id !== c.id"));
      final semComentarios = confirmar
          .split('\n')
          .where((l) => !l.trimLeft().startsWith('//'))
          .join('\n');
      expect(semComentarios, isNot(contains('refunds.create')),
          reason: 'a ronda nunca devolve dinheiro: só lê');
      expect(semComentarios, isNot(contains('disputes.')),
          reason: 'nem responde a contestações');
    });

    test('nenhuma das duas credita carteiras nem chama o stripe-webhook', () {
      for (final f in <String>[pagamento, confirmar]) {
        final semComentarios = f
            .split('\n')
            .where((l) => !l.trimLeft().startsWith('//'))
            .join('\n');
        expect(semComentarios, isNot(contains('wallet')));
        expect(semComentarios, isNot(contains('stripe-webhook')));
        expect(semComentarios, isNot(contains('stripe_webhook_core')));
      }
    });
  });

  group('página pública do presente', () {
    test('lê só o que a função pública devolve e não indexa', () {
      final html = File('web/presente.html').readAsStringSync();
      expect(html, contains('/rest/v1/rpc/presente_ver'));
      expect(html, contains('noindex, nofollow'));
      expect(html, contains('no-referrer'));
      for (final campo in <String>[
        'd.morada',
        'd.address',
        'd.total',
        'd.preco',
        'd.telefone',
        'd.items'
      ]) {
        expect(html, isNot(contains(campo)), reason: campo);
      }
    });
  });
}
