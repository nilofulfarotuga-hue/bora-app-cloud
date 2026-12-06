import 'package:flutter/material.dart';

import '../../config/app_spacing.dart';
import '../../config/bora_tema.dart';

/// Linha de lista Bora (nota-90 · B0.1): ícone num círculo suave, título,
/// frase de apoio e o que fica à direita (valor, seta, interruptor).
/// Altura mínima de 56 para o dedo; o texto parte em vez de cortar quando a
/// letra do sistema é grande.
class BoraLinhaLista extends StatelessWidget {
  const BoraLinhaLista({
    super.key,
    required this.titulo,
    this.subtitulo,
    this.icon,
    this.trailing,
    this.onTap,
    this.perigo = false,
  });

  final String titulo;
  final String? subtitulo;
  final IconData? icon;

  /// O que fica à direita. Sem nada e com [onTap], desenha-se a seta.
  final Widget? trailing;
  final VoidCallback? onTap;

  /// `true` = linha destrutiva ("Apagar conta"): título e ícone a vermelho.
  final bool perigo;

  @override
  Widget build(BuildContext context) {
    final t = context.tema;
    final corTitulo = perigo ? t.erro : t.texto;
    final linha = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 56),
      child: Padding(
        padding: const EdgeInsets.symmetric(
            horizontal: Spacing.lg, vertical: Spacing.md),
        child: Row(
          children: [
            if (icon != null) ...[
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: perigo ? t.erroFundo : t.marcaVeu,
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Icon(icon,
                    size: 20, color: perigo ? t.erro : t.marcaTexto),
              ),
              const SizedBox(width: Spacing.md),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    titulo,
                    style: TextStyle(
                      color: corTitulo,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      height: 1.25,
                    ),
                  ),
                  if (subtitulo != null) ...[
                    const SizedBox(height: Spacing.xxs),
                    Text(
                      subtitulo!,
                      style: TextStyle(
                        color: t.textoSecundario,
                        fontSize: 13,
                        height: 1.3,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (trailing != null) ...[
              const SizedBox(width: Spacing.md),
              trailing!,
            ] else if (onTap != null) ...[
              const SizedBox(width: Spacing.sm),
              Icon(Icons.chevron_right, color: t.textoSuave),
            ],
          ],
        ),
      ),
    );
    if (onTap == null) return linha;
    return InkWell(onTap: onTap, child: linha);
  }
}
