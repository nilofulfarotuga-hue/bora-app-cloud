import 'package:flutter/material.dart';

import '../../config/app_spacing.dart';
import '../../config/bora_tema.dart';
import '../../l10n/tr.dart';

/// Carregamento em esqueleto Bora (nota-90 · B0.1): em vez de um círculo a
/// rodar, desenha-se a FORMA do que vai chegar, com um brilho leve a passar.
///
/// Uso: um [BoraEsqueleto] à volta de [BoraOsso]s (blocos com a forma do
/// conteúdo). UM relógio para todos os ossos lá dentro.
///
/// ```dart
/// BoraEsqueleto(
///   child: Column(children: [
///     BoraOsso(altura: 120),                 // a foto
///     SizedBox(height: 12),
///     BoraOsso(largura: 180, altura: 16),    // o título
///   ]),
/// )
/// ```
///
/// Respeita "reduzir movimento" do sistema: o brilho pára e ficam só os
/// blocos. Sem relógio a correr fora de vista: o `TickerMode` do Flutter
/// cala-o quando o ecrã está tapado por outro.
class BoraEsqueleto extends StatefulWidget {
  const BoraEsqueleto({super.key, required this.child});

  final Widget child;

  /// Uma volta do brilho.
  static const Duration volta = Duration(milliseconds: 1400);

  @override
  State<BoraEsqueleto> createState() => _BoraEsqueletoState();
}

class _BoraEsqueletoState extends State<BoraEsqueleto>
    with SingleTickerProviderStateMixin {
  late final AnimationController _relogio =
      AnimationController(vsync: this, duration: BoraEsqueleto.volta);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final parado = MediaQuery.maybeDisableAnimationsOf(context) == true;
    if (parado) {
      _relogio
        ..stop()
        ..value = 0;
    } else if (!_relogio.isAnimating) {
      _relogio.repeat();
    }
  }

  @override
  void dispose() {
    _relogio.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'A carregar'.tr,
      child: ExcludeSemantics(
        child: _EsqueletoEscopo(relogio: _relogio, child: widget.child),
      ),
    );
  }
}

class _EsqueletoEscopo extends InheritedWidget {
  const _EsqueletoEscopo({required this.relogio, required super.child});

  final Animation<double> relogio;

  @override
  bool updateShouldNotify(_EsqueletoEscopo old) => old.relogio != relogio;
}

/// Um bloco do esqueleto. Fora de um [BoraEsqueleto] fica parado.
class BoraOsso extends StatelessWidget {
  const BoraOsso({
    super.key,
    this.largura,
    required this.altura,
    this.raio,
    this.redondo = false,
  });

  /// `null` = ocupa a largura disponível.
  final double? largura;
  final double altura;

  /// Por omissão, `BoraTema.raioSm`.
  final double? raio;

  /// Círculo (fotografia de perfil, ícone).
  final bool redondo;

  @override
  Widget build(BuildContext context) {
    final t = context.tema;
    final relogio =
        context.dependOnInheritedWidgetOfExactType<_EsqueletoEscopo>()?.relogio;
    final forma = redondo
        ? const BoxDecoration(shape: BoxShape.circle)
        : BoxDecoration(borderRadius: BorderRadius.circular(raio ?? t.raioSm));
    Widget bloco(double fase) {
      // O brilho entra pela esquerda e sai pela direita: -1 → 2.
      final x = -1.0 + 3.0 * fase;
      return DecoratedBox(
        decoration: forma.copyWith(
          gradient: LinearGradient(
            begin: Alignment(x - 0.6, 0),
            end: Alignment(x + 0.6, 0),
            colors: [t.esqueleto, t.esqueletoBrilho, t.esqueleto],
          ),
        ),
        child: SizedBox(width: largura, height: altura),
      );
    }

    if (relogio == null) return bloco(0);
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: relogio,
        builder: (_, __) => bloco(relogio.value),
      ),
    );
  }
}

/// O esqueleto mais pedido: [linhas] cartões com foto e duas linhas de texto.
class BoraEsqueletoLista extends StatelessWidget {
  const BoraEsqueletoLista({super.key, this.linhas = 5, this.comFoto = true});

  final int linhas;
  final bool comFoto;

  @override
  Widget build(BuildContext context) {
    final t = context.tema;
    return BoraEsqueleto(
      child: ListView.separated(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(
            Spacing.lg, Spacing.md, Spacing.lg, Spacing.lg),
        itemCount: linhas,
        separatorBuilder: (_, __) => SizedBox(height: t.entreCartoes),
        itemBuilder: (_, __) => Container(
          padding: EdgeInsets.all(t.respiroCartao),
          decoration: BoxDecoration(
            color: t.superficie,
            borderRadius: BorderRadius.circular(t.raioLg),
            border: t.contornoCartao == null
                ? null
                : Border.all(color: t.contornoCartao!),
          ),
          child: Row(
            children: [
              if (comFoto) ...[
                BoraOsso(largura: 56, altura: 56, raio: t.raioMd),
                const SizedBox(width: Spacing.md),
              ],
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    FractionallySizedBox(
                      widthFactor: 0.62,
                      child: BoraOsso(altura: 14),
                    ),
                    SizedBox(height: Spacing.sm),
                    FractionallySizedBox(
                      widthFactor: 0.38,
                      child: BoraOsso(altura: 12),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
