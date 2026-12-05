import 'package:flutter/material.dart';

import '../../config/bora_tema.dart';
import '../../config/app_spacing.dart';

class BoraEmptyPlaceholder extends StatelessWidget {
  const BoraEmptyPlaceholder({
    super.key,
    required this.icon,
    required this.title,
    this.message,
  });

  final IconData icon;
  final String title;
  final String? message;

  @override
  Widget build(BuildContext context) {
    final t = context.tema;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.all(Spacing.xxl),
            decoration: BoxDecoration(
              color: t.marca.withValues(alpha: 0.08),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 56, color: t.marcaTexto),
          ),
          const SizedBox(height: Spacing.xl),
          Text(
            title,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: t.texto,
            ),
            textAlign: TextAlign.center,
          ),
          if (message != null) ...[
            const SizedBox(height: Spacing.sm),
            Text(
              message!,
              style: TextStyle(
                fontSize: 14,
                color: t.textoSecundario,
                height: 1.4,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ],
      ),
    );
  }
}
