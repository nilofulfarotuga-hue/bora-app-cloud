// Loja semanal de terça (missão loja-semanal-terca-2026-12-13 + adendo 1).
// Contas do texto da missão (B9): camisola 23,49 · com nome e número 33,49 ·
// rápida 26,99 · ovos 14,90 + 3,49 = 18,39. E a escolha obrigatória no carrinho.
import 'package:bora_app/models/cart_item.dart';
import 'package:bora_app/models/order_service_type.dart';
import 'package:bora_app/models/product_option.dart';
import 'package:bora_app/models/restaurant_model.dart';
import 'package:bora_app/services/entrega_semanal.dart';
import 'package:bora_app/stores/cart_store.dart';
import 'package:bora_app/utils/euros.dart' as euros;
import 'package:bora_app/utils/nota_do_pedido.dart';
import 'package:bora_app/widgets/aviso_alergenios.dart';
import 'package:bora_app/widgets/camisola3d/camisola3d.dart';
import 'package:bora_app/widgets/entrega_semanal_seletor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

/// O que o servidor (`entrega_semanal_opcoes`) responde para as duas lojas.
Map<String, dynamic> opcoes({required bool rapida, bool diario = false, bool levantar = false, double taxaEntrega = 2.5}) => {
      'ligado': true,
      'modo_diario': diario,
      'levantar': {'disponivel': levantar, 'texto': 'Levantar na loja do clube — Estádio Municipal da Guarda'},
      'taxa_entrega': taxaEntrega,
      'taxa_servico': 0.99,
      'corte_texto': 'Encomendas até domingo às 23:59',
      'datas': [
        {
          'data': '2026-12-15',
          'rotulo': 'terça-feira, 15 de dezembro',
          'janelas': [
            {'id': 'manha', 'nome': 'Manhã', 'inicio': '09:00', 'fim': '13:00'},
            {'id': 'tarde', 'nome': 'Tarde', 'inicio': '14:00', 'fim': '18:00'},
            {'id': 'noite', 'nome': 'Noite', 'inicio': '19:00', 'fim': '22:00'},
          ],
        },
      ],
      'rapida': {'disponivel': rapida, 'taxa': rapida ? 6.0 : 0},
    };

final marcacoes = <Map<String, dynamic>>[];

Future<Object?> servidor(String fn, Map<String, dynamic> p) async {
  switch (fn) {
    case 'entrega_semanal_opcoes':
      final rid = p['p_restaurant_id'];
      if (rid == 'guarda-fc-loja') return opcoes(rapida: true, levantar: true);
      if (rid == 'ovos-frescos-guarda') return opcoes(rapida: false, diario: true, taxaEntrega: 0);
      return {'ligado': false};
    case 'entrega_semanal_lojas_resumo':
      return [
        {'restaurant_id': 'guarda-fc-loja', 'taxa_entrega': 2.5, 'modo_diario': false, 'dias': [2], 'de': '10:00', 'ate': '20:00'},
        {'restaurant_id': 'ovos-frescos-guarda', 'taxa_entrega': 0, 'modo_diario': true, 'dias': [1, 2, 3, 4, 5, 6, 7], 'de': '10:00', 'ate': '20:00'},
      ];
    case 'client_preparar_entrega_semanal':
      marcacoes.add(p);
      if (p['p_modo'] == 'rapida' && p['p_restaurant_id'] != 'guarda-fc-loja') {
        return {'ok': false, 'error': 'rapida_desligada'};
      }
      if (p['p_modo'] == 'levantar' && p['p_restaurant_id'] != 'guarda-fc-loja') {
        return {'ok': false, 'error': 'levantar_desligado'};
      }
      if (p['p_modo'] == 'terca' && p['p_data'] != '2026-12-15') {
        return {'ok': false, 'error': 'data_fora_do_prazo'};
      }
      return {'ok': true};
  }
  return null;
}

Future<CartStore> carrinho(String loja) async {
  final c = CartStore();
  c.configureSession(
    serviceType: OrderServiceType.restaurant,
    isPartnerStore: true,
    vendorName: loja,
    vendorRestaurantId: loja,
    distanceKm: 3,
  );
  await EntregaSemanalEstado.instance.verificarLoja(loja);
  return c;
}

