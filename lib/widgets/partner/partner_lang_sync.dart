import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../l10n/bora_lang.dart';
import '../language_toggle.dart';

/// Idioma do painel do parceiro, gravado POR CONTA (missão
/// jyosmi-parceiro-2026-12-02: o dono do Jyosmi Sushi fala inglês).
///
/// A escolha vive em `restaurants.partner_lang` ('pt' | 'en' | 'zh') e muda pelo
/// botão PT/EN/中文 da barra do painel ([PartnerLanguageToggle]) ou pelo admin.
/// Ao entrar no painel lê-se a escolha da loja e aplica-se ao aparelho
/// ([BoraLang.set]), por isso vale no Android, no iPhone e na web, e segue o
/// parceiro se ele entrar noutro telemóvel. O resto da app continua em
/// português por defeito: só muda quem carrega no botão.
class PartnerLangSync extends StatefulWidget {
  const PartnerLangSync({super.key, required this.restaurantId, required this.child});

  final String restaurantId;
  final Widget child;

  @override
  State<PartnerLangSync> createState() => _PartnerLangSyncState();
}

class _PartnerLangSyncState extends State<PartnerLangSync> {
  /// Lojas já aplicadas nesta sessão: se o parceiro carregar no botão depois,
  /// a escolha dele ganha e não se volta a ler.
  static final Set<String> _aplicadas = <String>{};

  @override
  void initState() {
    super.initState();
    _aplicar();
  }

  Future<void> _aplicar() async {
    if (_aplicadas.contains(widget.restaurantId)) return;
    _aplicadas.add(widget.restaurantId);
    try {
      final row = await Supabase.instance.client
          .from('restaurants')
          .select('partner_lang')
          .eq('id', widget.restaurantId)
          .maybeSingle();
      final lang = row?['partner_lang'] as String?;
      if (lang == null) return;
      // Enquanto a conta só guarda 'pt' | 'en', o 'pt' é também o valor de
      // origem: não apaga o chinês escolhido neste aparelho.
      if (lang == 'pt' && BoraLang.current == AppLang.zh) return;
      await BoraLang.set(AppLang.deCodigo(lang));
    } catch (_) {
      // Sem rede fica o idioma que o aparelho já tinha — nunca bloqueia o painel.
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Botão PT/EN do painel do parceiro: muda o idioma já e grava-o na conta
/// (`partner_set_lang`), para o próximo login e para o admin ver.
class PartnerLanguageToggle extends StatelessWidget {
  const PartnerLanguageToggle({super.key});

  @override
  Widget build(BuildContext context) {
    return LanguageToggle(
      comChines: true,
      onChanged: (lang) async {
        try {
          await Supabase.instance.client.rpc('partner_set_lang',
              params: {'p_lang': lang.codigo});
        } catch (_) {
          // A troca vale já neste aparelho mesmo que a gravação falhe.
        }
      },
    );
  }
}
