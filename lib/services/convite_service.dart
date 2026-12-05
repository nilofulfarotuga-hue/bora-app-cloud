// nota-90 · Adendo 2 (05/12/2026) — convite por link.
//
// Três coisas, todas trocáveis nos testes:
//  - [ConviteApi]: as chamadas ao servidor (regras, estado, aplicar);
//  - [LeitorReferrer]: o referrer da Play Store (só Android);
//  - [ConviteEntrada]: o código que chegou por link fica guardado no aparelho
//    até a pessoa criar conta, e é aplicado sozinho nesse momento.
//
// Nada aqui decide dinheiro: quem paga, quanto e quando é o servidor.

import 'dart:async';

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
      return ResultadoConvite.deMotivo(r is Map ? r['motivo'] as String? : null);
    } catch (e) {
      debugPrint('[Convite] convite_aplicar falhou: $e');
      return ResultadoConvite.erro;
    }
  }
}

/// Quem lê o referrer de instalação da Play Store. Só existe no Android; a
/// implementação a sério está em `convite_referrer_play.dart`.
abstract class LeitorReferrer {
  /// O texto do referrer, ou `null` se não houver. Pode lançar.
  Future<String?> ler();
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
            (() => InterruptoresApp.instance.ligado(InterruptoresApp.conviteLink));

  /// A instância da app. Os testes trocam-na e repõem-na.
  static ConviteEntrada instance = ConviteEntrada();

  final ConviteApi _api;
  final Future<bool> Function() _ligado;

  ConviteApi get api => _api;

  static const _kCodigo = 'bora_app.convite.codigo';
  static const _kOrigem = 'bora_app.convite.origem';
  static const _kLoja = 'bora_app.convite.loja';
  static const _kReferrerLido = 'bora_app.convite.referrer_lido';
  static const _kAparelho = 'bora_app.convite.aparelho';

  /// O convite por link está ligado no painel? Nunca lança.
  Future<bool> ligado() async {
    try {
      return await _ligado().timeout(const Duration(seconds: 6));
    } catch (_) {
      return false;
    }
  }

  /// No arranque da app: lê o código que veio no endereço (web) ou no
  /// referrer da Play Store (Android, lido UMA vez por instalação).
  ///
  /// - sem conta: fica guardado no aparelho até a pessoa criar conta;
  /// - com conta ([temConta]): pede-se logo ao servidor, que é quem decide
  ///   (conta com pedidos entregues não entra; o próprio código também não);
  /// - código sem formato de código: não se guarda nem se pede nada.
  ///
  /// Nunca lança; devolve o que ficou guardado.
  Future<ConvitePendente?> capturarAoArrancar({
    required bool naWeb,
    required TargetPlatform plataforma,
    required bool temConta,
    Uri? url,
    LeitorReferrer? leitor,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      ConviteLido? lido;
      var origem = OrigemConvite.linkWeb;
      if (naWeb) {
        lido = ConviteLido.daUrl(url);
      } else if (plataforma == TargetPlatform.android &&
          leitor != null &&
          prefs.getBool(_kReferrerLido) != true) {
        String? texto;
        try {
          texto = await leitor.ler().timeout(const Duration(seconds: 8));
        } catch (e) {
          // Sem Play Store, sem rede: tenta-se outra vez no próximo arranque.
          debugPrint('[Convite] referrer não se leu: $e');
          return pendente();
        }
        await prefs.setBool(_kReferrerLido, true);
        lido = ConviteLido.doReferrer(texto);
        origem = OrigemConvite.linkAndroid;
      }
      if (lido != null) {
        if (temConta) {
          await _api.aplicar(lido.codigo,
              aparelho: await aparelho(), origem: origem);
        } else {
          await _guardar(prefs, lido, origem);
        }
      }
    } catch (e) {
      debugPrint('[Convite] capturar falhou: $e');
    }
    return pendente();
  }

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
  /// caminho novo e esquece o que estava guardado. Nunca lança.
  Future<ResultadoConvite> aplicarNoRegisto(String codigo,
      {OrigemConvite origem = OrigemConvite.codigo}) async {
    final c = CodigoConvite.normalizar(codigo);
    if (c == null) return ResultadoConvite.codigoInvalido;
    final r = await _api.aplicar(c, aparelho: await aparelho(), origem: origem);
    if (r != ResultadoConvite.erro) await esquecer();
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
