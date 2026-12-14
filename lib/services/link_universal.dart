// Links que abrem a app instalada (14/12/2026, link do site do Guarda FC).
//
// O link sem # é https://app.boraguarda.com/l/<rota>?<query>, por exemplo
//   https://app.boraguarda.com/l/loja/guarda-fc-loja?add=…&tam=M
// No iPhone (Universal Links, web/.well-known/apple-app-site-association) e
// no Android (App Links, web/.well-known/assetlinks.json) o sistema entrega-o
// à app, que abre a mesma rota dos links de sempre (/#/loja/<id>?…) já com a
// sessão da pessoa. Sem a app, a web redireciona /l/… para /#/… (index.html).
// Os links antigos com # continuam a funcionar e não se renomeiam.
import 'dart:async';

import 'package:flutter/foundation.dart';

import 'convite_service.dart' show FonteLinks;

const String kHostLinksApp = 'app.boraguarda.com';
const String kPrefixoLinkApp = '/l/';

/// As rotas que um link de fora pode abrir (as do `onGenerateRoute`).
const List<String> _rotasPermitidas = ['/loja/', '/servico/', '/grupo/'];

/// A rota da app (`/loja/<id>?<query>`) que o link pede, ou `null` se não é
/// um link destes.
String? rotaDoLinkApp(Uri uri) {
  if (uri.scheme != 'https' || uri.host != kHostLinksApp) return null;
  if (!uri.path.startsWith(kPrefixoLinkApp)) return null;
  final rota = uri.path.substring(kPrefixoLinkApp.length - 1);
  final permitida = _rotasPermitidas.any((p) => rota.startsWith(p) && rota.length > p.length);
  if (!permitida) return null;
  return uri.hasQuery ? '$rota?${uri.query}' : rota;
}

/// Ouve o link com que a app abriu e os que chegam com ela aberta; cada um
/// válido abre a sua rota com [abrir]. Nunca lança.
StreamSubscription<Uri>? ouvirLinksDaApp({
  required FonteLinks fonte,
  required void Function(String rota) abrir,
}) {
  void tratar(Uri? uri) {
    final rota = uri == null ? null : rotaDoLinkApp(uri);
    if (rota != null) abrir(rota);
  }

  unawaited(Future<void>(() async {
    try {
      tratar(await fonte.inicial());
    } catch (e) {
      debugPrint('[LinkApp] link inicial: $e');
    }
  }));
  try {
    return fonte.novos().listen(tratar, onError: (Object e) => debugPrint('[LinkApp] $e'));
  } catch (e) {
    debugPrint('[LinkApp] ouvir: $e');
    return null;
  }
}
