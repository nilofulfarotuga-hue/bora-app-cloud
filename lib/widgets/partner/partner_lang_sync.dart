import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../l10n/bora_lang.dart';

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
      // Enquanto a conta só guarda 'pt' | 'en', o chinês vive no aparelho: o
      // valor da conta não o apaga.
      if (BoraLang.current == AppLang.zh) return;
      await BoraLang.set(AppLang.deCodigo(lang));
    } catch (_) {
      // Sem rede fica o idioma que o aparelho já tinha — nunca bloqueia o painel.
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Botão PT/EN/中文 do painel do parceiro: muda o idioma já e grava-o na conta
/// (`partner_set_lang`), para o próximo login e para o admin ver.
class PartnerLanguageToggle extends StatelessWidget {
  const PartnerLanguageToggle({super.key});

  static const _nomes = {
    AppLang.pt: ('PT', 'Português'),
    AppLang.en: ('EN', 'English'),
    AppLang.zh: ('中文', '中文'),
  };

  Future<void> _escolher(AppLang lang) async {
    await BoraLang.set(lang);
    try {
      await Supabase.instance.client
          .rpc('partner_set_lang', params: {'p_lang': lang.codigo});
    } catch (_) {
      // A troca vale já neste aparelho mesmo que a gravação falhe.
    }
  }

  @override
  Widget build(BuildContext context) {
    // Um só botão com menu: três pedaços lado a lado apertavam o nome da loja.
    return ValueListenableBuilder<AppLang>(
      valueListenable: BoraLang.notifier,
      builder: (context, atual, _) => Semantics(
        identifier: 'language_toggle',
        child: PopupMenuButton<AppLang>(
          tooltip: 'Idioma · Language · 语言',
          initialValue: atual,
          onSelected: _escolher,
          itemBuilder: (_) => [
            for (final e in _nomes.entries)
              PopupMenuItem(value: e.key, child: Text(e.value.$2)),
          ],
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 12),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _nomes[atual]!.$1,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const Icon(Icons.arrow_drop_down, color: Colors.white, size: 20),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
