// fecho-tudo-2026-12-07, BLOCO C (segurança) — colunas privadas das lojas.
//
// O servidor vai fechar (fase 2) as colunas privadas de `restaurants` (NIF,
// IBAN, telefones, email, Stripe, documentos…) e o preço de balcão de
// `products`. Com permissões por coluna, um `select()` / `select('*')` falha
// INTEIRO. Este teste vigia o lib/ inteiro: nenhuma leitura direta pede uma
// coluna privada nem lê tudo; o privado vem das funções guardadas
// (LojaColunas).
import 'dart:io';

import 'package:bora_app/services/loja_colunas.dart';
import 'package:bora_app/widgets/loja_contacto_estafeta.dart';
import 'package:flutter_test/flutter_test.dart';

/// Leituras diretas de [tabela] com colunas proibidas. Devolve "ficheiro:linha
/// motivo" por cada uma.
List<String> leiturasProibidas(String path, String src, String tabela,
    List<String> proibidas) {
  final out = <String>[];
  final from = RegExp("\\.from\\('$tabela'\\)");
  for (final m in from.allMatches(src)) {
    final resto = src.substring(m.end);
    final fim = resto.indexOf(';');
    final stmt = fim < 0 ? resto : resto.substring(0, fim);
    final sel = RegExp(r'\.select\(([^)]*)\)').firstMatch(stmt);
    if (sel == null) continue; // update/insert/delete sem leitura
    final arg = sel.group(1)!;
    final linha = '\n'.allMatches(src.substring(0, m.start)).length + 1;
    final literais = RegExp(r"'([^']*)'").allMatches(arg).map((x) => x.group(1)!);
    final cols = literais.join();
    if (arg.trim().isEmpty || cols.trim() == '*') {
      out.add('$path:$linha select() inteiro em $tabela');
      continue;
    }
    if (cols.contains('*')) out.add('$path:$linha "*" em $tabela');
    final toks = RegExp(r'[a-z_]+').allMatches(cols).map((x) => x.group(0)!);
    for (final t in toks) {
      if (proibidas.contains(t)) out.add('$path:$linha coluna privada $t');
    }
  }
  return out;
}

void main() {
  group('vigia do lib/', () {
    test('o vigia apanha os padrões antigos (autoteste)', () {
      const antigo = """
        await sb.from('restaurants').select().eq('id', id);
        await sb.from('restaurants').select('name, legal_name, nif, address');
        await sb.from('restaurants').select('*');
        await sb.from('products').select('id, partner_shelf_price');
        await sb.from('restaurants').update({'phone': x}).eq('id', id);
        await sb.from('restaurants').select('id, name').eq('id', id);
      """;
      final r = leiturasProibidas('x', antigo, 'restaurants', LojaColunas.privadas);
      expect(r.where((e) => e.contains('select() inteiro')).length, 2);
      expect(r.where((e) => e.contains('legal_name')), isNotEmpty);
      expect(r.where((e) => e.contains('nif')), isNotEmpty);
      expect(r.any((e) => e.contains('phone')), isFalse,
          reason: 'update não é leitura');
      final p = leiturasProibidas(
          'x', antigo, 'products', LojaColunas.produtoPrivadas);
      expect(p, hasLength(1));
    });

    test('nenhuma leitura direta de restaurants/products pede o que é privado',
        () {
      final achados = <String>[];
      for (final f in Directory('lib').listSync(recursive: true)) {
        if (f is! File || !f.path.endsWith('.dart')) continue;
        final src = f.readAsStringSync();
        achados
          ..addAll(leiturasProibidas(
              f.path, src, 'restaurants', LojaColunas.privadas))
          ..addAll(leiturasProibidas(
              f.path, src, 'products', LojaColunas.produtoPrivadas));
      }
      expect(achados, isEmpty, reason: achados.join('\n'));
    });

    test('a projeção de produtos do RestaurantStore não pede preço de balcão',
        () {
      final src = File('lib/stores/restaurant_store.dart').readAsStringSync();
      final i = src.indexOf('_productProjection =');
      expect(i, greaterThan(0));
      final proj = src.substring(i, src.indexOf(';', i));
      for (final c in LojaColunas.produtoPrivadas) {
        expect(proj.contains(c), isFalse, reason: c);
      }
    });
  });

  group('LojaColunas', () {
    test('o modelo público não tem colunas privadas nem do dono', () {
      final cols = LojaColunas.modelo.split(',');
      for (final c in cols) {
        expect(LojaColunas.privadas.contains(c), isFalse, reason: c);
        expect(LojaColunas.dono.contains(c), isFalse, reason: c);
      }
      expect(cols, containsAll(['id', 'name', 'is_partner', 'business_hours']));
    });

    test('com sessão junta user_id e user_; sem sessão não', () {
      expect(LojaColunas.doModelo(comSessao: false), LojaColunas.modelo);
      expect(LojaColunas.doModelo(comSessao: true),
          '${LojaColunas.modelo},user_id,user_');
    });

    test('privadosPorId e juntar', () {
      final m = LojaColunas.privadosPorId([
        {'id': 'a', 'phone': '911', 'email': 'x@y'},
        {'id': '', 'phone': '0'},
        'lixo',
      ]);
      expect(m.keys, ['a']);
      final j = LojaColunas.juntar({'id': 'a', 'name': 'A'}, m['a']);
      expect(j['phone'], '911');
      expect(j['name'], 'A');
      expect(LojaColunas.juntar({'id': 'b'}, null), {'id': 'b'});
      expect(LojaColunas.privadosPorId(null), isEmpty);
    });

    test('precosPorId lê números e texto', () {
      final m = LojaColunas.precosPorId([
        {'id': 'p1', 'partner_shelf_price': 2.5, 'shelf_price_per_kg': '9.90'},
        {'id': 'p2', 'partner_shelf_price': null},
      ]);
      expect(m['p1']!.balcao, 2.5);
      expect(m['p1']!.porKg, 9.9);
      expect(m['p2']!.balcao, isNull);
      expect(LojaColunas.precosPorId({'x': 1}), isEmpty);
    });
  });

  test('o telefone da função guardada chega ao botão do estafeta', () {
    // _buscar monta {'is_partner', 'phone'} com o número da função guardada.
    expect(
        LojaContactoEstafeta.telefoneDaLinha(
            {'is_partner': true, 'phone': '271 000 000'}),
        '271000000');
    expect(
        LojaContactoEstafeta.telefoneDaLinha(
            {'is_partner': false, 'phone': '271000000'}),
        isNull);
    expect(
        LojaContactoEstafeta.telefoneDaLinha({'is_partner': true, 'phone': null}),
        isNull);
  });
}
