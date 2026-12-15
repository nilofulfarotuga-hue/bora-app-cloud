// Missão partilha-no-inicio-2026-12-15 — a faixa "Partilha o teu link e
// ganha 5 €" no Início da cara nova, no sítio da "Chega a horas", com o botão
// que abre logo a partilha do telemóvel. Servidor falso: nada toca produção.
import 'dart:io';

import 'package:bora_app/config/bora_tema.dart';
import 'package:bora_app/models/convite.dart';
import 'package:bora_app/screens/admin/admin_convite_link_tab.dart';
import 'package:bora_app/screens/admin/admin_platform_settings_screen.dart'
    show kInterruptoresApp;
import 'package:bora_app/screens/referral_screen.dart' show mensagemDoConvite;
import 'package:bora_app/services/convite_service.dart';
import 'package:bora_app/services/interruptores_app.dart';
import 'package:bora_app/widgets/home/faixa_partilha_convite.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _regras = ConviteRegras(
  ativo: true,
  premioConvidaCents: 500,
  premioAmigoCents: 500,
  minimoCents: 1000,
  validadeDias: 30,
);

ConviteEstado _estado(String codigo, {ConviteRegras regras = _regras}) =>
    ConviteEstado(
      codigo: codigo,
      amigosEntraram: 0,
      primeirosPedidos: 0,
      aEspera: 0,
      naoContaram: 0,
      tokensGanhos: 0,
      regras: regras,
    );

/// O servidor falso: conta as chamadas e cria o código na 1.ª vez que se
/// pede o estado (como `convite_meu_estado`, que chama
/// `client_get_or_create_referral_code`).
class _Api implements ConviteApi {
  _Api({this.regrasDoServidor = _regras, this.estadoFalha = false});

  final ConviteRegras regrasDoServidor;
  final bool estadoFalha;
  int chamadasRegras = 0;
  int chamadasEstado = 0;
  String? codigoCriado;

  @override
  Future<ConviteRegras> regras() async {
    chamadasRegras++;
    return regrasDoServidor;
  }

  @override
  Future<ConviteEstado> meuEstado({String? aparelho}) async {
    chamadasEstado++;
    if (estadoFalha) throw StateError('servidor em baixo');
    codigoCriado ??= 'BORA-ANA-1A2B';
    return _estado(codigoCriado!, regras: regrasDoServidor);
  }

  @override
  Future<ResultadoConvite> aplicar(String codigo,
          {String? aparelho,
          OrigemConvite origem = OrigemConvite.codigo}) async =>
      ResultadoConvite.erro;
}

