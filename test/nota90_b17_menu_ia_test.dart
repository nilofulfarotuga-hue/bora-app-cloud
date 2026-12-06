// nota-90 B17 (06/12/2026) — IA de menu: a IA sugere, o parceiro aprova, só o
// aprovado chega ao cliente. A prova na base (RLS, funções, ração) está em
// docs/propostas/nota-90-2026-12-05/b17/saida_prova.txt; aqui provam-se o
// modelo, o serviço, o cartão do parceiro e o ecrã do admin.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show FunctionException;

import 'package:bora_app/models/sugestao_menu_ia.dart';
import 'package:bora_app/screens/admin/admin_menu_ia_screen.dart';
import 'package:bora_app/services/interruptores_app.dart';
import 'package:bora_app/services/menu_ia_service.dart';
import 'package:bora_app/widgets/descricao_ia_cartao.dart';

/// Um "servidor" de brincar com um prato, que faz o mesmo que as funções da
/// PROPOSTA: a sugestão fica à parte; só `menu_ia_aprovar` muda o prato.
class _ServidorDeBrincar {
  String descricaoDoPrato = 'Bacalhau';
  List<String> etiquetasDoPrato = const [];
  final Map<String, Map<String, dynamic>> sugestoes = {};
  final List<String> chamadas = [];

  Future<Object?> invocar(String f, Map<String, dynamic> corpo) async {
    chamadas.add(f);
    final id = 's${sugestoes.length + 1}';
    sugestoes[id] = {
      'id': id,
      'product_id': corpo['product_id'],
      'restaurant_id': 'loja-1',
      'descricao_sugerida': 'Bacalhau desfiado com batata palha, ovo e salsa.',
      'etiquetas_sugeridas': ['picante'],
      'estado': 'sugerido',
    };
    return {
      'ok': true,
      'sugestao': {
        'id': id,
        'descricao': 'Bacalhau desfiado com batata palha, ovo e salsa.',
        'etiquetas': ['picante'],
      },
    };
  }

  Future<Object?> rpc(String nome, Map<String, dynamic> p) async {
    chamadas.add(nome);
    final s = sugestoes[p['p_sugestao_id']];
    if (s == null) return {'ok': false, 'motivo': 'nao_existe'};
    if (s['estado'] != 'sugerido') return {'ok': false, 'motivo': 'ja_decidida'};
    if (nome == 'menu_ia_aprovar') {
      s['estado'] = 'aprovado';
      s['descricao_final'] = p['p_descricao'];
      s['etiquetas_finais'] = p['p_etiquetas'];
      descricaoDoPrato = p['p_descricao'] as String;
      etiquetasDoPrato = List<String>.from(p['p_etiquetas'] as List);
    } else {
      s['estado'] = 'rejeitado';
    }
    return {'ok': true};
  }

  Future<List<Map<String, dynamic>>> lerPendente(String productId) async => [
        for (final s in sugestoes.values)
          if (s['product_id'] == productId && s['estado'] == 'sugerido') s,
      ];

  MenuIaService servico() =>
      MenuIaService(invocar: invocar, rpc: rpc, lerPendente: lerPendente);
}

SugestaoMenuIa _s(String estado, {String? final_}) => SugestaoMenuIa.fromMap({
      'id': 'x',
      'product_id': 'prato-1',
      'restaurant_id': 'loja-1',
      'descricao_sugerida': 'Texto da IA',
      'etiquetas_sugeridas': ['Picante', 'inventada'],
      'estado': estado,
      'descricao_final': final_,
      'products': {'name': 'Bacalhau à Brás'},
    });

