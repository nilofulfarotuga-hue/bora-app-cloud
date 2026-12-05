import 'package:flutter/material.dart';

import '../../config/bora_tema.dart';

/// Cartão Bora (nota-90 · B0.1): a superfície onde assenta um bloco de
/// conteúdo. Cor, cantos, sombra, contorno e respiro vêm do tema — é aqui
/// que o visual v2 dá "mais respiro" aos cartões sem cada ecrã ter de saber.
///
/// Com [onTap], o cartão responde ao toque (encolhe para
/// `BoraTema.escalaToque`); com "reduzir movimento" fica só a onda de tinta.
class BoraCartao extends StatefulWidget {
  const BoraCartao({
    super.key,
    required this.child,
    this.onTap,
    this.padding,
    this.cor,
    this.elevado = true,
  });

  final Widget child;
  final VoidCallback? onTap;

  /// Por omissão, `BoraTema.respiroCartao` a toda a volta.
  final EdgeInsetsGeometry? padding;

  /// Por omissão, `BoraTema.superficie`.
  final Color? cor;

  /// `false` = cartão raso (sem sombra), para listas densas.
  final bool elevado;

  @override
  State<BoraCartao> createState() => _BoraCartaoState();
}

class _BoraCartaoState extends State<BoraCartao> {
  bool _premido = false;

  @override
  Widget build(BuildContext context) {
    final t = context.tema;
    final raio = BorderRadius.circular(t.raioLg);
    final semMovimento = MediaQuery.maybeDisableAnimationsOf(context) == true;
    final corpo = Padding(
      padding: widget.padding ?? EdgeInsets.all(t.respiroCartao),
      child: widget.child,
    );
    final cartao = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: raio,
        boxShadow: widget.elevado ? t.sombraCartao : null,
      ),
      child: Material(
        color: widget.cor ?? t.superficie,
        shape: RoundedRectangleBorder(
          borderRadius: raio,
          side: t.contornoCartao == null
              ? BorderSide.none
              : BorderSide(color: t.contornoCartao!),
        ),
        clipBehavior: Clip.antiAlias,
        child: widget.onTap == null
            ? corpo
            : InkWell(
                onTap: widget.onTap,
                onHighlightChanged: (v) {
                  if (v != _premido) setState(() => _premido = v);
                },
                child: corpo,
              ),
      ),
    );
    if (widget.onTap == null) return cartao;
    return AnimatedScale(
      scale: _premido && !semMovimento ? t.escalaToque : 1.0,
      duration: semMovimento ? Duration.zero : const Duration(milliseconds: 120),
      curve: const Cubic(0.23, 1, 0.32, 1),
      child: cartao,
    );
  }
}
