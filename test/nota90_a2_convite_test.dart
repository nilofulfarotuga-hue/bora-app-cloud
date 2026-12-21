// nota-90 · Adendo 2 (05/12/2026) — convite por link: forma dos códigos,
// leitura do endereço e do link que abre a app, e o tratamento do link de
// entrada (com conta, sem conta, código inválido, rede lenta) com servidor e
// links falsos. 06/12/2026: sem o referrer da Play Store (o pacote saiu); o
// código vai no link `pt.boraapp.bora://convite/<código>`.
import 'dart:async';

import 'package:bora_app/models/convite.dart';
import 'package:bora_app/services/convite_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class ApiFalsa implements ConviteApi {
  ApiFalsa({this.resposta = ResultadoConvite.aplicado, this.respostas});

  ResultadoConvite resposta;

  /// Respostas por ordem (rede lenta: erro, erro, aplicado); acabadas, vale
  /// [resposta].
  final List<ResultadoConvite>? respostas;
  final List<({String codigo, String? aparelho, OrigemConvite origem})>
      aplicados = [];

  @override
  Future<ResultadoConvite> aplicar(String codigo,
      {String? aparelho, OrigemConvite origem = OrigemConvite.codigo}) async {
    aplicados.add((codigo: codigo, aparelho: aparelho, origem: origem));
    final r = respostas;
    if (r != null && aplicados.length <= r.length) {
      return r[aplicados.length - 1];
    }
    return resposta;
  }

  @override
  Future<ConviteEstado> meuEstado({String? aparelho}) =>
      throw UnimplementedError();

  @override
  Future<ConviteRegras> regras() async => ConviteRegras.semResposta;
}

class LinksFalsos implements FonteLinks {
  LinksFalsos({this.primeiro, this.falhaInicial = false});

  final Uri? primeiro;
  final bool falhaInicial;
  final StreamController<Uri> chegam = StreamController<Uri>.broadcast();

  @override
  Future<Uri?> inicial() async {
    if (falhaInicial) throw StateError('sem link');
    return primeiro;
  }

  @override
  Stream<Uri> novos() => chegam.stream;
}

