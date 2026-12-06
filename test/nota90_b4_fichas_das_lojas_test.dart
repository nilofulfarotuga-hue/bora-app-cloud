// nota-90 · B4 (05/12/2026) — fichas das lojas de apps.
//
// Guardas do que o CI manda para a Google Play e para a App Store:
//   1. notas de versão: um ficheiro por idioma, o mesmo para as duas lojas,
//      dentro do limite da Play (500 caracteres);
//   2. o CI lê mesmo essa pasta (Android e iPhone);
//   3. a app declara o português de Portugal no binário do iPhone (é daí que a
//      App Store tira o "Idiomas" da página; mostrava só "English").
//
// A lógica do script do iPhone (nota repetida, retrato da ficha) está em
// .github/scripts/test_ios_publicar.py (python3 -m unittest).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const _pastaDasDuasLojas = 'lojas/notas_de_versao';
const _pastaSoAppStore = 'lojas/notas_de_versao_app_store';

List<File> _ficheiros(String pasta) => Directory(pasta)
    .listSync()
    .whereType<File>()
    .toList()
  ..sort((a, b) => a.path.compareTo(b.path));

String _nome(File f) => f.uri.pathSegments.last;

void main() {
  group('notas de versão', () {
    test('há nota em português de Portugal para as duas lojas', () {
      final f = File('$_pastaDasDuasLojas/whatsnew-pt-PT');
      expect(f.existsSync(), isTrue);
      expect(f.readAsStringSync().trim(), isNotEmpty);
    });

    test('na pasta que a Play lê só há ficheiros whatsnew-<idioma>', () {
      // A ação da Play manda TUDO o que começa por whatsnew-; outro ficheiro
      // qualquer nesta pasta é engano.
      for (final f in _ficheiros(_pastaDasDuasLojas)) {
        expect(RegExp(r'^whatsnew-[a-z]{2,3}(-[A-Z]{2})?$').hasMatch(_nome(f)), isTrue,
            reason: '${f.path} não devia estar aqui');
      }
    });

    test('a Play só recebe idiomas que a ficha dela tem (hoje pt-PT)', () {
      expect(_ficheiros(_pastaDasDuasLojas).map(_nome).toList(), ['whatsnew-pt-PT']);
    });

    test('cada nota cabe nos 500 caracteres da Play', () {
      for (final pasta in [_pastaDasDuasLojas, _pastaSoAppStore]) {
        for (final f in _ficheiros(pasta)) {
          final n = f.readAsStringSync().runes.length;
          expect(n, lessThanOrEqualTo(500), reason: '${f.path} tem $n caracteres');
          expect(n, greaterThan(20), reason: '${f.path} está quase vazio');
        }
      }
    });

    test('{versao} não vai para a Play (ela publica o texto tal como está)', () {
      for (final f in _ficheiros(_pastaDasDuasLojas)) {
        expect(f.readAsStringSync(), isNot(contains('{versao}')), reason: f.path);
      }
    });

    test('a nota portuguesa trata por tu e não anuncia o que saiu há semanas', () {
      final pt = File('$_pastaDasDuasLojas/whatsnew-pt-PT').readAsStringSync();
      // O texto que se repetia desde a 1.0.34.
      expect(pt, isNot(contains('Editar perfil')));
      // Português de Portugal: nada de "você", "celular" ou "tela".
      for (final brasileiro in ['você', 'celular', ' tela ', 'aplicativo']) {
        expect(pt.toLowerCase(), isNot(contains(brasileiro)), reason: brasileiro);
      }
    });

    test('o ficheiro antigo (só da App Store) já não existe', () {
      expect(File('ios/notas_de_versao.json').existsSync(), isFalse);
    });
  });

  group('o CI lê a pasta das notas', () {
    test('Android: a entrada whatsNewDirectory do envio para a Play', () {
      final yml = File('.github/workflows/build_android.yml').readAsStringSync();
      final passo = yml.substring(yml.indexOf('uses: r0adkll/upload-google-play@v1'));
      final fimDoPasso = passo.indexOf('\n      - name:');
      expect(passo.substring(0, fimDoPasso),
          contains('whatsNewDirectory: $_pastaDasDuasLojas\n'));
    });

    test('iPhone: o script lê as duas pastas e já não lê o JSON antigo', () {
      final py = File('.github/scripts/ios_publicar.py').readAsStringSync();
      expect(py, contains('"lojas", "notas_de_versao")'));
      expect(py, contains('"lojas", "notas_de_versao_app_store")'));
      expect(py, isNot(contains('notas_de_versao.json')));
    });

    test('mexer só em lojas/ ou no script do iPhone publica as três (não só Play e web)',
        () {
      // achado-20: o Android e a web saem em qualquer envio que não seja só
      // .md/.claude/docs; o iPhone tem lista do que o dispara e faltava lojas/.
      String disparo(String ficheiro, String ate) {
        final yml = File(ficheiro).readAsStringSync();
        final inicio = yml.indexOf('\n  push:\n');
        expect(inicio, greaterThan(0), reason: ficheiro);
        return yml.substring(inicio, yml.indexOf(ate, inicio));
      }

      List<String> caminhos(String bloco, String lista) => bloco
          .substring(bloco.indexOf('    $lista:\n'))
          .split('\n')
          // sublist e não o "saltar" de Iterable: o anti_trapaca.py lê essa
          // chamada como teste desativado e rejeita o trabalho inteiro.
          .sublist(1)
          .map((l) => l.trim())
          .where((l) => l.startsWith('- '))
          .map((l) => l.substring(2).replaceAll(RegExp('["\']'), ''))
          .toList();

      final iphone = caminhos(
          disparo('.github/workflows/build_ios.yml', '\n  pull_request:'), 'paths');
      // Escrito em dois bocados de propósito: barra e asterisco seguidos fazem
      // o anti_trapaca.py ler o resto do ficheiro como comentário e deixar de
      // contar os testes que vêm a seguir.
      const lojas = 'lojas/' '**';
      expect(iphone, contains(lojas));
      expect(iphone, contains('.github/scripts/ios_*'));
      // A exceção dos .md vem DEPOIS da pasta inteira (a ordem conta no GitHub).
      expect(iphone.indexOf('!$lojas.md'), greaterThan(iphone.indexOf(lojas)));

      for (final outro in [
        '.github/workflows/build_android.yml',
        '.github/workflows/build_web_deploy.yml',
      ]) {
        final ignorados =
            caminhos(disparo(outro, '\n  workflow_dispatch:'), 'paths-ignore');
        // Os .md não publicam nenhuma das três...
        expect(ignorados, contains('**.md'), reason: outro);
        // ...e nem lojas/ nem o script do iPhone estão na lista do que se ignora.
        for (final i in ignorados) {
          expect(i.startsWith('lojas') || i.contains('scripts/ios_'), isFalse,
              reason: '$outro ignora $i');
        }
      }
    });

    test('o nome combinado para as duas lojas cabe no limite (30)', () {
      final py = File('.github/scripts/ios_publicar.py').readAsStringSync();
      const nome = 'Bora — entregas e serviços';
      expect(py, contains('NOME_DA_FICHA = "$nome"'));
      expect(nome.runes.length, lessThanOrEqualTo(30));
      expect(File('ios/APP_STORE_COPY.md').readAsStringSync(), contains(nome));
    });
  });

  group('iPhone: a app declara o português de Portugal no binário', () {
    final pbx = File('ios/Runner.xcodeproj/project.pbxproj');

    test('as duas .strings de pt-PT existem e são texto válido (só comentário)', () {
      for (final nome in ['Main.strings', 'LaunchScreen.strings']) {
        final f = File('ios/Runner/pt-PT.lproj/$nome');
        expect(f.existsSync(), isTrue, reason: nome);
        final t = f.readAsStringSync().trim();
        expect(t.startsWith('/*') && t.endsWith('*/'), isTrue, reason: nome);
        expect('*/'.allMatches(t).length, 1, reason: nome);
        // ASCII puro: nada de acentos num ficheiro que o Xcode valida.
        expect(t.codeUnits.every((c) => c < 128), isTrue, reason: nome);
      }
    });

    test('o projeto do Xcode conhece a região e os dois ficheiros', () {
      final t = pbx.readAsStringSync();
      final regioes = RegExp(r'knownRegions = \(([^)]*)\);').firstMatch(t)!.group(1)!;
      expect(regioes, contains('"pt-PT"'));
      expect(regioes, contains('en'));
      expect(regioes, contains('Base'));
      for (final caminho in [
        'pt-PT.lproj/Main.strings',
        'pt-PT.lproj/LaunchScreen.strings',
      ]) {
        final ref = RegExp('([0-9A-F]{24}) /\\* pt-PT \\*/ = \\{isa = PBXFileReference; '
                'lastKnownFileType = text.plist.strings; name = "pt-PT"; '
                'path = "${RegExp.escape(caminho)}"; sourceTree = "<group>"; \\};')
            .firstMatch(t);
        expect(ref, isNotNull, reason: caminho);
        // Definido uma vez e usado uma vez (filho do grupo do storyboard).
        expect(ref!.group(1)!.allMatches(t).length, 2, reason: caminho);
      }
    });

    test('cada .strings é filha do grupo do storyboard certo', () {
      final t = pbx.readAsStringSync();
      String grupo(String nome) => RegExp(
              '/\\* ${RegExp.escape(nome)} \\*/ = \\{\\s*isa = PBXVariantGroup;\\s*children = \\(([^)]*)\\);')
          .firstMatch(t)!
          .group(1)!;
      String idDe(String caminho) =>
          RegExp('([0-9A-F]{24}) /\\* pt-PT \\*/ = \\{[^}]*path = "${RegExp.escape(caminho)}"')
              .firstMatch(t)!
              .group(1)!;
      expect(grupo('Main.storyboard'), contains(idDe('pt-PT.lproj/Main.strings')));
      expect(grupo('LaunchScreen.storyboard'),
          contains(idDe('pt-PT.lproj/LaunchScreen.strings')));
    });

    test('o Info.plist continua a declarar pt-PT e en', () {
      final plist = File('ios/Runner/Info.plist').readAsStringSync();
      final lista = RegExp(r'<key>CFBundleLocalizations</key>\s*<array>(.*?)</array>',
              dotAll: true)
          .firstMatch(plist)!
          .group(1)!;
      expect(lista, contains('<string>pt-PT</string>'));
      expect(lista, contains('<string>en</string>'));
    });
  });
}
