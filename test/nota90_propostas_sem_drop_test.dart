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
//
// Fase 3 (06/12/2026): a mesma regra vale para as PROPOSTAs B16–B23 e para as
// partes do B14/B15. Aí também se guarda: políticas e gatilhos só nascem dentro de
// "if not exists" (sem DROP antes), nenhum cron.unschedule, o B22 não troca a
// restrição de tipos do ledger_entries e o B18 só mexe nas funções de acerto de
// produção com a MESMA assinatura (remendo por âncoras / CREATE OR REPLACE).
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';

final _nome = RegExp(r'^PROPOSTA_2026120[56].*nota90_(a2|b11|b13|b01|b26|b27|b29|b31|b35).*\.sql$');

final _nomeFase3 = RegExp(r'^PROPOSTA_20261206_nota90_(b1[6-9]|b2[0-3]|b14_parte|b15_parte).*\.sql$');

List<File> _fase3() => Directory('supabase/migrations')
    .listSync()
    .whereType<File>()
    .where((f) => _nomeFase3.hasMatch(f.uri.pathSegments.last))
    .toList()
  ..sort((a, b) => a.path.compareTo(b.path));

/// Bloco a que um ficheiro pertence (as partes do B14/B15 contam como um só ficheiro).
String _bloco(String nome) => RegExp(r'nota90_(b\d\d)').firstMatch(nome)!.group(1)!;

/// Código sem comentários de linha, em minúsculas.
String _semComentarios(File f) => f
    .readAsLinesSync()
    .map((l) {
      final i = l.indexOf('--');
      return (i < 0 ? l : l.substring(0, i)).toLowerCase();
    })
    .join('\n');

/// Funções e tabelas criadas num pedaço de código.
Set<String> _criadosEm(String codigo) => <String>{
      for (final m in RegExp(r'create\s+(?:or\s+replace\s+)?(?:function|table\s+if\s+not\s+exists|table)\s+public\.(\w+)')
          .allMatches(codigo))
        m.group(1)!,
    };

