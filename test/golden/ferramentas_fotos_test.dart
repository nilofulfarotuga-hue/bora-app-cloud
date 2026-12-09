// Fotografias do ecrã Ferramentas (missão ferramentas-bora-2026-12-08) nos 3 tamanhos de ecrã, com as
// ilustrações e a letra Inter verdadeiras. Falha se algum cartão for cortado. PNG em test/golden/_fotos/.
import 'package:bora_app/screens/ferramentas_screen.dart';
import 'package:bora_app/services/ferramentas_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fabrica_de_fotos.dart';

class _Falso extends FerramentasService {
  _Falso() : super(abrirUrl: null);

  @override
  bool get temSessao => true;

  @override
  Future<FerramentasEstado> estado() async => const FerramentasEstado(
      professoraLigada: true, tradutorLigado: true, emDiaLigado: true, professoraRestanteMin: 7, tradutorRestanteMin: 10);
}

void main() {
  setUpAll(() async {
    await carregaFonteInter();
    await carregaFontesSdk();
  });

  for (final tamanho in kTamanhos) {
    testWidgets('ferramentas ${tamanho.$1}', (t) async {
      await fotografaTela(
        t,
        nome: 'ferramentas',
        tela: FerramentasScreen(servico: _Falso()),
        tamanho: tamanho,
        interagir: (t) async {
          // deixa as ilustrações (assets/ferramentas/*.webp) descodificarem antes da fotografia
          await t.runAsync(() async {
            for (final f in ['professora', 'tradutor', 'emdia']) {
              await rootBundle.load('assets/ferramentas/$f.webp');
            }
            for (final e in t.widgetList<Image>(find.byType(Image))) {
              await precacheImage(e.image, t.element(find.byType(FerramentasScreen)));
            }
          });
          await t.pump();
        },
      );
    });
  }
}
