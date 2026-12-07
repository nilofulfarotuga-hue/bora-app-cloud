// Viagem com vários pedidos (missão viagem-varios-pedidos-2026-12-03, Blocos 2–5).
//
// Lado da app da regra (a ordem é do servidor — prova em
// supabase/tests/viagem_plano_test.sql, 13 cenários, gémea desta):
// - lê a viagem do servidor (letras, cores, paragem atual);
// - UM só botão por paragem, com a letra e o nome; a recolha de 2–3 pedidos só
//   com os vistos todos; a entrega "A caminho do…" / "Entreguei o…";
// - avisos "Novo pedido C adicionado (paragem 4)" e "O pedido B (Luís) foi
//   cancelado. O resto continua.";
// - textos do cliente, da loja e dos erros do servidor;
// - fotografias de cada cenário em test/golden/_fotos/viagem_*.png.

import 'package:bora_app/models/order_model.dart';
import 'package:bora_app/models/viagem_model.dart';
import 'package:bora_app/screens/driver_map_screen.dart' show ReceiptCaptureSheet;
import 'package:bora_app/services/viagem_service.dart';
import 'package:bora_app/widgets/aviso_estafeta_noutro_pedido.dart';
import 'package:bora_app/widgets/viagem_parceiro_letras.dart';
import 'package:bora_app/widgets/viagem_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'golden/fabrica_de_fotos.dart';

const _telemovel = ('telemovel', Size(412, 915));

Map<String, dynamic> _ped(String id, String letra, String cor, String cliente,
        {String status = 'driverAccepted',
        bool recolhido = false,
        bool compra = false,
        String loja = 'Boom! Burger',
        String itens = '',
        String morada = ''}) =>
    {
      'order_id': id,
      'letra': letra,
      'cor': cor,
      'cliente': cliente,
      'codigo': '#${(id.length > 4 ? id.substring(0, 4) : id).toUpperCase()}',
      'status': status,
      'recolhido': recolhido,
      'compra': compra,
      'compra_feita': false,
      'loja': loja,
      'itens_resumo': itens,
      'precisa_codigo': false,
      'e_morada': morada,
      'atrasado': false,
    };

Map<String, dynamic> _par(int ordem, String chave, String tipo, bool atual,
        List<Map<String, dynamic>> pedidos,
        {String? loja, String? morada, String eta = '2026-12-03T20:15:00Z'}) =>
    {
      'ordem': ordem,
      'chave': chave,
      'tipo': tipo,
      'atual': atual,
      'loja': loja,
      'morada': morada,
      'lat': 40.538,
      'lng': -7.268,
      'eta': eta,
      'tempo_estimado': false,
      'pedidos': pedidos,
    };

final _bruna = _ped('9fafb5f7-a', 'A', '#2563EB', 'Bruna Costa',
    itens: '3 Duplo Smash, Fanta Laranja, Coca-Cola Zero, Ice Tea Pêssego',
    morada: 'Travessa do Rosmaninho, Guarda');
final _luis = _ped('57d2cfdb-b', 'B', '#9333EA', 'Luís Martins',
    itens: '2 Duplo Smash', morada: 'Rua da Cadeia, Guarda');

/// Cenário 1 (Boom! Burger, 03/12): uma recolha com A e B, depois 2 entregas.
Viagem _boomRecolha() => Viagem.fromJson({
      'ok': true,
      'atual': 'R:boom',
      'regra': 'estrada',
      'paragens': [
        _par(1, 'R:boom', 'recolha', true, [_bruna, _luis],
            loja: 'Boom! Burger', morada: 'Rua 31 de Janeiro, Guarda'),
        _par(2, 'E:9fafb5f7-a', 'entrega', false, [{..._bruna, 'recolhido': false}],
            morada: 'Travessa do Rosmaninho, Guarda'),
        _par(3, 'E:57d2cfdb-b', 'entrega', false, [_luis], morada: 'Rua da Cadeia, Guarda'),
      ],
    });

