import 'package:flutter/material.dart';

import '../../config/app_spacing.dart';
import '../../config/bora_tema.dart';

/// O que a etiqueta quer dizer. A cor sai do tema; o texto (e o ícone, se
/// houver) dizem o mesmo, para quem não distingue cores.
enum TomEtiqueta { neutro, marca, sucesso, aviso, erro, info }

/// Etiqueta Bora (nota-90 · B0.1): rótulo curto e parado em cima de um cartão
/// ou de uma linha ("Novo", "Aberto", "Em preparação", "Esgotado"). Não se
/// toca — para escolher usa-se o `BoraChip`.
class BoraEtiqueta extends StatelessWidget {
  const BoraEtiqueta({
    super.key,
    required this.texto,
    this.tom = TomEtiqueta.neutro,
    this.icon,
  });

  final String texto;
  final TomEtiqueta tom;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final t = context.tema;
    final (Color fundo, Color letra) = switch (tom) {
      TomEtiqueta.neutro => (t.pedra200, t.textoSecundario),
      TomEtiqueta.marca => (t.marcaSuave, t.marcaTexto),
      TomEtiqueta.sucesso => (t.sucessoFundo, t.sucessoTexto),
      TomEtiqueta.aviso => (t.avisoFundo, t.avisoTexto),
      TomEtiqueta.erro => (t.erroFundo, t.erroTexto),
      TomEtiqueta.info => (t.infoFundo, t.info),
    };
    return Container(
      padding: const EdgeInsets.symmetric(
          horizontal: Spacing.sm, vertical: Spacing.xs),
      decoration: BoxDecoration(
        color: fundo,
        borderRadius: BorderRadius.circular(t.raioSm),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 14, color: letra),
            const SizedBox(width: Spacing.xs),
          ],
          Flexible(
            child: Text(
              texto,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: letra,
                fontSize: 12,
                fontWeight: FontWeight.w700,
                height: 1.2,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
