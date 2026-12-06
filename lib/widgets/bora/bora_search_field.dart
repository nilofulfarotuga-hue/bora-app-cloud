import 'package:flutter/material.dart';

import '../../config/bora_tema.dart';
import '../../config/app_spacing.dart';

/// Campo de pesquisa Bora — pill branco com ícone magnifier à esquerda.
///
/// Apresentação única (sem border colorido nem fill diferente): alinhado
/// com a referência visual da home.
class BoraSearchField extends StatelessWidget {
  const BoraSearchField({
    super.key,
    required this.hint,
    this.controller,
    this.onChanged,
    this.onSubmitted,
    this.onTap,
    this.readOnly = false,
  });

  final String hint;
  final TextEditingController? controller;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final VoidCallback? onTap;
  final bool readOnly;

  @override
  Widget build(BuildContext context) {
    final t = context.tema;
    return Container(
      height: 52,
      padding: const EdgeInsets.symmetric(horizontal: Spacing.lg),
      decoration: BoxDecoration(
        color: t.superficie2,
        borderRadius: BorderRadius.circular(Radii.pill),
        border: Border.all(color: t.divisor),
      ),
      child: Row(
        children: [
          Icon(
            Icons.search,
            color: t.textoSecundario,
            size: 22,
          ),
          const SizedBox(width: Spacing.sm),
          Expanded(
            child: TextField(
              controller: controller,
              onChanged: onChanged,
              onSubmitted: onSubmitted,
              onTap: onTap,
              readOnly: readOnly,
              decoration: InputDecoration(
                hintText: hint,
                hintStyle: TextStyle(
                  color: t.textoSuave,
                  fontSize: 15,
                  fontWeight: FontWeight.w400,
                ),
                border: InputBorder.none,
                isDense: true,
              ),
              style: TextStyle(
                color: t.texto,
                fontSize: 15,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
