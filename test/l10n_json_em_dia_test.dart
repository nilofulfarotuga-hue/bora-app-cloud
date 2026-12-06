// nota-90 (achado-3, 05/12/2026): o dicionário da app tem de ser igual aos JSON.
//
// Cicatriz: durante meses acrescentaram-se pares à mão em `lib/l10n/strings_en.dart`.
// A 05/12 havia 700 frases só lá. Quem corresse o gerador
// (`python tool/l10n/gerar_dicionario.py --write`) apagava-as sem aviso, e ainda
// deitava fora 629 frases traduzidas por variável (`etiqueta.tr`), 463 delas vivas.
//
// Regra: um par novo entra num ficheiro de `tool/l10n/traducoes/` e o dicionário
// gera-se. Este teste chumba se alguém voltar a escrever no `.dart` à mão (ou se
// esquecer de gerar depois de mexer num JSON).
import 'dart:convert';
import 'dart:io';

import 'package:bora_app/l10n/strings_en.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('strings_en.dart é igual à soma dos JSON de tool/l10n/traducoes', () {
    final pasta = Directory('tool/l10n/traducoes');
    final ficheiros = pasta
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.json'))
        .toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    expect(ficheiros, isNotEmpty);

    // Pela mesma ordem do gerador: o ficheiro que vem depois ganha.
    final dosJson = <String, String>{};
    for (final f in ficheiros) {
      final m = jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
      m.forEach((k, v) => dosJson[k] = v as String);
    }

    final soNoDart =
        kStringsEn.keys.where((k) => !dosJson.containsKey(k)).toList();
    final soNosJson =
        dosJson.keys.where((k) => !kStringsEn.containsKey(k)).toList();
    final diferentes = kStringsEn.keys
        .where((k) => dosJson.containsKey(k) && dosJson[k] != kStringsEn[k])
        .toList();

    const comoResolver =
        'Põe o par num ficheiro de tool/l10n/traducoes/ e corre '
        '`python tool/l10n/gerar_dicionario.py --write`.';
    expect(soNoDart, isEmpty,
        reason: 'Pares escritos à mão no strings_en.dart. $comoResolver');
    expect(soNosJson, isEmpty,
        reason: 'Pares nos JSON que ainda não foram gerados. $comoResolver');
    expect(diferentes, isEmpty,
        reason: 'O inglês do .dart não é o do JSON. $comoResolver');
  });
}
