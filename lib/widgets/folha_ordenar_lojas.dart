import 'package:flutter/material.dart';

import '../config/app_colors.dart';
import '../config/app_spacing.dart';
import '../l10n/tr.dart';
import '../models/ordem_lojas.dart';

/// Nome de cada ordem, como o cliente o lê (nota-90-2026-12-05, bloco B7).
String rotuloOrdemLojas(OrdemLojas ordem) {
  switch (ordem) {
    case OrdemLojas.maisPerto:
      return 'Mais perto'.tr;
    case OrdemLojas.maisRapido:
      return 'Mais rápido'.tr;
    case OrdemLojas.maisBarato:
      return 'Mais barato'.tr;
    case OrdemLojas.melhorNota:
      return 'Melhor nota'.tr;
    case OrdemLojas.maisPedidos:
      return 'Mais pedidos'.tr;
    case OrdemLojas.recomendadas:
      return 'Recomendadas'.tr;
  }
}

/// A linha pequena que diz o que cada ordem faz.
String explicacaoOrdemLojas(OrdemLojas ordem) {
  switch (ordem) {
    case OrdemLojas.maisPerto:
      return 'As lojas mais próximas de ti primeiro'.tr;
    case OrdemLojas.maisRapido:
      return 'Menos tempo de espera até à tua porta'.tr;
    case OrdemLojas.maisBarato:
      return 'Taxa de entrega mais baixa primeiro'.tr;
    case OrdemLojas.melhorNota:
      return 'As mais bem avaliadas por quem já pediu'.tr;
    case OrdemLojas.maisPedidos:
      return 'As que a Guarda mais pede'.tr;
    case OrdemLojas.recomendadas:
      return 'Parceiros do Bora primeiro'.tr;
  }
}

// Os mesmos ícones que o cartão da loja usa para cada dado.
IconData _iconeOrdemLojas(OrdemLojas ordem) {
  switch (ordem) {
    case OrdemLojas.maisPerto:
      return Icons.place_outlined;
    case OrdemLojas.maisRapido:
      return Icons.schedule;
    case OrdemLojas.maisBarato:
      return Icons.delivery_dining;
    case OrdemLojas.melhorNota:
      return Icons.star_outline_rounded;
    case OrdemLojas.maisPedidos:
      return Icons.local_fire_department_outlined;
    case OrdemLojas.recomendadas:
      return Icons.handshake_outlined;
  }
}

/// Folha "Ordenar por": uma linha por ordem, um toque escolhe e fecha.
/// Devolve a ordem tocada, ou null se a pessoa fechou sem escolher.
Future<OrdemLojas?> mostrarFolhaOrdenarLojas(
  BuildContext context, {
  required OrdemLojas atual,
  required List<OrdemLojas> opcoes,
}) {
  return showModalBottomSheet<OrdemLojas>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheetCtx) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: Spacing.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  Spacing.lg, 0, Spacing.lg, Spacing.sm),
              child: Text(
                'Ordenar por'.tr,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
            for (final ordem in opcoes)
              _LinhaOrdem(
                ordem: ordem,
                escolhida: ordem == atual,
                onTap: () => Navigator.of(sheetCtx).pop(ordem),
              ),
          ],
        ),
      ),
    ),
  );
}

class _LinhaOrdem extends StatelessWidget {
  const _LinhaOrdem({
    required this.ordem,
    required this.escolhida,
    required this.onTap,
  });

  final OrdemLojas ordem;
  final bool escolhida;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: escolhida,
      child: InkWell(
        key: Key('ordem_${ordem.chave}'),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 60),
          child: Padding(
            padding: const EdgeInsets.symmetric(
                horizontal: Spacing.lg, vertical: Spacing.sm),
            child: Row(
              children: [
                Icon(
                  _iconeOrdemLojas(ordem),
                  size: 24,
                  color: escolhida ? AppColors.primary : AppColors.textSecondary,
                ),
                const SizedBox(width: Spacing.md),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        rotuloOrdemLojas(ordem),
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight:
                              escolhida ? FontWeight.w700 : FontWeight.w600,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: Spacing.xxs),
                      Text(
                        explicacaoOrdemLojas(ordem),
                        style: const TextStyle(
                          fontSize: 13,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                if (escolhida)
                  const Icon(Icons.check_circle,
                      size: 24, color: AppColors.primary),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