Viagem _boomEntregaA({String estado = 'onTheWay'}) => Viagem.fromJson({
      'ok': true,
      'atual': 'E:9fafb5f7-a',
      'paragens': [
        _par(1, 'E:9fafb5f7-a', 'entrega', true,
            [{..._bruna, 'recolhido': true, 'status': estado}],
            morada: 'Travessa do Rosmaninho, Guarda'),
        _par(2, 'E:57d2cfdb-b', 'entrega', false,
            [{..._luis, 'recolhido': true, 'status': estado}],
            morada: 'Rua da Cadeia, Guarda'),
      ],
    });

/// Cenário 2 (Fuku Sushi + Continente, 03/12): compra com A e B no mesmo sítio.
Viagem _fuku() {
  final a = _ped('2d9cfd27-a', 'A', '#2563EB', 'Isabel Rebelo',
      compra: true, loja: 'Fuku Sushi', itens: 'T4 Nigiri Misto');
  final b = _ped('accc11c5-b', 'B', '#9333EA', 'Isabel Rebelo',
      compra: true, loja: 'Fuku Sushi', itens: 'T2 Sashimi Salmão, Atum e Peixe Branco');
  final c = _ped('e27e2581-c', 'C', '#DB2777', 'Isabel Rebelo',
      compra: true, loja: 'Continente', itens: '2 Leite meio-gordo, Pão');
  return Viagem.fromJson({
    'ok': true,
    'atual': 'R:fuku',
    'paragens': [
      _par(1, 'R:fuku', 'compra', true, [a, b], loja: 'Fuku Sushi', morada: 'Av. dos Bombeiros, Guarda'),
      _par(2, 'R:cont', 'compra', false, [c], loja: 'Continente', morada: 'Guarda Gare'),
      _par(3, 'E:2d9cfd27-a', 'entrega', false, [a], morada: 'R. Miguel Unamuno, Guarda'),
      _par(4, 'E:accc11c5-b', 'entrega', false, [b], morada: 'R. Miguel Unamuno, Guarda'),
      _par(5, 'E:e27e2581-c', 'entrega', false, [c], morada: 'R. Miguel Unamuno, Guarda'),
    ],
  });
}

/// Cenário 3: três lojas, o primeiro atrasado → entregas pela aceitação.
Viagem _tresLojas() {
  final x = _ped('aaaa1111-x', 'A', '#2563EB', 'Ana', loja: 'KFC', itens: 'Menu Zinger');
  final y = _ped('bbbb2222-y', 'B', '#9333EA', 'Rui', loja: 'McDonald\'s', itens: 'Big Mac');
  final z = _ped('cccc3333-z', 'C', '#DB2777', 'Eva', loja: 'Boom! Burger', itens: 'Duplo Smash');
  return Viagem.fromJson({
    'ok': true,
    'atual': 'R:l1',
    'regra': 'aceitacao',
    'paragens': [
      _par(1, 'R:l1', 'recolha', true, [x], loja: 'KFC', morada: 'La Vie Guarda'),
      _par(2, 'R:l2', 'recolha', false, [y], loja: 'McDonald\'s', morada: 'Av. Rainha D. Amélia'),
      _par(3, 'R:l3', 'recolha', false, [z], loja: 'Boom! Burger', morada: 'Rua 31 de Janeiro'),
      _par(4, 'E:aaaa1111-x', 'entrega', false, [{...x, 'atrasado': true}], morada: 'Bairro da Luz'),
      _par(5, 'E:bbbb2222-y', 'entrega', false, [y], morada: 'Sé'),
      _par(6, 'E:cccc3333-z', 'entrega', false, [z], morada: 'Estação'),
    ],
  });
}

OrderModel _ordem(String id, {String pagamento = 'cash', bool parceiro = true}) =>
    OrderModel.fromSupabase({
      'id': id,
      'status': 'onTheWay',
      'service_type': 'restaurant',
      'is_partner_store': parceiro,
      'payment_method': pagamento,
      'price': 18.58,
      'total': 18.58,
      'cash_total_due': pagamento == 'cash' ? 18.58 : null,
      'vendor_name': 'Boom! Burger',
      'customer_name': 'Bruna Costa',
      'items': const [],
    });

