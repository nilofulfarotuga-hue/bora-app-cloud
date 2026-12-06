// nota-90 · Adendo 2 (05/12/2026) — ecrã "Convidar amigos" com o convite por
// link ligado: link pessoal, botões de partilha e estado, com servidor falso.
import 'package:bora_app/models/convite.dart';
import 'package:bora_app/screens/referral_screen.dart';
import 'package:bora_app/services/convite_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _regras = ConviteRegras(
  ativo: true,
  premioConvidaTokens: 1000,
  premioAmigoTokens: 1000,
  premioConvidaCents: 500,
  premioAmigoCents: 500,
  minimoCents: 1000,
  validadeDias: 30,
);

class _Api implements ConviteApi {
  _Api(this.estado);

  final ConviteEstado estado;
  String? aparelhoRecebido;

  @override
  Future<ConviteEstado> meuEstado({String? aparelho}) async {
    aparelhoRecebido = aparelho;
    return estado;
  }

  @override
  Future<ConviteRegras> regras() async => estado.regras;

  @override
  Future<ResultadoConvite> aplicar(String codigo,
          {String? aparelho,
          OrigemConvite origem = OrigemConvite.codigo}) async =>
      ResultadoConvite.aplicado;
}

ConviteEstado _estado({int naoContaram = 0, int aEspera = 0}) => ConviteEstado(
      codigo: 'BORA-ANA-1A2B',
      amigosEntraram: 4,
      primeirosPedidos: 2,
      aEspera: aEspera,
      naoContaram: naoContaram,
      tokensGanhos: 2000,
      regras: _regras,
    );

void main() {
  const link = 'https://boraguarda.com/c/BORA-ANA-1A2B';
  late List<Uri> abertos;
  late List<String> partilhados;
  late List<String> copiados;
  late bool abre;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    abertos = [];
    partilhados = [];
    copiados = [];
    abre = true;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copiados.add((call.arguments as Map)['text'] as String);
      }
      return null;
    });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
  });

  Future<_Api> abrir(WidgetTester tester, ConviteEstado estado) async {
    final api = _Api(estado);
    tester.view.physicalSize = const Size(1080, 2600);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: ReferralScreen(
        entrada: ConviteEntrada(api: api, ligado: () async => true),
        abrirEndereco: (u) async {
          abertos.add(u);
          return abre;
        },
        partilhar: (mensagem, assunto) async => partilhados.add(mensagem),
      ),
    ));
    await tester.pumpAndSettle();
    return api;
  }

  testWidgets('mostra o link pessoal, as regras do servidor e o estado',
      (tester) async {
    final api = await abrir(tester, _estado());

    expect(find.text(link), findsOneWidget);
    expect(find.text('Código: BORA-ANA-1A2B'), findsOneWidget);
    expect(api.aparelhoRecebido, isNotNull);

    // Regras lidas do servidor: mínimo de 10,00 € (não os "€20" de antes).
    expect(
        find.text(
            'Quando o teu amigo receber o 1.º pedido (de 10,00 € ou mais), tu ganhas 1000 Bora Tokens (≈5,00 €) e ele ganha 1000 (≈5,00 €).'),
        findsOneWidget);
    expect(find.text('Os convites valem 30 dias. Pedido mínimo de 10,00 €.'),
        findsOneWidget);
    expect(find.textContaining('€20'), findsNothing);

    // Estado: amigos que entraram, primeiros pedidos, quanto ganhou.
    Finder linha(String rotulo, String valor) => find.ancestor(
        of: find.text(valor),
        matching: find.ancestor(of: find.text(rotulo), matching: find.byType(Row)));
    expect(linha('Amigos que entraram', '4'), findsWidgets);
    expect(linha('Primeiros pedidos feitos', '2'), findsWidgets);
    expect(find.text('2000 Bora Tokens (≈10,00 €)'), findsOneWidget);
    expect(find.text('Não contaram'), findsNothing);
    expect(find.text('À espera de confirmação'), findsNothing);
  });

  testWidgets('os que não contaram e os que esperam aparecem com explicação',
      (tester) async {
    await abrir(tester, _estado(naoContaram: 1, aEspera: 2));
    expect(find.text('Não contaram'), findsOneWidget);
    expect(find.text('À espera de confirmação'), findsOneWidget);
    expect(find.textContaining('já tinha sido usado noutra conta'),
        findsOneWidget);
  });

  testWidgets('WhatsApp, Facebook, Email e SMS abrem com o link na mensagem',
      (tester) async {
    await abrir(tester, _estado());
    for (final chave in ['whatsapp', 'facebook', 'email', 'sms']) {
      await tester.tap(find.byKey(ValueKey('convite-$chave')));
      await tester.pumpAndSettle();
    }
    expect(abertos, hasLength(4));
    expect(abertos[0].host, 'wa.me');
    expect(abertos[0].queryParameters['text'], contains(link));
    expect(abertos[0].queryParameters['text'], contains('5,00 €'));
    expect(abertos[0].queryParameters['text'], contains('10,00 €'));
    expect(abertos[1].host, 'www.facebook.com');
    expect(abertos[1].queryParameters['u'], link);
    expect(abertos[2].scheme, 'mailto');
    expect(Uri.decodeComponent(abertos[2].toString()), contains(link));
    expect(abertos[3].scheme, 'sms');
    expect(Uri.decodeComponent(abertos[3].toString()), contains(link));
    expect(find.byKey(const ValueKey('convite-aviso')), findsNothing);
  });

  testWidgets('Copiar link copia o link e diz que copiou', (tester) async {
    await abrir(tester, _estado());
    await tester.tap(find.byKey(const ValueKey('convite-copiar')));
    await tester.pumpAndSettle();
    expect(copiados, [link]);
    expect(find.text('Link copiado!'), findsOneWidget);
  });

  testWidgets('Partilhar chama a partilha do sistema com a mensagem e o link',
      (tester) async {
    await abrir(tester, _estado());
    await tester.tap(find.byKey(const ValueKey('convite-partilhar')));
    await tester.pumpAndSettle();
    expect(partilhados.single, contains(link));
    expect(partilhados.single, contains('5,00 €'));
  });

  testWidgets('sem a app de destino: copia o link e avisa dentro do ecrã',
      (tester) async {
    await abrir(tester, _estado());
    abre = false;
    await tester.tap(find.byKey(const ValueKey('convite-whatsapp')));
    await tester.pumpAndSettle();
    expect(copiados, [link]);
    expect(
        find.text(
            'Não foi possível abrir WhatsApp. Copiámos o link: cola-o onde quiseres.'),
        findsOneWidget);
  });

  test('sem números do servidor, os textos não prometem valor nenhum', () {
    const semNada = ConviteRegras.semResposta;
    expect(mensagemDoConvite(semNada, link), contains(link));
    expect(mensagemDoConvite(semNada, link), isNot(contains('€')));
    expect(passoDoPremio(semNada), isNot(contains('€')));
    expect(notaDasRegras(semNada), isNull);
    // Só com o mínimo e a validade (antes de a função nova existir).
    final soMinimo = ConviteRegras.deDefinicoes({
      'referral_min_first_order_cents': 1000,
      'referral_invite_expires_days': 30,
    });
    expect(passoDoPremio(soMinimo), contains('10,00 €'));
    expect(passoDoPremio(soMinimo), isNot(contains('1000')));
    expect(notaDasRegras(soMinimo),
        'Os convites valem 30 dias. Pedido mínimo de 10,00 €.');
  });
}
