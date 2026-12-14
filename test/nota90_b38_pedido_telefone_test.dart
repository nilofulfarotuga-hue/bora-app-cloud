// nota-90 · B38 · Pede por telefone e paga um familiar (06/12/2026). DINHEIRO: só preparado.
//
// Estes testes leem as PARTES SQL, as Edge e o painel e guardam:
//  (A) nenhuma parte apaga nada: 0 DROP no código, cada REVOKE é de uma função ou tabela NOVA;
//  (B) tudo nasce DESLIGADO e longe das zonas protegidas (orders, carteiras, ledger, tokens,
//      stripe-webhook, finalizePurchase) e nunca usa whatsapp_saida;
//  (C) o PARTES.md tem a ordem e o md5 certo de cada parte e a prova local acabou certa;
//  (D) a atendente de voz só ganha as ferramentas do pedido ao telefone e com o interruptor;
//      o link nunca volta para ela ler em voz alta;
//  (E) o interruptor está no código, no painel e na lista editável;
//  (F) o painel (PT-BR) mostra, cancela com motivo e exporta.
import 'dart:io';
import 'dart:math' as math;

import 'package:bora_app/screens/admin/admin_pedidos_telefone_screen.dart';
import 'package:bora_app/screens/admin/admin_platform_settings_screen.dart';
import 'package:bora_app/services/interruptores_app.dart';
import 'package:bora_app/services/pedido_telefone_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const String _pasta = 'docs/propostas/nota-90-2026-12-05/b38';
const String _mig = 'supabase/migrations';
const List<String> _partes = <String>[
  '$_mig/PROPOSTA_20261206_nota90_b38_parte1_tabelas.sql',
  '$_mig/PROPOSTA_20261206_nota90_b38_parte2_funcoes.sql',
  '$_mig/PROPOSTA_20261206_nota90_b38_parte3_cron.sql',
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

Set<String> _criados(String todas) => <String>{
      for (final m in RegExp(
              r'create\s+(?:or\s+replace\s+function|table\s+if\s+not\s+exists)\s+public\.(\w+)',
              caseSensitive: false)
          .allMatches(todas))
        m.group(1)!.toLowerCase(),
    };

List<String> _alvosRevoke(String codigo) {
  final alvos = <String>[];
  for (final m in RegExp(r'\brevoke\b([^;]*);', caseSensitive: false).allMatches(codigo)) {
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

class _Falso extends PedidoTelefoneService {
  _Falso(this.pedidos);
  final List<PedidoTelefone> pedidos;
  bool ligadoNaBase = false;
  final List<String> chamadas = <String>[];

  @override
  Future<List<PedidoTelefone>> listar({int dias = 30}) async => pedidos;

  @override
  Future<Map<String, dynamic>> resumo() async => <String, dynamic>{
        'ligado': ligadoNaBase,
        'sms_ativo': false,
        'criar_conta': false,
        'mes_montados': 3,
        'mes_links': 2,
        'mes_pagos': 2,
        'mes_pagos_cents': 3538,
        'mes_pagos_familiar': 1,
        'a_pagar_agora': 0,
        'mensagens_sem_canal': 1,
      };

  @override
  Future<String?> cancelar(String id, String motivo) async {
    chamadas.add('cancelar:$id:$motivo');
    return null;
  }

  @override
  Future<bool> marcarMensagemEnviada(int mensagemId) async {
    chamadas.add('enviada:$mensagemId');
    return true;
  }

  @override
  Future<void> ligar(bool ligado) async {
    chamadas.add('ligar:$ligado');
    ligadoNaBase = ligado;
  }
}

PedidoTelefone _pedido({String estado = 'por_pagar', bool teste = false}) => PedidoTelefone(<String, dynamic>{
      'id': 'p-1',
      'criado_em': '2026-12-06T19:00:00Z',
      'estado': estado,
      'is_teste': teste,
      'loja': 'Tasca da Sé',
      'telefone_quem_liga': '+351912345678',
      'nome_quem_liga': 'Maria Silva',
      'itens': <Map<String, dynamic>>[
        <String, dynamic>{'nome': 'Sopa', 'quantidade': 2},
        <String, dynamic>{'nome': 'Bacalhau', 'quantidade': 1},
      ],
      'morada': 'Rua Direita 1, Guarda',
      'cobrar_cents': 1769,
      'pagador': 'familiar',
      'pagador_nome': 'Rui',
      'link': 'https://app.boraguarda.com/pagar.html?c=${'a' * 64}',
      'mensagens': <Map<String, dynamic>>[
        <String, dynamic>{'id': 7, 'tipo': 'link', 'telefone': '+351936000111', 'texto': 'Bora: link', 'estado': 'sem_canal'},
      ],
    });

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
    test('as 3 partes existem', () {
      for (final p in _partes) {
        expect(File(p).existsSync(), isTrue, reason: p);
      }
    });

    test('0 DROP, 0 TRUNCATE, 0 ALTER FUNCTION e 0 unschedule no código das partes', () {
      expect(RegExp(r'\bdrop\b', caseSensitive: false).hasMatch(codigo), isFalse);
      expect(RegExp(r'\btruncate\b', caseSensitive: false).hasMatch(codigo), isFalse);
      expect(RegExp(r'\balter\s+function\b', caseSensitive: false).hasMatch(codigo), isFalse);
      expect(codigo.contains('unschedule'), isFalse);
    });

    test('REVOKE só em funções e tabelas NOVAS, criadas nas próprias partes', () {
      final criados = _criados(todas);
      final alvos = _alvosRevoke(codigo);
      expect(alvos, isNotEmpty);
      // a sequência da tabela nova (bigserial) também nasce nas partes
      final novos = <String>{...criados, for (final c in criados) '${c}_id_seq'};
      expect(alvos.where((a) => !novos.contains(a)), isEmpty);
      for (final existente in <String>['orders', 'platform_settings', 'payment_drafts', 'client_wallets', 'is_admin', 'create_order', 'quote_order_pricing']) {
        expect(criados.contains(existente), isFalse, reason: existente);
      }
    });

    test('ALTER TABLE só nas tabelas novas; tabelas e índices com IF NOT EXISTS; políticas só se não existirem', () {
      final criados = _criados(todas);
      final alterados = RegExp(r'\balter\s+table\s+public\.(\w+)', caseSensitive: false)
          .allMatches(codigo)
          .map((m) => m.group(1)!.toLowerCase())
          .toSet();
      expect(alterados.difference(criados), isEmpty);
      expect(RegExp(r'create\s+table\s+(?!if\s+not\s+exists)', caseSensitive: false).hasMatch(codigo), isFalse);
      expect(RegExp(r'create\s+(unique\s+)?index\s+(?!if\s+not\s+exists)', caseSensitive: false).hasMatch(codigo),
          isFalse);
      expect(RegExp(r'create\s+function', caseSensitive: false).hasMatch(codigo), isFalse);
      expect(RegExp(r'\bcreate\s+trigger\b', caseSensitive: false).hasMatch(codigo), isFalse);
      final linhas = codigo.split('\n');
      for (var i = 0; i < linhas.length; i++) {
        if (RegExp(r'\bcreate\s+policy\b', caseSensitive: false).hasMatch(linhas[i])) {
          final antes = linhas.sublist(i - 3 < 0 ? 0 : i - 3, i).join('\n');
          expect(antes, contains('if not exists (select 1 from pg_policies'), reason: linhas[i]);
        }
      }
    });
  });

  group('(B) desligado e longe das zonas protegidas', () {
    test('os 3 interruptores nascem DESLIGADOS e não pisam o que existe', () {
      for (final k in <String>['feature_pedido_telefone', 'pedido_telefone_criar_conta', 'pedido_telefone_sms_ativo']) {
        expect(RegExp("\\('$k',\\s*'false'::jsonb").hasMatch(codigo), isTrue, reason: k);
      }
      expect(codigo, contains('on conflict (key) do nothing'));
      expect(codigo.toLowerCase().contains('update public.platform_settings'), isFalse);
    });

    test('nunca escreve em orders, rascunhos, carteiras, ledger ou tokens; nunca usa whatsapp_saida', () {
      final c = codigo.toLowerCase();
      for (final t in <String>['orders', 'payment_drafts', 'client_wallets', 'wallet_transactions', 'ledger_entries', 'bora_tokens', 'payouts']) {
        for (final verbo in <String>['insert into public.$t', 'update public.$t', 'delete from public.$t']) {
          expect(c.contains(verbo), isFalse, reason: verbo);
        }
      }
      expect(c.contains('whatsapp_saida'), isFalse);
      expect(c.contains('finalizepurchase'), isFalse);
      expect(c.contains('add_tokens'), isFalse);
      // o preço é sempre o da cotação oficial
      expect(c, contains('public.quote_order_pricing('));
    });

    test('as Edge do bloco não tocam em carteira, tokens nem whatsapp_saida', () {
      for (final f in <String>[
        'supabase/functions/pedido-telefone/index.ts',
        'supabase/functions/pedido-telefone/logica.ts',
      ]) {
        // o que corre (sem os comentários, que dizem "NUNCA pela fila whatsapp_saida")
        final ts = _ler(f).split('\n').where((l) => !l.trimLeft().startsWith('//')).join('\n');
        for (final p in <String>['whatsapp_saida', 'client_wallets', 'wallet_credit', 'bora_tokens', 'ledger_entries', ".from('orders')"]) {
          expect(ts.contains(p), isFalse, reason: '$f: $p');
        }
      }
      // O PaymentIntent leva o draft_id: é o stripe-webhook de sempre que cria o pedido.
      final edge = _ler('supabase/functions/pedido-telefone/index.ts');
      expect(edge, contains('metadata: { draft_id: draftRow.id'));
      expect(edge, contains("kind: 'pedido_telefone'"));
    });

    test('nenhuma zona protegida foi mexida pelo bloco', () {
      for (final f in <String>[
        'lib/services/pricing_service.dart',
        'supabase/functions/stripe-webhook/index.ts',
        'lib/screens/driver_map_screen.dart',
        'lib/screens/chat_screen.dart',
      ]) {
        if (!File(f).existsSync()) continue;
        expect(_ler(f).contains('B38'), isFalse, reason: f);
      }
    });
  });

  group('(C) PARTES.md e provas', () {
    test('lista as 3 partes pela ordem, cada uma com o md5 do ficheiro', () {
      final partes = _ler('$_pasta/PARTES.md');
      final linhas = RegExp(r'^\|\s*B38\.(\d)\s*\|\s*`([^`]+)`\s*\|\s*`([0-9a-f]{32})`', multiLine: true)
          .allMatches(partes)
          .toList();
      expect(linhas.map((m) => '$_mig/${m.group(2)}').toList(), _partes);
      for (final m in linhas) {
        final p = '$_mig/${m.group(2)}';
        final bytes = File(p).readAsBytesSync().where((b) => b != 13).toList();
        expect(_md5(bytes), m.group(3), reason: p);
      }
    });

    test('reverter e prova em rollback com o md5 do PARTES.md; a prova local acabou certa', () {
      final partes = _ler('$_pasta/PARTES.md');
      for (final f in <String>['REVERTER_b38.sql', 'PROVA_EM_ROLLBACK_b38.sql']) {
        final m = RegExp('`$f`\\s*\\|\\s*`([0-9a-f]{32})`').firstMatch(partes);
        expect(m, isNotNull, reason: f);
        final bytes = File('$_pasta/$f').readAsBytesSync().where((b) => b != 13).toList();
        expect(_md5(bytes), m!.group(1), reason: f);
      }
      expect(_ler('$_pasta/PROVA_EM_ROLLBACK_b38.sql'), contains('TUDO CERTO'));
      final saida = _ler('$_pasta/saida_prova.txt');
      expect(saida, contains('RESULT TUDO CERTO'));
      expect(saida, contains('== FIM: tudo certo'));
      expect(saida, isNot(contains('FALHOU')));
      // as contas à mão do DINHEIRO.md estão provadas
      final dinheiro = _ler('$_pasta/DINHEIRO.md');
      for (final v in <String>['17,69', '18,90', '20,55', '86,59', '35,38']) {
        expect(saida, contains(v), reason: v);
        expect(dinheiro, contains(v), reason: v);
      }
      // a entrega conta ao km proporcional (regra: +0,50 €/km acima de 4), nunca arredondada
      expect(saida, isNot(contains('20,69')));
      expect(_ler('$_pasta/00_base_local.sql'), isNot(contains('ceil(v_km')));
    });

    test('revisão: margem de pagamento, prazo do rascunho, alerta e cron (achados de 07/12)', () {
      final p2 = _codigo(_ler(_partes[1]));
      // o familiar nunca paga mais do que o total lido ao telefone
      expect(p2, contains('if v_cobrar <> v_total then'));
      expect(p2, contains("'margem_de_pagamento'"));
      // a reserva devolve o prazo do link e a Edge põe-no no rascunho (não os 30 min padrão)
      expect(p2, contains("'link_expira_em', v_p.link_expira_em"));
      final edge = _ler('supabase/functions/pedido-telefone/index.ts');
      expect(edge, contains('expires_at: expiraRascunho(r.link_expira_em, Date.now())'));
      // pago sem pedido não fica a tentar em silêncio
      expect(edge, contains('alertarPagoSemPedido(pi.created, Date.now())'));
      expect(edge, contains('PAGO SEM PEDIDO'));
      // o cron só acorda a Edge pelo RGPD quando o prazo de apagar já passou
      final cron = p2.substring(p2.indexOf('function public.pedido_telefone_cron()'));
      expect(cron.substring(0, cron.indexOf('return null;')), contains("'pedido_telefone_apagar_dias'"));
      final saida = _ler('$_pasta/saida_prova.txt');
      expect(saida, contains('OK  margem de pagamento acima de 1'));
      expect(saida, contains('OK  reservar devolve o prazo do link'));
      expect(saida, contains('OK  rascunho vale até ao fim do link + 30 min'));
      expect(saida, contains('OK  pago sem pedido: alerta aos 15 min'));
    });
  });

  group('(D) a atendente de voz', () {
    late String voz;
    setUpAll(() => voz = _ler('supabase/functions/voz-cerebro/index.ts'));

    test('as ferramentas do pedido só entram ao telefone e com o interruptor ligado', () {
      expect(voz, contains('const pedidoLigado = !wa && await pedidoPorTelefoneLigado();'));
      // 08/12/2026 (whatsapp-bora-sabe-tudo): o WhatsApp tem a sua própria lista, sem as ferramentas do pedido.
      // 14/12/2026 (robo-facebook-2026-12-14): o Facebook tem a sua lista, à frente de tudo, também sem as do pedido.
      expect(voz, contains('const tools = fb ? [...FERRAMENTAS.filter((f) => !FORA_DO_FACEBOOK.has(f.name)), ...FERRAMENTAS_FACEBOOK]\n'
          '    : pedidoLigado ? [...FERRAMENTAS, ...FERRAMENTAS_PEDIDO]\n'
          '    : wa ? [...FERRAMENTAS.filter((f) => f.name !== "terminar_chamada"), ...FERRAMENTAS_WHATSAPP] : FERRAMENTAS;'));
      expect(voz, contains('contexto = fb ? contextoFacebook('));
      expect('FERRAMENTAS_PEDIDO]'.allMatches(voz).length, 1);
      expect(voz, contains('.eq("key", "feature_pedido_telefone")'));
      expect(voz, contains('pedidoLigado ? PEDIDO_POR_TELEFONE : ""'));
      // as duas chamadas ao Claude da conversa usam a lista certa; o aquecer fica igual
      expect(RegExp(r'^\s*tools,\s*$', multiLine: true).allMatches(voz).length, 2);
      expect('tools: FERRAMENTAS,'.allMatches(voz).length, 1);
      // e o próprio tratador recusa se o interruptor estiver desligado ou for WhatsApp
      expect(voz, contains('if (!ctx.pedidoLigado || ctx.canal === "whatsapp")'));
    });

    test('as 3 ferramentas são estritas e pedem o sim claro antes de fechar', () {
      for (final n in <String>['procurar_pratos', 'montar_pedido', 'fechar_pedido_e_enviar_link']) {
        expect(voz, contains('name: "$n"'), reason: n);
      }
      expect(voz, contains('pessoa_disse_sim'));
      expect(voz, contains('confirmado: inp?.pessoa_disse_sim === true'));
      expect(voz, contains('Lês SEMPRE o resumo antes de fechar'));
      expect(voz, contains('Não lês o link em voz alta'));
    });

    test('o link nunca volta à atendente (vai por mensagem)', () {
      final edge = _ler('supabase/functions/pedido-telefone/index.ts');
      final i = edge.indexOf('async function acaoConfirmar');
      final corpo = edge.substring(i, edge.indexOf('async function acaoPagar'));
      final volta = corpo.substring(corpo.lastIndexOf('return json('));
      expect(volta.contains('link'), isFalse);
      expect(volta.contains('codigo'), isFalse);
    });
  });

  group('(E) interruptor', () {
    test('no código, nasce desligado, e está na lista editável do painel', () {
      expect(InterruptoresApp.pedidoTelefone, 'feature_pedido_telefone');
      expect(InterruptoresApp.instance.ligadoAgora(InterruptoresApp.pedidoTelefone), isFalse);
      expect(kInterruptoresApp, contains('feature_pedido_telefone'));
    });

    test('o painel tem a entrada no menu', () {
      final menu = _ler('lib/screens/admin/admin_menu_registry.dart');
      expect(menu, contains("id: 'clientes_pedidos_telefone'"));
      expect(menu, contains('builder: () => const AdminPedidosTelefoneScreen()'));
    });
  });

  group('(F) painel e serviço', () {
    test('euros, estados e CSV', () {
      expect(euros(1769), '17,69 €');
      expect(euros(5), '0,05 €');
      expect(euros(-250), '-2,50 €');
      expect(euros(null), '—');
      expect(rotuloEstadoPedidoTelefone('por_pagar'), 'Link enviado, esperando pagamento');
      expect(rotuloEstadoMensagem('sem_canal'), 'Sem SMS: enviar à mão');
      final csv = csvPedidosTelefone(<PedidoTelefone>[_pedido()]).split('\n');
      expect(csv.first, startsWith('id;criado_lisboa;estado'));
      expect(csv[1], contains('"2x Sopa, 1x Bacalhau"'));
      expect(csv[1], contains('"17,69"'));
      expect(csv[1], contains('"familiar"'));
    });

    test('só se cancela antes de haver pagamento', () {
      expect(_pedido(estado: 'por_pagar').podeCancelar, isTrue);
      expect(_pedido(estado: 'cotado').podeCancelar, isTrue);
      expect(_pedido(estado: 'a_pagar').podeCancelar, isFalse);
      expect(_pedido(estado: 'pago').podeCancelar, isFalse);
    });

    testWidgets('mostra o resumo, o pedido, liga o interruptor e cancela com motivo', (t) async {
      final falso = _Falso(<PedidoTelefone>[_pedido(), _pedido(teste: true)]);
      await t.pumpWidget(MaterialApp(home: AdminPedidosTelefoneScreen(service: falso)));
      await t.pumpAndSettle();
      expect(find.text('Pedidos por telefone'), findsOneWidget);
      expect(find.textContaining('35,38 €'), findsOneWidget);
      expect(find.textContaining('1 mensagens esperando envio à mão'), findsOneWidget);
      // o de teste fica escondido por omissão
      expect(find.text('Tasca da Sé · 17,69 €'), findsOneWidget);
      expect(find.textContaining('TESTE'), findsNothing);

      await t.tap(find.byKey(const Key('pedido_telefone_ligar')));
      await t.pumpAndSettle();
      expect(falso.chamadas, contains('ligar:true'));

      await t.tap(find.text('Tasca da Sé · 17,69 €'));
      await t.pumpAndSettle();
      expect(find.text('2× Sopa'), findsOneWidget);
      await t.ensureVisible(find.byTooltip('Marcar como enviada à mão'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Marcar como enviada à mão'));
      await t.pumpAndSettle();
      expect(falso.chamadas, contains('enviada:7'));

      await t.ensureVisible(find.text('Cancelar'));
      await t.pumpAndSettle();
      await t.tap(find.text('Cancelar'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), 'cliente desistiu');
      await t.tap(find.text('Cancelar pedido'));
      await t.pumpAndSettle();
      expect(falso.chamadas, contains('cancelar:p-1:cliente desistiu'));
    });
  });
}
