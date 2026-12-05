// nota-90 · Adendo 2 (05/12/2026) — o referrer de instalação da Play Store.
//
// Único sítio que toca no pacote `play_install_referrer` (só Android). O resto
// da app fala com a interface [LeitorReferrer], que os testes trocam por uma
// falsa.

import 'package:play_install_referrer/play_install_referrer.dart';

import 'convite_service.dart';

class LeitorReferrerPlay implements LeitorReferrer {
  const LeitorReferrerPlay();

  @override
  Future<String?> ler() async {
    final detalhes = await PlayInstallReferrer.installReferrer;
    return detalhes.installReferrer;
  }
}
