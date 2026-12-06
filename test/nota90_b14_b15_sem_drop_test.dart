// nota-90 · B14 + B15 · versão SEM APAGAR NADA (06/12/2026, ordem da Claude.ai das 21:15).
//
// A ronda das 20:25 não conseguiu aplicar a parte 1 do B14: o Supabase pediu confirmação
// humana por causa do DROP da wallet_credit_generic de 5 parâmetros (e2e_log 24304). Não pode
// haver confirmação a pedir ao Danilo. Estes testes leem as PARTES novas e guardam:
//  (A) nenhuma parte tem DROP (nem em comentários) e cada REVOKE é de uma função ou tabela
//      NOVA, criada nas próprias partes;
//  (B) nenhuma função, tabela ou gatilho que já exista é trocado: a wallet_credit_generic e a
//      restrição dos tipos da carteira ficam; o cartão credita pela função NOVA
//      wallet_credit_gift_card (fechada a anon e authenticated) com a chave gift_card:<id>;
//  (C) gatilhos e políticas só nascem se ainda não existirem (idempotente);
//  (D) os interruptores nascem DESLIGADOS e as zonas protegidas ficam de fora;
//  (E) o PARTES.md tem a ordem e a impressão digital (md5) certa de cada parte;
//  (F) as Edge cartao-presente-* não chamam a carteira; as PROPOSTA de 05/12 estão marcadas
//      como substituídas.
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';

const String _pasta = 'docs/propostas/nota-90-2026-12-05/b14-b15-sem-drop';
const String _mig = 'supabase/migrations';

const List<String> _partesB14 = <String>[
  '$_mig/PROPOSTA_20261206_nota90_b14_parte1_presente.sql',
  '$_mig/PROPOSTA_20261206_nota90_b14_parte2_cartao_tabelas_carteira.sql',
  '$_mig/PROPOSTA_20261206_nota90_b14_parte3_cartao_funcoes.sql',
  '$_mig/PROPOSTA_20261206_nota90_b14_parte4_crons.sql',
];
const List<String> _partesB15 = <String>[
  '$_mig/PROPOSTA_20261206_nota90_b15_parte1_tabelas_promessa.sql',
  '$_mig/PROPOSTA_20261206_nota90_b15_parte2_gatilhos_pedido.sql',
  '$_mig/PROPOSTA_20261206_nota90_b15_parte3_garantia_painel_crons.sql',
];
const List<String> _partes = <String>[..._partesB14, ..._partesB15];

/// Objetos que JÁ existem em produção e que as partes nunca podem trocar nem fechar.
const List<String> _existentes = <String>[
  'wallet_credit_generic',
  'wallet_transactions',
  'client_wallets',
  'orders',
  'drivers',
  'platform_settings',
  'bora_tokens',
  'add_tokens',
  'ledger_entries',
  'fecho_contabilista_extras',
  'admin_update_setting',
  'is_admin',
  'is_demo_user',
];

String _ler(String p) => File(p).readAsStringSync().replaceAll('\r\n', '\n');

/// Tira os comentários de linha (o que fica é o que a base executa).
String _codigo(String sql) => sql
    .split('\n')
    .map((l) {
      final i = l.indexOf('--');
      return i < 0 ? l : l.substring(0, i);
    })
    .join('\n');

/// Funções e tabelas criadas nas partes.
Set<String> _criados(String todas) => <String>{
      for (final m in RegExp(
              r'create\s+(?:or\s+replace\s+function|table\s+if\s+not\s+exists)\s+public\.(\w+)',
              caseSensitive: false)
          .allMatches(todas))
        m.group(1)!.toLowerCase(),
    };

/// Os objetos de cada instrução REVOKE (várias tabelas por instrução, várias linhas).
List<String> _alvosRevoke(String codigo) {
  final alvos = <String>[];
  for (final m in RegExp(r'\brevoke\b([^;]*);', caseSensitive: false)
      .allMatches(codigo)) {
    var inst = m.group(1)!;
    final de = RegExp(r'\sfrom\s', caseSensitive: false).firstMatch(inst);
    if (de != null) inst = inst.substring(0, de.start);
    inst = inst.replaceAll(RegExp(r'\([^)]*\)'), '');
    for (final a in RegExp(r'public\.(\w+)').allMatches(inst)) {
      alvos.add(a.group(1)!.toLowerCase());
    }
  }
  return alvos;
}

