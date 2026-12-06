// nota-90 · Adendo 2 (05/12/2026) — convite por link.
//
// Três coisas, todas trocáveis nos testes:
//  - [ConviteApi]: as chamadas ao servidor (regras, estado, aplicar);
//  - [FonteLinks]: os links que abrem a app no telemóvel (deep link
//    `pt.boraapp.bora://convite/<código>`); a verdadeira é [FonteLinksApp];
//  - [ConviteEntrada]: o código que chegou por link fica guardado no aparelho
//    até ser aplicado: no registo, ou sozinho com a conta aberta, tentando
//    outra vez com espera crescente quando a rede falha (correção do revisor,
//    06/12/2026). Só se esquece com uma resposta certa do servidor.
//
// 06/12/2026: sem o pacote play_install_referrer (risco para a compilação
// Android de produção, nunca tinha sido compilado). O código vai no link.
//
// Nada aqui decide dinheiro: quem paga, quanto e quando é o servidor.

import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../models/convite.dart';
import 'definicoes_publicas.dart';
import 'interruptores_app.dart';

/// As chamadas ao servidor.
abstract class ConviteApi {
  /// As regras em vigor. Nunca lança: sem resposta dá
  /// [ConviteRegras.semResposta].
  Future<ConviteRegras> regras();

  /// O código, o estado e as regras de quem tem sessão. Lança se falhar.
  Future<ConviteEstado> meuEstado({String? aparelho});

  /// Aplica o convite à conta com sessão. Nunca lança.
  Future<ResultadoConvite> aplicar(String codigo,
      {String? aparelho, OrigemConvite origem = OrigemConvite.codigo});
}

class SupabaseConviteApi implements ConviteApi {
  const SupabaseConviteApi();

  static const _espera = Duration(seconds: 12);

  SupabaseClient get _sb => Supabase.instance.client;

  @override
  Future<ConviteRegras> regras() async {
    try {
      final r = await _sb.rpc('convite_regras').timeout(_espera);
      return ConviteRegras.fromJson(r);
    } catch (e) {
      // A função só existe depois da migração do bloco: até lá leem-se as
      // mesmas definições que o servidor usa (mínimo e validade).
      debugPrint('[Convite] convite_regras falhou: $e');
    }
    try {
      final d = await lerDefinicoesPublicas(const [
        'referral_min_first_order_cents',
        'referral_invite_expires_days',
      ]).timeout(_espera);
      return ConviteRegras.deDefinicoes(d);
    } catch (e) {
      debugPrint('[Convite] definições falharam: $e');
      return ConviteRegras.semResposta;
    }
  }

  @override
  Future<ConviteEstado> meuEstado({String? aparelho}) async {
    final r = await _sb.rpc('convite_meu_estado',
        params: {'p_aparelho': aparelho}).timeout(_espera);
    final estado = ConviteEstado.fromJson(r);
    if (estado == null) throw const FormatException('convite_meu_estado');
    return estado;
  }

  @override
  Future<ResultadoConvite> aplicar(String codigo,
      {String? aparelho, OrigemConvite origem = OrigemConvite.codigo}) async {
    try {
      final r = await _sb.rpc('convite_aplicar', params: {
        'p_codigo': codigo,
        'p_aparelho': aparelho,
        'p_origem': origem.servidor,
      }).timeout(_espera);
      if (r is Map && r['ok'] == true) return ResultadoConvite.aplicado;
      return ResultadoConvite.deMotivo(
          r is Map ? r['motivo'] as String? : null);
    } catch (e) {
      debugPrint('[Convite] convite_aplicar falhou: $e');
      return ResultadoConvite.erro;
    }
  }
}

/// Os links que abrem a app no telemóvel (o da página do convite).
abstract class FonteLinks {
  /// O link com que a app foi aberta, se houver. Pode lançar.
  Future<Uri?> inicial();

  /// Os links que chegam com a app já aberta.
  Stream<Uri> novos();
}

/// A fonte verdadeira: o `app_links` que o `supabase_flutter` já traz (o
/// mesmo pacote nativo que a recuperação da palavra-passe usa; nada novo para
/// compilar).
class FonteLinksApp implements FonteLinks {
  FonteLinksApp();

  final AppLinks _links = AppLinks();

  @override
  Future<Uri?> inicial() => _links.getInitialLink();

  @override
  Stream<Uri> novos() => _links.uriLinkStream;
}

/// Um convite à espera de a pessoa criar conta.
class ConvitePendente {
  const ConvitePendente(this.codigo, this.origem, {this.loja});

  final String codigo;
  final OrigemConvite origem;
  final String? loja;
}

/// O código que chegou por link, guardado no aparelho até ao registo.
class ConviteEntrada {
  ConviteEntrada({
    ConviteApi api = const SupabaseConviteApi(),
    Future<bool> Function()? ligado,
  })  : _api = api,
        _ligado = ligado ??
            (() =>
                InterruptoresApp.instance.ligado(InterruptoresApp.conviteLink));

