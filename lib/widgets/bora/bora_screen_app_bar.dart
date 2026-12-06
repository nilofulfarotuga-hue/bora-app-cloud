import 'package:flutter/material.dart';

import '../../config/bora_tema.dart';

/// AppBar padronizado Bora para ecrãs internos (back + título + actions).
///
/// - Fundo: gradiente verde Bora (`AppColors.headerGradient`).
/// - Seta voltar, título e ícones de acção: **brancos** (regra de ouro do
///   laranja — só 1 elemento laranja por ecrã, nunca no header).
/// - Usar no slot `appBar:` do Scaffold.
///
/// Exemplo:
/// ```dart
/// Scaffold(
///   appBar: const BoraScreenAppBar(title: 'Enviar Encomenda'),
///   body: ...,
/// );
/// ```
class BoraScreenAppBar extends StatelessWidget implements PreferredSizeWidget {
  const BoraScreenAppBar({
    super.key,
    required this.title,
    this.actions,
    this.bottom,
  });

  final String title;
  final List<Widget>? actions;

  /// Barra de separadores por baixo do titulo (TabBar). Opcional — so o
  /// painel de papeis a usa. Sem isto, um ecra com separadores teria de usar
  /// um `AppBar` cru e perdia o verde da casa.
  final PreferredSizeWidget? bottom;

  @override
  Size get preferredSize => Size.fromHeight(
      kToolbarHeight + (bottom?.preferredSize.height ?? 0));

  @override
  Widget build(BuildContext context) {
    final t = context.tema;
    return AppBar(
      // B4 (2026-06-11): era Colors.transparent + gradiente só no
      // flexibleSpace — quando o flexibleSpace não pinta (DecoratedBox sem
      // child pode colapsar consoante as constraints), o título branco fica
      // sobre o fundo claro do Scaffold (#F0F2EF) = header ilegível
      // (Marcações / Agenda / Sugestões do Robot no build 278). Fundo sólido
      // primary é visualmente IGUAL ao headerGradient ([primary, primary])
      // e garante header verde mesmo que o flexibleSpace falhe.
      backgroundColor: t.barraTopo,
      // M3: impede o tint de scrolled-under de alterar a cor do header.
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      elevation: 0,
      bottom: bottom,
      iconTheme: IconThemeData(color: t.sobreBarraTopo),
      actionsIconTheme: IconThemeData(color: t.sobreBarraTopo),
      title: Text(
        title,
        style: TextStyle(
          color: t.sobreBarraTopo,
          fontWeight: FontWeight.w600,
        ),
      ),
      flexibleSpace: DecoratedBox(
        decoration: BoxDecoration(gradient: t.gradienteTopo),
      ),
      actions: actions,
    );
  }
}
