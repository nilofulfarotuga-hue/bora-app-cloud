import 'package:flutter/material.dart';

import '../../config/app_spacing.dart';
import '../../config/bora_tema.dart';
import 'bora_bottom_action_bar.dart';

/// Folha de baixo Bora (nota-90 · B0.1): a superfície que sobe do fundo do
/// ecrã para uma escolha ou uma confirmação.
///
/// O que garante sempre:
///  · cantos de cima e cor do tema, com a pega ao centro;
///  · o conteúdo rola se não couber (ecrã pequeno, letra grande);
///  · folga em baixo para o teclado e para a barra do sistema
///    (`BoraBottomActionBar.folgaInferior`), para o último botão nunca ficar
///    tapado.
///
/// Um erro de quem está na folha mostra-se DENTRO dela, não por trás.
Future<T?> mostrarBoraFolha<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  String? titulo,
  bool fechaAoTocarFora = true,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    isDismissible: fechaAoTocarFora,
    backgroundColor: Colors.transparent,
    barrierColor: BoraTema.of(context).pelicula,
    builder: (ctx) => BoraFolha(titulo: titulo, child: builder(ctx)),
  );
}

/// O corpo da folha. Pode usar-se sozinho dentro de um
/// `showModalBottomSheet` que já exista.
class BoraFolha extends StatelessWidget {
  const BoraFolha({super.key, required this.child, this.titulo});

  final Widget child;
  final String? titulo;

  @override
  Widget build(BuildContext context) {
    final t = context.tema;
    return Material(
      color: t.superficie,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(t.raioXxl)),
        side: t.contornoCartao == null
            ? BorderSide.none
            : BorderSide(color: t.contornoCartao!),
      ),
      clipBehavior: Clip.antiAlias,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          Spacing.xl,
          Spacing.md,
          Spacing.xl,
          BoraBottomActionBar.folgaInferior(context, base: Spacing.xl),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                key: const Key('bora_folha_pega'),
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: t.divisorForte,
                  borderRadius: BorderRadius.circular(t.raioPill),
                ),
              ),
            ),
            const SizedBox(height: Spacing.lg),
            if (titulo != null) ...[
              Semantics(
                header: true,
                child: Text(
                  titulo!,
                  style: TextStyle(
                    color: t.texto,
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    height: 1.2,
                  ),
                ),
              ),
              const SizedBox(height: Spacing.lg),
            ],
            child,
          ],
        ),
      ),
    );
  }
}