/// Objetos de cada instrução REVOKE (várias linhas, vários objetos por instrução).
List<String> _alvosRevogados(String codigo) {
  final alvos = <String>[];
  for (final m in RegExp(r'\brevoke\b([^;]*);').allMatches(codigo)) {
    final inst = m.group(1)!.replaceAll(RegExp(r'\s+'), ' ');
    final on = inst.indexOf(' on ');
    final from = inst.lastIndexOf(' from ');
    if (on < 0 || from < 0) {
      alvos.add('?${inst.trim()}');
      continue;
    }
    final alvo = inst.substring(on + 4, from).trim();
    final re = alvo.startsWith('function')
        ? RegExp(r'public\.(\w+)\s*\(')
        : RegExp(r'public\.(\w+)');
    final nomes = re.allMatches(alvo).map((x) => x.group(1)!).toList();
    if (nomes.isEmpty) alvos.add('?$alvo');
    alvos.addAll(nomes);
  }
  return alvos;
}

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

  group('fase 3 (B16–B23 e partes do B14/B15)', () {
    final f3 = _fase3();
    final porBloco = <String, String>{};
    for (final f in f3) {
      final b = _bloco(f.uri.pathSegments.last);
      porBloco[b] = '${porBloco[b] ?? ''}\n${_semComentarios(f)}';
    }

    test('encontra as PROPOSTAs de todos os blocos', () {
      for (final b in ['b14', 'b15', 'b16', 'b17', 'b18', 'b19', 'b20', 'b21', 'b22', 'b23']) {
        expect(porBloco.keys, contains(b), reason: 'falta a PROPOSTA $b');
      }
      expect(f3.where((f) => f.path.contains('b14_parte')).length, 4);
      expect(f3.where((f) => f.path.contains('b15_parte')).length, 3);
    });

    for (final f in f3) {
      final nome = f.uri.pathSegments.last;
      final codigo = _semComentarios(f);
      final linhas = codigo.split('\n');

      group(nome, () {
        test('sem DROP, ALTER FUNCTION nem cron.unschedule', () {
          final maus = <String>[];
          for (var i = 0; i < linhas.length; i++) {
            final l = linhas[i].trim();
            if (RegExp(r'\bdrop\b').hasMatch(l) ||
                l.startsWith('alter function') ||
                l.contains('cron.unschedule')) {
              maus.add('${i + 1}: $l');
            }
          }
          expect(maus, isEmpty, reason: 'instrução que pede confirmação em $nome');
        });

        test('REVOKE só sobre objetos criados no próprio bloco', () {
          final criados = _criadosEm(porBloco[_bloco(nome)]!);
          final maus = _alvosRevogados(codigo).where((a) {
            if (criados.contains(a)) return false;
            // sequência de uma tabela nova (bigserial): <tabela>_<coluna>_seq
            if (a.endsWith('_seq') && criados.any((t) => a.startsWith('${t}_'))) return false;
            return true;
          }).toList();
          expect(maus, isEmpty, reason: 'REVOKE sobre objeto que já existe em produção');
        });

        test('políticas e gatilhos só nascem dentro de "if not exists"', () {
          final maus = <String>[];
          for (final m in RegExp(r'create\s+(policy|trigger)\s+(\w+)').allMatches(codigo)) {
            final antes = codigo.substring(math.max(0, m.start - 400), m.start);
            final tabela = m.group(1) == 'policy' ? 'pg_policies' : 'pg_trigger';
            if (!antes.contains('if not exists') || !antes.contains(tabela) || !antes.contains(m.group(2)!)) {
              maus.add(m.group(0)!);
            }
          }
          expect(maus, isEmpty);
        });
      });
    }

    test('PARTES.md da fase 3 tem a ordem b16, b17, b19, b20, b21, b22, b23, b18', () {
      final partes = File('docs/propostas/nota-90-2026-12-05/fase3-sem-drop/PARTES.md').readAsStringSync();
      final ordem = RegExp(r'`(PROPOSTA_20261206_nota90_b\d\d\w*\.sql)`')
          .allMatches(partes.substring(0, partes.indexOf('## O que mudou')))
          .map((m) => m.group(1)!)
          .toList();
      expect(ordem.map(_bloco).toList(), ['b16', 'b17', 'b19', 'b20', 'b21', 'b22', 'b23', 'b18', 'b18']);
      expect(ordem.last, contains('destaque_acerto'), reason: 'o acerto do B18 é o último');
      for (final nome in ordem) {
        expect(File('supabase/migrations/$nome').existsSync(), isTrue, reason: nome);
      }
    });

    test('B22: o ledger_entries e a sua restrição de tipos ficam intocados', () {
      final b22 = porBloco['b22']!;
      expect(b22, isNot(contains('alter table public.ledger_entries')));
      expect(b22, isNot(contains('ledger_entries_type_check')));
      expect(b22, isNot(contains('insert into public.ledger_entries')));
      expect(b22, contains('create table if not exists public.cupoes_loja_razao'));
    });

    test('B18: funções de acerto de produção com a MESMA assinatura', () {
      final acerto = File('supabase/migrations/PROPOSTA_20261206_nota90_b18_destaque_acerto.sql').readAsStringSync();
      final prod = File('docs/propostas/nota-90-2026-12-05/b18/_producao_funcoes_acerto.sql').readAsStringSync();
      // compute_: já não há cópia inteira, só o remendo (não apaga o remendo do B22).
      expect(acerto, isNot(contains('CREATE OR REPLACE FUNCTION public.compute_partner_weekly_settlement')));
      expect(acerto, contains("_remendar_b18('public.compute_partner_weekly_settlement(text,timestamptz,boolean)'"));
      // close_: CREATE OR REPLACE com o cabeçalho exato de produção (assinatura e retorno).
      String cabecalho(String sql) {
        final i = sql.indexOf('CREATE OR REPLACE FUNCTION public.close_partner_week_settlements');
        return sql.substring(i, sql.indexOf('AS \$function\$', i));
      }
      expect(cabecalho(acerto), cabecalho(prod));
    });
  });

  test('A2: as duas funções que já existem em produção ficam sem REVOKE', () {
    final a2 = ficheiros.firstWhere((f) => f.path.contains('nota90_a2'));
    final codigo = _linhas(a2).map((e) => e.$2).join('\n');
    expect(codigo, isNot(contains('revoke all on function public.fn_referral_reward_on_first_delivery')));
    expect(codigo, isNot(contains('revoke all on function public.client_register_with_referral')));
  });
}
