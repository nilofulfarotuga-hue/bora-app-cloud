// nota-90-2026-12-05, bloco B9: paridade no painel admin (PT-BR).
// O admin vê as lojas que cada coleção mostra agora, liga/desliga a seção e
// cada coleção, marca as lojas da terra e edita as listas prontas. O ecrã está
// registado no menu.
import 'package:bora_app/models/descobrir.dart';
import 'package:bora_app/screens/admin/admin_descobrir_screen.dart';
import 'package:bora_app/screens/admin/admin_menu_registry.dart';
import 'package:bora_app/services/admin_descobrir_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class FonteAdminFalsa implements AdminDescobrirFonte {
  bool? oLigado = true;
  bool falhaAoGravar = false;
  Map<String, dynamic> aConfig = {
    'minimo_lojas': 3,
    'a_bombar_hoje': {'ligada': true},
    'bem_avaliados': {'ligada': true, 'nota_minima': 4.0},
    'para_o_frio': {
      'ligada': true,
      'termos': ['sopa', 'caldo'],
    },
  };
  List<LojaDaTerraAdmin> asLojas = const [
    LojaDaTerraAdmin(id: 'boom', nome: 'Boom Burger', daTerra: true),
    LojaDaTerraAdmin(id: 'fuku', nome: 'Fuku Sushi', daTerra: true),
    LojaDaTerraAdmin(id: 'goola', nome: 'Goola Açaí', daTerra: true),
    LojaDaTerraAdmin(id: 'mc', nome: 'McDonald\'s', daTerra: false),
  ];
  List<ListaPronta> asListas = const [
    ListaPronta(
      id: 'u1',
      slug: 'pequeno-almoco',
      titulo: 'Pequeno-almoço',
      ordem: 1,
      itens: [ItemListaPronta(nome: 'Leite', pesquisa: 'leite meio gordo')],
    ),
  ];

  final gravacoes = <String>[];
  ListaPronta? listaGravada;

  @override
  Future<bool?> ligado() async => oLigado;

  @override
  Future<void> definirLigado(bool valor) async {
    if (falhaAoGravar) throw Exception('sem rede');
    oLigado = valor;
    gravacoes.add('ligado=$valor');
  }

  @override
  Future<Map<String, dynamic>> config() async => aConfig;

  @override
  Future<void> gravarConfig(Map<String, dynamic> config) async {
    aConfig = config;
    gravacoes.add('config');
  }

  @override
  Future<List<ColecaoLojas>> colecoes() async => [
        ColecaoLojas(
          colecao: ColecaoDescobrir.aBombarHoje,
          janelaHoras: 72,
          lojaIds: const ['goola', 'boom', 'fuku'],
          ligada: (aConfig['a_bombar_hoje'] as Map?)?['ligada'] != false,
        ),
        const ColecaoLojas(
          colecao: ColecaoDescobrir.bemAvaliados,
          lojaIds: ['boom', 'apagada'],
          visivel: false,
        ),
      ];

  @override
  Future<List<LojaDaTerraAdmin>> lojas() async => asLojas;

  @override
  Future<void> marcarDaTerra(String restaurantId, bool daTerra) async {
    asLojas = [
      for (final l in asLojas)
        l.id == restaurantId ? l.com(daTerra: daTerra) : l,
    ];
    gravacoes.add('terra:$restaurantId=$daTerra');
  }

  @override
  Future<List<ListaPronta>> listas() async => asListas;

  @override
  Future<void> gravarLista(ListaPronta lista) async {
    listaGravada = lista;
    gravacoes.add('lista:${lista.slug}');
  }
}