  /// A instância da app. Os testes trocam-na e repõem-na.
  static ConviteEntrada instance = ConviteEntrada();

  final ConviteApi _api;
  final Future<bool> Function() _ligado;

  ConviteApi get api => _api;

  static const _kCodigo = 'bora_app.convite.codigo';
  static const _kOrigem = 'bora_app.convite.origem';
  static const _kLoja = 'bora_app.convite.loja';
  static const _kAparelho = 'bora_app.convite.aparelho';

  /// Esperas entre tentativas de aplicar o convite guardado quando o servidor
  /// não responde (rede lenta): crescem; no fim o código continua guardado e
  /// volta a tentar-se no próximo arranque ou na próxima entrada na conta.
  static const List<Duration> esperasPadrao = <Duration>[
    Duration(seconds: 2),
    Duration(seconds: 5),
    Duration(seconds: 15),
    Duration(seconds: 30),
  ];

  bool _aplicando = false;

  /// O convite por link está ligado no painel? Nunca lança.
  Future<bool> ligado() async {
    try {
      return await _ligado().timeout(const Duration(seconds: 6));
    } catch (_) {
      return false;
    }
  }

  /// No arranque da app na WEB: lê o código que veio no endereço
  /// (`app.boraguarda.com/?c=<código>`). No telemóvel o código chega pelo link
  /// que abre a app ([ouvirLinks]).
  ///
  /// - sem conta: fica guardado no aparelho até a pessoa criar conta;
  /// - com conta ([temConta]): fica guardado e pede-se logo ao servidor, que
  ///   é quem decide (conta com pedidos entregues não entra; o próprio código
  ///   também não); sem rede, tenta outra vez com espera crescente;
  /// - código sem formato de código: não se guarda nem se pede nada.
  ///
  /// Nunca lança; devolve o que ficou guardado.
  Future<ConvitePendente?> capturarAoArrancar({
    required bool naWeb,
    required TargetPlatform plataforma,
    required bool temConta,
    Uri? url,
    List<Duration> esperas = esperasPadrao,
  }) async {
    if (!naWeb) return pendente();
    return _tratar(ConviteLido.daUrl(url), OrigemConvite.linkWeb,
        temConta: temConta, esperas: esperas);
  }

  /// Um link que abriu a app no telemóvel (`pt.boraapp.bora://convite/...`).
  /// Outros links (recuperar a palavra-passe) são ignorados. Nunca lança.
  Future<ConvitePendente?> capturarLink(
    Uri? uri, {
    required TargetPlatform plataforma,
    required bool temConta,
    List<Duration> esperas = esperasPadrao,
  }) {
    return _tratar(
        ConviteLido.doLinkDaApp(uri),
        plataforma == TargetPlatform.iOS
            ? OrigemConvite.linkIos
            : OrigemConvite.linkAndroid,
        temConta: temConta,
        esperas: esperas);
  }

  /// No telemóvel: o link com que a app abriu e os que chegarem depois.
  /// Devolve a subscrição (para os testes a fecharem). Nunca lança.
  StreamSubscription<Uri>? ouvirLinks({
    required FonteLinks fonte,
    required TargetPlatform plataforma,
    required bool Function() temConta,
    List<Duration> esperas = esperasPadrao,
  }) {
    Future<void> tratar(Uri? uri) async {
      if (ConviteLido.doLinkDaApp(uri) == null) return;
      await capturarLink(uri,
          plataforma: plataforma, temConta: temConta(), esperas: esperas);
    }

    try {
      unawaited(fonte.inicial().then(tratar).catchError((Object e) {
        debugPrint('[Convite] link inicial falhou: $e');
      }));
      return fonte.novos().listen(
            (uri) => unawaited(tratar(uri)),
            onError: (Object e) => debugPrint('[Convite] link falhou: $e'),
          );
    } catch (e) {
      debugPrint('[Convite] ouvir links falhou: $e');
      return null;
    }
  }

  Future<ConvitePendente?> _tratar(ConviteLido? lido, OrigemConvite origem,
      {required bool temConta, required List<Duration> esperas}) async {
    try {
      if (lido != null) {
        final prefs = await SharedPreferences.getInstance();
        await _guardar(prefs, lido, origem);
        if (temConta) await aplicarPendente(esperas: esperas);
      }
    } catch (e) {
      debugPrint('[Convite] capturar falhou: $e');
    }
    return pendente();
  }

