// nota-90 · B4 (05/12/2026) — pedir a avaliação da loja de apps.
//
// A regra: quem deu 5 estrelas a um pedido ENTREGUE vê o pedido de avaliação da
// loja de apps (Play / App Store), no máximo uma vez a cada N dias (90 por
// defeito) por pessoa. Nunca na web, nunca em contas de demonstração/teste,
// nunca em pedidos de teste, e só com o interruptor ligado.
//
//   1. a decisão (função pura)
//   2. as peças pequenas (e-mail de demonstração, dias válidos, falta a loja)
//   3. o serviço com a loja e o servidor de brincar
//   4. interruptores no código e no painel admin
//   5. o ecrã de avaliação chama o serviço (5 estrelas pede, 4 não)
//   6. o SQL aplicado (duas partes) respeita as regras da casa
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:bora_app/l10n/bora_lang.dart';
import 'package:bora_app/models/order_model.dart';
import 'package:bora_app/models/rating_model.dart';
import 'package:bora_app/screens/admin/admin_platform_settings_screen.dart';
import 'package:bora_app/screens/rating_screen.dart';
import 'package:bora_app/services/interruptores_app.dart';
import 'package:bora_app/services/pedir_avaliacao_loja_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _uid = '11111111-2222-4333-8444-555555555555';
final _agora = DateTime.utc(2026, 12, 5, 12);

DecisaoAvaliacaoLoja _decide({
  bool interruptorLigado = true,
  bool naWeb = false,
  bool plataformaComLoja = true,
  bool temSessao = true,
  bool contaDeDemonstracao = false,
  bool pedidoDeTeste = false,
  OrderStatus estadoDoPedido = OrderStatus.delivered,
  int estrelas = 5,
  DateTime? ultimoPedido,
  int diasEntrePedidos = 90,
}) =>
    decidirPedirAvaliacaoLoja(
      interruptorLigado: interruptorLigado,
      naWeb: naWeb,
      plataformaComLoja: plataformaComLoja,
      temSessao: temSessao,
      contaDeDemonstracao: contaDeDemonstracao,
      pedidoDeTeste: pedidoDeTeste,
      estadoDoPedido: estadoDoPedido,
      estrelas: estrelas,
      agora: _agora,
      ultimoPedido: ultimoPedido,
      diasEntrePedidos: diasEntrePedidos,
    );

OrderModel _pedido({
  String id = 'p1',
  OrderStatus estado = OrderStatus.delivered,
  bool lojaParceira = true,
  String? restaurantId = 'r1',
  bool deTeste = false,
}) =>
    OrderModel(
      id: id,
      total: 15,
      serviceType: OrderServiceType.restaurant,
      status: estado,
      vendorName: 'Tasca da Sé',
      restaurantId: restaurantId,
      isPartnerStore: lojaParceira,
      isTestOrder: deTeste,
      assignedDriverId: 'e1',
    );

/// Loja de apps e servidor de brincar: contam o que lhes pedem.
class _Mundo {
  bool lojaDisponivel = true;
  bool lojaRebenta = false;

  /// Quanto tempo "passa" enquanto a loja de apps diz se existe.
  Duration demoraDaLoja = Duration.zero;

  /// Se não for nulo, o registo no servidor só acaba quando o teste quiser.
  Completer<void>? registoPendurado;
  bool interruptorNuncaResponde = false;
  int pedidosNaLoja = 0;
  EstadoServidorAvaliacaoLoja? servidor =
      const EstadoServidorAvaliacaoLoja(contaDemo: false, ultimoPedidoEm: null);
  bool servidorRebenta = false;
  final List<(String, String)> registados = [];

  /// A pior nota que o servidor tem deste pedido (tabela `ratings`).
  int? piorNotaNoServidor;
  bool notasRebentam = false;
  bool notasNuncaRespondem = false;
  final List<(String, String)> notasPedidas = [];
  bool interruptor = true;
  int dias = 90;
  bool naWeb = false;
  TargetPlatform plataforma = TargetPlatform.android;
  ({String id, String? email})? sessao = (id: _uid, email: 'ana@gmail.com');
  DateTime agora = _agora;

  PedirAvaliacaoLojaService servico() => PedirAvaliacaoLojaService(
        lojaDisponivel: () async {
          agora = agora.add(demoraDaLoja);
          return lojaDisponivel;
        },
        pedirNaLoja: () async {
          if (lojaRebenta) throw StateError('a loja rebentou');
          pedidosNaLoja++;
        },
        lerServidor: () async {
          if (servidorRebenta) throw StateError('sem rede');
          return servidor;
        },
        registarNoServidor: (pedido, plataforma) async {
          if (servidorRebenta) throw StateError('sem rede');
          registados.add((pedido, plataforma));
          if (registoPendurado != null) await registoPendurado!.future;
        },
        piorNotaNoServidor: (pedido, quem) {
          notasPedidas.add((pedido, quem));
          if (notasNuncaRespondem) return Completer<int?>().future;
          if (notasRebentam) return Future.error(StateError('sem rede'));
          return Future.value(piorNotaNoServidor);
        },
        esperaPelasNotas: const Duration(milliseconds: 50),
        esperaPeloInterruptor: const Duration(milliseconds: 50),
        sessao: () => sessao,
        agora: () => agora,
        naWeb: () => naWeb,
        plataforma: () => plataforma,
        interruptorLigado: () => interruptorNuncaResponde
            ? Completer<bool>().future
            : Future.value(interruptor),
        diasEntrePedidos: () async => dias,
      );
}

// ── servidor de mentira para o teste do ecrã ────────────────────────────────
final List<String> _chamadas = [];
final List<Map<String, dynamic>> _registosRpc = [];
final List<Map<String, dynamic>> _gravadoNoPainel = [];

/// O que a tabela `ratings` devolve a quem pergunta pelas suas notas.
List<Map<String, Object?>> _notasNoServidor = [];
final List<Map<String, String>> _leiturasDeNotas = [];

String _b64(Map<String, Object?> m) =>
    base64Url.encode(utf8.encode(jsonEncode(m))).replaceAll('=', '');

Map<String, Object?> _sessaoFalsa() {
  final exp =
      DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch ~/ 1000;
  return {
    'access_token': '${_b64({'alg': 'HS256', 'typ': 'JWT'})}.'
        '${_b64({'sub': _uid, 'exp': exp, 'role': 'authenticated'})}.assinatura',
    'token_type': 'bearer',
    'expires_in': 3600,
    'refresh_token': 'refresh-de-teste',
    'user': {
      'id': _uid,
      'aud': 'authenticated',
      'role': 'authenticated',
      'email': 'ana.cliente@gmail.com',
      'app_metadata': <String, Object?>{},
      'user_metadata': <String, Object?>{},
      'created_at': '2026-11-01T00:00:00Z',
    },
  };
}

