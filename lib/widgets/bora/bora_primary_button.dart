import 'package:flutter/material.dart';

import '../../config/app_colors.dart';
import '../../config/app_spacing.dart';
import '../../config/bora_tema.dart';

/// Botão primário Bora — verde `#1B5E20`, radius 14, altura 52.
///
/// Usar para CTAs principais (Finalizar pedido, Confirmar reserva, Entrar).
/// Para acção secundária usar `OutlinedButton` do theme global.
class BoraPrimaryButton extends StatelessWidget {
  const BoraPrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.loading = false,
    this.expanded = true,
    this.color = AppColors.primary,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool loading;
  final bool expanded;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final t = context.tema;
    // O verde por omissão segue o tema (verde de ação); uma cor pedida à mão
    // por quem chama fica como veio, com a letra branca de sempre.
    final deOmissao = this.color == AppColors.primary;
    final color = deOmissao ? t.acao : this.color;
    final letra = deOmissao ? t.sobreAcao : Colors.white;
    final button = SizedBox(
      height: 52,
      child: ElevatedButton(
        onPressed: loading ? null : onPressed,
        style: ElevatedButton.styleFrom(
          backgroundColor: color,
          foregroundColor: letra,
          disabledBackgroundColor: color.withValues(alpha: 0.5),
          disabledForegroundColor: letra.withValues(alpha: 0.7),
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(t.raioBotao),
          ),
          padding:
              const EdgeInsets.symmetric(horizontal: Spacing.xxl),
          textStyle: const TextStyle(
            fontFamily: 'Inter',
            fontSize: 16,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.3,
          ),
        ),
        child: loading
            ? SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: letra,
                ),
              )
            : Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (icon != null) ...[
                    Icon(icon, size: 20),
                    const SizedBox(width: Spacing.sm),
                  ],
                  Flexible(
                    child: Text(
                      label,
                      overflow: TextOverflow.ellipsis,
                      maxLines: 2,
                      textAlign: TextAlign.center,
                    ),
                  ),
                ],
              ),
      ),
    );
    return expanded ? SizedBox(width: double.infinity, child: button) : button;
  }
}