  /// Aplica o convite guardado à conta com sessão (arranque com conta aberta,
  /// entrada na conta, link aberto com conta). Com o interruptor desligado
  /// não faz nada (o código fica guardado). Sem resposta do servidor tenta
  /// outra vez depois de cada espera de [esperas]; só esquece o código com
  /// uma resposta certa (aplicado, recusado). Devolve `null` se não havia
  /// nada para aplicar ou se já está a aplicar. Nunca lança.
  ///
  /// [atraso]: espera antes de começar. Na entrada na conta dá tempo ao ecrã
  /// de registo de aplicar ele o código (e dizer o resultado à pessoa); se o
  /// aplicar, o código já não está guardado e aqui não se faz nada.
  Future<ResultadoConvite?> aplicarPendente(
      {List<Duration> esperas = esperasPadrao,
      Duration atraso = Duration.zero}) async {
    if (_aplicando) return null;
    _aplicando = true;
    try {
      if (atraso > Duration.zero) await Future<void>.delayed(atraso);
      final p = await pendente();
      if (p == null || !await ligado()) return null;
      var r = ResultadoConvite.erro;
      for (var tentativa = 0;; tentativa++) {
        r = await _api.aplicar(p.codigo,
            aparelho: await aparelho(), origem: p.origem);
        if (_definitivo(r)) {
          await esquecer();
          return r;
        }
        if (tentativa >= esperas.length) return r;
        await Future<void>.delayed(esperas[tentativa]);
      }
    } catch (e) {
      debugPrint('[Convite] aplicar o guardado falhou: $e');
      return ResultadoConvite.erro;
    } finally {
      _aplicando = false;
    }
  }

  /// Resposta certa do servidor: o código já não precisa de ficar guardado.
  /// "Desligado" não é: o código espera que o convite volte a ser ligado.
  static bool _definitivo(ResultadoConvite r) =>
      r != ResultadoConvite.erro && r != ResultadoConvite.desligado;

  Future<void> _guardar(
      SharedPreferences prefs, ConviteLido lido, OrigemConvite origem) async {
    await prefs.setString(_kCodigo, lido.codigo);
    await prefs.setString(_kOrigem, origem.servidor);
    if (lido.loja != null) {
      await prefs.setString(_kLoja, lido.loja!);
    } else {
      await prefs.remove(_kLoja);
    }
  }

  /// O convite guardado, se houver (e se ainda tiver formato de código).
  Future<ConvitePendente?> pendente() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final codigo = CodigoConvite.normalizar(prefs.getString(_kCodigo));
      if (codigo == null) return null;
      return ConvitePendente(
          codigo, OrigemConvite.deTexto(prefs.getString(_kOrigem)),
          loja: prefs.getString(_kLoja));
    } catch (_) {
      return null;
    }
  }

  Future<void> esquecer() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_kCodigo);
      await prefs.remove(_kOrigem);
      await prefs.remove(_kLoja);
    } catch (_) {}
  }

  /// Identificador desta instalação (aleatório, criado pela app; não é o
  /// número do telemóvel nem nenhum identificador do sistema). O servidor só
  /// guarda a impressão dele, para o mesmo aparelho não contar duas vezes.
  Future<String?> aparelho() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      var id = prefs.getString(_kAparelho);
      if (id == null || id.length < 16) {
        id = const Uuid().v4();
        await prefs.setString(_kAparelho, id);
      }
      return id;
    } catch (_) {
      return null;
    }
  }

  /// Ao criar conta com um código (escrito, do link ou colado): aplica-o pelo
  /// caminho novo, com poucas tentativas curtas (a pessoa está à espera no
  /// ecrã). Se o servidor não responder, o código fica GUARDADO e
  /// [aplicarPendente] volta a tentar sozinho (no arranque ou na entrada na
  /// conta). Com resposta certa, esquece o que estava guardado. Nunca lança.
  Future<ResultadoConvite> aplicarNoRegisto(String codigo,
      {OrigemConvite origem = OrigemConvite.codigo,
      List<Duration> esperas = const <Duration>[
        Duration(seconds: 1),
        Duration(seconds: 3),
      ]}) async {
    final c = CodigoConvite.normalizar(codigo);
    if (c == null) return ResultadoConvite.codigoInvalido;
    var r = ResultadoConvite.erro;
    for (var tentativa = 0;; tentativa++) {
      r = await _api.aplicar(c, aparelho: await aparelho(), origem: origem);
      if (_definitivo(r) || tentativa >= esperas.length) break;
      await Future<void>.delayed(esperas[tentativa]);
    }
    try {
      if (_definitivo(r)) {
        await esquecer();
      } else {
        final antes = await pendente();
        await _guardar(
            await SharedPreferences.getInstance(),
            ConviteLido(c, loja: antes?.codigo == c ? antes!.loja : null),
            origem);
      }
    } catch (_) {}
    return r;
  }
}

/// Mostra-se o convite a amigos depois de uma avaliação? Só a quem deu 5
/// estrelas a um pedido entregue, sem percalço nenhum na avaliação.
bool convidarDepoisDeAvaliar({
  required bool ligado,
  required int estrelas,
  required bool pedidoEntregue,
  required bool pedidoDeTeste,
  required bool comPercalco,
}) =>
    ligado && estrelas == 5 && pedidoEntregue && !pedidoDeTeste && !comPercalco;
