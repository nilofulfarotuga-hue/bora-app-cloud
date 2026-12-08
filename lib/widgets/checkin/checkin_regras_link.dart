// lib/widgets/checkin/checkin_regras_link.dart
//
// "Ver regras" do check-in (08/12/2026, missão checkin-niveis): abre a página
// pública com as regras completas (https://boraguarda.com/regras-checkin), que
// o servidor manda em `client_checkin_premios().regras_url`.
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../config/app_colors.dart';
import '../../l10n/tr.dart';

/// Abre [url] no navegador. Devolve `false` se não abriu. Nunca rebenta.
Future<bool> abrirRegrasCheckin(String url) async {
  try {
    return await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  } catch (_) {
    return false;
  }
}

class CheckinRegrasLink extends StatelessWidget {
  const CheckinRegrasLink({super.key, required this.url, this.abrir});

  final String url;

  /// Para os testes; por omissão [abrirRegrasCheckin].
  final Future<bool> Function(String url)? abrir;

  @override
  Widget build(BuildContext context) {
    return TextButton.icon(
      key: const Key('btn_ver_regras_checkin'),
      onPressed: () async {
        final messenger = ScaffoldMessenger.maybeOf(context);
        final ok = await (abrir ?? abrirRegrasCheckin)(url);
        if (!ok) {
          messenger?.showSnackBar(
            SnackBar(content: Text('Não foi possível abrir as regras. Vê em {0}'.trArgs([url]))),
          );
        }
      },
      icon: const Icon(Icons.rule_outlined, size: 16),
      label: Text('Ver regras'.tr),
      style: TextButton.styleFrom(foregroundColor: AppColors.primaryDark),
    );
  }
}
