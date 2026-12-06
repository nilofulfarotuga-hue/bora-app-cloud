import 'package:flutter/material.dart';

import '../../config/app_spacing.dart';
import '../../config/bora_tema.dart';

/// Chip Bora (nota-90 · B0.1): uma opção que se liga e desliga com um toque
/// (filtro, escolha rápida). Ligado: tinta verde suave e letra verde, com um
/// visto — a cor nunca é o único sinal. Altura de toque de 44.
class BoraChip extends StatelessWidget {
  const BoraChip({
    super.key,
    required this.label,
    required this.selecionado,
    required this.onTap,
    this.icon,
  });

  final String label;
  final bool selecionado;
  final VoidCallback? onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final t = context.tema;
    final cor = selecionado ? t.marcaTexto : t.texto;
    return Semantics(
      button: true,
      selected: selecionado,
      child: Material(
        color: selecionado ? t.marcaSuave : t.superficie,
        shape: StadiumBorder(
          side: BorderSide(color: selecionado ? t.marcaTexto : t.divisorForte),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: Spacing.lg),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (selecionado) ...[
                    Icon(Icons.check_rounded, size: 18, color: cor),
                    const SizedBox(width: Spacing.xs),
                  ] else if (icon != null) ...[
                    Icon(icon, size: 18, color: t.textoSecundario),
                    const SizedBox(width: Spacing.xs),
                  ],
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: cor,
                        fontSize: 14,
                        fontWeight:
                            selecionado ? FontWeight.w700 : FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
