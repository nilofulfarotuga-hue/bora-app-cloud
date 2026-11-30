import 'package:flutter/material.dart';

import '../../config/app_colors.dart';
import '../../config/app_spacing.dart';
import '../../l10n/tr.dart';
import '../../models/cleaning_qualidade_models.dart';

/// App do CLIENTE — extras da limpeza, contados em TEMPO ao preço por hora
/// (janelas, forno, frigorífico por dentro, engomar, varanda). Missão limpeza-extras-2026-11-30.
/// Só mostra; o valor que se cobra é o que o servidor devolve (cleaning_booking_set_extras).
class EscolhaExtrasLimpeza extends StatelessWidget {
  const EscolhaExtrasLimpeza({
    super.key,
    required this.catalogo,
    required this.escolhidos,
    required this.centsPorHora,
    required this.onChanged,
  });

  final List<CleaningExtra> catalogo;
  final Set<String> escolhidos;
  final int centsPorHora;
  final ValueChanged<Set<String>> onChanged;

  @override
  Widget build(BuildContext context) {
    if (catalogo.isEmpty) return const SizedBox.shrink();
    final soma = somaExtras(catalogo.where((e) => escolhidos.contains(e.codigo)), centsPorHora);
    return Column(
      key: const Key('limpeza_extras'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Extras (opcional)'.tr, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
        const SizedBox(height: Spacing.xs),
        Text('Contam como tempo a mais, ao mesmo preço por hora.'.tr,
            style: const TextStyle(color: AppColors.textSecondary, fontSize: 12)),
        const SizedBox(height: Spacing.sm),
        Wrap(
          spacing: Spacing.sm,
          runSpacing: Spacing.xs,
          children: [
            for (final e in catalogo)
              FilterChip(
                key: Key('limpeza_extra_${e.codigo}'),
                label: Text('{0} · +{1} · +{2}'.trArgs([e.nome, duracaoCurta(e.minutos), euros(e.cents(centsPorHora))])),
                selected: escolhidos.contains(e.codigo),
                selectedColor: AppColors.primaryLight,
                checkmarkColor: AppColors.primary,
                onSelected: (on) {
                  final novo = {...escolhidos};
                  on ? novo.add(e.codigo) : novo.remove(e.codigo);
                  onChanged(novo);
                },
              ),
          ],
        ),
        if (soma.minutos > 0)
          Padding(
            padding: const EdgeInsets.only(top: Spacing.sm),
            child: Text('Extras: +{0} · +{1} (somados ao total)'.trArgs([duracaoCurta(soma.minutos), euros(soma.cents)]),
                key: const Key('limpeza_extras_soma'),
                style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.primary)),
          ),
      ],
    );
  }
}
