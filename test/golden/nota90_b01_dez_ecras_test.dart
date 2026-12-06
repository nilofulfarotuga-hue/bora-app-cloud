// nota-90 · B0.1 (05/12/2026) — OS 10 ECRÃS PRINCIPAIS NOS TRÊS VISUAIS.
//
// Fotografa cada um dos 10 ecrãs verdadeiros com:
//   · `v1`        — o visual de sempre (é o que a app mostra com os dois
//                   interruptores desligados);
//   · `v2_claro`  — o visual novo, claro (`feature_visual_v2`);
//   · `v2_escuro` — o visual novo, escuro (`feature_modo_escuro`).
//
// As fotos ficam em test/golden/_fotos/nota90_b01_<ecrã>_<visual>.png — nomes
// novos, nenhuma foto antiga é tocada. Como os outros goldens desta casa, a
// foto é GRAVADA (não comparada ao píxel entre máquinas); o que faz o teste
// falhar é o ecrã rebentar a montar ou estourar o layout.
//
// A foto "antes" (o mesmo ecrã no código de antes da missão) tira-se com
// `nota90_b01_fabrica.dart` a correr numa cópia do código antigo; a comparação
// byte a byte com a `v1` daqui está em
// docs/propostas/nota-90-2026-12-05/b01/.
import 'package:bora_app/config/bora_tema.dart';
import 'package:flutter_test/flutter_test.dart';

import 'nota90_b01_fabrica.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(preparaFabricaB01);

  final visuais = <String, BoraTema>{
    'v1': BoraTema.v1,
    'v2_claro': BoraTema.v2Claro,
    'v2_escuro': BoraTema.v2Escuro,
  };

  for (final ecra in kEcrasB01) {
    for (final visual in visuais.entries) {
      testWidgets('${ecra.nome} — ${visual.key} monta sem rebentar',
          (tester) async {
        final erros = await fotografaEcraB01(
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
