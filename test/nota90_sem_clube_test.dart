// nota-90-2026-12-05 · B10 · ADENDO 3 — A PÁGINA INICIAL VIVA NÃO FALA DE DESPORTO.
//
// PORQUÊ: ordem do Danilo de 05/12/2026 (adendo 3, 10:27). A página inicial
// reage só à HORA, ao TEMPO e aos FERIADOS. A equipa da cidade não tem nada a
// ver com o Bora e não aparece em nenhum ecrã, texto, sugestão, semente, teste,
// comentário ou documento do bloco. A primeira versão do B10 trazia, por
// engano, um tipo de evento para as partidas dessa equipa: foi tirado. O texto
// da ordem está em docs/propostas/nota-90-2026-12-05/b10/ADENDO-3.md.
//
// Este teste LÊ os ficheiros do bloco e falha se o assunto voltar. Os tipos de
// evento que existem são três: feriado_nacional, feriado_municipal e outro.
//
// As palavras proibidas estão escritas em dois pedaços ('aa' 'bb') para este
// ficheiro não se apanhar a si próprio, nem ao grep de conferência do adendo.
import 'dart:io';

import 'package:bora_app/screens/admin/admin_menu_registry.dart';
import 'package:flutter_test/flutter_test.dart';

/// Procurados sem distinguir maiúsculas de minúsculas.
const _proibidas = <String>[
  'guarda ' 'fc',
  'guarda' 'fc',
  'fute' 'bol',
  'jo' 'go do',
  'jo' 'gos do',
];

/// O tipo de evento que foi tirado, entre plicas ou aspas (como se escreve em
/// Dart, em SQL e em JSON).
final _tipoTirado = RegExp('[\'"]jo' 'go[\'"]', caseSensitive: false);

List<File> _daPasta(String pasta, bool Function(String nome) serve) {
  final dir = Directory(pasta);
  if (!dir.existsSync()) return const [];
  return [
    for (final f in dir.listSync().whereType<File>())
      if (serve(f.uri.pathSegments.last)) f,
  ]..sort((a, b) => a.path.compareTo(b.path));
}

bool _eDoBloco(String nome) => nome.contains('inicio_vivo');

/// Tudo o que o bloco B10 escreveu: app, painel, proposta de SQL, prova,
/// traduções e os próprios testes.
List<File> _ficheirosDoBloco() => [
      File('lib/models/inicio_vivo.dart'),
      File('lib/screens/admin/admin_inicio_vivo_screen.dart'),
      File('lib/utils/inicio_vivo.dart'),
      ..._daPasta('lib/widgets/home', (n) => n.startsWith('inicio_vivo') && n.endsWith('.dart')),
      ..._daPasta('lib/services', _eDoBloco),
      ..._daPasta('lib/stores', _eDoBloco),
      File('supabase/migrations/PROPOSTA_20261205_nota90_b10_inicio_vivo.sql'),
      File('docs/propostas/nota-90-2026-12-05/b10/prova_b10.sql'),
      File('docs/propostas/nota-90-2026-12-05/b10/saida_prova.txt'),
      File('docs/propostas/nota-90-2026-12-05/b10/ADENDO-3.md'),
      ..._daPasta('tool/l10n/traducoes',
          (n) => n.startsWith('pt-en-50-nota-90-b10') && n.endsWith('.json')),
      ..._daPasta('test', (n) => n.startsWith('nota90_b10_') && n.endsWith('.dart')),
      File('test/golden/nota90_b10_inicio_vivo_fotos_test.dart'),
    ];

/// As linhas de [texto] que tocam no assunto proibido, com o número da linha.
List<String> _achados(String texto) {
  final linhas = texto.split('\n');
  return [
    for (var i = 0; i < linhas.length; i++)
      if (_proibidas.any(linhas[i].toLowerCase().contains) || _tipoTirado.hasMatch(linhas[i]))
        '${i + 1}: ${linhas[i].trim()}',
  ];
}

void main() {
  test('o teste vê mesmo o texto (controlo)', () {
    expect(_achados('Hoje é feriado na Guarda.\nTempo na Guarda: 4 °C'), isEmpty);
    expect(_achados('a\nGUARDA ' 'FC hoje'), ['2: GUARDA ' 'FC hoje']);
    expect(_achados('Guarda' 'FC'), hasLength(1));
    expect(_achados('noite de Fute' 'bol'), hasLength(1));
    expect(_achados('Jo' 'go do dia'), hasLength(1));
    expect(_achados('os jo' 'gos do mês'), hasLength(1));
    expect(_achados("tipo in ('feriado_nacional', 'jo" "go', 'outro')"), hasLength(1));
    expect(_achados('"tipo": "jo' 'go"'), hasLength(1));
  });

  test('os ficheiros do bloco existem e são os esperados', () {
    final caminhos = [for (final f in _ficheirosDoBloco()) f.path];
    for (final f in _ficheirosDoBloco()) {
      expect(f.existsSync(), isTrue, reason: 'falta ${f.path}');
    }
    expect(
      caminhos,
      containsAll(<String>[
        'lib/models/inicio_vivo.dart',
        'lib/screens/admin/admin_inicio_vivo_screen.dart',
        'lib/widgets/home/inicio_vivo_seccoes.dart',
        'lib/services/inicio_vivo_service.dart',
        'lib/stores/inicio_vivo_store.dart',
        'supabase/migrations/PROPOSTA_20261205_nota90_b10_inicio_vivo.sql',
        'tool/l10n/traducoes/pt-en-50-nota-90-b10.json',
        'test/nota90_b10_inicio_vivo_test.dart',
        'test/nota90_b10_admin_inicio_vivo_test.dart',
      ]),
    );
  });

  test('nenhum ficheiro do bloco fala da equipa nem tem o tipo de evento tirado', () {
    final achados = <String>[];
    for (final f in _ficheirosDoBloco()) {
      for (final linha in _achados(f.readAsStringSync())) {
        achados.add('${f.path}:$linha');
      }
    }
    expect(achados, isEmpty,
        reason: 'Ordem do Danilo (05/12/2026, adendo 3): a página inicial viva reage só à '
            'hora, ao tempo e aos feriados.\n${achados.join('\n')}');
  });

  test('a proposta de SQL só aceita feriado nacional, feriado municipal e outro', () {
    final sql =
        File('supabase/migrations/PROPOSTA_20261205_nota90_b10_inicio_vivo.sql').readAsStringSync();
    expect(sql, contains("check (tipo in ('feriado_nacional', 'feriado_municipal', 'outro'))"));
    expect(sql, contains("p_tipo not in ('feriado_nacional', 'feriado_municipal', 'outro')"));
  });

  test('a busca do painel não encontra a página inicial viva por esse assunto', () {
    final clientes = adminMenuSections().firstWhere((s) => s.id == 'clientes');
    final item = clientes.items.firstWhere((i) => i.id == 'clientes_inicio_vivo');
    for (final busca in ['guarda ' 'fc', 'fute' 'bol', 'jo' 'go']) {
      expect(item.matches(busca), isFalse, reason: busca);
    }
    expect(item.matches('feriado'), isTrue);
  });
}