http.Response _json(http.Request req, Object? corpo) => http.Response(
      jsonEncode(corpo),
      200,
      request: req,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

Future<http.Response> _servidor(http.Request req) async {
  final p = req.url.path;
  _chamadas.add(p);
  if (p.endsWith('/auth/v1/token')) return _json(req, _sessaoFalsa());
  if (p.endsWith('/rpc/submit_rating')) {
    return _json(req, {'rating_id': 'aval-1', 'updated': false});
  }
  if (p.endsWith('/rpc/pedir_avaliacao_loja_estado')) {
    return _json(req, {'conta_demo': false, 'ultimo_pedido_em': null});
  }
  if (p.endsWith('/rpc/pedir_avaliacao_loja_registar')) {
    _registosRpc.add((jsonDecode(req.body) as Map).cast<String, dynamic>());
    return _json(req, {'ok': true});
  }
  if (p.endsWith('/rest/v1/ratings')) {
    _leiturasDeNotas.add(req.url.queryParameters);
    return _json(req, _notasNoServidor);
  }
  if (p.endsWith('/rpc/admin_list_settings')) {
    // O que o painel recebe (o SQL está aplicado em produção).
    return _json(req, [
      {
        'key': 'feature_pedir_avaliacao_loja',
        'value': true,
        'description': 'Pedir avaliação na loja de aplicativos.',
        'category': 'cliente'
      },
      {
        'key': 'pedir_avaliacao_loja_dias',
        'value': 90,
        'description': 'Quantos dias esperar antes de pedir de novo.',
        'category': 'cliente'
      },
    ]);
  }
  if (p.endsWith('/rpc/admin_update_setting')) {
    _gravadoNoPainel.add((jsonDecode(req.body) as Map).cast<String, dynamic>());
    return _json(req, {'key': 'pedir_avaliacao_loja_dias', 'value': 60});
  }
  final precisaObjeto =
      (req.headers['Accept'] ?? req.headers['accept'] ?? '').contains('pgrst.object');
  return http.Response(precisaObjeto ? 'null' : '[]', 200,
      request: req,
      headers: {'content-type': 'application/json; charset=utf-8'});
}

Future<void> _espera(WidgetTester t, bool Function() pronto) async {
  for (var i = 0; i < 40 && !pronto(); i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
    await t.pump();
  }
}

Widget _appComAvaliacao(OrderModel pedido, RatingSubjectType avaliado) => MaterialApp(
      home: Builder(
        builder: (ctx) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () => Navigator.of(ctx).push(MaterialPageRoute<bool>(
                builder: (_) => RatingScreen(
                  order: pedido,
                  subjectType: avaliado,
                  subjectId: avaliado == RatingSubjectType.driver ? 'e1' : 'r1',
                ),
              )),
              child: const Text('abrir'),
            ),
          ),
        ),
      ),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'http://127.0.0.1:1',
      publishableKey: 'teste',
      debug: false,
      authOptions: const FlutterAuthClientOptions(detectSessionInUri: false),
      httpClient: MockClient(_servidor),
    );
    await Supabase.instance.client.auth
        .signInWithPassword(email: 'ana.cliente@gmail.com', password: 'x');
  });

  // ── 1. A decisão ───────────────────────────────────────────────────────────
  group('decidirPedirAvaliacaoLoja (função pura)', () {
    test('5 estrelas, entregue, nunca pedido, interruptor ligado → pede', () {
      expect(_decide(), DecisaoAvaliacaoLoja.pedir);
    });

    test('interruptor desligado → não pede', () {
      expect(_decide(interruptorLigado: false),
          DecisaoAvaliacaoLoja.interruptorDesligado);
    });

    test('na web nunca pede', () {
      expect(_decide(naWeb: true), DecisaoAvaliacaoLoja.naWeb);
    });

    test('plataforma sem loja de apps (computador) → não pede', () {
      expect(_decide(plataformaComLoja: false),
          DecisaoAvaliacaoLoja.plataformaSemLoja);
    });

    test('sem sessão → não pede', () {
      expect(_decide(temSessao: false), DecisaoAvaliacaoLoja.semSessao);
    });

    test('conta de demonstração → não pede', () {
      expect(_decide(contaDeDemonstracao: true),
          DecisaoAvaliacaoLoja.contaDeDemonstracao);
    });

    test('pedido de teste → não pede', () {
      expect(_decide(pedidoDeTeste: true), DecisaoAvaliacaoLoja.pedidoDeTeste);
    });

    test('só pede com o pedido ENTREGUE', () {
      for (final estado in OrderStatus.values) {
        final d = _decide(estadoDoPedido: estado);
        if (estado == OrderStatus.delivered) {
          expect(d, DecisaoAvaliacaoLoja.pedir, reason: estado.name);
        } else {
          expect(d, DecisaoAvaliacaoLoja.pedidoNaoEntregue, reason: estado.name);
        }
      }
    });

    test('só pede com 5 estrelas', () {
      for (var e = 0; e <= 4; e++) {
        expect(_decide(estrelas: e), DecisaoAvaliacaoLoja.menosDeCincoEstrelas,
            reason: '$e estrelas');
      }
      expect(_decide(estrelas: 5), DecisaoAvaliacaoLoja.pedir);
    });

    test('no máximo uma vez a cada 90 dias', () {
      DateTime ha(int dias) => _agora.subtract(Duration(days: dias));
      expect(_decide(ultimoPedido: ha(0)), DecisaoAvaliacaoLoja.dentroDoPrazo);
      expect(_decide(ultimoPedido: ha(89)), DecisaoAvaliacaoLoja.dentroDoPrazo);
      expect(
          _decide(
              ultimoPedido: _agora
                  .subtract(const Duration(days: 90))
                  .add(const Duration(minutes: 1))),
          DecisaoAvaliacaoLoja.dentroDoPrazo);
      expect(_decide(ultimoPedido: ha(90)), DecisaoAvaliacaoLoja.pedir);
      expect(_decide(ultimoPedido: ha(400)), DecisaoAvaliacaoLoja.pedir);
    });

    test('os dias são configuráveis', () {
      final ha40 = _agora.subtract(const Duration(days: 40));
      expect(_decide(ultimoPedido: ha40, diasEntrePedidos: 30),
          DecisaoAvaliacaoLoja.pedir);
      expect(_decide(ultimoPedido: ha40, diasEntrePedidos: 60),
          DecisaoAvaliacaoLoja.dentroDoPrazo);
    });

    test('data no futuro (relógio errado) não abre a porta', () {
      expect(_decide(ultimoPedido: _agora.add(const Duration(days: 3))),
          DecisaoAvaliacaoLoja.dentroDoPrazo);
    });

    test('o interruptor manda primeiro; a web manda antes da conta', () {
      expect(
          _decide(interruptorLigado: false, naWeb: true, estrelas: 1),
          DecisaoAvaliacaoLoja.interruptorDesligado);
      expect(_decide(naWeb: true, contaDeDemonstracao: true),
          DecisaoAvaliacaoLoja.naWeb);
    });
  });

  // ── 2. Peças pequenas ──────────────────────────────────────────────────────
  group('peças pequenas', () {
    test('e-mails de demonstração e de teste (os mesmos padrões do servidor)', () {
      for (final e in [
        'demo@bora.app',
        'Demo.Loja@bora.app',
        'teste.cliente@bora.app',
        'prova.farmacia@bora.app',
        'qualquer@boraapp.test',
        'alguem@test.com',
        'e2e_cliente@gmail.com',
        'test_x@gmail.com',
        'guest@bora.com',
      ]) {
        expect(emailDeDemonstracao(e), isTrue, reason: e);
      }
      for (final e in [
        'ana@gmail.com',
        // Há parceiros reais com @bora.app: não são demonstração.
        'mr.kebab@bora.app',
        'contestar@gmail.com',
        null,
        '',
      ]) {
        expect(emailDeDemonstracao(e), isFalse, reason: '$e');
      }
    });

    test('dias inválidos caem nos 90', () {
      expect(diasEntrePedidosValidos(90), 90);
      expect(diasEntrePedidosValidos(30), 30);
      expect(diasEntrePedidosValidos(1), 1);
      expect(diasEntrePedidosValidos(0), 90);
      expect(diasEntrePedidosValidos(-5), 90);
      expect(diasEntrePedidosValidos(100000), 90);
    });

    test('depois do estafeta ainda falta avaliar a loja parceira', () {
      expect(faltaAvaliarALoja(_pedido(), RatingSubjectType.driver), isTrue);
      expect(faltaAvaliarALoja(_pedido(), RatingSubjectType.partner), isFalse);
      expect(
          faltaAvaliarALoja(
              _pedido(lojaParceira: false), RatingSubjectType.driver),
          isFalse);
      expect(
          faltaAvaliarALoja(_pedido(restaurantId: ''), RatingSubjectType.driver),
          isFalse);
      expect(
          faltaAvaliarALoja(
              _pedido(restaurantId: null), RatingSubjectType.driver),
          isFalse);
    });

    test('estado do servidor lê-se do JSON e aguenta lixo', () {
      final e = EstadoServidorAvaliacaoLoja.deJson(
          {'conta_demo': true, 'ultimo_pedido_em': '2026-11-01T10:00:00Z'});
      expect(e!.contaDemo, isTrue);
      expect(e.ultimoPedidoEm, DateTime.utc(2026, 11, 1, 10));
      final vazio = EstadoServidorAvaliacaoLoja.deJson(
          {'conta_demo': false, 'ultimo_pedido_em': null});
      expect(vazio!.contaDemo, isFalse);
      expect(vazio.ultimoPedidoEm, isNull);
      expect(EstadoServidorAvaliacaoLoja.deJson('texto'), isNull);
      expect(EstadoServidorAvaliacaoLoja.deJson(null), isNull);
      expect(
          EstadoServidorAvaliacaoLoja.deJson({'ultimo_pedido_em': 'ontem'})!
              .ultimoPedidoEm,
          isNull);
    });
  });

  // ── 3. O serviço ───────────────────────────────────────────────────────────
  group('PedirAvaliacaoLojaService', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('5 estrelas à loja num pedido entregue: pede, guarda a data e regista',
        () async {
      final m = _Mundo();
      final s = m.servico();
      final d = await s.depoisDeAvaliar(
          pedido: _pedido(), avaliado: RatingSubjectType.partner, estrelas: 5);
      expect(d, DecisaoAvaliacaoLoja.pedir);
      expect(m.pedidosNaLoja, 1);
      expect(m.registados, [('p1', 'android')]);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(chaveUltimoPedidoAvaliacaoLoja(_uid)),
          _agora.toIso8601String());
    });

    test('segunda vez dentro dos 90 dias não pede; ao dia 90 volta a pedir',
        () async {
      final m = _Mundo();
      final s = m.servico();
      await s.depoisDeAvaliar(
          pedido: _pedido(), avaliado: RatingSubjectType.partner, estrelas: 5);
      m.agora = _agora.add(const Duration(days: 30));
      final d2 = await s.depoisDeAvaliar(
          pedido: _pedido(id: 'p2'),
          avaliado: RatingSubjectType.partner,
          estrelas: 5);
      expect(d2, DecisaoAvaliacaoLoja.dentroDoPrazo);
      expect(m.pedidosNaLoja, 1);

      m.agora = _agora.add(const Duration(days: 90));
      final d3 = await s.depoisDeAvaliar(
          pedido: _pedido(id: 'p3'),
          avaliado: RatingSubjectType.partner,
          estrelas: 5);
      expect(d3, DecisaoAvaliacaoLoja.pedir);
      expect(m.pedidosNaLoja, 2);
    });

    test('a data guardada é por pessoa: outra conta no mesmo aparelho pede',
        () async {
      final m = _Mundo();
      await m.servico().depoisDeAvaliar(
          pedido: _pedido(), avaliado: RatingSubjectType.partner, estrelas: 5);
      m.sessao = (id: 'outra-pessoa', email: 'rui@gmail.com');
      final d = await m.servico().depoisDeAvaliar(
          pedido: _pedido(id: 'p9'),
          avaliado: RatingSubjectType.partner,
          estrelas: 5);
      expect(d, DecisaoAvaliacaoLoja.pedir);
      expect(m.pedidosNaLoja, 2);
    });

    test('o servidor lembra-se (aparelho novo): não volta a pedir e copia a data',
        () async {
      final m = _Mundo()
        ..servidor = EstadoServidorAvaliacaoLoja(
            contaDemo: false,
            ultimoPedidoEm: _agora.subtract(const Duration(days: 10)));
      final d = await m.servico().depoisDeAvaliar(
          pedido: _pedido(), avaliado: RatingSubjectType.partner, estrelas: 5);
      expect(d, DecisaoAvaliacaoLoja.dentroDoPrazo);
      expect(m.pedidosNaLoja, 0);
      expect(m.registados, isEmpty);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(chaveUltimoPedidoAvaliacaoLoja(_uid)),
          _agora.subtract(const Duration(days: 10)).toIso8601String());
    });

    test('conta de demonstração dita pelo servidor → não pede', () async {
      final m = _Mundo()
        ..servidor =
            const EstadoServidorAvaliacaoLoja(contaDemo: true, ultimoPedidoEm: null);
      final d = await m.servico().depoisDeAvaliar(
          pedido: _pedido(), avaliado: RatingSubjectType.partner, estrelas: 5);
      expect(d, DecisaoAvaliacaoLoja.contaDeDemonstracao);
      expect(m.pedidosNaLoja, 0);
    });

    test('conta de demonstração pelo e-mail → não pede nem vai ao servidor',
        () async {
      final m = _Mundo()
        ..sessao = (id: _uid, email: 'demo@bora.app')
        ..servidorRebenta = true;
      final d = await m.servico().depoisDeAvaliar(
          pedido: _pedido(), avaliado: RatingSubjectType.partner, estrelas: 5);
      expect(d, DecisaoAvaliacaoLoja.contaDeDemonstracao);
      expect(m.pedidosNaLoja, 0);
    });

    test('funções do servidor a falhar (as notas leem-se): vale a data do aparelho',
        () async {
      final m = _Mundo()..servidorRebenta = true;
      final s = m.servico();
      final d = await s.depoisDeAvaliar(
          pedido: _pedido(), avaliado: RatingSubjectType.partner, estrelas: 5);
      expect(d, DecisaoAvaliacaoLoja.pedir);
      expect(m.pedidosNaLoja, 1);
      final d2 = await s.depoisDeAvaliar(
          pedido: _pedido(id: 'p2'),
          avaliado: RatingSubjectType.partner,
          estrelas: 5);
      expect(d2, DecisaoAvaliacaoLoja.dentroDoPrazo);
      expect(m.pedidosNaLoja, 1);
    });

    test('loja de apps indisponível: não pede e não gasta a vez', () async {
      final m = _Mundo()..lojaDisponivel = false;
      final s = m.servico();
      final d = await s.depoisDeAvaliar(
          pedido: _pedido(), avaliado: RatingSubjectType.partner, estrelas: 5);
      expect(d, DecisaoAvaliacaoLoja.lojaIndisponivel);
      expect(m.pedidosNaLoja, 0);
      expect(m.registados, isEmpty);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(chaveUltimoPedidoAvaliacaoLoja(_uid)), isNull);
    });

    test('a loja rebentar não rebenta a app (e a vez fica gasta)', () async {
      final m = _Mundo()..lojaRebenta = true;
      final d = await m.servico().depoisDeAvaliar(
          pedido: _pedido(), avaliado: RatingSubjectType.partner, estrelas: 5);
      expect(d, DecisaoAvaliacaoLoja.pedir);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(chaveUltimoPedidoAvaliacaoLoja(_uid)), isNotNull);
    });

    test('estafeta primeiro e loja a seguir: só pede no fim e só se as duas forem 5',
        () async {
      final m = _Mundo();
      final s = m.servico();
      final d1 = await s.depoisDeAvaliar(
          pedido: _pedido(), avaliado: RatingSubjectType.driver, estrelas: 5);
      expect(d1, DecisaoAvaliacaoLoja.faltaAvaliarALoja);
      expect(m.pedidosNaLoja, 0);
      final d2 = await s.depoisDeAvaliar(
          pedido: _pedido(), avaliado: RatingSubjectType.partner, estrelas: 5);
      expect(d2, DecisaoAvaliacaoLoja.pedir);
      expect(m.pedidosNaLoja, 1);
    });

    test('estafeta com 3 estrelas e loja com 5: não pede', () async {
      final m = _Mundo();
      final s = m.servico();
      await s.depoisDeAvaliar(
          pedido: _pedido(), avaliado: RatingSubjectType.driver, estrelas: 3);
      final d = await s.depoisDeAvaliar(
          pedido: _pedido(), avaliado: RatingSubjectType.partner, estrelas: 5);
      expect(d, DecisaoAvaliacaoLoja.menosDeCincoEstrelas);
      expect(m.pedidosNaLoja, 0);
    });

    // Revisão B4: a gorjeta (ou a foto) falhou → a pessoa acabou de ver um
    // aviso de erro; não é o momento de lhe pedir uma avaliação da app.
    test('gorjeta falhou ao avaliar o estafeta: a loja com 5 estrelas a seguir NÃO pede',
        () async {
      final m = _Mundo();
      final s = m.servico();
      final d1 = await s.depoisDeAvaliar(
          pedido: _pedido(),
          avaliado: RatingSubjectType.driver,
          estrelas: 5,
          comPercalco: true);
      expect(d1, DecisaoAvaliacaoLoja.faltaAvaliarALoja);
      final d2 = await s.depoisDeAvaliar(
          pedido: _pedido(), avaliado: RatingSubjectType.partner, estrelas: 5);
      expect(d2, DecisaoAvaliacaoLoja.avaliacaoComPercalco);
      expect(m.pedidosNaLoja, 0);
      expect(m.registados, isEmpty);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(chaveUltimoPedidoAvaliacaoLoja(_uid)), isNull,
          reason: 'não se gasta a vez de quem não viu a caixa');
    });

    test('foto falhou ao avaliar a loja: não pede; noutro pedido sem percalço pede',
        () async {
      final m = _Mundo();
      final s = m.servico();
      final d1 = await s.depoisDeAvaliar(
          pedido: _pedido(),
          avaliado: RatingSubjectType.partner,
          estrelas: 5,
          comPercalco: true);
      expect(d1, DecisaoAvaliacaoLoja.avaliacaoComPercalco);
      expect(m.pedidosNaLoja, 0);
      final d2 = await s.depoisDeAvaliar(
          pedido: _pedido(id: 'p2'),
          avaliado: RatingSubjectType.partner,
          estrelas: 5);
      expect(d2, DecisaoAvaliacaoLoja.pedir);
      expect(m.pedidosNaLoja, 1);
    });

    test('estafeta com 2 estrelas e gorjeta falhada, loja com 5: não pede',
        () async {
      final m = _Mundo();
      final s = m.servico();
      await s.depoisDeAvaliar(
          pedido: _pedido(),
          avaliado: RatingSubjectType.driver,
          estrelas: 2,
          comPercalco: true);
      final d = await s.depoisDeAvaliar(
          pedido: _pedido(), avaliado: RatingSubjectType.partner, estrelas: 5);
      expect(d, isNot(DecisaoAvaliacaoLoja.pedir));
      expect(m.pedidosNaLoja, 0);
    });

    // achado-21: a "pior nota do pedido" vivia só na memória da app.
    test('estafeta com 3 estrelas noutra sessão da app, loja com 5 agora: NÃO pede',
        () async {
      // Serviço acabado de nascer = app reaberta: a memória não sabe do estafeta.
      final m = _Mundo()..piorNotaNoServidor = 3;
      final d = await m.servico().depoisDeAvaliar(
          pedido: _pedido(), avaliado: RatingSubjectType.partner, estrelas: 5);
      expect(d, DecisaoAvaliacaoLoja.menosDeCincoEstrelas);
      expect(m.notasPedidas, [('p1', _uid)]);
      expect(m.pedidosNaLoja, 0);
      expect(m.registados, isEmpty);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(chaveUltimoPedidoAvaliacaoLoja(_uid)), isNull,
          reason: 'não se gasta a vez de quem não viu a caixa');
    });

    test('gorjeta falhou ao dar 2 estrelas ao estafeta, app fechada, loja com 5: NÃO pede',
        () async {
      // Primeira sessão: o ecrã chama o serviço mesmo com o aviso da gorjeta.
      final antes = _Mundo();
      final d1 = await antes.servico().depoisDeAvaliar(
          pedido: _pedido(),
          avaliado: RatingSubjectType.driver,
          estrelas: 2,
          comPercalco: true);
      expect(d1, DecisaoAvaliacaoLoja.faltaAvaliarALoja);
      // Segunda sessão: a nota baixa está no servidor, não na memória.
      final depois = _Mundo()..piorNotaNoServidor = 2;
      final d2 = await depois.servico().depoisDeAvaliar(
          pedido: _pedido(), avaliado: RatingSubjectType.partner, estrelas: 5);
      expect(d2, DecisaoAvaliacaoLoja.menosDeCincoEstrelas);
      expect(depois.pedidosNaLoja, 0);
    });

    test('o servidor confirma que as notas do pedido são todas 5: pede', () async {
      final m = _Mundo()..piorNotaNoServidor = 5;
      final d = await m.servico().depoisDeAvaliar(
          pedido: _pedido(), avaliado: RatingSubjectType.partner, estrelas: 5);
      expect(d, DecisaoAvaliacaoLoja.pedir);
      expect(m.notasPedidas, [('p1', _uid)]);
      expect(m.pedidosNaLoja, 1);
    });

    test('a nota baixa lida do servidor fica lembrada: nem se volta a perguntar',
        () async {
      final m = _Mundo()..piorNotaNoServidor = 4;
      final s = m.servico();
      await s.depoisDeAvaliar(
          pedido: _pedido(), avaliado: RatingSubjectType.partner, estrelas: 5);
      final d = await s.depoisDeAvaliar(
          pedido: _pedido(), avaliado: RatingSubjectType.partner, estrelas: 5);
      expect(d, DecisaoAvaliacaoLoja.menosDeCincoEstrelas);
      expect(m.notasPedidas, hasLength(1));
      expect(m.pedidosNaLoja, 0);
    });

    test('não se conseguem ler as notas do pedido: na dúvida NÃO pede nem gasta a vez',
        () async {
      final m = _Mundo()..notasRebentam = true;
      final s = m.servico();
      final d = await s.depoisDeAvaliar(
          pedido: _pedido(), avaliado: RatingSubjectType.partner, estrelas: 5);
      expect(d, DecisaoAvaliacaoLoja.notasPorConfirmar);
      expect(m.pedidosNaLoja, 0);
      expect(m.registados, isEmpty);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(chaveUltimoPedidoAvaliacaoLoja(_uid)), isNull);
      // Não ficou preso: quando a rede volta, o pedido seguinte já pede.
      m.notasRebentam = false;
      final d2 = await s.depoisDeAvaliar(
          pedido: _pedido(id: 'p2'),
          avaliado: RatingSubjectType.partner,
          estrelas: 5);
      expect(d2, DecisaoAvaliacaoLoja.pedir);
    });

    test('a leitura das notas demora mais do que o limite: NÃO pede', () async {
      final m = _Mundo()..notasNuncaRespondem = true;
      final d = await m.servico().depoisDeAvaliar(
          pedido: _pedido(), avaliado: RatingSubjectType.partner, estrelas: 5);
      expect(d, DecisaoAvaliacaoLoja.notasPorConfirmar);
      expect(m.pedidosNaLoja, 0);
    });

    test('o limite da leitura das notas na app a sério são 4 segundos', () {
      final fonte =
          File('lib/services/pedir_avaliacao_loja_service.dart').readAsStringSync();
      expect(fonte,
          contains('Duration esperaPelasNotas = const Duration(seconds: 4)'));
    });

    // achado-22: esperas em fila e a caixa a aparecer tarde de mais.
    test('a caixa não espera pelo registo no servidor (segue sozinho)', () async {
      final m = _Mundo()..registoPendurado = Completer<void>();
      final d = await m
          .servico()
          .depoisDeAvaliar(
              pedido: _pedido(),
              avaliado: RatingSubjectType.partner,
              estrelas: 5)
          .timeout(const Duration(seconds: 2));
      // O registo ainda está a meio e a caixa já foi pedida, com a vez gasta.
      expect(m.registoPendurado!.isCompleted, isFalse);
      expect(d, DecisaoAvaliacaoLoja.pedir);
      expect(m.pedidosNaLoja, 1);
      expect(m.registados, [('p1', 'android')]);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(chaveUltimoPedidoAvaliacaoLoja(_uid)),
          _agora.toIso8601String());
      m.registoPendurado!.complete();
    });

    test('o registo no servidor falhar mais tarde não rebenta nada', () async {
      final m = _Mundo()..registoPendurado = Completer<void>();
      final d = await m.servico().depoisDeAvaliar(
          pedido: _pedido(), avaliado: RatingSubjectType.partner, estrelas: 5);
      expect(d, DecisaoAvaliacaoLoja.pedir);
      // Um erro sem dono faria este teste falhar: tem de ficar apanhado.
      m.registoPendurado!.completeError(StateError('sem rede'));
      await Future<void>.delayed(Duration.zero);
      expect(m.pedidosNaLoja, 1);
    });

    test('interruptor que nunca responde: não pede e não fica preso', () async {
      final m = _Mundo()..interruptorNuncaResponde = true;
      final s = m.servico();
      final d = await s
          .depoisDeAvaliar(
              pedido: _pedido(),
              avaliado: RatingSubjectType.partner,
              estrelas: 5)
          .timeout(const Duration(seconds: 2));
      expect(d, DecisaoAvaliacaoLoja.demorouDemais);
      expect(m.pedidosNaLoja, 0);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(chaveUltimoPedidoAvaliacaoLoja(_uid)), isNull);
      // "_aPedir" voltou a falso: a avaliação seguinte decide normalmente.
      m.interruptorNuncaResponde = false;
      final d2 = await s.depoisDeAvaliar(
          pedido: _pedido(id: 'p2'),
          avaliado: RatingSubjectType.partner,
          estrelas: 5);
      expect(d2, DecisaoAvaliacaoLoja.pedir);
      expect(m.pedidosNaLoja, 1);
    });

    test('passaram mais de 8 s desde o fecho do ecrã: já não mostra nem gasta a vez',
        () async {
      final m = _Mundo()..demoraDaLoja = const Duration(seconds: 9);
      final s = m.servico();
      final d = await s.depoisDeAvaliar(
          pedido: _pedido(), avaliado: RatingSubjectType.partner, estrelas: 5);
      expect(d, DecisaoAvaliacaoLoja.demorouDemais);
      expect(m.pedidosNaLoja, 0);
      expect(m.registados, isEmpty);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(chaveUltimoPedidoAvaliacaoLoja(_uid)), isNull);
      // Não ficou preso nem gastou a vez: com a rede boa, o seguinte pede.
      m.demoraDaLoja = Duration.zero;
      final d2 = await s.depoisDeAvaliar(
          pedido: _pedido(id: 'p2'),
          avaliado: RatingSubjectType.partner,
          estrelas: 5);
      expect(d2, DecisaoAvaliacaoLoja.pedir);
    });

    test('8 s certos ainda mostra (o teto é "mais de 8 s")', () async {
      final m = _Mundo()..demoraDaLoja = const Duration(seconds: 8);
      final d = await m.servico().depoisDeAvaliar(
          pedido: _pedido(), avaliado: RatingSubjectType.partner, estrelas: 5);
      expect(d, DecisaoAvaliacaoLoja.pedir);
      expect(m.pedidosNaLoja, 1);
    });

    test('as notas do pedido pedem-se ao mesmo tempo que o estado do servidor',
        () async {
      // O estado do servidor só responde depois de as notas terem sido pedidas.
      final m = _Mundo();
      late final PedirAvaliacaoLojaService s;
      var notasJaPedidasQuandoOEstadoRespondeu = false;
      s = PedirAvaliacaoLojaService(
        lojaDisponivel: () async => true,
        pedirNaLoja: () async => m.pedidosNaLoja++,
        lerServidor: () async {
          await Future<void>.delayed(Duration.zero);
          notasJaPedidasQuandoOEstadoRespondeu = m.notasPedidas.isNotEmpty;
          return m.servidor;
        },
        registarNoServidor: (p, q) async {},
        piorNotaNoServidor: (p, q) async {
          m.notasPedidas.add((p, q));
          return 5;
        },
        sessao: () => m.sessao,
        agora: () => m.agora,
        naWeb: () => false,
        plataforma: () => TargetPlatform.android,
        interruptorLigado: () async => true,
        diasEntrePedidos: () async => 90,
      );
      final d = await s.depoisDeAvaliar(
          pedido: _pedido(), avaliado: RatingSubjectType.partner, estrelas: 5);
      expect(d, DecisaoAvaliacaoLoja.pedir);
      expect(notasJaPedidasQuandoOEstadoRespondeu, isTrue);
    });

    test('os limites na app a sério: 4 s para o interruptor, 8 s no total', () {
      final fonte =
          File('lib/services/pedir_avaliacao_loja_service.dart').readAsStringSync();
      expect(fonte,
          contains('Duration esperaPeloInterruptor = const Duration(seconds: 4)'));
      expect(fonte, contains('Duration tetoTotal = const Duration(seconds: 8)'));
    });

    test('o serviço não mudou a leitura partilhada das definições', () {
      // O tempo-limite é só deste serviço: os outros ecrãs leem como liam.
      final fonte =
          File('lib/services/definicoes_publicas.dart').readAsStringSync();
      expect(fonte, isNot(contains('.timeout(')));
    });

    test('loja não parceira: as 5 estrelas ao estafeta já pedem', () async {
      final m = _Mundo();
      final d = await m.servico().depoisDeAvaliar(
          pedido: _pedido(lojaParceira: false),
          avaliado: RatingSubjectType.driver,
          estrelas: 5);
      expect(d, DecisaoAvaliacaoLoja.pedir);
      expect(m.pedidosNaLoja, 1);
    });

    test('4 estrelas, pedido de teste, não entregue, interruptor, web, sem sessão',
        () async {
      Future<DecisaoAvaliacaoLoja> corre(_Mundo m,
              {OrderModel? pedido, int estrelas = 5}) =>
          m.servico().depoisDeAvaliar(
              pedido: pedido ?? _pedido(),
              avaliado: RatingSubjectType.partner,
              estrelas: estrelas);

      final m = _Mundo();
      expect(await corre(m, estrelas: 4),
          DecisaoAvaliacaoLoja.menosDeCincoEstrelas);
      expect(await corre(m, pedido: _pedido(deTeste: true)),
          DecisaoAvaliacaoLoja.pedidoDeTeste);
      expect(await corre(m, pedido: _pedido(estado: OrderStatus.onTheWay)),
          DecisaoAvaliacaoLoja.pedidoNaoEntregue);
      expect(await corre(_Mundo()..interruptor = false),
          DecisaoAvaliacaoLoja.interruptorDesligado);
      expect(await corre(_Mundo()..naWeb = true), DecisaoAvaliacaoLoja.naWeb);
      expect(await corre(_Mundo()..plataforma = TargetPlatform.windows),
          DecisaoAvaliacaoLoja.plataformaSemLoja);
      expect(await corre(_Mundo()..sessao = null), DecisaoAvaliacaoLoja.semSessao);
      expect(m.pedidosNaLoja, 0);
    });

    test('no iPhone regista a plataforma ios', () async {
      final m = _Mundo()..plataforma = TargetPlatform.iOS;
      await m.servico().depoisDeAvaliar(
          pedido: _pedido(), avaliado: RatingSubjectType.partner, estrelas: 5);
      expect(m.registados, [('p1', 'ios')]);
    });

    test('dias vindos do painel: 30 dias chega', () async {
      final m = _Mundo()..dias = 30;
      final s = m.servico();
      await s.depoisDeAvaliar(
          pedido: _pedido(), avaliado: RatingSubjectType.partner, estrelas: 5);
      m.agora = _agora.add(const Duration(days: 31));
      final d = await s.depoisDeAvaliar(
          pedido: _pedido(id: 'p2'),
          avaliado: RatingSubjectType.partner,
          estrelas: 5);
      expect(d, DecisaoAvaliacaoLoja.pedir);
      expect(m.pedidosNaLoja, 2);
    });
  });

  // ── 4. Interruptores ───────────────────────────────────────────────────────
  group('interruptores', () {
    test('chaves e valores de recurso (ligado, 90 dias)', () async {
      expect(InterruptoresApp.pedirAvaliacaoLoja, 'feature_pedir_avaliacao_loja');
      expect(InterruptoresApp.pedirAvaliacaoLojaDias, 'pedir_avaliacao_loja_dias');
      // Cache fresca e vazia = servidor sem as chaves: vale o recurso.
      InterruptoresApp.instance.definirParaTeste({});
      expect(
          await InterruptoresApp.instance
              .ligado(InterruptoresApp.pedirAvaliacaoLoja),
          isTrue);
      expect(
          await InterruptoresApp.instance
              .inteiro(InterruptoresApp.pedirAvaliacaoLojaDias),
          90);
      InterruptoresApp.instance.definirParaTeste({
        InterruptoresApp.pedirAvaliacaoLoja: false,
        InterruptoresApp.pedirAvaliacaoLojaDias: 45,
      });
      expect(
          await InterruptoresApp.instance
              .ligado(InterruptoresApp.pedirAvaliacaoLoja),
          isFalse);
      expect(
          await InterruptoresApp.instance
              .inteiro(InterruptoresApp.pedirAvaliacaoLojaDias),
          45);
    });

    test('o painel admin deixa editar as duas chaves, sem caminho de dinheiro', () {
      expect(kInterruptoresApp, contains(InterruptoresApp.pedirAvaliacaoLoja));
      expect(kInterruptoresApp, contains(InterruptoresApp.pedirAvaliacaoLojaDias));
    });

    test('o painel recusa dias sem sentido e interruptor que não seja sim/não', () {
      const dias = InterruptoresApp.pedirAvaliacaoLojaDias;
      const liga = InterruptoresApp.pedirAvaliacaoLoja;
      expect(erroPedirAvaliacaoLoja(dias, 90), isNull);
      expect(erroPedirAvaliacaoLoja(dias, 1), isNull);
      expect(erroPedirAvaliacaoLoja(dias, 365), isNull);
      expect(erroPedirAvaliacaoLoja(dias, 0), isNotNull);
      expect(erroPedirAvaliacaoLoja(dias, -3), isNotNull);
      expect(erroPedirAvaliacaoLoja(dias, 366), isNotNull);
      expect(erroPedirAvaliacaoLoja(dias, 30.5), isNotNull);
      expect(erroPedirAvaliacaoLoja(dias, 'noventa'), isNotNull);
      expect(erroPedirAvaliacaoLoja(liga, true), isNull);
      expect(erroPedirAvaliacaoLoja(liga, false), isNull);
      expect(erroPedirAvaliacaoLoja(liga, 1), isNotNull);
      expect(erroPedirAvaliacaoLoja('outra_chave', 'x'), isNull);
    });

    Future<void> abrirClienteNoPainel(WidgetTester t) async {
      await t.runAsync(() async {
        await t.pumpWidget(const MaterialApp(home: AdminPlatformSettingsScreen()));
        for (var i = 0; i < 20; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await t.pump();
          if (find.text('CLIENTE').evaluate().isNotEmpty) break;
        }
      });
      expect(find.text('CLIENTE'), findsOneWidget);
      await t.tap(find.text('CLIENTE'));
      await t.pumpAndSettle();
    }

    testWidgets(
        'painel admin > Configurações > CLIENTE: as duas chaves aparecem e o interruptor é um botão',
        (t) async {
      await abrirClienteNoPainel(t);
      expect(find.text('feature_pedir_avaliacao_loja'), findsOneWidget);
      expect(find.text('pedir_avaliacao_loja_dias'), findsOneWidget);
      expect(find.text('Pedir avaliação na loja de aplicativos.'), findsOneWidget);
      await t.tap(find.text('feature_pedir_avaliacao_loja'));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('interruptor_definicao')), findsOneWidget);
      expect(find.text('Ligado'), findsOneWidget);
      // Não é chave de dinheiro: não pede motivo.
      expect(find.textContaining('Motivo'), findsNothing);
    });

    testWidgets('painel admin: 0 dias é recusado, 60 dias é gravado', (t) async {
      _gravadoNoPainel.clear();
      await abrirClienteNoPainel(t);

      await t.tap(find.text('pedir_avaliacao_loja_dias'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), '0');
      await t.tap(find.text('Atualizar'));
      await t.pumpAndSettle();
      expect(find.textContaining('Use dias INTEIROS entre 1 e 365'), findsOneWidget);
      expect(_gravadoNoPainel, isEmpty);

      await t.tap(find.text('pedir_avaliacao_loja_dias'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), '60');
      await t.tap(find.text('Atualizar'));
      await _espera(t, () => _gravadoNoPainel.isNotEmpty);
      expect(_gravadoNoPainel.single,
          {'p_key': 'pedir_avaliacao_loja_dias', 'p_value': 60});
    });
  });

  // ── 5. O ecrã de avaliação chama o serviço ────────────────────────────────
  group('ecrã de avaliação do pedido', () {
    late _Mundo mundo;
    late PedirAvaliacaoLojaService original;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      BoraLang.notifier.value = AppLang.pt;
      _chamadas.clear();
      _registosRpc.clear();
      _notasNoServidor = [];
      _leiturasDeNotas.clear();
      InterruptoresApp.instance.definirParaTeste({
        InterruptoresApp.avaliacaoComFoto: false,
        InterruptoresApp.pedirAvaliacaoLoja: true,
        InterruptoresApp.pedirAvaliacaoLojaDias: 90,
      });
      mundo = _Mundo();
      original = PedirAvaliacaoLojaService.instance;
      // A loja de apps é de brincar; o servidor é o MockClient (as RPC reais).
      PedirAvaliacaoLojaService.instance = PedirAvaliacaoLojaService(
        lojaDisponivel: () async => mundo.lojaDisponivel,
        pedirNaLoja: () async => mundo.pedidosNaLoja++,
      );
    });

    tearDown(() => PedirAvaliacaoLojaService.instance = original);

    Future<void> avaliar(WidgetTester t, int estrelas) async {
      expect(Supabase.instance.client.auth.currentUser?.id, _uid);
      await t.pumpWidget(_appComAvaliacao(_pedido(), RatingSubjectType.partner));
      await t.tap(find.text('abrir'));
      await t.pumpAndSettle();
      expect(find.text('Como correu?'), findsOneWidget);
      await t.tap(find.byIcon(Icons.star_border).at(estrelas - 1));
      await t.pump();
      await t.ensureVisible(find.text('Enviar avaliação'));
      await t.tap(find.text('Enviar avaliação'));
      await _espera(
          t, () => _chamadas.any((c) => c.endsWith('/rpc/submit_rating')));
      await _espera(t, () => find.text('Como correu?').evaluate().isEmpty);
    }

    testWidgets('5 estrelas: grava a avaliação, fecha o ecrã e pede a da loja de apps',
        (t) async {
      await avaliar(t, 5);
      await _espera(t, () => mundo.pedidosNaLoja > 0);
      expect(mundo.pedidosNaLoja, 1);
      expect(_chamadas.where((c) => c.endsWith('/rpc/pedir_avaliacao_loja_estado')),
          hasLength(1));
      await _espera(t, () => _registosRpc.isNotEmpty);
      expect(_registosRpc.single,
          {'p_order_id': 'p1', 'p_plataforma': 'android'});
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(chaveUltimoPedidoAvaliacaoLoja(_uid)), isNotNull);
    });

    testWidgets(
        '5 estrelas à loja, mas o servidor tem 3 ao estafeta (outra sessão): NÃO pede',
        (t) async {
      _notasNoServidor = [
        {'stars': 3},
        {'stars': 5},
      ];
      await avaliar(t, 5);
      await _espera(t, () => _leiturasDeNotas.isNotEmpty);
      await _espera(t, () => false);
      // A leitura a sério: as notas DESTA pessoa NESTE pedido, coluna stars.
      expect(_leiturasDeNotas.single, {
        'select': 'stars',
        'rater_user_id': 'eq.$_uid',
        'order_id': 'eq.p1',
      });
      expect(mundo.pedidosNaLoja, 0);
      expect(_registosRpc, isEmpty);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(chaveUltimoPedidoAvaliacaoLoja(_uid)), isNull);
    });

    testWidgets('4 estrelas: grava a avaliação e NÃO pede a da loja de apps',
        (t) async {
      await avaliar(t, 4);
      await _espera(t, () => false);
      expect(mundo.pedidosNaLoja, 0);
      expect(_chamadas.where((c) => c.contains('pedir_avaliacao_loja')), isEmpty);
    });

    testWidgets('interruptor desligado no painel: 5 estrelas não pedem', (t) async {
      InterruptoresApp.instance.definirParaTeste({
        InterruptoresApp.avaliacaoComFoto: false,
        InterruptoresApp.pedirAvaliacaoLoja: false,
      });
      await avaliar(t, 5);
      await _espera(t, () => false);
      expect(mundo.pedidosNaLoja, 0);
      expect(_chamadas.where((c) => c.contains('pedir_avaliacao_loja')), isEmpty);
    });
  });

  // ── 6. O SQL aplicado ──────────────────────────────────────────────────────
  // Aplicado em produção a 05/12/2026 em duas partes (tabela + funções).
  group('SQL aplicado (regras da casa)', () {
    const ficheiros = [
      'supabase/migrations/20261205115929_nota90_b4_pedir_avaliacao_loja_tabela.sql',
      'supabase/migrations/20261205120220_nota90_b4_pedir_avaliacao_loja_funcoes.sql',
    ];
    late List<String> partes;
    late String semComentarios;

    /// As linhas de comentário do topo, até à primeira linha de SQL.
    String cabecalho(String sql) => sql
        .split('\n')
        .takeWhile((l) => l.trim().isEmpty || l.trimLeft().startsWith('--'))
        .join('\n')
        .toLowerCase();

    setUpAll(() {
      partes = [
        for (final caminho in ficheiros)
          () {
            final f = File(caminho);
            expect(f.existsSync(), isTrue, reason: 'falta $caminho');
            return f.readAsStringSync();
          }(),
      ];
      semComentarios = partes
          .join('\n')
          .split('\n')
          .where((l) => !l.trimLeft().startsWith('--'))
          .join('\n')
          .toLowerCase();
    });

    test('a proposta já não está no repo (foi aplicada e trocada pelas duas partes)',
        () {
      expect(
          File('supabase/migrations/PROPOSTA_20261205_nota90_b4_pedir_avaliacao_loja.sql')
              .existsSync(),
          isFalse);
    });

    test('cabeçalho diz o que faz, porquê e como se reverte', () {
      final tabela = cabecalho(partes[0]);
      expect(tabela, contains('o que faz'));
      expect(tabela, contains('porqu'));
      expect(tabela, contains('como se reverte'));
      // A parte 2 diz o que faz e remete a reversão para a parte 1.
      final funcoes = cabecalho(partes[1]);
      expect(funcoes, contains('o que faz'));
      expect(funcoes, contains('como se reverte'));
      for (final topo in [tabela, funcoes]) {
        expect(topo, contains('aplicada em produção'));
      }
    });

    test('os dois interruptores nascem na categoria cliente, sem pisar o admin', () {
      expect(semComentarios, contains("'feature_pedir_avaliacao_loja'"));
      expect(semComentarios, contains("'pedir_avaliacao_loja_dias'"));
      expect(semComentarios, contains("'true'::jsonb"));
      expect(semComentarios, contains("'90'::jsonb"));
      expect(semComentarios, contains("'cliente'"));
      expect(semComentarios, contains('on conflict (key) do nothing'));
    });

    test('tabela com RLS e funções fechadas a anónimos', () {
      expect(semComentarios,
          contains('alter table public.pedidos_avaliacao_loja enable row level security'));
      expect(semComentarios, contains('create policy'));
      for (final fn in [
        'pedir_avaliacao_loja_estado()',
        'pedir_avaliacao_loja_registar(text, text)',
      ]) {
        expect(semComentarios,
            contains('revoke all on function public.$fn from public, anon'),
            reason: fn);
        expect(semComentarios,
            contains('grant execute on function public.$fn to authenticated'),
            reason: fn);
      }
    });

    test('guardas com auth.uid(), search_path fixo, nada de proibido', () {
      expect(semComentarios, contains('auth.uid()'));
      expect("set search_path to 'public'".allMatches(semComentarios).length, 2);
      expect(semComentarios, isNot(contains('current_user')));
      expect(semComentarios, isNot(contains('when others then null')));
      for (final tabela in [
        'orders',
        'drivers',
        'wallets',
        'ledger_entries',
        'bora_tokens'
      ]) {
        expect(RegExp('(update|insert into|delete from)\\s+(public\\.)?$tabela\\b')
            .hasMatch(semComentarios), isFalse,
            reason: 'não se escreve em $tabela');
      }
    });
  });

  test('a plataforma dos testes é o Android (o serviço real não corre na web)', () {
    expect(kIsWeb, isFalse);
  });
}
