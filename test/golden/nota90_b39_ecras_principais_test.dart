// nota-90 · B39 (07/12/2026) — MAIS ECRÃS PRINCIPAIS NOS TRÊS VISUAIS.
//
// Igual à B0.1 (`nota90_b01_dez_ecras_test.dart`), com outros ecrãs: 7 do
// estafeta, 6 do parceiro e 6 do cliente que a B0.1 não fotografa. Cada um é
// fotografado em `v1`, `v2_claro` e `v2_escuro`, e a foto fica em
// test/golden/_fotos/nota90_b39_<ecrã>_<visual>.png (nomes novos).
//
// A foto é GRAVADA, não comparada ao píxel; o teste falha se o ecrã rebentar
// a montar ou estourar o layout.
import 'package:bora_app/config/bora_tema.dart';
import 'package:flutter_test/flutter_test.dart';

import 'nota90_b39_fabrica.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(preparaFabricaB01);

  final visuais = <String, BoraTema>{
    'v1': BoraTema.v1,
    'v2_claro': BoraTema.v2Claro,
    'v2_escuro': BoraTema.v2Escuro,
  };

  for (final ecra in kEcrasB39) {
    for (final visual in visuais.entries) {
      testWidgets('${ecra.nome} — ${visual.key} monta sem rebentar',
          (tester) async {
        final erros = await fotografaEcraB39(
          tester,
          ecra: ecra,
          tema: temaDados(visual.value),
          sufixo: visual.key,
        );
        expect(erros, isEmpty,
            reason: '${ecra.nome} (${visual.key}) lançou: $erros');
      });
    }
  }
}
