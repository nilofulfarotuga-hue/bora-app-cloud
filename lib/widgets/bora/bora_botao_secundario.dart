import 'package:flutter/material.dart';

import '../../config/app_spacing.dart';
import '../../config/bora_tema.dart';

/// Botão secundário Bora (nota-90 · B0.1): contorno verde, fundo da própria
/// superfície. Para a ação que acompanha o botão principal ("Agora não",
/// "Ver detalhes"), nunca para a ação que fecha o ecrã.
///
/// Mesma altura (52) e mesmos cantos do [BoraPrimaryButton], para os dois
/// ficarem lado a lado ou empilhados sem desalinhar.
class BoraBotaoSecundario extends StatelessWidget {
  const BoraBotaoSecundario({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.expanded = true,
    this.perigo = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool expanded;

  /// `true` = ação destrutiva (cancelar pedido, apagar): contorno e letra a
  /// vermelho de erro.
  final bool perigo;

  @override
  Widget build(BuildContext context) {
    final t = context.tema;
    final cor = perigo ? t.erro : t.marcaTexto;
    final botao = SizedBox(
      height: 52,
      child: OutlinedButton(
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(
          foregroundColor: cor,
          disabledForegroundColor: t.pedra400,
          side: BorderSide(
            color: onPressed == null ? t.divisorForte : cor,
            width: 1.5,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(t.raioBotao),
          ),
          padding: const EdgeInsets.symmetric(horizontal: Spacing.xxl),
          textStyle: const TextStyle(
            fontFamily: 'Inter',
            fontSize: 16,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.3,
          ),
        ),
        child: Row(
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
    return expanded ? SizedBox(width: double.infinity, child: botao) : botao;
  }
}