// ── MD5 (RFC 1321), para conferir as impressões digitais sem pacotes de fora ──
String _md5(List<int> dados) {
  const s = <int>[
    7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22, //
    5, 9, 14, 20, 5, 9, 14, 20, 5, 9, 14, 20, 5, 9, 14, 20,
    4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23,
    6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21,
  ];
  final k = List<int>.generate(
      64, (i) => (math.sin(i + 1).abs() * 4294967296).floor() & 0xFFFFFFFF);
  final msg = <int>[...dados, 0x80];
  while (msg.length % 64 != 56) {
    msg.add(0);
  }
  final bits = dados.length * 8;
  for (var i = 0; i < 8; i++) {
    msg.add((bits >> (8 * i)) & 0xFF);
  }
  var a0 = 0x67452301, b0 = 0xefcdab89, c0 = 0x98badcfe, d0 = 0x10325476;
  int rot(int x, int c) => ((x << c) | (x >> (32 - c))) & 0xFFFFFFFF;
  for (var bloco = 0; bloco < msg.length; bloco += 64) {
    final m = List<int>.generate(
        16,
        (i) =>
            msg[bloco + 4 * i] |
            (msg[bloco + 4 * i + 1] << 8) |
            (msg[bloco + 4 * i + 2] << 16) |
            (msg[bloco + 4 * i + 3] << 24));
    var a = a0, b = b0, c = c0, d = d0;
    for (var i = 0; i < 64; i++) {
      int f, g;
      if (i < 16) {
        f = (b & c) | ((~b) & d);
        g = i;
      } else if (i < 32) {
        f = (d & b) | ((~d) & c);
        g = (5 * i + 1) % 16;
      } else if (i < 48) {
        f = b ^ c ^ d;
        g = (3 * i + 5) % 16;
      } else {
        f = c ^ (b | (~d & 0xFFFFFFFF));
        g = (7 * i) % 16;
      }
      f = (f + a + k[i] + m[g]) & 0xFFFFFFFF;
      a = d;
      d = c;
      c = b;
      b = (b + rot(f, s[i])) & 0xFFFFFFFF;
    }
    a0 = (a0 + a) & 0xFFFFFFFF;
    b0 = (b0 + b) & 0xFFFFFFFF;
    c0 = (c0 + c) & 0xFFFFFFFF;
    d0 = (d0 + d) & 0xFFFFFFFF;
  }
  final sb = StringBuffer();
  for (final v in <int>[a0, b0, c0, d0]) {
    for (var i = 0; i < 4; i++) {
      sb.write(((v >> (8 * i)) & 0xFF).toRadixString(16).padLeft(2, '0'));
    }
  }
  return sb.toString();
}