String eur(double v) => v.toStringAsFixed(2);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final e = EntregaSemanalEstado.instance;

  setUp(() {
    e.repor();
    e.chamarParaTeste = servidor;
    marcacoes.clear();
  });
  tearDown(e.repor);

  group('visitante sem conta (link do site, 14/12/2026)', () {
    test('escolhe a janela sem sessão: fica no carrinho, o servidor não é chamado', () async {
      e.temSessaoParaTeste = () => false;
      final c = await carrinho('guarda-fc-loja');
      c.addItem(CartItem(productId: 'gfc-camisola-principal-2026-27', name: 'Camisola', price: 30, quantity: 1));
      expect(c.entregaSemanalEmFalta, isTrue);
      expect(await e.escolher('guarda-fc-loja', const EscolhaSemanal.terca(data: '2026-12-15', janelaId: 'tarde')), isNull);
      expect(c.entregaSemanalEmFalta, isFalse, reason: 'o Finalizar já não pede a janela');
      expect(marcacoes, isEmpty, reason: 'sem sessão o servidor devolvia sem_sessao');
      expect(e.textoChegada('guarda-fc-loja'), contains('Tarde'));
    });

    test('sem sessão, uma janela que a loja não oferece não fica guardada', () async {
      e.temSessaoParaTeste = () => false;
      await carrinho('guarda-fc-loja');
      expect(await e.escolher('guarda-fc-loja', const EscolhaSemanal.terca(data: '2026-12-22', janelaId: 'tarde')),
          'janela_invalida');
      expect(e.escolhaDe('guarda-fc-loja'), isNull);
    });

    test('depois de entrar, a escolha guardada marca-se no servidor antes do pagamento', () async {
      var sessao = false;
      e.temSessaoParaTeste = () => sessao;
      await carrinho('ovos-frescos-guarda');
      expect(await e.escolher('ovos-frescos-guarda', const EscolhaSemanal.terca(data: '2026-12-15', janelaId: 'manha')), isNull);
      expect(marcacoes, isEmpty);
      sessao = true; // entrou na conta no "Finalizar pedido"
      expect(await e.prepararAntesDeCriar('ovos-frescos-guarda'), isNull);
      expect(marcacoes.single, containsPair('p_janela', 'manha'));
      expect(marcacoes.single, containsPair('p_data', '2026-12-15'));
      expect(e.escolhaDe('ovos-frescos-guarda'), isNotNull, reason: 'a janela continua escolhida');
    });
  });

  test('lê as opções do servidor (datas, janelas, taxas, rápida)', () {
    final o = OpcoesSemanal.fromJson(opcoes(rapida: true));
    expect(o.ligado, isTrue);
    expect(o.taxaEntrega, 2.5);
    expect(o.taxaServico, 0.99);
    expect(o.datas.single.janelas.map((j) => j.rotulo),
        ['Manhã (09:00–13:00)', 'Tarde (14:00–18:00)', 'Noite (19:00–22:00)']);
    expect(o.rapidaDisponivel, isTrue);
    expect(o.taxaRapida, 6.0);
    expect(OpcoesSemanal.fromJson({'ligado': false}).ligado, isFalse);
    expect(OpcoesSemanal.fromJson(null).ligado, isFalse, reason: 'sem servidor = loja normal');
  });

  test('camisola 20,00 € à terça: 20,00 + 2,50 + 0,99 = 23,49 €', () async {
    final c = await carrinho('guarda-fc-loja');
    c.addItem(CartItem(productId: 'gfc-camisola-principal-2026-27', name: 'Camisola', price: 20, quantity: 1));
    expect(c.entregaSemanal, isTrue);
    expect(c.entregaSemanalEmFalta, isTrue, reason: 'tem de escolher dia e janela');
    expect(await e.escolher('guarda-fc-loja', const EscolhaSemanal.terca(data: '2026-12-15', janelaId: 'tarde')), isNull);
    expect(c.entregaSemanalEmFalta, isFalse);
    final b = c.pricingBreakdown;
    expect(eur(b.subtotal), '20.00');
    expect(eur(b.deliveryFee), '2.50');
    expect(eur(b.serviceFee), '0.99');
    expect(b.bagFee, 0);
    expect(b.platformCommission, 0);
    expect(eur(b.customerTotal), '23.49');
    expect(e.rotuloEntrega('guarda-fc-loja'), 'Entrega terça');
    expect(marcacoes.last, containsPair('p_janela', 'tarde'));
  });

  test('camisola com nome e número (+5 + 5): 33,49 €', () async {
    final c = await carrinho('guarda-fc-loja');
    c.addItem(CartItem(
      productId: 'gfc-camisola-principal-2026-27',
      name: 'Camisola',
      price: 30,
      basePrice: 20,
      quantity: 1,
      selectedOptions: const [
        SelectedOption(group: 'Tamanho', items: ['M']),
        SelectedOption(group: 'Nome', items: ['Com nome'], texto: 'SILVA'),
        SelectedOption(group: 'Número', items: ['Com número'], texto: '10'),
      ],
    ));
    await e.escolher('guarda-fc-loja', const EscolhaSemanal.terca(data: '2026-12-15', janelaId: 'manha'));
    expect(eur(c.pricingBreakdown.customerTotal), '33.49');
  });

  test('entrega rápida da Guarda FC: 20,00 + 6,00 + 0,99 = 26,99 €', () async {
    final c = await carrinho('guarda-fc-loja');
    c.addItem(CartItem(productId: 'gfc-camisola-principal-2026-27', name: 'Camisola', price: 20, quantity: 1));
    expect(await e.escolher('guarda-fc-loja', const EscolhaSemanal.rapida()), isNull);
    expect(eur(c.pricingBreakdown.deliveryFee), '6.00');
    expect(eur(c.pricingBreakdown.customerTotal), '26.99');
    expect(e.rotuloEntrega('guarda-fc-loja'), 'Entrega rápida');
  });

  test('ovos 60 (14,90 €): entrega grátis, 14,90 + 0,99 = 15,89 € e sem entrega rápida', () async {
    final c = await carrinho('ovos-frescos-guarda');
    c.addItem(CartItem(productId: 'ovos-l-caixa-60', name: 'Ovos 60', price: 14.90, quantity: 1));
    expect(e.opcoesDe('ovos-frescos-guarda')!.rapidaDisponivel, isFalse);
    expect(await e.escolher('ovos-frescos-guarda', const EscolhaSemanal.rapida()), 'rapida_desligada');
    await e.escolher('ovos-frescos-guarda', const EscolhaSemanal.terca(data: '2026-12-15', janelaId: 'noite'));
    final b = c.pricingBreakdown;
    expect(eur(b.deliveryFee + b.serviceFee), '0.99');
    expect(eur(b.customerTotal), '15.89');
  });

  test('ovos todos os dias, entrega grátis (Danilo 13/12 21:06): 2 caixas de 60 = 29,80 + 0,99 = 30,79 €', () async {
    final c = await carrinho('ovos-frescos-guarda');
    c.addItem(CartItem(productId: 'ovos-l-caixa-60', name: 'Ovos 60', price: 14.90, quantity: 2));
    final o = e.opcoesDe('ovos-frescos-guarda')!;
    expect(o.modoDiario, isTrue);
    expect(o.levantarDisponivel, isFalse, reason: 'nos ovos não há ir buscar');
    expect(c.lojaSemanal, isTrue, reason: 'sem o "Ir buscar" genérico no carrinho');
    expect(c.agendamentoDisponivel, isFalse, reason: 'sem "Entregar agora / Agendar"');
    expect(await e.escolher('ovos-frescos-guarda', const EscolhaSemanal.levantar()), 'levantar_desligado');
    await e.escolher('ovos-frescos-guarda', const EscolhaSemanal.terca(data: '2026-12-15', janelaId: 'manha'));
    expect(e.rotuloEntrega('ovos-frescos-guarda'), 'Entrega grátis');
    expect(e.taxaEntregaDaLoja('ovos-frescos-guarda'), 0);
    expect(c.pricingBreakdown.deliveryFee, 0);
    expect(eur(c.pricingBreakdown.customerTotal), '30.79');
  });

  test('adendo 2 · Guarda FC: levantar no estádio = 20,00 + 0,99 = 20,99 €', () async {
    final c = await carrinho('guarda-fc-loja');
    c.addItem(CartItem(productId: 'gfc-camisola-principal-2026-27', name: 'Camisola', price: 20, quantity: 1));
    final o = e.opcoesDe('guarda-fc-loja')!;
    expect(o.levantarDisponivel, isTrue);
    expect(o.levantarTexto, contains('Estádio Municipal da Guarda'));
    expect(await e.escolher('guarda-fc-loja', const EscolhaSemanal.levantar()), isNull);
    expect(marcacoes.last, containsPair('p_modo', 'levantar'));
    expect(c.pricingBreakdown.deliveryFee, 0);
    expect(eur(c.pricingBreakdown.customerTotal), '20.99');
    expect(e.rotuloEntrega('guarda-fc-loja'), 'Levantar na loja');
  });

  test('passou o corte: a escolha cai e o carrinho volta a pedir dia', () async {
    final c = await carrinho('guarda-fc-loja');
    c.addItem(CartItem(productId: 'gfc-camisola-principal-2026-27', name: 'Camisola', price: 20, quantity: 1));
    expect(await e.escolher('guarda-fc-loja', const EscolhaSemanal.terca(data: '2026-12-08', janelaId: 'manha')),
        'data_fora_do_prazo');
    expect(c.entregaSemanalEmFalta, isTrue);
    expect(EntregaSemanalEstado.mensagem('data_fora_do_prazo'), 'Esse dia já fechou. Escolha o próximo.');
  });

  test('sem escolha, criar o pedido para com o erro certo', () async {
    await carrinho('guarda-fc-loja');
    expect(await e.prepararAntesDeCriar('guarda-fc-loja'), 'entrega_semanal_sem_escolha');
    expect(await e.prepararAntesDeCriar('outra-loja'), isNull, reason: 'loja normal não muda');
  });

  group('web-publicada-2 (Danilo 13/12): janelas em vez de minutos', () {
    test('carrinho: a janela escolhida, o levantar ou a rápida; sem escolha nada', () async {
      await carrinho('guarda-fc-loja');
      expect(e.textoChegada('guarda-fc-loja'), isNull, reason: 'sem escolha não promete nada');
      await e.escolher('guarda-fc-loja', const EscolhaSemanal.terca(data: '2026-12-15', janelaId: 'manha'));
      expect(e.textoChegada('guarda-fc-loja'), 'Terça 15/12, Manhã 09:00–13:00');
      await e.escolher('guarda-fc-loja', const EscolhaSemanal.levantar());
      expect(e.textoChegada('guarda-fc-loja'), 'Levantar na loja do clube — Estádio Municipal da Guarda');
      await e.escolher('guarda-fc-loja', const EscolhaSemanal.rapida());
      expect(e.textoChegada('guarda-fc-loja'), 'Entrega rápida até 1 hora');
      await carrinho('boom');
      expect(e.textoChegada('boom'), isNull, reason: 'loja normal fica com a promessa de sempre');
    });

    test('topo da loja: "Todos os dias 9–22h" nos ovos, "À terça" no Guarda FC', () async {
      await carrinho('ovos-frescos-guarda');
      await carrinho('guarda-fc-loja');
      await carrinho('boom');
      expect(e.textoJanelasDaLoja('ovos-frescos-guarda'), 'Todos os dias 9–22h');
      expect(e.textoJanelasDaLoja('guarda-fc-loja'), 'À terça');
      expect(e.textoJanelasDaLoja('boom'), isNull);
    });

    testWidgets('o widget troca a promessa pela janela só nas lojas semanais', (t) async {
      await t.runAsync(() async {
        await e.verificarLoja('guarda-fc-loja');
        await e.verificarLoja('boom');
      });
      Widget app(String loja, {bool cartao = false}) => MaterialApp(
            home: Scaffold(
              body: ChegadaEntregaSemanal(lojaId: loja, cartao: cartao, senao: const Text('Chega em 40–55 min')),
            ),
          );
      await t.pumpWidget(app('boom'));
      expect(find.text('Chega em 40–55 min'), findsOneWidget);
      await t.pumpWidget(app('guarda-fc-loja'));
      expect(find.text('Chega em 40–55 min'), findsNothing, reason: 'nunca a promessa de minutos');
      await t.runAsync(() => e.escolher('guarda-fc-loja', const EscolhaSemanal.terca(data: '2026-12-15', janelaId: 'tarde')));
      await t.pump();
      expect(find.text('Terça 15/12, Tarde 14:00–18:00'), findsOneWidget);
      await t.pumpWidget(app('guarda-fc-loja', cartao: true));
      expect(find.byKey(const Key('chegada_semanal_carrinho')), findsOneWidget);
    });
  });

  group('achados da prova 2 (Claude.ai 13/12)', () {
    test('camisolas não pedem alergénios; ovos sim; o resto como sempre', () {
      expect(categoriaSemAlergenios('Camisolas'), isTrue);
      expect(categoriaSemAlergenios('Ovos'), isFalse);
      expect(carrinhoComAlergeniosEmFalta(['gfc-1'], {'gfc-1': []}, semComida: {'gfc-1'}), isFalse);
      expect(carrinhoComAlergeniosEmFalta(['ovos-60'], {'ovos-60': []}), isTrue);
      expect(carrinhoComAlergeniosEmFalta(['gfc-1', 'prato'], {'gfc-1': [], 'prato': []}, semComida: {'gfc-1'}),
          isTrue, reason: 'um prato sem lista continua a pedir o aviso');
    });

    testWidgets('nos ovos o aviso diz "produtos", nos restaurantes "pratos"', (t) async {
      await t.pumpWidget(const MaterialApp(
          home: Scaffold(body: Column(children: [
        AvisoAlergenios(noCarrinho: true, produtos: true),
        AvisoAlergenios(noCarrinho: true),
      ]))));
      expect(find.textContaining('Há produtos sem a lista'), findsOneWidget);
      expect(find.textContaining('Há pratos sem a lista'), findsOneWidget);
    });

    testWidgets('escolher "Levantar na loja" tira a gorjeta (não há estafeta)', (t) async {
      final c = await t.runAsync(() => carrinho('guarda-fc-loja'));
      c!.addItem(CartItem(productId: 'gfc-camisola-principal-2026-27', name: 'Camisola', price: 20, quantity: 1));
      c.setTipCents(200);
      await t.pumpWidget(ChangeNotifierProvider<CartStore>.value(
        value: c,
        child: const MaterialApp(home: Scaffold(body: SingleChildScrollView(child: EntregaSemanalNoCarrinho()))),
      ));
      await t.pump();
      await t.ensureVisible(find.byKey(const Key('entrega_semanal_levantar')));
      await t.tap(find.byKey(const Key('entrega_semanal_levantar')));
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await t.pump();
      expect(e.escolhaDe('guarda-fc-loja')?.levantar, isTrue);
      expect(c.tipCents, 0);
    });
  });

  group('P0 13/12 22:50: cartões das listas nas lojas semanais', () {
    test('uma chamada traz o resumo: ovos "Todos os dias 10–20h" grátis, Guarda FC "À terça" 2,50 €', () async {
      await e.carregarResumo();
      final ovos = e.resumoDe('ovos-frescos-guarda')!;
      final gfc = e.resumoDe('guarda-fc-loja')!;
      expect(ovos.textoHorario, 'Todos os dias 10–20h');
      expect(ovos.entregaGratis, isTrue);
      expect(gfc.textoHorario, 'À terça');
      expect(gfc.taxaEntrega, 2.5);
      expect(e.resumoDe('boom'), isNull);
      // O topo da loja usa o resumo enquanto as opções da loja não chegam.
      expect(e.textoJanelasDaLoja('ovos-frescos-guarda'), 'Todos os dias 10–20h');
    });

    test('cartões: Restaurantes e Supermercados mostram a taxa da loja e o horário, nunca "min"', () async {
      await e.carregarResumo();
      final ovos = e.resumoDe('ovos-frescos-guarda')!;
      final gfc = e.resumoDe('guarda-fc-loja')!;
      expect(ovos.textoTaxa, 'Entrega grátis');
      expect(ovos.textoRodape, 'Entrega grátis · Todos os dias 10–20h');
      expect(gfc.textoTaxa, euros.eur(2.5));
      expect(gfc.textoRodape, 'Entrega ${euros.eur(2.5)} · À terça');
      expect(ovos.textoRodape, isNot(contains('min')));
      expect(ovos.textoRodape, isNot(contains('rápida')));
    });

    test('loja dos ovos não é comida: sem "SEM TALHERES" na nota', () {
      const ovos = RestaurantModel(
        id: 'ovos-frescos-guarda',
        name: 'Ovos Fulfaro',
        phone: '',
        address: 'Guarda',
        email: '',
        photoUrl: '',
        cuisineType: '',
        isPartner: true,
        category: BusinessCategory.store,
      );
      expect(ovos.lojaNaoComida, isTrue);
      expect(
          NotaDoPedido.perguntaTalheresNaLoja(OrderServiceType.restaurant,
              lojaNaoComida: ovos.lojaNaoComida, lojaSemanal: false),
          isFalse);
      expect(
          NotaDoPedido.perguntaTalheresNaLoja(OrderServiceType.restaurant,
              lojaNaoComida: false, lojaSemanal: true),
          isFalse);
      // Restaurante de comida continua a perguntar.
      expect(
          NotaDoPedido.perguntaTalheresNaLoja(OrderServiceType.restaurant,
              lojaNaoComida: false, lojaSemanal: false),
          isTrue);
    });

    test('pedido semanal com janela: hora do cliente (parceiro não pergunta, acompanhamento sem "Fica pronto")', () async {
      await e.verificarLoja('ovos-frescos-guarda');
      final quarta = DateTime(2026, 12, 16, 14);
      expect(e.horaDoCliente('ovos-frescos-guarda', quarta), isTrue);
      expect(e.horaDoCliente('ovos-frescos-guarda', null), isFalse);
      expect(e.horaDoCliente('boom', quarta), isFalse);
    });
  });

  test('loja normal: nada muda', () async {
    final c = await carrinho('boom');
    expect(c.entregaSemanal, isFalse);
    expect(c.entregaSemanalEmFalta, isFalse);
  });

  group('opção com texto (nome/número da camisola)', () {
    const nome = ProductOptionGroup(
        id: 'n', productId: 'p', name: 'Nome', inputTipo: 'texto', inputMaxLen: 12, items: []);
    const numero = ProductOptionGroup(
        id: 'u', productId: 'p', name: 'Número', inputTipo: 'numero', inputMin: 1, inputMax: 99, items: []);

    test('nome: só letras, até 12', () {
      expect(nome.textoValido('Silva'), isTrue);
      expect(nome.textoValido('JOÃO'), isTrue);
      expect(nome.textoValido('ABCDEFGHIJKLM'), isFalse);
      expect(nome.textoValido('R2D2'), isFalse);
      expect(nome.textoValido(''), isFalse);
    });

    test('número: 1 a 99', () {
      expect(numero.textoValido('10'), isTrue);
      expect(numero.textoValido('0'), isFalse);
      expect(numero.textoValido('100'), isFalse);
      expect(numero.textoValido('7a'), isFalse);
    });

    test('o texto vai no pedido e muda a linha do carrinho', () {
      const o = SelectedOption(group: 'Nome', items: ['Com nome'], texto: 'SILVA');
      expect(o.toJson()['texto'], 'SILVA');
      expect(o.resumo, contains('«SILVA»'));
      final a = CartItem(productId: 'p', name: 'C', price: 25, quantity: 1, selectedOptions: const [o]);
      final b = CartItem(productId: 'p', name: 'C', price: 25, quantity: 1,
          selectedOptions: const [SelectedOption(group: 'Nome', items: ['Com nome'], texto: 'COSTA')]);
      expect(a.lineKey == b.lineKey, isFalse, reason: 'SILVA e COSTA são camisolas diferentes');
    });
  });

  group('camisola 3D', () {
    test('lê a mensagem "adicionar" da página', () {
      final e3 = Camisola3dEscolha.daMensagem(
          {'tipo': 'camisola3d_adicionar', 'tamanho': 'm', 'nome': 'silva', 'numero': 10})!;
      expect(e3.tamanho, 'M');
      expect(e3.nome, 'SILVA');
      expect(e3.numero, 10);
      final sem = Camisola3dEscolha.daMensagem({'tipo': 'camisola3d_adicionar', 'tamanho': 'XL', 'nome': null})!;
      expect(sem.nome, isNull);
      expect(sem.numero, isNull);
      expect(Camisola3dEscolha.daMensagem({'tipo': 'camisola3d_adicionar', 'tamanho': 'XXXL'}), isNull);
      expect(Camisola3dEscolha.daMensagem({'tipo': 'camisola3d_pronta'}), isNull);
    });

    test('abre a página com os valores da ficha', () {
      final c = caminhoCamisola3d(tamanho: 'M', nome: 'SILVA', numero: 10);
      expect(c, startsWith('camisola3d/index.html?'));
      final q = Uri.parse(c).queryParameters;
      expect(q['tamanho'], 'M');
      expect(q['nome'], 'SILVA');
      expect(q['numero'], '10');
      expect(q['preco'], '20.00');
      expect(q['extra_nome'], '5.00');
    });
  });
}