Widget _app(Widget filho, {BoraTema? tema}) => MaterialApp(
      theme: temaDados(tema ?? BoraTema.caraNovaClaro),
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: filho,
        ),
      ),
    );

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() => InterruptoresApp.instance.esquecer());

  Future<_Api> abrir(
    WidgetTester tester, {
    bool temConta = true,
    bool ligado = true,
    ConviteRegras regras = _regras,
    bool estadoFalha = false,
    PartilharConvite? partilhar,
    VoidCallback? abrirConvite,
    BoraTema? tema,
  }) async {
    final api = _Api(regrasDoServidor: regras, estadoFalha: estadoFalha);
    await tester.pumpWidget(_app(
      FaixaPartilhaConvite(
        temConta: temConta,
        entrada: ConviteEntrada(api: api, ligado: () async => ligado),
        partilhar: partilhar ?? (m, a, o) async {},
        abrirConvite: abrirConvite,
      ),
      tema: tema,
    ));
    await tester.pumpAndSettle();
    return api;
  }

  final faixa = find.byKey(const Key('faixa_partilha_convite'));
  final botao = find.text('Partilhar o meu link');

  group('quando aparece', () {
    testWidgets('com conta, convite ligado e regras ativas', (tester) async {
      await abrir(tester);
      expect(faixa, findsOneWidget);
      expect(find.text('Indica e ganha'), findsOneWidget);
      expect(find.text('Partilha o teu link e ganha 5\u00A0€.'), findsOneWidget);
      expect(
          find.text(
              'Quando o teu amigo receber o 1.º pedido (de 10\u00A0€ ou mais), tu ganhas 5\u00A0€ em Bora Tokens e ele também.'),
          findsOneWidget);
      expect(botao, findsOneWidget);
      expect(find.byIcon(Icons.share_rounded), findsOneWidget);
    });

    testWidgets('sem conta: não aparece e não chama o servidor',
        (tester) async {
      final api = await abrir(tester, temConta: false);
      expect(faixa, findsNothing);
      expect(api.chamadasRegras, 0);
      expect(api.chamadasEstado, 0);
    });

    testWidgets('convite por link desligado: não aparece', (tester) async {
      final api = await abrir(tester, ligado: false);
      expect(faixa, findsNothing);
      expect(api.chamadasRegras, 0);
    });

    testWidgets('servidor diz que não está ativo: não aparece',
        (tester) async {
      await abrir(tester,
          regras: const ConviteRegras(ativo: false, premioConvidaCents: 500));
      expect(faixa, findsNothing);
    });

    testWidgets('sem os números do servidor: a variante sem valores',
        (tester) async {
      await abrir(tester, regras: const ConviteRegras(ativo: true));
      expect(find.text('Partilha o teu link e ganha Bora Tokens.'),
          findsOneWidget);
      expect(
          find.text(
              'Quando o teu amigo receber o 1.º pedido, os dois recebem Bora Tokens.'),
          findsOneWidget);
      expect(find.textContaining('€'), findsNothing);
    });

    testWidgets('prémios diferentes: escreve os dois valores',
        (tester) async {
      await abrir(tester,
          regras: const ConviteRegras(
              ativo: true,
              premioConvidaCents: 500,
              premioAmigoCents: 300,
              minimoCents: 1000));
      expect(
          find.text(
              'Quando o teu amigo receber o 1.º pedido (de 10\u00A0€ ou mais), tu ganhas 5\u00A0€ em Bora Tokens e ele ganha 3\u00A0€.'),
          findsOneWidget);
    });

    testWidgets('em escuro também monta', (tester) async {
      await abrir(tester, tema: BoraTema.caraNovaEscuro);
      expect(faixa, findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  test('euros redondos: 500 → "5 €", 1000 → "10 €", 250 → "2,50 €"', () {
    expect(eurosDaFaixaConvite(500), '5\u00A0€');
    expect(eurosDaFaixaConvite(1000), '10\u00A0€');
    expect(eurosDaFaixaConvite(250), '2,50\u00A0€');
  });

  group('o botão', () {
    testWidgets(
        'abre a partilha com a mensagem do convite e o link pessoal (e cria o código)',
        (tester) async {
      final partilhas = <(String, String)>[];
      final api = await abrir(tester,
          partilhar: (m, a, o) async => partilhas.add((m, a)));
      expect(api.codigoCriado, isNull, reason: 'ainda sem código');
      await tester.tap(botao);
      await tester.pumpAndSettle();
      expect(api.chamadasEstado, 1);
      expect(api.codigoCriado, 'BORA-ANA-1A2B');
      expect(partilhas, hasLength(1));
      final (mensagem, assunto) = partilhas.single;
      expect(mensagem,
          mensagemDoConvite(_regras, LinkConvite.de('BORA-ANA-1A2B')));
      expect(mensagem, contains('https://boraguarda.com/c/BORA-ANA-1A2B'));
      expect(assunto, 'Convite Bora App');
    });

    testWidgets('mostra a espera enquanto prepara o link', (tester) async {
      await abrir(tester,
          partilhar: (m, a, o) =>
              Future<void>.delayed(const Duration(seconds: 1)));
      await tester.tap(botao);
      await tester.pump();
      expect(find.byKey(const Key('faixa_partilha_convite_espera')),
          findsOneWidget);
      await tester.pumpAndSettle(const Duration(seconds: 2));
      expect(find.byKey(const Key('faixa_partilha_convite_espera')),
          findsNothing);
    });

    testWidgets('partilha falha: copia a mensagem e avisa', (tester) async {
      String? copiado;
      tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copiado = (call.arguments as Map)['text'] as String?;
        }
        return null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null));
      await abrir(tester,
          partilhar: (m, a, o) async => throw UnsupportedError('web'));
      await tester.tap(botao);
      await tester.pumpAndSettle();
      expect(copiado, contains('https://boraguarda.com/c/BORA-ANA-1A2B'));
      expect(find.text('Mensagem copiada — cola no WhatsApp/SMS!'),
          findsOneWidget);
    });

    testWidgets('servidor não responde: mensagem curta, sem erro técnico',
        (tester) async {
      var partilhou = false;
      await abrir(tester,
          estadoFalha: true, partilhar: (m, a, o) async => partilhou = true);
      await tester.tap(botao);
      await tester.pumpAndSettle();
      expect(partilhou, isFalse);
      expect(find.text('Não foi possível preparar o teu link. Tenta outra vez.'),
          findsOneWidget);
      expect(find.textContaining('StateError'), findsNothing);
      expect(botao, findsOneWidget, reason: 'pode tentar outra vez');
    });

    testWidgets('tocar no resto do cartão abre o ecrã do convite',
        (tester) async {
      var abriu = 0;
      await abrir(tester, abrirConvite: () => abriu++);
      await tester.tap(find.text('Partilha o teu link e ganha 5\u00A0€.'));
      await tester.pumpAndSettle();
      expect(abriu, 1);
    });
  });

  group('interruptor feature_convite_no_topo', () {
    test('existe na app com recurso LIGADO', () {
      expect(InterruptoresApp.conviteNoTopo, 'feature_convite_no_topo');
      InterruptoresApp.instance.esquecer();
      expect(
          InterruptoresApp.instance
              .ligadoAgora(InterruptoresApp.conviteNoTopo),
          isTrue);
    });

    test('a migração está no repo igual à do servidor', () {
      final sql = File(
              'supabase/migrations/20261215134331_feature_convite_no_topo_2026_12_15.sql')
          .readAsStringSync();
      expect(sql, contains("'feature_convite_no_topo', 'true'::jsonb"));
      expect(sql, contains('on conflict (key) do nothing'));
    });

    test('o painel trata-o como interruptor de ecrã (não dinheiro)', () {
      expect(kInterruptoresApp, contains('feature_convite_no_topo'));
      expect(kChaveConviteNoTopo, 'feature_convite_no_topo');
    });

    testWidgets('o painel (aba Link) liga e desliga, em PT-BR',
        (tester) async {
      tester.view.physicalSize = const Size(1400, 6000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final gravados = <bool>[];
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: AdminConviteLinkTab(
            carregarFunil: () async => <String, dynamic>{},
            carregarDefinicoes: () async => <String, dynamic>{
              kChaveConviteLink: true,
              kChaveConviteNoTopo: true,
            },
            gravarInterruptorTopo: (v) async => gravados.add(v),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      final sw = find.byKey(const ValueKey('convite-admin-interruptor-topo'));
      expect(sw, findsOneWidget);
      expect(
          find.text(
              "Mostrar 'Partilha o teu link e ganha' no topo da página inicial (no lugar da faixa 'Chega a horas')"),
          findsOneWidget);
      expect(tester.widget<SwitchListTile>(sw).value, isTrue);
      await tester.tap(sw);
      await tester.pumpAndSettle();
      expect(gravados, [false]);
      expect(find.textContaining('volta a faixa "Chega a horas"'),
          findsOneWidget);
    });
  });
}
