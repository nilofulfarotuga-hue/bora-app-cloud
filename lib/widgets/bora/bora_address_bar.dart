import 'package:flutter/material.dart';

import '../../config/bora_tema.dart';
import '../../config/app_spacing.dart';

/// Barra de morada Bora — card branco com pin verde + morada em 2 linhas.
///
/// Padrão da home do cliente: "Entrega em" + rua/cidade. Toque abre selector.
///
/// `onHeader: true` adiciona uma border 1px subtil para destacar contra
/// fundos verdes (ex.: quando colocado dentro do gradient header). Sombra
/// `shadowSm` sempre activa (subtil em ambos os contextos).
class BoraAddressBar extends StatelessWidget {
  const BoraAddressBar({
    super.key,
    required this.label,
    required this.address,
    this.onTap,
    this.onHeader = false,
  });

  /// Prefixo (e.g. "Entrega em", "Recolha em").
  final String label;

  /// Endereço principal formatado.
  final String address;

  final VoidCallback? onTap;

  /// True quando renderizado sobre o header verde — adiciona border subtil.
  final bool onHeader;

  @override
  Widget build(BuildContext context) {
    final t = context.tema;
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(t.raioLg),
        boxShadow: t.sombraSm,
      ),
      child: Material(
        color: t.superficie,
        borderRadius: BorderRadius.circular(t.raioLg),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(t.raioLg),
          child: Container(
            padding: const EdgeInsets.symmetric(
              horizontal: Spacing.lg,
              vertical: Spacing.md,
            ),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(t.raioLg),
              border: onHeader ? Border.all(color: t.divisor) : null,
            ),
            child: Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: t.marcaVeu,
                    shape: BoxShape.circle,
                  ),
                  alignment: Alignment.center,
                  child: Icon(
                    Icons.location_on,
                    color: t.marcaTexto,
                    size: 20,
                  ),
                ),
                const SizedBox(width: Spacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        style: TextStyle(
                          color: t.textoSecundario,
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        address,
                        style: TextStyle(
                          color: t.texto,
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                if (onTap != null)
                  Icon(
                    Icons.chevron_right,
                    color: t.textoSecundario,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