Future<void> abrir(WidgetTester tester, FonteAdminFalsa fonte) async {
  tester.view.physicalSize = const Size(1200, 3600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester
      .pumpWidget(MaterialApp(home: AdminDescobrirScreen(fonte: fonte)));
  await tester.pumpAndSettle();
}

void main() {
  test('o ecrã está no menu do painel, fora do arquivo', () {
    final item = adminMenuSections()
        .where((s) => !s.archived)
        .expand((s) => s.items)
        .where((i) => i.id == 'clientes_descobrir')
        .toList();
    expect(item, hasLength(1));
    expect(item.single.title, 'Descobrir');
    expect(item.single.builder(), isA<AdminDescobrirScreen>());
    final achados = adminMenuBuscar(adminMenuSections(), 'listas prontas');
    expect(achados.map((r) => r.item.id), contains('clientes_descobrir'));
  });

  testWidgets('mostra as lojas de cada coleção agora, pela ordem do cliente',
      (tester) async {
    await abrir(tester, FonteAdminFalsa());
    expect(
        find.text('Lojas agora, na ordem do cliente: '
            'Goola Açaí, Boom Burger, Fuku Sushi'),
        findsOneWidget);
    expect(find.textContaining('últimas 72 horas'), findsOneWidget);
    // Loja que já não existe aparece pelo id, não some calada.
    expect(find.text('Lojas agora, na ordem do cliente: Boom Burger, apagada'),
        findsOneWidget);
    // Menos de 3 lojas: o painel diz que o cliente não vê.
    expect(
        find.byKey(const Key('colecao_poucas_bem_avaliados')), findsOneWidget);
    expect(find.byKey(const Key('colecao_poucas_a_bombar_hoje')), findsNothing);
    // As 6 coleções têm cartão, mesmo as que o servidor não devolveu.
    for (final c in ColecaoDescobrir.values) {
      expect(find.byKey(Key('colecao_ligada_${c.chave}')), findsOneWidget);
    }
  });

  testWidgets('desligar uma coleção grava só a chave dela na configuração',
      (tester) async {
    final fonte = FonteAdminFalsa();
    await abrir(tester, fonte);
    await tester.tap(find.byKey(const Key('colecao_ligada_a_bombar_hoje')));
    await tester.pumpAndSettle();
    expect(fonte.gravacoes, ['config']);
    expect((fonte.aConfig['a_bombar_hoje'] as Map)['ligada'], isFalse);
    expect((fonte.aConfig['bem_avaliados'] as Map)['nota_minima'], 4.0,
        reason: 'o resto da configuração fica como estava');
    final interruptor = tester.widget<SwitchListTile>(
        find.byKey(const Key('colecao_ligada_a_bombar_hoje')));
    expect(interruptor.value, isFalse);
  });

  testWidgets('desligar a seção inteira usa o interruptor feature_descobrir',
      (tester) async {
    final fonte = FonteAdminFalsa();
    await abrir(tester, fonte);
    await tester.tap(find.byKey(const Key('descobrir_interruptor')));
    await tester.pumpAndSettle();
    expect(fonte.gravacoes, ['ligado=false']);
    expect(kChaveDescobrirLigado, 'feature_descobrir');
  });

  testWidgets('falha ao gravar aparece escrita no ecrã', (tester) async {
    final fonte = FonteAdminFalsa()..falhaAoGravar = true;
    await abrir(tester, fonte);
    await tester.tap(find.byKey(const Key('descobrir_interruptor')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('descobrir_admin_erro')), findsOneWidget);
    expect(fonte.oLigado, isTrue);
  });

  testWidgets('ajustes: mínimo de lojas e palavras do frio', (tester) async {
    final fonte = FonteAdminFalsa();
    await abrir(tester, fonte);
    await tester.enterText(find.byKey(const Key('descobrir_minimo')), '4');
    await tester.enterText(
        find.byKey(const Key('descobrir_termos_frio')), 'Sopa, canja ,, Ramen');
    await tester.tap(find.byKey(const Key('descobrir_salvar_ajustes')));
    await tester.pumpAndSettle();
    expect(fonte.aConfig['minimo_lojas'], 4);
    expect((fonte.aConfig['para_o_frio'] as Map)['termos'],
        ['sopa', 'canja', 'ramen']);
    expect((fonte.aConfig['para_o_frio'] as Map)['ligada'], isTrue);
  });

  testWidgets('aba Lojas da terra: marcar e desmarcar', (tester) async {
    final fonte = FonteAdminFalsa();
    await abrir(tester, fonte);
    await tester.tap(find.text('Lojas da terra'));
    await tester.pumpAndSettle();
    expect(
        tester.widget<SwitchListTile>(find.byKey(const Key('terra_mc'))).value,
        isFalse);
    await tester.tap(find.byKey(const Key('terra_boom')));
    await tester.pumpAndSettle();
    expect(fonte.gravacoes, ['terra:boom=false']);
    expect(
        tester
            .widget<SwitchListTile>(find.byKey(const Key('terra_boom')))
            .value,
        isFalse);
  });

  testWidgets('aba Listas prontas: criar uma lista nova', (tester) async {
    final fonte = FonteAdminFalsa();
    await abrir(tester, fonte);
    await tester.tap(find.text('Listas prontas'));
    await tester.pumpAndSettle();
    expect(find.text('Pequeno-almoço'), findsOneWidget);

    await tester.tap(find.byKey(const Key('lista_nova')));
    await tester.pumpAndSettle();
    // Sem título nem produtos não grava e diz porquê.
    await tester.tap(find.byKey(const Key('lista_salvar')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('lista_editor_erro')), findsOneWidget);
    expect(fonte.listaGravada, isNull);

    await tester.enterText(
        find.byKey(const Key('lista_campo_titulo')), 'Lanche da tarde');
    await tester.enterText(find.byKey(const Key('lista_campo_itens')),
        'Bolachas | bolachas maria | 2\nSumo');
    await tester.tap(find.byKey(const Key('lista_salvar')));
    await tester.pumpAndSettle();

    final nova = fonte.listaGravada!;
    expect(nova.id, isNull, reason: 'lista nova');
    expect(nova.slug, 'lanche-da-tarde');
    expect(nova.itens.map((i) => i.toJson()), [
      {'nome': 'Bolachas', 'pesquisa': 'bolachas maria', 'unidades': 2},
      {'nome': 'Sumo', 'pesquisa': 'Sumo', 'unidades': 1},
    ]);
    expect(nova.ativa, isTrue);
  });

  testWidgets('aba Listas prontas: desligar e editar uma lista que existe',
      (tester) async {
    final fonte = FonteAdminFalsa();
    await abrir(tester, fonte);
    await tester.tap(find.text('Listas prontas'));
    await tester.pumpAndSettle();

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(fonte.listaGravada!.id, 'u1');
    expect(fonte.listaGravada!.ativa, isFalse);
    expect(fonte.listaGravada!.itens, hasLength(1),
        reason: 'desligar não mexe nos produtos');

    await tester.tap(find.byKey(const Key('lista_editar_pequeno-almoco')));
    await tester.pumpAndSettle();
    expect(find.text('Leite | leite meio gordo | 1'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('lista_campo_itens')),
        'Leite | leite meio gordo | 1\nManteiga | manteiga com sal | 1');
    await tester.tap(find.byKey(const Key('lista_salvar')));
    await tester.pumpAndSettle();
    expect(fonte.listaGravada!.id, 'u1');
    expect(fonte.listaGravada!.slug, 'pequeno-almoco',
        reason: 'o identificador nunca muda ao editar');
    expect(fonte.listaGravada!.itens.map((i) => i.nome), ['Leite', 'Manteiga']);
  });

  testWidgets('servidor ainda sem a migração: explica em vez de rebentar',
      (tester) async {
    final fonte = FonteAdminFalsa()..oLigado = null;
    await abrir(tester, fonte);
    expect(
        find.byKey(const Key('descobrir_admin_por_instalar')), findsOneWidget);
    expect(find.byKey(const Key('descobrir_interruptor')), findsNothing);
  });
}
