import 'package:flutter/material.dart';

import '../config/app_colors.dart';
import '../l10n/bora_lang.dart';


/// Alternador de idioma "PT | EN" do app cliente.
///
/// Pensado para o slot `actions` da [BoraAppBar] (header verde), por isso a
/// variante clara é a predefinida: pastilha branca translúcida, com o idioma
/// activo a cheio. Não usa laranja de propósito — o acento laranja está
/// reservado à acção principal de cada ecrã (regra "1 laranja por ecrã").
class LanguageToggle extends StatelessWidget {
  const LanguageToggle({super.key, this.onDark = true, this.onChanged, this.comChines = false});

  /// Chamado depois de mudar o idioma (o painel do parceiro grava-o na conta).
  final ValueChanged<AppLang>? onChanged;

  /// Junta o botão "中文" (só na entrada e no painel do parceiro). Com três
  /// idiomas cada pedaço é um botão; com dois, o toque alterna como sempre.
  final bool comChines;

  Future<void> _escolher(AppLang l) async {
    await BoraLang.set(l);
    onChanged?.call(l);
  }

  /// True quando assenta sobre o header verde (predefinição).
  /// False para fundos claros — ex.: uma linha do ecrã de perfil.
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    final base = onDark ? Colors.white : AppColors.primary;
    return ValueListenableBuilder<AppLang>(
      valueListenable: BoraLang.notifier,
      builder: (context, lang, _) {
        return Semantics(
          // Identificador estável para testes E2E — não muda com o idioma.
          identifier: 'language_toggle',
          button: !comChines,
          label: comChines
              ? null
              : lang == AppLang.en
              ? 'Language: English. Tap to switch to Portuguese.'
              : 'Idioma: português. Toca para mudar para inglês.',
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(999),
                onTap: comChines
                    ? null
                    : () async {
                        await BoraLang.toggle();
                        onChanged?.call(BoraLang.current);
                      },
                child: Container(
                  padding: const EdgeInsets.all(2),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: base.withValues(alpha: 0.55)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _Seg(
                        text: 'PT',
                        onTap: comChines ? () => _escolher(AppLang.pt) : null,
                        active: lang == AppLang.pt,
                        base: base,
                        onDark: onDark,
                      ),
                      _Seg(
                        text: 'EN',
                        onTap: comChines ? () => _escolher(AppLang.en) : null,
                        active: lang == AppLang.en,
                        base: base,
                        onDark: onDark,
                      ),
                      if (comChines)
                        _Seg(
                          text: '中文',
                          onTap: () => _escolher(AppLang.zh),
                          active: lang == AppLang.zh,
                          base: base,
                          onDark: onDark,
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _Seg extends StatelessWidget {
  const _Seg({
    required this.text,
    required this.active,
    required this.base,
    required this.onDark,
    this.onTap,
  });

  final VoidCallback? onTap;

  final String text;
  final bool active;
  final Color base;
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    final pedaco = AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      padding: EdgeInsets.symmetric(
          horizontal: 8, vertical: onTap == null ? 3 : 7),
      decoration: BoxDecoration(
        color: active ? base : Colors.transparent,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11,
          height: 1.1,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.2,
          color: active
              ? (onDark ? AppColors.primary : Colors.white)
              : base.withValues(alpha: 0.85),
        ),
      ),
    );
    if (onTap == null) return pedaco;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: pedaco,
    );
  }
}