Widget _tela(Viagem v,
    {Set<String> conferidos = const {},
    Map<String, String> estados = const {},
    Map<String, OrderModel> locais = const {},
    int feitas = 0}) {
  final p = v.paragemAtual!;
  final plano = acaoDaParagem(p,
      comAcao: {for (final x in p.pedidos) x.orderId}, estados: estados, conferidos: conferidos);
  final texto = plano?.bloqueada ??
      plano?.rotulo ??
      (p.tipo == TipoParagem.compra ? 'Agora pagar o ${p.pedidos.first.rotulo}' : '—');
  return Scaffold(
    body: SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ViagemBarra(viagem: v, feitas: feitas, onTap: () {}),
            const SizedBox(height: 12),
            ParagemAtualCartao(
              paragem: p,
              pedidosLocais: locais,
              conferidos: conferidos,
              onConferir: (_, __) {},
            ),
            const SizedBox(height: 12),
            ElevatedButton(
              onPressed: plano?.bloqueada != null ? null : () {},
              child: Padding(padding: const EdgeInsets.all(12), child: Text(texto)),
            ),
          ],
        ),
      ),
    ),
  );
}

void main() {
  setUpAll(() async {
    await carregaFonteInter();
    await carregaFontesSdk();
  });

  group('modelo da viagem (resposta do servidor)', () {
    test('lê letras, cores, a paragem atual e os pedidos sem repetir', () {
      final v = _boomRecolha();
      expect(v.paragemAtual!.chave, 'R:boom');
      expect(v.paragemAtual!.tipo, TipoParagem.recolha);
      expect(v.pedidos.map((p) => p.rotulo), ['A — Bruna', 'B — Luís']);
      expect(v.pedidos.first.cor, const Color(0xFF2563EB));
      expect(v.recolhasPorFazer, 1);
      expect(v.paragens.first.verbo, 'RECOLHER');
    });
  });

  group('um só botão por paragem, com a letra e o nome', () {
    test('C1: recolha de 2 da mesma loja só com os vistos todos', () {
      final p = _boomRecolha().paragemAtual!;
      final ids = {for (final x in p.pedidos) x.orderId};
      final semVistos = acaoDaParagem(p, comAcao: ids, estados: const {});
      expect(semVistos!.rotulo, isNull);
      expect(semVistos.bloqueada, 'Confere os 2 pedidos primeiro');
      final umVisto = acaoDaParagem(p, comAcao: ids, estados: const {}, conferidos: {'9fafb5f7-a'});
      expect(umVisto!.bloqueada, isNotNull);
      final todos = acaoDaParagem(p, comAcao: ids, estados: const {}, conferidos: ids);
      expect(todos!.rotulo, 'Recolhi os 2 (A — Bruna, B — Luís)');
      expect(todos.pedidos, ['9fafb5f7-a', '57d2cfdb-b']);
    });

    test('C1: entrega — "A caminho do" e depois "Entreguei o", só desse pedido', () {
      final vA = _boomEntregaA(estado: 'pickedUp');
      final a = acaoDaParagem(vA.paragemAtual!,
          comAcao: {'9fafb5f7-a'}, estados: {'9fafb5f7-a': 'pickedUp'});
      expect(a!.rotulo, 'A caminho do A — Bruna');
      final b = acaoDaParagem(_boomEntregaA().paragemAtual!,
          comAcao: {'9fafb5f7-a'}, estados: {'9fafb5f7-a': 'onTheWay'});
      expect(b!.rotulo, 'Entreguei o A — Bruna');
      expect(b.pedidos, ['9fafb5f7-a']);
    });

    test('C1: depois de recolher, o ecrã só mostra a paragem atual (nunca "Entregar" de outra)', () {
      final v = _boomRecolha();
      // a paragem atual é a recolha; as entregas estão na lista mas não são a atual
      expect(v.paragens.where((p) => p.atual).length, 1);
      expect(v.paragemAtual!.tipo, isNot(TipoParagem.entrega));
    });

    test('compra e Favor ficam com a ação do próprio pedido (talão primeiro)', () {
      expect(acaoDaParagem(_fuku().paragemAtual!, comAcao: const {}, estados: const {}), isNull);
    });
  });

  group('avisos da viagem (pedido novo, cancelado) — ViagemService', () {
    late List<String> avisos;
    late List<Map<String, dynamic>> respostas;

    setUp(() {
      ViagemService.limparParaTeste();
      avisos = [];
      ViagemService.avisos.stream.listen(avisos.add);
      respostas = [];
      ViagemService.rpcParaTeste = (fn, p) async => respostas.removeAt(0);
    });
    tearDown(() => ViagemService.rpcParaTeste = null);

    test('servidor com erro: não volta a pedir a cada desenho do mapa (caso 06/12)', () async {
      var chamadas = 0;
      ViagemService.rpcParaTeste = (fn, p) async {
        chamadas++;
        throw Exception('400 letra null');
      };
      for (var i = 0; i < 20; i++) {
        await ViagemService.atualizarSeMudou(['fc65:onTheWay']);
      }
      expect(chamadas, 1);
    });

    test('C6: pedido novo a meio — "Novo pedido C adicionado (paragem 3)", a atual não muda', () async {
      final antes = {
        'ok': true,
        'atual': 'E:a',
        'paragens': [
          _par(1, 'E:a', 'entrega', true, [_ped('a-1', 'A', '#2563EB', 'Bruna', recolhido: true)]),
          _par(2, 'E:b', 'entrega', false, [_ped('b-1', 'B', '#9333EA', 'Luís', recolhido: true)]),
        ],
      };
      final depois = {
        'ok': true,
        'atual': 'E:a',
        'paragens': [
          ...(antes['paragens'] as List),
          _par(3, 'R:kfc', 'recolha', false, [_ped('c-1', 'C', '#DB2777', 'Rita', loja: 'KFC')]),
          _par(4, 'E:c', 'entrega', false, [_ped('c-1', 'C', '#DB2777', 'Rita', loja: 'KFC')]),
        ],
      };
      respostas.addAll([antes, depois]);
      await ViagemService.recarregar();
      await ViagemService.recarregar();
      await Future<void>.delayed(Duration.zero);
      expect(avisos, ['Novo pedido C adicionado (paragem 3)']);
      expect(ViagemService.atual.value.atual, 'E:a');
    });

    test('C5: cancelado a meio — "O pedido B (Luís) foi cancelado. O resto continua."', () async {
      final b = _ped('b-1', 'B', '#9333EA', 'Luís Martins');
      respostas.addAll([
        {
          'ok': true,
          'atual': 'R:boom',
          'paragens': [
            _par(1, 'R:boom', 'recolha', true, [_ped('a-1', 'A', '#2563EB', 'Bruna'), b]),
            _par(2, 'E:a-1', 'entrega', false, [_ped('a-1', 'A', '#2563EB', 'Bruna')]),
            _par(3, 'E:b-1', 'entrega', false, [b]),
          ],
        },
        {
          'ok': true,
          'atual': 'R:boom',
          'paragens': [
            _par(1, 'R:boom', 'recolha', true, [_ped('a-1', 'A', '#2563EB', 'Bruna')]),
            _par(2, 'E:a-1', 'entrega', false, [_ped('a-1', 'A', '#2563EB', 'Bruna')]),
          ],
        },
      ]);
      await ViagemService.recarregar();
      await ViagemService.recarregar(foiCancelado: (id) => id == 'b-1');
      await Future<void>.delayed(Duration.zero);
      expect(avisos, ['O pedido B (Luís) foi cancelado. O resto continua.']);
      expect(ViagemService.paragensFeitas, 0, reason: 'a entrega cancelada não conta como feita');
    });

    test('paragens feitas contam para "Paragem 2 de 5"', () async {
      respostas.addAll([
        _boomRecolhaJson(),
        {
          'ok': true,
          'atual': 'E:9fafb5f7-a',
          'paragens': [
            _par(1, 'E:9fafb5f7-a', 'entrega', true, [_bruna]),
            _par(2, 'E:57d2cfdb-b', 'entrega', false, [_luis]),
          ],
        },
      ]);
      await ViagemService.recarregar();
      await ViagemService.recarregar();
      expect(ViagemService.paragensFeitas, 1);
    });

    test('C4: escolher outra paragem — erro do servidor chega em português', () async {
      respostas.add({'ok': false, 'erro': 'recolha_primeiro', 'mensagem': 'Primeiro tens de recolher o pedido B.'});
      expect(await ViagemService.escolher('E:b'), 'Primeiro tens de recolher o pedido B.');
    });
  });

  group('textos', () {
    test('cliente: "O estafeta tem mais 1 entrega antes da sua" e a hora', () {
      expect(
        textoViagemCliente({'ok': true, 'ativo': true, 'entregas_antes': 1, 'eta': '2026-12-03T20:15:00', 'tempo_estimado': false}),
        startsWith('O estafeta tem mais 1 entrega antes da sua. Chega por volta das 20:15'),
      );
      expect(textoViagemCliente({'ok': true, 'ativo': true, 'entregas_antes': 0}), isNull);
      expect(textoViagemCliente({'ok': true, 'ativo': true, 'entregas_antes': 2, 'eta': null}),
          'O estafeta tem mais 2 entregas antes da sua.');
    });

    test('loja: "O estafeta leva 2 pedidos: A — Bruna, B — Luís"', () {
      final v = _boomRecolha();
      expect(textoViagemParceiro(v.pedidos), 'O estafeta leva 2 pedidos: A — Bruna, B — Luís');
      expect(textoViagemParceiro(v.pedidos.take(1).toList()), isNull);
    });

    test('erro do servidor em português, com a letra (caso accc11c5)', () {
      expect(
          mensagemDoServidor(
              'PostgrestException(message: Falta o talão deste pedido (o valor pago na loja)., code: P0001, details: null, hint: talao_em_falta)',
              letra: 'A'),
          'Falta o talão do pedido A. Faz a compra e o talão antes de seguir.');
      expect(mensagemDoServidor('pin_required'), 'Este pedido precisa do código do cliente.');
    });

    test('C7: pagamento — 100 % dinheiro cobra e NÃO pede código; MB Way já pago e pede', () {
      final dinheiro = _ordem('11111111-dinheiro');
      final mbway = _ordem('22222222-mbway', pagamento: 'mbway');
      expect(textoPagamento(dinheiro), 'Cobrar 18,58 € em dinheiro');
      expect(dinheiro.precisaCodigoEntrega, isFalse);
      expect(textoPagamento(mbway), 'Já pago na app');
      expect(mbway.precisaCodigoEntrega, isTrue);
    });
  });

  group('fotografias dos cenários (test/golden/_fotos/viagem_*.png)', () {
    testWidgets('C1a recolha Boom com A e B — botão à espera dos vistos', (t) async {
      await fotografaTela(t, nome: 'viagem_c1a_recolha_por_conferir', tela: _tela(_boomRecolha()), tamanho: _telemovel);
      expect(find.text('Confere os 2 pedidos primeiro'), findsOneWidget);
      expect(find.textContaining('Entreguei'), findsNothing);
      expect(find.text('RECOLHER'), findsOneWidget);
      expect(find.text('Paragem 1 de 3'), findsOneWidget);
    });

    testWidgets('C1b recolha com os 2 vistos — "Recolhi os 2 (A — Bruna, B — Luís)"', (t) async {
      final v = _boomRecolha();
      await fotografaTela(t,
          nome: 'viagem_c1b_recolha_conferida',
          tela: _tela(v, conferidos: {for (final p in v.pedidos) p.orderId}),
          tamanho: _telemovel);
      expect(find.text('Recolhi os 2 (A — Bruna, B — Luís)'), findsOneWidget);
    });

    testWidgets('C1c entrega da Bruna — um só botão com o nome', (t) async {
      await fotografaTela(t,
          nome: 'viagem_c1c_entrega_a',
          tela: _tela(_boomEntregaA(),
              estados: {'9fafb5f7-a': 'onTheWay'},
              locais: {'9fafb5f7-a': _ordem('9fafb5f7-a', pagamento: 'mbway')},
              feitas: 1),
          tamanho: _telemovel);
      expect(find.text('Entreguei o A — Bruna'), findsOneWidget);
      expect(find.textContaining('Luís'), findsNothing, reason: 'nada da paragem seguinte no cartão');
      expect(find.text('Paragem 2 de 3'), findsOneWidget);
      expect(find.text('Já pago na app'), findsOneWidget);
    });

    testWidgets('C1d entregar longe da morada pede confirmação', (t) async {
      await fotografaTela(t,
          nome: 'viagem_c1d_longe_da_morada',
          tela: Builder(
              builder: (ctx) => Scaffold(
                    body: Center(
                      child: ElevatedButton(
                        onPressed: () => confirmarLongeDaMorada(ctx, nome: 'Bruna Costa', metros: 640),
                        child: const Text('Entreguei o A — Bruna'),
                      ),
                    ),
                  )),
          tamanho: _telemovel,
          interagir: (t) async => t.tap(find.text('Entreguei o A — Bruna')));
      expect(find.text('Estás longe da morada de Bruna'), findsOneWidget);
      expect(find.text('Estás a cerca de 640 m da morada. É mesmo este pedido?'), findsOneWidget);
    });

    testWidgets('C2 compra no Fuku com separadores A e B', (t) async {
      await fotografaTela(t, nome: 'viagem_c2_compra_fuku', tela: _tela(_fuku()), tamanho: _telemovel);
      expect(find.text('Paga um pedido de cada vez, cada um com o seu talão:'), findsOneWidget);
      expect(find.text('Agora pagar o A — Isabel'), findsOneWidget);
      expect(find.textContaining('T2 Sashimi'), findsOneWidget);
    });

    testWidgets('C2 talão diz de que pedido é: "Este talão é do A — Isabel (T4 Nigiri Misto)"', (t) async {
      final v = _fuku();
      final a = v.pedidos.firstWhere((p) => p.letra == 'A');
      final b = v.pedidos.firstWhere((p) => p.letra == 'B');
      await fotografaTela(t,
          nome: 'viagem_c2_talao_do_pedido',
          tela: Scaffold(
            body: Align(
              alignment: Alignment.bottomCenter,
              child: ReceiptCaptureSheet(isCash: true, pedidoViagem: a, outrosDaLoja: [b]),
            ),
          ),
          tamanho: _telemovel);
      expect(find.text('Este talão é do A — Isabel (T4 Nigiri Misto)'), findsOneWidget);
      expect(find.text('Talão do A — Isabel  #2D9C'), findsOneWidget);
    });

    testWidgets('C3 lista de paragens — 3 recolhas e depois 3 entregas (aceitação)', (t) async {
      final v = _tresLojas();
      await fotografaTela(t,
          nome: 'viagem_c3_lista_paragens',
          tela: Builder(
              builder: (ctx) => Scaffold(
                    body: Center(
                      child: ElevatedButton(
                        onPressed: () => mostrarListaParagens(ctx, viagem: v, feitas: 0, onEscolher: (_) async => null),
                        child: const Text('abrir'),
                      ),
                    ),
                  )),
          tamanho: _telemovel,
          interagir: (t) async => t.tap(find.text('abrir')));
      expect(find.text('As paragens desta viagem'), findsOneWidget);
      expect(find.textContaining('ordem em que os aceitaste'), findsOneWidget);
      expect(find.text('AGORA'), findsOneWidget);
    });

    testWidgets('C4 tocar noutra paragem pergunta "Ir primeiro aqui?"', (t) async {
      final v = _tresLojas();
      String? escolhida;
      await fotografaTela(t,
          nome: 'viagem_c4_ir_primeiro_aqui',
          tela: Builder(
              builder: (ctx) => Scaffold(
                    body: Center(
                      child: ElevatedButton(
                        onPressed: () => mostrarListaParagens(ctx, viagem: v, feitas: 0, onEscolher: (c) async {
                          escolhida = c;
                          return null;
                        }),
                        child: const Text('abrir'),
                      ),
                    ),
                  )),
          tamanho: _telemovel,
          interagir: (t) async {
            await t.tap(find.text('abrir'));
            await t.pumpAndSettle();
            await t.tap(find.text('Recolher em Boom! Burger'));
          });
      expect(find.text('Ir primeiro aqui?'), findsOneWidget);
      await t.tap(find.text('Sim, ir aqui'));
      await t.pumpAndSettle();
      expect(escolhida, 'R:l3');
    });
  });
}

Map<String, dynamic> _boomRecolhaJson() => {
      'ok': true,
      'atual': 'R:boom',
      'paragens': [
        _par(1, 'R:boom', 'recolha', true, [_bruna, _luis], loja: 'Boom! Burger'),
        _par(2, 'E:9fafb5f7-a', 'entrega', false, [_bruna]),
        _par(3, 'E:57d2cfdb-b', 'entrega', false, [_luis]),
      ],
    };
