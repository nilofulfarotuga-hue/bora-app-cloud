import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

/// Foto da internet leve (03/12/2026, missão app-leve-sem-fechar, Bloco 4).
///
/// PORQUÊ: o `Image.network` não guarda nada em disco (cada vez que o
/// cartão volta ao ecrã a foto desce outra vez) e descodifica a foto no
/// tamanho original — uma foto de 800×800 ocupa ~2,5 MB de memória mesmo
/// mostrada num quadrado de 52 px. Num Android de 3 GB, a rolar uma loja com
/// centenas de produtos, isso ajudava o sistema a matar a app.
///
/// Aqui: guarda em disco (CachedNetworkImage) e descodifica só no tamanho em
/// que a foto aparece (× densidade do ecrã), com um fundo cinzento leve
/// enquanto carrega. A foto é a mesma — só muda o tamanho em memória.
class FotoRede extends StatelessWidget {
  const FotoRede(
    this.url, {
    super.key,
    this.largura,
    this.altura,
    this.fit = BoxFit.cover,
    this.erro,
    this.aCarregar,
    this.opacidade,
  });

  final String url;

  /// Tamanho em que a foto aparece. Sem ele usa-se o espaço disponível.
  final double? largura;
  final double? altura;
  final BoxFit fit;

  /// O que mostrar se a foto não carregar (por defeito, nada).
  final Widget? erro;

  /// O que mostrar enquanto carrega (por defeito, um fundo cinzento leve).
  final Widget? aCarregar;

  /// 0..1 — para fotos de fundo esbatidas.
  final double? opacidade;

  /// Largura de descodificação em píxeis: o lado maior × densidade, entre 48
  /// e 1080 (uma foto nunca precisa de mais do que a largura de um telemóvel).
  static int larguraEmMemoria(double lado, double densidade) {
    if (!lado.isFinite || lado <= 0) return 600;
    return (lado * densidade).round().clamp(48, 1080);
  }

  @override
  Widget build(BuildContext context) {
    final densidade = MediaQuery.maybeDevicePixelRatioOf(context) ?? 2.0;
    final ladoFixo = math.max(largura ?? 0, altura ?? 0);
    if (ladoFixo > 0) return _foto(larguraEmMemoria(ladoFixo, densidade));
    return LayoutBuilder(
      builder: (context, c) {
        final lado = math.max(
          c.maxWidth.isFinite ? c.maxWidth : 0.0,
          c.maxHeight.isFinite ? c.maxHeight : 0.0,
        );
        return _foto(larguraEmMemoria(lado, densidade));
      },
    );
  }

  Widget _foto(int larguraMemoria) {
    final o = opacidade;
    return CachedNetworkImage(
      imageUrl: url,
      width: largura,
      height: altura,
      fit: fit,
      memCacheWidth: larguraMemoria,
      fadeInDuration: const Duration(milliseconds: 150),
      color: o == null ? null : Colors.white.withValues(alpha: o),
      colorBlendMode: o == null ? null : BlendMode.modulate,
      // Foto de fundo esbatida: sem fundo cinzento por cima da cor da secção.
      placeholder: (_, __) =>
          aCarregar ??
          (o == null
              ? const ColoredBox(color: Color(0xFFF0F0F0))
              : const SizedBox.shrink()),
      errorWidget: (_, __, ___) => erro ?? const SizedBox.shrink(),
    );
  }
}
