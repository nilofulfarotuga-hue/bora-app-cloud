// nota-90-2026-12-05 · PROPOSTAs sem DROP (ordem da Claude.ai, 06/12/2026 21:15).
//
// O Supabase pede confirmação humana quando uma migração tem um DROP; não pode
// haver confirmação a pedir ao Danilo. Por isso as PROPOSTAs ainda por aplicar
// (A2, B11, B13, B01) não podem ter:
//   - nenhuma linha que comece por DROP (function, trigger, table, policy,
//     index, column, view...), nem "drop constraint" dentro de um ALTER TABLE;
//   - nenhum ALTER FUNCTION;
//   - REVOKE sobre um objeto que o próprio ficheiro não cria (um REVOKE só vale
//     para funções/tabelas NOVAS desta proposta).
// Os comentários (linhas "--") não contam: os REVERTER vivem fora destes
// ficheiros ou em comentário, e não se aplicam.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

final _nome = RegExp(r'^PROPOSTA_2026120[56].*nota90_(a2|b11|b13|b01|b26|b27|b29|b31|b35).*\.sql$');

List<File> _propostas() {
  final ficheiros = Directory('supabase/migrations')
      .listSync()
      .whereType<File>()
      .where((f) => _nome.hasMatch(f.uri.pathSegments.last))
      .toList()
    ..sort((a, b) => a.path.compareTo(b.path));
  return ficheiros;
}

/// Linhas de código (sem comentários de linha inteira), em minúsculas.
List<(int, String)> _linhas(File f) {
  final out = <(int, String)>[];
  final linhas = f.readAsLinesSync();
  for (var i = 0; i < linhas.length; i++) {
    final l = linhas[i].trim().toLowerCase();
    if (l.isEmpty || l.startsWith('--')) continue;
    out.add((i + 1, l));
  }
  return out;
}

void main() {
  final ficheiros = _propostas();

  test('encontra as PROPOSTAs da A2, B11, B13, B01 e B29', () {
    final nomes = ficheiros.map((f) => f.uri.pathSegments.last).join(' ');
    for (final bloco in ['a2', 'b11', 'b13', 'b01', 'b26', 'b27', 'b29', 'b31', 'b35']) {
      expect(nomes, contains('nota90_$bloco'), reason: 'falta a PROPOSTA $bloco');
    }
  });

  for (final f in ficheiros) {
    final nome = f.uri.pathSegments.last;

    group(nome, () {
      final linhas = _linhas(f);
      final codigo = linhas.map((e) => e.$2).join('\n');

      test('nenhuma linha começa por DROP nem há "drop constraint"', () {
        final maus = linhas
            .where((e) => e.$2.startsWith('drop') || e.$2.contains('drop constraint'))
            .map((e) => '${e.$1}: ${e.$2}')
            .toList();
        expect(maus, isEmpty, reason: 'DROP em $nome');
      });

      test('nenhum ALTER FUNCTION', () {
        final maus = linhas
            .where((e) => e.$2.startsWith('alter function'))
            .map((e) => '${e.$1}: ${e.$2}')
            .toList();
        expect(maus, isEmpty);
      });

      test('REVOKE só sobre objetos criados no próprio ficheiro', () {
        final maus = <String>[];
        final revFn = RegExp(r'revoke .* on function (public\.[a-z0-9_]+)');
        final revTab = RegExp(r'revoke .* on (?:table )?((?:public\.[a-z0-9_]+(?:\s*,\s*)?)+)');
        for (final (n, l) in linhas) {
          if (!l.startsWith('revoke')) continue;
          final fn = revFn.firstMatch(l);
          if (fn != null) {
            final alvo = fn.group(1)!;
            if (!RegExp('create (or replace )?function ${RegExp.escape(alvo)}\\(').hasMatch(codigo)) {
              maus.add('$n: $l');
            }
            continue;
          }
          final tab = revTab.firstMatch(l);
          if (tab == null) {
            maus.add('$n: $l');
            continue;
          }
          for (final alvo in tab.group(1)!.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty)) {
            if (!RegExp('create table (if not exists )?${RegExp.escape(alvo)}\\b').hasMatch(codigo)) {
              maus.add('$n: $l');
            }
          }
        }
        expect(maus, isEmpty, reason: 'REVOKE sobre objeto que já existe fora desta proposta');
      });
    });
  }

  test('A2: as duas funções que já existem em produção ficam sem REVOKE', () {
    final a2 = ficheiros.firstWhere((f) => f.path.contains('nota90_a2'));
    final codigo = _linhas(a2).map((e) => e.$2).join('\n');
    expect(codigo, isNot(contains('revoke all on function public.fn_referral_reward_on_first_delivery')));
    expect(codigo, isNot(contains('revoke all on function public.client_register_with_referral')));
  });
}
