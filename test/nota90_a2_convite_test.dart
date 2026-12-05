// nota-90 · Adendo 2 (05/12/2026) — convite por link: forma dos códigos,
// leitura do endereço e do referrer, e o tratamento do link de entrada
// (com conta, sem conta, código inválido) com servidor e Play Store falsos.
import 'package:bora_app/models/convite.dart';
import 'package:bora_app/services/convite_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class ApiFalsa implements ConviteApi {
  ApiFalsa({this.resposta = ResultadoConvite.aplicado});

  ResultadoConvite resposta;
  final List<({String codigo, String? aparelho, OrigemConvite origem})>
      aplicados = [];

  @override
  Future<ResultadoConvite> aplicar(String codigo,
      {String? aparelho, OrigemConvite origem = OrigemConvite.codigo}) async {
    aplicados.add((codigo: codigo, aparelho: aparelho, origem: origem));
    return resposta;
  }

  @override
  Future<ConviteEstado> meuEstado({String? aparelho}) =>
      throw UnimplementedError();

  @override
  Future<ConviteRegras> regras() async => ConviteRegras.semResposta;
}

class LeitorFalso implements LeitorReferrer {
  LeitorFalso(this.texto, {this.falha = false});

  final String? texto;
  bool falha;
  int leituras = 0;

