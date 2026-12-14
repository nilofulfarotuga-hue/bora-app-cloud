// Links sem # que abrem a app instalada (14/12/2026, site do Guarda FC).
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:bora_app/services/convite_service.dart' show FonteLinks;
import 'package:bora_app/services/link_universal.dart';
import 'package:flutter_test/flutter_test.dart';

class _Fonte implements FonteLinks {
  _Fonte(this._inicial);
  final Uri? _inicial;
  final StreamController<Uri> c = StreamController<Uri>();
  @override
  Future<Uri?> inicial() async => _inicial;
  @override
  Stream<Uri> novos() => c.stream;
}

void main() {
  test('o link /l/loja/<id>?… dá a rota da loja com a query inteira', () {
    final u = Uri.parse(
        'https://app.boraguarda.com/l/loja/guarda-fc-loja?add=gfc-camisola-principal-2026-27&kit=principal&tam=M&nome=SILVA&num=7&qtd=1');
    expect(rotaDoLinkApp(u),
        '/loja/guarda-fc-loja?add=gfc-camisola-principal-2026-27&kit=principal&tam=M&nome=SILVA&num=7&qtd=1');
    expect(rotaDoLinkApp(Uri.parse('https://app.boraguarda.com/l/loja/ovos')), '/loja/ovos');
    expect(rotaDoLinkApp(Uri.parse('https://app.boraguarda.com/l/servico/barbearia-x')), '/servico/barbearia-x');
  });

  test('outros links não abrem nada', () {
    for (final s in [
      'https://app.boraguarda.com/#/loja/guarda-fc-loja', // o antigo com # é da web
      'https://app.boraguarda.com/l/',
      'https://app.boraguarda.com/l/loja/',
      'https://app.boraguarda.com/l/admin/orders/1', // só loja/serviço/grupo
      'https://outro.pt/l/loja/x',
      'http://app.boraguarda.com/l/loja/x',
      'pt.boraapp.bora://convite/ABC',
    ]) {
      expect(rotaDoLinkApp(Uri.parse(s)), isNull, reason: s);
    }
  });

  test('abre o link com que a app arrancou e os que chegam depois', () async {
    final f = _Fonte(Uri.parse('https://app.boraguarda.com/l/loja/guarda-fc-loja?add=x&tam=M'));
    final abertas = <String>[];
    final sub = ouvirLinksDaApp(fonte: f, abrir: abertas.add);
    await Future<void>.delayed(Duration.zero);
    f.c.add(Uri.parse('pt.boraapp.bora://convite/ABC'));
    f.c.add(Uri.parse('https://app.boraguarda.com/l/loja/ovos'));
    await Future<void>.delayed(Duration.zero);
    expect(abertas, ['/loja/guarda-fc-loja?add=x&tam=M', '/loja/ovos']);
    await sub?.cancel();
  });

  test('o ficheiro da Apple e o _headers servem os links como JSON', () {
    final aasa = jsonDecode(File('web/.well-known/apple-app-site-association').readAsStringSync()) as Map;
    final d = (aasa['applinks']['details'] as List).single as Map;
    expect(d['appIDs'], ['6ZS4ZU3L5P.pt.boraapp.bora']);
    expect(d['paths'], ['/l/*']);
    final headers = File('web/_headers').readAsStringSync();
    expect(headers, contains('/.well-known/apple-app-site-association\n  Content-Type: application/json'));
    expect(headers, contains('/.well-known/assetlinks.json\n  Content-Type: application/json'));
    final manifesto = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    expect(manifesto, contains('android:host="app.boraguarda.com" android:pathPrefix="/l/"'));
    expect(File('ios/Runner/Runner.entitlements').readAsStringSync(), contains('applinks:app.boraguarda.com'));
  });
}
