// 04/12/2026 · missão acerto-sem-teste-2026-12-04: a folha do dono diz desde
// quando conta (abertura da empresa, 09/10/2026), vinda do servidor.
import 'package:flutter_test/flutter_test.dart';
import 'package:bora_app/screens/admin/admin_extrato_dono_screen.dart';

void main() {
  test('mostra a data que o servidor devolve', () {
    expect(textoContasDesde('2026-10-09'),
        startsWith('Contas a partir de 09/10/2026'));
  });

  test('sem data do servidor, usa a abertura da sociedade', () {
    expect(textoContasDesde(null), startsWith('Contas a partir de 09/10/2026'));
    expect(textoContasDesde('lixo'), startsWith('Contas a partir de 09/10/2026'));
  });

  test('explica em PT-BR que os registros antigos não se apagam', () {
    expect(textoContasDesde('2026-10-09'), contains('registros'));
    expect(textoContasDesde('2026-10-09'), contains('continuam guardados'));
  });
}