  @override
  Future<String?> ler() async {
    leituras++;
    if (falha) throw StateError('sem Play Store');
    return texto;
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('forma do código', () {
    test('normaliza para maiúsculas e recusa o que não é código', () {
      expect(CodigoConvite.normalizar(' bora-ana-1a2b '), 'BORA-ANA-1A2B');
      expect(CodigoConvite.normalizar('BEMVINDO'), 'BEMVINDO');
      expect(CodigoConvite.normalizar(''), isNull);
      expect(CodigoConvite.normalizar(null), isNull);
      expect(CodigoConvite.normalizar('ab'), isNull);
      expect(CodigoConvite.normalizar('BORA ANA'), isNull);
      expect(CodigoConvite.normalizar("X';drop--"), isNull);
      expect(CodigoConvite.normalizar('A' * 40), isNull);
    });

    test('área de transferência: só o formato que a Bora gera', () {
      expect(CodigoConvite.daAreaDeTransferencia('bora-ana-1a2b\n'),
          'BORA-ANA-1A2B');
      expect(CodigoConvite.daAreaDeTransferencia('BEMVINDO'), isNull);
      expect(CodigoConvite.daAreaDeTransferencia('a minha palavra-passe'),
          isNull);
      expect(
          CodigoConvite.daAreaDeTransferencia(
              'Olá! Usa o código BORA-ANA-1A2B'),
          isNull);
      expect(CodigoConvite.daAreaDeTransferencia('912345678'), isNull);
      expect(CodigoConvite.daAreaDeTransferencia(null), isNull);
    });
  });

  group('ler o convite de fora', () {
    test('endereço da web: ?c= e ?loja=', () {
      final l = ConviteLido.daUrl(
          Uri.parse('https://app.boraguarda.com/?c=bora-ana-1a2b&loja=rest_12'));
      expect(l!.codigo, 'BORA-ANA-1A2B');
      expect(l.loja, 'rest_12');
      expect(ConviteLido.daUrl(Uri.parse('https://app.boraguarda.com/')),
          isNull);
      expect(
          ConviteLido.daUrl(Uri.parse('https://app.boraguarda.com/?c=a%20b')),
          isNull);
      expect(
          ConviteLido.daUrl(Uri.parse(
                  'https://app.boraguarda.com/?c=BORA-ANA-1A2B&loja=../x'))!
              .loja,
          isNull);
    });

    test('referrer da Play Store: convite=…; o referrer normal não é convite',
        () {
      final l = ConviteLido.doReferrer('convite=BORA-ANA-1A2B&loja=42');
      expect(l!.codigo, 'BORA-ANA-1A2B');
      expect(l.loja, '42');
      expect(
          ConviteLido.doReferrer(
              'utm_source=google-play&utm_medium=organic'),
          isNull);
      expect(ConviteLido.doReferrer(''), isNull);
      expect(ConviteLido.doReferrer(null), isNull);
      expect(ConviteLido.doReferrer('convite=%%%'), isNull);
      expect(ConviteLido.doReferrer('convite=${'A' * 600}'), isNull);
    });

    test('link pessoal e endereços de partilha', () {
      expect(LinkConvite.de('BORA-ANA-1A2B'),
          'https://boraguarda.com/c/BORA-ANA-1A2B');
      expect(LinkConvite.de('BORA-ANA-1A2B', loja: 'r 1'),
          'https://boraguarda.com/c/BORA-ANA-1A2B?loja=r+1');
      expect(LinkConvite.whatsApp('olá & tu').toString(),
          'https://wa.me/?text=ol%C3%A1%20%26%20tu');
      expect(LinkConvite.facebook('https://boraguarda.com/c/X1Y').toString(),
          contains('u=https%3A%2F%2Fboraguarda.com%2Fc%2FX1Y'));
      expect(LinkConvite.email('a b', 'c&d').toString(),
          'mailto:?subject=a%20b&body=c%26d');
      expect(LinkConvite.sms('c d').toString(), 'sms:?body=c%20d');
    });
  });

  group('regras e estado vindos do servidor', () {
    test('convite_regras', () {
      final r = ConviteRegras.fromJson({
        'ativo': true,
        'premio_convida_tokens': 1000,
        'premio_amigo_tokens': 1000,
        'premio_convida_cents': 500,
        'premio_amigo_cents': 500,
        'minimo_cents': 1000,
        'validade_dias': 30,
      });
      expect(r.ativo, isTrue);
      expect(r.premioAmigoTokens, 1000);
      expect(r.premioAmigoCents, 500);
      expect(r.minimoCents, 1000);
      expect(r.validadeDias, 30);
      expect(ConviteRegras.fromJson(null).ativo, isFalse);
      expect(ConviteRegras.fromJson('x').minimoCents, isNull);
    });

    test('sem a função nova: só o mínimo e a validade, das definições', () {
      final r = ConviteRegras.deDefinicoes({
        'referral_min_first_order_cents': 1000,
        'referral_invite_expires_days': '30',
      });
      expect(r.ativo, isFalse);
      expect(r.minimoCents, 1000);
      expect(r.validadeDias, 30);
      expect(r.premioAmigoTokens, isNull);
    });

    test('convite_meu_estado', () {
      final e = ConviteEstado.fromJson({
        'codigo': 'BORA-ANA-1A2B',
        'amigos_entraram': 3,
        'primeiros_pedidos': 2,
        'a_espera': 1,
        'nao_contaram': 0,
        'tokens_ganhos': 2000,
        'regras': {'ativo': true, 'premio_convida_tokens': 1000},
      })!;
      expect(e.codigo, 'BORA-ANA-1A2B');
      expect(e.amigosEntraram, 3);
      expect(e.primeirosPedidos, 2);
      expect(e.aEspera, 1);
      expect(e.tokensGanhos, 2000);
      expect(e.regras.ativo, isTrue);
      expect(ConviteEstado.fromJson({'codigo': ''}), isNull);
      expect(ConviteEstado.fromJson(null), isNull);
    });

    test('motivos do servidor', () {
      expect(ResultadoConvite.deMotivo('conta_antiga'),
          ResultadoConvite.contaAntiga);
      expect(ResultadoConvite.deMotivo('proprio_codigo'),
          ResultadoConvite.proprioCodigo);
      expect(ResultadoConvite.deMotivo('ja_tem_convite'),
          ResultadoConvite.jaTemConvite);
      expect(ResultadoConvite.deMotivo('codigo_invalido'),
          ResultadoConvite.codigoInvalido);
      expect(ResultadoConvite.deMotivo('desligado'), ResultadoConvite.desligado);
      expect(ResultadoConvite.deMotivo('outra coisa'), ResultadoConvite.erro);
      expect(ResultadoConvite.deMotivo(null), ResultadoConvite.erro);
    });
  });

  group('link de entrada', () {
    test('web SEM conta: guarda o código até ao registo e aplica-o lá',
        () async {
      final api = ApiFalsa();
      final e = ConviteEntrada(api: api, ligado: () async => true);
      final p = await e.capturarAoArrancar(
        naWeb: true,
        plataforma: TargetPlatform.android,
        temConta: false,
        url: Uri.parse('https://app.boraguarda.com/?c=bora-ana-1a2b&loja=7'),
      );
      expect(p!.codigo, 'BORA-ANA-1A2B');
      expect(p.origem, OrigemConvite.linkWeb);
      expect(p.loja, '7');
      expect(api.aplicados, isEmpty, reason: 'sem conta não se pede nada');

      // Outro arranque, já sem o ?c= no endereço: o código continua guardado.
      final outra = ConviteEntrada(api: api, ligado: () async => true);
      await outra.capturarAoArrancar(
        naWeb: true,
        plataforma: TargetPlatform.android,
        temConta: false,
        url: Uri.parse('https://app.boraguarda.com/'),
      );
      final guardado = await outra.pendente();
      expect(guardado!.codigo, 'BORA-ANA-1A2B');

      final r = await outra.aplicarNoRegisto(guardado.codigo,
          origem: guardado.origem);
      expect(r, ResultadoConvite.aplicado);
      expect(api.aplicados.single.codigo, 'BORA-ANA-1A2B');
      expect(api.aplicados.single.origem, OrigemConvite.linkWeb);
      expect(api.aplicados.single.aparelho, isNotNull);
      expect(await outra.pendente(), isNull, reason: 'aplicado = esquecido');
    });

    test('web COM conta: pede logo ao servidor e não guarda nada', () async {
      final api = ApiFalsa(resposta: ResultadoConvite.contaAntiga);
      final e = ConviteEntrada(api: api, ligado: () async => true);
      final p = await e.capturarAoArrancar(
        naWeb: true,
        plataforma: TargetPlatform.iOS,
        temConta: true,
        url: Uri.parse('https://app.boraguarda.com/?c=BORA-ANA-1A2B'),
      );
      expect(p, isNull);
      expect(api.aplicados.single.codigo, 'BORA-ANA-1A2B');
      expect(api.aplicados.single.origem, OrigemConvite.linkWeb);
    });

    test('código inválido no endereço: nem guarda nem pede', () async {
      final api = ApiFalsa();
      final e = ConviteEntrada(api: api, ligado: () async => true);
      for (final temConta in [false, true]) {
        final p = await e.capturarAoArrancar(
          naWeb: true,
          plataforma: TargetPlatform.android,
          temConta: temConta,
          url: Uri.parse('https://app.boraguarda.com/?c=%3Cscript%3E'),
        );
        expect(p, isNull);
      }
      expect(api.aplicados, isEmpty);
      expect(await e.aplicarNoRegisto('a b'), ResultadoConvite.codigoInvalido);
      expect(api.aplicados, isEmpty);
    });

    test('Android: lê o referrer da Play Store UMA vez por instalação',
        () async {
      final api = ApiFalsa();
      final e = ConviteEntrada(api: api, ligado: () async => true);
      final leitor = LeitorFalso('convite=BORA-RUI-9Z8Y');
      final p = await e.capturarAoArrancar(
        naWeb: false,
        plataforma: TargetPlatform.android,
        temConta: false,
        leitor: leitor,
      );
      expect(p!.codigo, 'BORA-RUI-9Z8Y');
      expect(p.origem, OrigemConvite.linkAndroid);
      await e.capturarAoArrancar(
        naWeb: false,
        plataforma: TargetPlatform.android,
        temConta: false,
        leitor: leitor,
      );
      expect(leitor.leituras, 1);
    });

    test('Android: referrer normal da Play não é convite; iPhone nem lê',
        () async {
      final e = ConviteEntrada(api: ApiFalsa(), ligado: () async => true);
      final leitor =
          LeitorFalso('utm_source=google-play&utm_medium=organic');
      expect(
          await e.capturarAoArrancar(
            naWeb: false,
            plataforma: TargetPlatform.android,
            temConta: false,
            leitor: leitor,
          ),
          isNull);
      final noIphone = LeitorFalso('convite=BORA-RUI-9Z8Y');
      expect(
          await e.capturarAoArrancar(
            naWeb: false,
            plataforma: TargetPlatform.iOS,
            temConta: false,
            leitor: noIphone,
          ),
          isNull);
      expect(noIphone.leituras, 0);
    });

    test('Android: leitura falhada não rebenta e tenta outra vez depois',
        () async {
      final e = ConviteEntrada(api: ApiFalsa(), ligado: () async => true);
      final leitor = LeitorFalso('convite=BORA-RUI-9Z8Y', falha: true);
      expect(
          await e.capturarAoArrancar(
            naWeb: false,
            plataforma: TargetPlatform.android,
            temConta: false,
            leitor: leitor,
          ),
          isNull);
      leitor.falha = false;
      final p = await e.capturarAoArrancar(
        naWeb: false,
        plataforma: TargetPlatform.android,
        temConta: false,
        leitor: leitor,
      );
      expect(p!.codigo, 'BORA-RUI-9Z8Y');
      expect(leitor.leituras, 2);
    });

    test('sem rede ao aplicar: o código fica guardado', () async {
      final api = ApiFalsa(resposta: ResultadoConvite.erro);
      final e = ConviteEntrada(api: api, ligado: () async => true);
      await e.capturarAoArrancar(
        naWeb: true,
        plataforma: TargetPlatform.android,
        temConta: false,
        url: Uri.parse('https://app.boraguarda.com/?c=BORA-ANA-1A2B'),
      );
      expect(await e.aplicarNoRegisto('BORA-ANA-1A2B'), ResultadoConvite.erro);
      expect((await e.pendente())!.codigo, 'BORA-ANA-1A2B');
    });

    test('o identificador da instalação é sempre o mesmo', () async {
      final e = ConviteEntrada(api: ApiFalsa(), ligado: () async => true);
      final a = await e.aparelho();
      expect(a, isNotNull);
      expect(a!.length, greaterThanOrEqualTo(16));
      expect(await e.aparelho(), a);
    });

    test('interruptor que rebenta conta como desligado', () async {
      final e = ConviteEntrada(
          api: ApiFalsa(), ligado: () async => throw StateError('x'));
      expect(await e.ligado(), isFalse);
    });
  });

  test('convidar depois de avaliar: só 5 estrelas num pedido entregue', () {
    bool f({
      bool ligado = true,
      int estrelas = 5,
      bool entregue = true,
      bool teste = false,
      bool percalco = false,
    }) =>
        convidarDepoisDeAvaliar(
          ligado: ligado,
          estrelas: estrelas,
          pedidoEntregue: entregue,
          pedidoDeTeste: teste,
          comPercalco: percalco,
        );
    expect(f(), isTrue);
    expect(f(ligado: false), isFalse);
    expect(f(estrelas: 4), isFalse);
    expect(f(entregue: false), isFalse);
    expect(f(teste: true), isFalse);
    expect(f(percalco: true), isFalse);
  });
}
