import 'package:flutter/material.dart';

import '../config/app_colors.dart';
import '../l10n/tr.dart';
import '../models/partner_product.dart';

/// Prato do dia (21/12/2026): os 7 dias da semana como botões. Nenhum
/// marcado = o produto pede-se todos os dias (o normal). 1 = segunda … 7 =
/// domingo. Usado no formulário do produto do parceiro e no painel admin.
class DiasSemanaSeletor extends StatelessWidget {
  const DiasSemanaSeletor({
    super.key,
    required this.dias,
    required this.aoMudar,
    this.titulo = 'Dias em que se pede',
    this.ajuda =
        'Para pratos do dia. Sem nenhum dia marcado, pede-se todos os dias.',
  });

  final List<int> dias;
  final ValueChanged<List<int>> aoMudar;
  final String titulo;
  final String ajuda;

  void _trocar(int dia) {
    final novo = {...dias};
    if (!novo.remove(dia)) novo.add(dia);
    aoMudar(novo.toList()..sort());
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(titulo.tr, style: tema.titleSmall),
        const SizedBox(height: 4),
        Text(ajuda.tr, style: tema.bodySmall),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (var d = 1; d <= 7; d++)
              FilterChip(
                key: Key('dia-semana-$d'),
                label: Text(kDiasSemanaCurtos[d - 1].tr),
                selected: dias.contains(d),
                selectedColor: AppColors.primary.withValues(alpha: 0.18),
                checkmarkColor: AppColors.primary,
                onSelected: (_) => _trocar(d),
              ),
          ],
        ),
      ],
    );
  }
}