/// Sem esperas nos testes (o número de tentativas é o que conta).
const _semEspera = <Duration>[Duration.zero, Duration.zero, Duration.zero];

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
      // panfletos (21/12/2026): a página copia a forma longa, a app mostra BORA2
      expect(CodigoConvite.daAreaDeTransferencia('BORA-DOIS-5EUR'), 'BORA2');
      expect(CodigoConvite.daAreaDeTransferencia('bora2'), 'BORA2');
      expect(CodigoConvite.daAreaDeTransferencia('BORA9'), isNull);
      expect(CodigoConvite.daAreaDeTransferencia('BEMVINDO'), isNull);
      expect(
          CodigoConvite.daAreaDeTransferencia('a minha palavra-passe'), isNull);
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
      final l = ConviteLido.daUrl(Uri.parse(
          'https://app.boraguarda.com/?c=bora-ana-1a2b&loja=rest_12'));
      expect(l!.codigo, 'BORA-ANA-1A2B');
      expect(l.loja, 'rest_12');
      expect(
          ConviteLido.daUrl(Uri.parse('https://app.boraguarda.com/')), isNull);
      expect(
          ConviteLido.daUrl(Uri.parse('https://app.boraguarda.com/?c=a%20b')),
          isNull);
      expect(
          ConviteLido.daUrl(Uri.parse(
                  'https://app.boraguarda.com/?c=BORA-ANA-1A2B&loja=../x'))!
              .loja,
          isNull);
    });

    test('link que abre a app: pt.boraapp.bora://convite/<código>', () {
      final l = ConviteLido.doLinkDaApp(
          Uri.parse('pt.boraapp.bora://convite/bora-ana-1a2b?loja=42'));
      expect(l!.codigo, 'BORA-ANA-1A2B');
      expect(l.loja, '42');
      expect(
          ConviteLido.doLinkDaApp(
                  Uri.parse('pt.boraapp.bora://convite?c=BORA-RUI-9Z8Y'))!
              .codigo,
          'BORA-RUI-9Z8Y');
      expect(
          ConviteLido.doLinkDaApp(
                  Uri.parse('https://boraguarda.com/c/BORA-ANA-1A2B'))!
              .codigo,
          'BORA-ANA-1A2B');
      // O link de recuperar a palavra-passe e outros não são convite.
      expect(
          ConviteLido.doLinkDaApp(
              Uri.parse('pt.boraapp.bora://reset-password?code=BORA-ANA-1A2B')),
          isNull);
      expect(
          ConviteLido.doLinkDaApp(
              Uri.parse('https://outro.pt/c/BORA-ANA-1A2B')),
          isNull);
      expect(
          ConviteLido.doLinkDaApp(
              Uri.parse('pt.boraapp.bora://convite/%3Cscript%3E')),
          isNull);
      expect(
          ConviteLido.doLinkDaApp(Uri.parse('pt.boraapp.bora://convite/a/b')),
          isNull);
      expect(
          ConviteLido.doLinkDaApp(
              Uri.parse('pt.boraapp.bora://convite/${'A' * 600}')),
          isNull);
      expect(ConviteLido.doLinkDaApp(null), isNull);
      expect(
          ConviteLido.doLinkDaApp(Uri.parse(
                  'pt.boraapp.bora://convite/BORA-ANA-1A2B?loja=../x'))!
              .loja,
          isNull);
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
      expect(
          ResultadoConvite.deMotivo('desligado'), ResultadoConvite.desligado);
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

    test('telemóvel SEM conta: o link que abre a app guarda o código',
        () async {
      final api = ApiFalsa();
      final e = ConviteEntrada(api: api, ligado: () async => true);
      final links = LinksFalsos(
          primeiro: Uri.parse('pt.boraapp.bora://convite/BORA-RUI-9Z8Y'));
      final sub = e.ouvirLinks(
        fonte: links,
        plataforma: TargetPlatform.android,
        temConta: () => false,
        esperas: _semEspera,
      );
      await pumpEventQueue();
      final p = await e.pendente();
      expect(p!.codigo, 'BORA-RUI-9Z8Y');
      expect(p.origem, OrigemConvite.linkAndroid);
      expect(api.aplicados, isEmpty, reason: 'sem conta não se pede nada');
      await sub!.cancel();
    });

    test(
        'telemóvel: link com a app já aberta; iPhone fica com origem iOS; '
        'outros links ignorados', () async {
      final api = ApiFalsa();
      final e = ConviteEntrada(api: api, ligado: () async => true);
      final links = LinksFalsos(falhaInicial: true);
      final sub = e.ouvirLinks(
        fonte: links,
        plataforma: TargetPlatform.iOS,
        temConta: () => false,
        esperas: _semEspera,
      );
      links.chegam.add(Uri.parse('pt.boraapp.bora://reset-password?x=1'));
      await pumpEventQueue();
      expect(await e.pendente(), isNull,
          reason: 'o link da palavra-passe não é convite');
      links.chegam.add(Uri.parse('pt.boraapp.bora://convite/BORA-ANA-1A2B'));
      await pumpEventQueue();
      final p = await e.pendente();
      expect(p!.codigo, 'BORA-ANA-1A2B');
      expect(p.origem, OrigemConvite.linkIos);
      await sub!.cancel();
    });

    test('telemóvel COM conta: aplica logo e esquece o código', () async {
      final api = ApiFalsa();
      final e = ConviteEntrada(api: api, ligado: () async => true);
      final p = await e.capturarLink(
          Uri.parse('pt.boraapp.bora://convite/BORA-RUI-9Z8Y'),
          plataforma: TargetPlatform.android,
          temConta: true,
          esperas: _semEspera);
      expect(p, isNull);
      expect(api.aplicados.single.codigo, 'BORA-RUI-9Z8Y');
      expect(api.aplicados.single.origem, OrigemConvite.linkAndroid);
      expect(api.aplicados.single.aparelho, isNotNull);
    });

    test('rede lenta: tenta outra vez com espera e aplica à 3.ª', () async {
      final api = ApiFalsa(respostas: [
        ResultadoConvite.erro,
        ResultadoConvite.erro,
        ResultadoConvite.aplicado,
      ]);
      final e = ConviteEntrada(api: api, ligado: () async => true);
      await e.capturarLink(Uri.parse('pt.boraapp.bora://convite/BORA-RUI-9Z8Y'),
          plataforma: TargetPlatform.android,
          temConta: false,
          esperas: _semEspera);
      final r = await e.aplicarPendente(esperas: _semEspera);
      expect(r, ResultadoConvite.aplicado);
      expect(api.aplicados.length, 3);
      expect(await e.pendente(), isNull, reason: 'aplicado = esquecido');
    });

    test('a espera entre tentativas cresce', () {
      const esperas = ConviteEntrada.esperasPadrao;
      expect(esperas.length, greaterThanOrEqualTo(3));
      for (var i = 1; i < esperas.length; i++) {
        expect(esperas[i], greaterThan(esperas[i - 1]));
      }
    });

    test(
        'sem rede nenhuma: as tentativas acabam e o código FICA guardado '
        'para o próximo arranque', () async {
      final api = ApiFalsa(resposta: ResultadoConvite.erro);
      final e = ConviteEntrada(api: api, ligado: () async => true);
      await e.capturarLink(Uri.parse('pt.boraapp.bora://convite/BORA-RUI-9Z8Y'),
          plataforma: TargetPlatform.android,
          temConta: true,
          esperas: _semEspera);
      expect(api.aplicados.length, _semEspera.length + 1);
      expect((await e.pendente())!.codigo, 'BORA-RUI-9Z8Y');
      // Próximo arranque (ou entrada na conta), já com rede.
      api.resposta = ResultadoConvite.aplicado;
      expect(await e.aplicarPendente(esperas: _semEspera),
          ResultadoConvite.aplicado);
      expect(await e.pendente(), isNull);
    });

    test('recusa certa do servidor também esquece; desligado guarda', () async {
      final api = ApiFalsa(resposta: ResultadoConvite.contaAntiga);
      final e = ConviteEntrada(api: api, ligado: () async => true);
      await e.capturarLink(Uri.parse('pt.boraapp.bora://convite/BORA-RUI-9Z8Y'),
          plataforma: TargetPlatform.android,
          temConta: true,
          esperas: _semEspera);
      expect(api.aplicados.length, 1, reason: 'recusa certa: não insiste');
      expect(await e.pendente(), isNull);

      final desligada = ConviteEntrada(api: api, ligado: () async => false);
      await desligada.capturarLink(
          Uri.parse('pt.boraapp.bora://convite/BORA-ANA-1A2B'),
          plataforma: TargetPlatform.android,
          temConta: true,
          esperas: _semEspera);
      expect(api.aplicados.length, 1,
          reason: 'com o convite desligado no painel não se pede nada');
      expect((await desligada.pendente())!.codigo, 'BORA-ANA-1A2B');
    });

    test('aplicar o guardado duas vezes ao mesmo tempo pede UMA vez', () async {
      final api = ApiFalsa();
      final e = ConviteEntrada(api: api, ligado: () async => true);
      await e.capturarLink(Uri.parse('pt.boraapp.bora://convite/BORA-RUI-9Z8Y'),
          plataforma: TargetPlatform.android,
          temConta: false,
          esperas: _semEspera);
      final rs = await Future.wait([
        e.aplicarPendente(esperas: _semEspera),
        e.aplicarPendente(esperas: _semEspera),
      ]);
      expect(
          rs.whereType<ResultadoConvite>().single, ResultadoConvite.aplicado);
      expect(api.aplicados.length, 1);
      expect(await e.aplicarPendente(esperas: _semEspera), isNull,
          reason: 'nada guardado: nada a fazer');
    });

    test('no telemóvel o arranque não lê endereço nenhum', () async {
      final api = ApiFalsa();
      final e = ConviteEntrada(api: api, ligado: () async => true);
      final p = await e.capturarAoArrancar(
        naWeb: false,
        plataforma: TargetPlatform.android,
        temConta: true,
        url: Uri.parse('https://app.boraguarda.com/?c=BORA-ANA-1A2B'),
      );
      expect(p, isNull);
      expect(api.aplicados, isEmpty);
    });

    test('sem rede ao aplicar: o código fica guardado', () async {
      final api = ApiFalsa(resposta: ResultadoConvite.erro);
      final e = ConviteEntrada(api: api, ligado: () async => true);
      await e.capturarAoArrancar(
        naWeb: true,
        plataforma: TargetPlatform.android,
        temConta: false,
        url: Uri.parse('https://app.boraguarda.com/?c=BORA-ANA-1A2B&loja=7'),
      );
      expect(await e.aplicarNoRegisto('BORA-ANA-1A2B', esperas: _semEspera),
          ResultadoConvite.erro);
      expect(api.aplicados.length, _semEspera.length + 1,
          reason: 'tenta outra vez antes de desistir');
      final p = (await e.pendente())!;
      expect(p.codigo, 'BORA-ANA-1A2B');
      expect(p.loja, '7', reason: 'a loja do link não se perde');
    });

    test('registo sem rede com código ESCRITO: fica guardado para depois',
        () async {
      final api = ApiFalsa(resposta: ResultadoConvite.erro);
      final e = ConviteEntrada(api: api, ligado: () async => true);
      expect(await e.aplicarNoRegisto('bora-ana-1a2b', esperas: const []),
          ResultadoConvite.erro);
      expect((await e.pendente())!.codigo, 'BORA-ANA-1A2B');
      api.resposta = ResultadoConvite.aplicado;
      expect(await e.aplicarPendente(esperas: const []),
          ResultadoConvite.aplicado);
      expect(await e.pendente(), isNull);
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
