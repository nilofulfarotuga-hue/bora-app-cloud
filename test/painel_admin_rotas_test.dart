// 27/12/2026: o painel novo mandava '/admin/pedidos', que não existia em main.dart
// ("Página não encontrada" ao tocar num pedido ao vivo). Toda rota do admin que o
// código ou o servidor mandam tem de estar registada.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Rotas que admin_painel_hoje e admin_robo_perguntar devolvem.
const _doServidor = [
  '/admin/casos',
  '/admin/acertos-semana',
  '/admin/pedidos',
  '/admin/marcacoes-por-confirmar',
  '/admin/dinheiro-retido-falta',
  '/admin/autorizacoes',
  '/admin/estafetas',
  '/admin/predio',
  '/admin/parceiros',
];

void main() {
  test('nenhum toque do painel leva a uma rota que não existe', () {
    final main_ = File('lib/main.dart').readAsStringSync();
    final registadas = RegExp(r"'(/admin[a-z0-9/_-]*)'\s*:")
        .allMatches(main_)
        .map((m) => m.group(1)!)
        .toSet();

    final usadas = <String>{..._doServidor};
    final pedido = RegExp(r"pushNamed\(\s*'(/admin[a-z0-9/_-]*)'");
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
      if (!f.path.endsWith('.dart')) continue;
      usadas.addAll(pedido.allMatches(f.readAsStringSync()).map((m) => m.group(1)!));
    }
    // '/admin/orders/<id>' é tratada no onGenerateRoute.
    usadas.removeWhere((r) => r.endsWith('/'));

    expect(usadas.difference(registadas), isEmpty);
  });
}