void main() {
  tearDown(() => InterruptoresApp.instance.esquecer());

  group('modelo', () {
    test('lê a linha da base e limpa as etiquetas', () {
      final s = _s('sugerido');
      expect(s.estado, EstadoSugestaoMenuIa.sugerido);
      expect(s.etiquetasSugeridas, ['picante']);
      expect(s.nomeProduto, 'Bacalhau à Brás');
      expect(s.pendente, isTrue);
      expect(EstadoSugestaoMenuIa.daChave('xpto'), EstadoSugestaoMenuIa.sugerido);
    });

    test('PRONTO: a sugerida é invisível ao cliente, a aprovada é visível', () {
      expect(_s('sugerido').visivelAoCliente, isFalse);
      expect(_s('rejeitado').visivelAoCliente, isFalse);
      final aprovada = _s('aprovado', final_: 'Bacalhau desfiado com ovo.');
      expect(aprovada.visivelAoCliente, isTrue);
    });

    test('PRONTO: a app do cliente nunca lê menu_ia_sugestoes (só products.description)', () {
      // A garantia real é a RLS (prova na base); aqui prova-se que nenhum
      // ecrã/serviço do cliente vai buscar a sugestão: só o serviço do
      // parceiro e o painel admin tocam na tabela.
      final leitores = <String>[];
      for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
        if (!f.path.endsWith('.dart')) continue;
        if (f.readAsStringSync().contains("'menu_ia_sugestoes'")) {
          leitores.add(f.path.replaceAll(r'\\', '/'));
        }
      }
      leitores.sort();
      expect(leitores, [
        'lib/screens/admin/admin_menu_ia_screen.dart',
        'lib/services/menu_ia_service.dart',
      ]);
    });
  });

  group('serviço', () {
    test('respostas da Edge Function em palavras do parceiro', () {
      final ok = interpretarPedidoMenuIa({
        'ok': true,
        'sugestao': {'id': 'a', 'descricao': ' Texto ', 'etiquetas': ['vegetariano', 'xx']},
      }, productId: 'p', restaurantId: 'l');
      expect(ok.sugestao?.descricaoSugerida, 'Texto');
      expect(ok.sugestao?.etiquetasSugeridas, ['vegetariano']);
      expect(ok.sugestao?.visivelAoCliente, isFalse);
      String? m(Object? r) =>
          interpretarPedidoMenuIa(r, productId: 'p', restaurantId: 'l').mensagem;
      expect(m({'ok': false, 'reason': 'desligado'}), 'A descrição por IA está desligada.');
      expect(m({'ok': false, 'reason': 'racao_esgotada'}),
          'Chegaste ao limite de sugestões de hoje. Amanhã há mais.');
      expect(m({'ok': false, 'reason': 'ia_indisponivel'}),
          'A IA não respondeu. Tenta outra vez daqui a pouco.');
      expect(m({'ok': false, 'error': 'nao_e_a_tua_loja'}), 'Este prato não é da tua loja.');
      expect(m(null), 'Não foi possível pedir a sugestão. Tenta outra vez.');
      expect(mensagemDecisaoMenuIa({'ok': true}), isNull);
      expect(mensagemDecisaoMenuIa({'ok': false, 'motivo': 'ja_decidida'}),
          'Esta sugestão já foi decidida.');
    });

    test('aprovar sem texto nem chega ao servidor; com texto manda etiquetas limpas', () async {
      final srv = _ServidorDeBrincar();
      final servico = srv.servico();
      final r = await servico.pedir('prato-1', 'loja-1');
      expect(await servico.aprovar(r.sugestao!.id, '   ', const []),
          'Escreve uma descrição antes de aprovar.');
      expect(srv.chamadas, ['descricao-menu-ia']);
      expect(await servico.aprovar(r.sugestao!.id, ' Novo texto ', ['Sem glúten', 'x']), isNull);
      expect(srv.descricaoDoPrato, 'Novo texto');
      expect(srv.etiquetasDoPrato, ['sem_gluten']);
    });

    test('CSV do painel com cabeçalho e aspas escapadas', () {
      final csv = csvSugestoesMenuIa([_s('aprovado', final_: 'Com "aspas"')]);
      final linhas = csv.trim().split('\n');
      expect(linhas.first, startsWith('criado_em;loja;produto_id;produto;estado'));
      expect(linhas[1], contains('"Com ""aspas"""'));
      expect(linhas[1], contains('"aprovado"'));
    });
  });

  group('cartão do parceiro', () {
    Future<void> montar(WidgetTester t, _ServidorDeBrincar srv,
        {void Function(String, List<String>)? aoAprovar}) async {
      await t.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: DescricaoIaCartao(
              productId: 'prato-1',
              restaurantId: 'loja-1',
              servico: srv.servico(),
              aoAprovar: aoAprovar ?? (_, __) {},
            ),
          ),
        ),
      ));
      await t.pumpAndSettle();
    }

    testWidgets('desligado no painel: não aparece', (t) async {
      InterruptoresApp.instance.definirParaTeste({InterruptoresApp.menuIaDescricoes: false});
      await montar(t, _ServidorDeBrincar());
      expect(find.byKey(const Key('cartao_descricao_ia')), findsNothing);
    });

    testWidgets('PRONTO: pede, a sugestão fica por aprovar; aprova e o cliente passa a ver',
        (t) async {
      InterruptoresApp.instance.definirParaTeste({InterruptoresApp.menuIaDescricoes: true});
      final srv = _ServidorDeBrincar();
      String? aprovada;
      await montar(t, srv, aoAprovar: (d, _) => aprovada = d);

      await t.tap(find.byKey(const Key('btn_pedir_descricao_ia')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('descricao_ia_pendente')), findsOneWidget);
      // Sugerida: o prato (o que o cliente vê) continua igual.
      expect(srv.descricaoDoPrato, 'Bacalhau');

      await t.enterText(find.byKey(const Key('campo_descricao_ia')),
          'Bacalhau desfiado com batata palha e ovo.');
      await t.tap(find.byKey(const Key('etiqueta_ia_picante'))); // tira o picante
      await t.pump();
      await t.tap(find.byKey(const Key('etiqueta_ia_vegetariano'))); // engano de propósito
      await t.pump();
      await t.tap(find.byKey(const Key('etiqueta_ia_vegetariano'))); // e corrige
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('btn_aprovar_descricao_ia')));
      await t.pumpAndSettle();

      expect(srv.descricaoDoPrato, 'Bacalhau desfiado com batata palha e ovo.');
      expect(srv.etiquetasDoPrato, isEmpty);
      expect(aprovada, 'Bacalhau desfiado com batata palha e ovo.');
      expect(find.text('Aprovado. Os clientes já veem a descrição nova.'), findsOneWidget);
      expect(find.byKey(const Key('btn_pedir_descricao_ia')), findsOneWidget);
    });

    testWidgets('deitar fora não muda o prato; a pendente aparece ao abrir', (t) async {
      InterruptoresApp.instance.definirParaTeste({InterruptoresApp.menuIaDescricoes: true});
      final srv = _ServidorDeBrincar();
      await srv.invocar('descricao-menu-ia', {'product_id': 'prato-1'});
      await montar(t, srv);
      expect(find.byKey(const Key('descricao_ia_pendente')), findsOneWidget);
      await t.tap(find.byKey(const Key('btn_rejeitar_descricao_ia')));
      await t.pumpAndSettle();
      expect(srv.descricaoDoPrato, 'Bacalhau');
      expect(srv.sugestoes['s1']!['estado'], 'rejeitado');
    });
  });

  group('painel admin', () {
    testWidgets('vê, filtra e liga/desliga', (t) async {
      final gravados = <String, Object>{};
      await t.pumpWidget(MaterialApp(
        home: AdminMenuIaScreen(
          ler: () async => DadosMenuIaAdmin(
            ligado: false,
            racao: 20,
            sugestoes: [_s('sugerido'), _s('aprovado', final_: 'Final')],
          ),
          gravar: (k, v) async => gravados[k] = v,
        ),
      ));
      await t.pumpAndSettle();
      expect(find.text('IA de menu'), findsOneWidget);
      expect(find.text('Por aprovar (1)'), findsOneWidget);
      expect(find.text('Aprovadas (1)'), findsOneWidget);
      await t.tap(find.byKey(const Key('admin_menu_ia_interruptor')));
      await t.pumpAndSettle();
      expect(gravados['feature_menu_ia_descricoes'], true);
      await t.enterText(find.byKey(const Key('admin_menu_ia_racao')), '35');
      await t.tap(find.text('Gravar'));
      await t.pumpAndSettle();
      expect(gravados['menu_ia_racao_diaria'], 35);
    });

    testWidgets('paridade: o admin aprova ou descarta uma sugestão pendente', (t) async {
      final srv = _ServidorDeBrincar();
      await srv.invocar('descricao-menu-ia', {'product_id': 'prato-1'});
      await srv.invocar('descricao-menu-ia', {'product_id': 'prato-2'});
      await t.pumpWidget(MaterialApp(
        home: AdminMenuIaScreen(
          ler: () async => DadosMenuIaAdmin(
            ligado: true,
            racao: 20,
            sugestoes: [for (final m in srv.sugestoes.values) SugestaoMenuIa.fromMap(m)],
          ),
          gravar: (k, v) async {},
          servico: srv.servico(),
        ),
      ));
      await t.pumpAndSettle();
      expect(find.text('Por aprovar (2)'), findsOneWidget);
      await t.tap(find.byKey(const Key('admin_menu_ia_aprovar_s1')));
      await t.pumpAndSettle();
      expect(srv.sugestoes['s1']!['estado'], 'aprovado');
      expect(srv.descricaoDoPrato, 'Bacalhau desfiado com batata palha, ovo e salsa.');
      expect(find.text('Aprovadas (1)'), findsOneWidget);
      expect(find.byKey(const Key('admin_menu_ia_aprovar_s1')), findsNothing);
      await t.tap(find.byKey(const Key('admin_menu_ia_descartar_s2')));
      await t.pumpAndSettle();
      expect(srv.sugestoes['s2']!['estado'], 'rejeitado');
      expect(find.text('Descartadas (1)'), findsOneWidget);
    });
  });

  group('FunctionException (HTTP fora de 2xx)', () {
    test('403 da Edge Function mostra o motivo, não a mensagem genérica', () async {
      final servico = MenuIaService(
        invocar: (f, c) async => throw const FunctionException(
            status: 403, details: {'ok': false, 'error': 'nao_e_a_tua_loja'}),
        rpc: (n, p) async => null,
        lerPendente: (id) async => [],
      );
      final r = await servico.pedir('prato-1', 'loja-1');
      expect(r.sugestao, isNull);
      expect(r.mensagem, 'Este prato não é da tua loja.');
    });
  });
}
