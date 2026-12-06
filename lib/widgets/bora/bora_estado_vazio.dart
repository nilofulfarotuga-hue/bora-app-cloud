import 'package:flutter/material.dart';

import '../../config/app_spacing.dart';
import '../../config/bora_tema.dart';
import 'bora_botao_secundario.dart';
import 'bora_primary_button.dart';

/// Estado vazio ilustrado Bora (nota-90 · B0.1): quando uma lista ou um ecrã
/// não tem nada para mostrar, diz-se o que se passa e o que a pessoa pode
/// fazer a seguir — um ecrã vazio é um convite, não um beco.
///
/// A ilustração é desenhada em código (sem ficheiros): a linha da serra da
/// Guarda ao fundo, com o sol baixo, e o [icon] do assunto por cima, dentro
/// de um disco. Não mexe: é paisagem, não enfeite animado.
class BoraEstadoVazio extends StatelessWidget {
  const BoraEstadoVazio({
    super.key,
    required this.icon,
    required this.titulo,
    this.frase,
    this.acao,
    this.aoTocarAcao,
    this.acaoPrincipal = true,
  });

  final IconData icon;

  /// O que se passa ("Ainda não tens pedidos").
  final String titulo;

  /// O que fazer a seguir, numa frase.
  final String? frase;

  /// Texto do botão. Sem [aoTocarAcao] o botão não aparece.
  final String? acao;
  final VoidCallback? aoTocarAcao;

  /// `false` = botão de contorno (quando o ecrã já tem um botão principal).
  final bool acaoPrincipal;

  @override
  Widget build(BuildContext context) {
    final t = context.tema;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(
            horizontal: Spacing.xxxl, vertical: Spacing.xxl),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ExcludeSemantics(
                child: SizedBox(
                  key: const Key('bora_estado_vazio_ilustracao'),
                  width: 200,
                  height: 132,
                  child: CustomPaint(
                    painter: _SerraPainter(t),
                    child: Align(
                      alignment: const Alignment(0, 0.15),
                      child: Container(
                        width: 72,
                        height: 72,
                        decoration: BoxDecoration(
                          color: t.superficie,
                          shape: BoxShape.circle,
                          boxShadow: t.sombraCartao,
                          border: t.contornoCartao == null
                              ? null
                              : Border.all(color: t.contornoCartao!),
                        ),
                        alignment: Alignment.center,
                        child: Icon(icon, size: 34, color: t.marcaTexto),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: Spacing.xl),
              Text(
                titulo,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: t.texto,
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  height: 1.2,
                ),
              ),
              if (frase != null) ...[
                const SizedBox(height: Spacing.sm),
                Text(
                  frase!,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: t.textoSecundario,
                    fontSize: 15,
                    height: 1.4,
                  ),
                ),
              ],
              if (acao != null && aoTocarAcao != null) ...[
                const SizedBox(height: Spacing.xxl),
                if (acaoPrincipal)
                  BoraPrimaryButton(label: acao!, onPressed: aoTocarAcao)
                else
                  BoraBotaoSecundario(label: acao!, onPressed: aoTocarAcao),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// A serra: duas linhas de monte sobrepostas e um sol baixo. Cores do tema.
class _SerraPainter extends CustomPainter {
  _SerraPainter(this.t);

  final BoraTema t;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    // Sol baixo, atrás do monte de trás.
    canvas.drawCircle(
      Offset(w * 0.74, h * 0.34),
      h * 0.15,
      Paint()..color = t.ouroFundo,
    );

    // Monte de trás (mais claro).
    final tras = Path()
      ..moveTo(0, h)
      ..lineTo(0, h * 0.70)
      ..lineTo(w * 0.20, h * 0.42)
      ..lineTo(w * 0.36, h * 0.60)
      ..lineTo(w * 0.58, h * 0.24)
      ..lineTo(w * 0.80, h * 0.56)
      ..lineTo(w, h * 0.44)
      ..lineTo(w, h)
      ..close();
    canvas.drawPath(tras, Paint()..color = t.pedra200);

    // Monte da frente (verde suave da marca).
    final frente = Path()
      ..moveTo(0, h)
      ..lineTo(0, h * 0.86)
      ..lineTo(w * 0.26, h * 0.62)
      ..lineTo(w * 0.48, h * 0.80)
      ..lineTo(w * 0.70, h * 0.58)
      ..lineTo(w, h * 0.82)
      ..lineTo(w, h)
      ..close();
    canvas.drawPath(frente, Paint()..color = t.marcaSuave);

    // Chão: um traço que assenta a paisagem.
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.06, h - 3, w * 0.88, 3),
        const Radius.circular(2),
      ),
      Paint()..color = t.divisorForte,
    );
  }

  @override
  bool shouldRepaint(_SerraPainter old) => old.t != t;
}