void main() {
  late Map<String, String> sql;
  late String todas;
  late String codigo;

  setUpAll(() {
    sql = <String, String>{for (final p in _partes) p: _ler(p)};
    todas = _partes.map((p) => sql[p]!).join('\n');
    codigo = _codigo(todas);
  });

  test('o md5 daqui bate com valores conhecidos (para confiar no PARTES.md)', () {
    expect(_md5(<int>[]), 'd41d8cd98f00b204e9800998ecf8427e');
    expect(_md5('abc'.codeUnits), '900150983cd24fb0d6963f7d28e17f72');
  });

  group('(A) nada se apaga', () {
    test('as 7 partes existem (4 do B14, 3 do B15)', () {
      for (final p in _partes) {
        expect(File(p).existsSync(), isTrue, reason: p);
      }
    });

    test('grep -niE "\\bdrop\\b" nas partes não apanha NADA (nem em comentários)', () {
      final achados = <String>[];
      for (final p in _partes) {
        final linhas = sql[p]!.split('\n');
        for (var i = 0; i < linhas.length; i++) {
          if (RegExp(r'\bdrop\b', caseSensitive: false).hasMatch(linhas[i])) {
            achados.add('$p:${i + 1}: ${linhas[i]}');
          }
        }
      }
      expect(achados, isEmpty);
    });

    test('REVOKE só em funções e tabelas NOVAS, criadas nas próprias partes', () {
      final criados = _criados(todas);
      final alvos = _alvosRevoke(codigo);
      expect(alvos, isNotEmpty);
      final fora = alvos.where((a) => !criados.contains(a)).toList();
      expect(fora, isEmpty, reason: 'REVOKE de objetos que não nascem nas partes');
      expect(alvos.where(_existentes.contains), isEmpty);
      // e nenhuma palavra "revoke" fora de uma instrução REVOKE de verdade (comentários incluídos)
      final linhasRevoke = todas
          .split('\n')
          .where((l) => RegExp(r'\brevoke\b', caseSensitive: false).hasMatch(l))
          .toList();
      expect(linhasRevoke.every((l) => l.trimLeft().toLowerCase().startsWith('revoke all on ')),
          isTrue,
          reason: linhasRevoke.join('\n'));
    });

    test('nenhum TRUNCATE nem ALTER FUNCTION; ALTER TABLE só nas tabelas novas', () {
      expect(RegExp(r'\btruncate\b', caseSensitive: false).hasMatch(codigo), isFalse);
      expect(RegExp(r'\balter\s+function\b', caseSensitive: false).hasMatch(codigo), isFalse);
      final criados = _criados(todas);
      final alterados = RegExp(r'\balter\s+table\s+public\.(\w+)', caseSensitive: false)
          .allMatches(codigo)
          .map((m) => m.group(1)!.toLowerCase())
          .toSet();
      expect(alterados, isNotEmpty);
      expect(alterados.difference(criados), isEmpty);
    });
  });

  group('(B) nada do que existe é trocado', () {
    test('nenhuma parte cria ou substitui uma função que já existe em produção', () {
      final criados = _criados(todas);
      expect(criados.intersection(_existentes.toSet()), isEmpty);
    });

    test('a wallet_credit_generic não é chamada nem tocada; a restrição dos tipos também não', () {
      expect(codigo.contains('wallet_credit_generic'), isFalse);
      expect(codigo.contains('wallet_transactions_kind_check'), isFalse);
      expect(RegExp(r'add\s+constraint', caseSensitive: false).hasMatch(codigo), isFalse);
    });

    test('o cartão credita pela função NOVA wallet_credit_gift_card, fechada, só service_role', () {
      final p2 = _codigo(sql[_partesB14[1]]!);
      expect(p2, contains('create or replace function public.wallet_credit_gift_card('));
      expect(
          p2,
          contains(
              'revoke all on function public.wallet_credit_gift_card(uuid, integer, text, text) from public, anon, authenticated;'));
      expect(p2,
          contains('grant execute on function public.wallet_credit_gift_card(uuid, integer, text, text) to service_role;'));
      final grants = RegExp(r'grant[^;]*wallet_credit_gift_card[^;]*;', caseSensitive: false)
          .allMatches(codigo)
          .map((m) => m.group(0)!)
          .toList();
      expect(grants, hasLength(1));
      expect(grants.single.contains('anon') || grants.single.contains('authenticated'), isFalse);
      // a chave é obrigatória e tem de começar por gift_card:
      expect(p2, contains("raise exception 'idempotency_key_required'"));
      expect(p2, contains("v_chave not like 'gift_card:_%'"));
      // a linha leva um tipo que a restrição de HOJE já aceita
      expect(p2, contains("values (p_user_id, p_amount_cents, 'adjustment', p_reason, null, v_chave);"));
      // a mesma chave ao mesmo tempo: a segunda não escreve nada
      expect(p2, contains('exception when unique_violation then'));
    });

    test('o resgate chama a função nova com a chave gift_card:<id do cartão>', () {
      final p3 = _codigo(sql[_partesB14[2]]!);
      final resgatar = p3.substring(
          p3.indexOf('create or replace function public.cartao_presente_resgatar('));
      expect(resgatar, contains('public.wallet_credit_gift_card('));
      expect(resgatar, contains("'gift_card:' || v_c.id::text"));
      // a trava do estado do cartão vem ANTES do crédito
      expect(resgatar.indexOf('for update'),
          lessThan(resgatar.indexOf('public.wallet_credit_gift_card(')));
    });

    test('só a função nova escreve na carteira (uma escrita em wallet_transactions)', () {
      expect(RegExp(r'insert\s+into\s+public\.wallet_transactions', caseSensitive: false)
          .allMatches(codigo)
          .length, 1);
      expect(RegExp(r'insert\s+into\s+public\.client_wallets', caseSensitive: false)
          .allMatches(codigo)
          .length, 1);
    });
  });

  group('(C) idempotente: gatilhos e políticas só se ainda não existirem', () {
    test('cada CREATE TRIGGER está dentro de um "if not exists (select 1 from pg_trigger"', () {
      final linhas = codigo.split('\n');
      var n = 0;
      for (var i = 0; i < linhas.length; i++) {
        if (RegExp(r'\bcreate\s+(constraint\s+)?trigger\b', caseSensitive: false)
            .hasMatch(linhas[i])) {
          n++;
          final antes = linhas.sublist(i - 4 < 0 ? 0 : i - 4, i).join('\n');
          expect(antes, contains('if not exists (select 1 from pg_trigger'), reason: linhas[i]);
          expect(antes, contains("tgrelid = 'public.orders'::regclass"), reason: linhas[i]);
        }
      }
      expect(n, 4, reason: 'os 4 gatilhos zzzzz_pedido_promessa_* do B15');
    });

    test('cada CREATE POLICY está dentro de um "if not exists (select 1 from pg_policies"', () {
      final linhas = codigo.split('\n');
      var n = 0;
      for (var i = 0; i < linhas.length; i++) {
        if (RegExp(r'\bcreate\s+policy\b', caseSensitive: false).hasMatch(linhas[i])) {
          n++;
          final antes = linhas.sublist(i - 3 < 0 ? 0 : i - 3, i).join('\n');
          expect(antes, contains('if not exists (select 1 from pg_policies'), reason: linhas[i]);
        }
      }
      expect(n, 12, reason: '6 políticas do B14 e 6 do B15');
    });

    test('tabelas e índices com IF NOT EXISTS; funções com CREATE OR REPLACE', () {
      expect(RegExp(r'create\s+table\s+(?!if\s+not\s+exists)', caseSensitive: false).hasMatch(codigo),
          isFalse);
      expect(
          RegExp(r'create\s+(unique\s+)?index\s+(?!if\s+not\s+exists)', caseSensitive: false)
              .hasMatch(codigo),
          isFalse);
      expect(RegExp(r'create\s+function', caseSensitive: false).hasMatch(codigo), isFalse);
      expect(RegExp(r'add\s+column\s+(?!if\s+not\s+exists)', caseSensitive: false).hasMatch(codigo),
          isFalse);
    });

    test('crons por nome (cron.schedule atualiza o que lá estiver), sem tirar nenhum', () {
      expect(codigo.contains('unschedule'), isFalse);
      expect(RegExp(r'cron\.schedule\(').allMatches(codigo).length, 6);
    });
  });

  group('(D) desligado e longe das zonas protegidas', () {
    test('os 4 interruptores nascem DESLIGADOS e não pisam o que existe', () {
      for (final k in <String>[
        'feature_enviar_presente',
        'feature_cartao_presente',
        'feature_tempos_justos',
        'feature_garantia_pontualidade',
      ]) {
        expect(RegExp("\\('$k',\\s*'false'::jsonb").hasMatch(codigo), isTrue, reason: k);
      }
      expect(RegExp(r'on conflict \(key\) do nothing').allMatches(codigo).length, 2);
    });

    test('não toca stripe-webhook, finalizePurchase, bora_tokens, ledger nem orders', () {
      for (final proibido in <String>[
        'stripe-webhook',
        'finalizePurchase',
        'insert into public.bora_tokens',
        'update public.bora_tokens',
        'delete from public.bora_tokens',
        'ledger_entries',
        'update public.orders',
        'insert into public.orders',
        'delete from public.orders',
        'update public.platform_settings',
      ]) {
        expect(codigo.toLowerCase().contains(proibido.toLowerCase()), isFalse, reason: proibido);
      }
      // a garantia só dá tokens pela função oficial
      expect(_codigo(sql[_partesB15[2]]!), contains('public.add_tokens('));
    });
  });

  group('(E) PARTES.md: ordem e impressões digitais', () {
    test('lista as 7 partes pela ordem, cada uma com o md5 do ficheiro', () {
      final partes = _ler('$_pasta/PARTES.md');
      final linhas = RegExp(r'^\|\s*(B1[45])\.(\d)\s*\|\s*`([^`]+)`\s*\|\s*`([0-9a-f]{32})`',
              multiLine: true)
          .allMatches(partes)
          .toList();
      expect(linhas.map((m) => '$_mig/${m.group(3)}').toList(), _partes);
      for (final m in linhas) {
        final p = '$_mig/${m.group(3)}';
        final bytes = File(p).readAsBytesSync().where((b) => b != 13).toList();
        expect(_md5(bytes), m.group(4), reason: p);
      }
    });

    test('provas, reverter e prova em rollback estão na pasta', () {
      for (final f in <String>[
        'REVERTER_b14.sql',
        'REVERTER_b15.sql',
        'PROVA_EM_ROLLBACK_b14.sql',
        'PROVA_EM_ROLLBACK_b15.sql',
        'correr_prova_b14.sh',
        'correr_prova_b15.sh',
        'saida_prova_b14.txt',
        'saida_prova_b15.txt',
      ]) {
        expect(File('$_pasta/$f').existsSync(), isTrue, reason: f);
      }
      expect(_ler('$_pasta/PROVA_EM_ROLLBACK_b14.sql'), contains("'TUDO CERTO'"));
      expect(_ler('$_pasta/PROVA_EM_ROLLBACK_b15.sql'), contains("'TUDO CERTO'"));
      expect(_ler('$_pasta/saida_prova_b14.txt'), contains('RESULT TUDO CERTO'));
      expect(_ler('$_pasta/saida_prova_b14.txt'), contains('B14 SEM DROP: TUDO CORRIDO ATE AO FIM'));
      expect(_ler('$_pasta/saida_prova_b15.txt'), contains('RESULT TUDO CERTO'));
      expect(_ler('$_pasta/saida_prova_b15.txt'), contains('B15 SEM DROP: TUDO CORRIDO ATE AO FIM'));
    });
  });

  group('(F) à volta', () {
    test('as Edge cartao-presente-* nunca chamam a carteira direto', () {
      for (final f in <String>[
        'supabase/functions/cartao-presente-pagamento/index.ts',
        'supabase/functions/cartao-presente-confirmar/index.ts',
      ]) {
        final ts = _ler(f);
        expect(ts.contains('wallet_credit_generic'), isFalse, reason: f);
        expect(ts.contains('wallet_credit_gift_card'), isFalse, reason: f);
      }
    });

    test('as PROPOSTA de 05/12 estão marcadas: SUBSTITUÍDA, não aplicar', () {
      for (final f in <String>[
        '$_mig/PROPOSTA_20261205_nota90_b14_presente_cartao.sql',
        '$_mig/PROPOSTA_20261205_nota90_b15_tempos_justos_garantia.sql',
      ]) {
        final topo = _ler(f).split('\n').take(8).join('\n');
        expect(topo, contains('SUBSTITUÍDA a 06/12/2026'), reason: f);
        expect(topo, contains('NÃO APLICAR'), reason: f);
      }
    });
  });
}
