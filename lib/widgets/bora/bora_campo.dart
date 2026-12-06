import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../config/app_spacing.dart';
import '../../config/bora_tema.dart';

/// Campo de texto Bora (nota-90 · B0.1): rótulo por cima (sempre visível,
/// nunca só o texto de exemplo), caixa com os cantos do tema e a mensagem de
/// erro logo por baixo, dentro do ecrã onde a pessoa está.
class BoraCampo extends StatelessWidget {
  const BoraCampo({
    super.key,
    required this.rotulo,
    this.controller,
    this.dica,
    this.erro,
    this.ajuda,
    this.icone,
    this.teclado,
    this.formatadores,
    this.onChanged,
    this.onSubmitted,
    this.linhas = 1,
    this.oculto = false,
    this.ativo = true,
    this.acaoTeclado,
  });

  /// O que se pede ("Telemóvel", "Nome da rua").
  final String rotulo;
  final TextEditingController? controller;

  /// Exemplo dentro da caixa ("912 345 678").
  final String? dica;

  /// Mensagem de erro; `null` = sem erro.
  final String? erro;

  /// Frase de ajuda por baixo (some quando há [erro]).
  final String? ajuda;
  final IconData? icone;
  final TextInputType? teclado;
  final List<TextInputFormatter>? formatadores;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final int linhas;
  final bool oculto;
  final bool ativo;
  final TextInputAction? acaoTeclado;

  @override
  Widget build(BuildContext context) {
    final t = context.tema;
    OutlineInputBorder contorno(Color cor, [double largura = 1]) =>
        OutlineInputBorder(
          borderRadius: BorderRadius.circular(t.raioCampo),
          borderSide: BorderSide(color: cor, width: largura),
        );
    final temErro = erro != null && erro!.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          rotulo,
          style: TextStyle(
            color: t.texto,
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: Spacing.xs + Spacing.xxs),
        TextField(
          controller: controller,
          enabled: ativo,
          keyboardType: teclado,
          inputFormatters: formatadores,
          onChanged: onChanged,
          onSubmitted: onSubmitted,
          maxLines: oculto ? 1 : linhas,
          obscureText: oculto,
          textInputAction: acaoTeclado,
          style: TextStyle(color: t.texto, fontSize: 16),
          cursorColor: t.marcaTexto,
          decoration: InputDecoration(
            hintText: dica,
            hintStyle: TextStyle(color: t.textoSuave, fontSize: 16),
            filled: true,
            fillColor: ativo ? t.superficie : t.superficie2,
            prefixIcon: icone == null
                ? null
                : Icon(icone, color: t.textoSecundario, size: 22),
            contentPadding: const EdgeInsets.symmetric(
                horizontal: Spacing.lg, vertical: Spacing.lg),
            border: contorno(t.divisorForte),
            enabledBorder: contorno(temErro ? t.erro : t.divisorForte),
            disabledBorder: contorno(t.divisor),
            focusedBorder: contorno(temErro ? t.erro : t.marcaTexto, 2),
          ),
        ),
        if (temErro || ajuda != null) ...[
          const SizedBox(height: Spacing.xs + Spacing.xxs),
          Semantics(
            liveRegion: temErro,
            child: Text(
              temErro ? erro! : ajuda!,
              style: TextStyle(
                color: temErro ? t.erro : t.textoSecundario,
                fontSize: 13,
                height: 1.3,
              ),
            ),
          ),
        ],
      ],
    );
  }
}
