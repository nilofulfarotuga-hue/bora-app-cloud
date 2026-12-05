// Cartão de fidelidade da loja (missão parceiros-fidelidade-relatorio-2026-12-05). Sem rede:
//   - o cartão do parceiro: selo "Novidade", exemplo dos carimbos; o parceiro escolhe a regra
//     e só então liga (Danilo 05/12 09:32); erro do servidor deixa desligado;
//   - a prova pedida: ligar numa loja faz aparecer "Faltam N compras" ao cliente, e numa
//     loja desligada não aparece nada;
//   - o cliente: "Faltam N compras para o teu prémio" só com o cartão da loja ligado;
//   - o pedido: a loja vê o prémio descontado (B4) ou o "oferecer X" (à mão);
//   - o carrinho: o prémio nunca desconta mais do que o que falta pagar.
import 'package:bora_app/models/cartao_fidelidade.dart';
import 'package:bora_app/screens/admin/admin_cartao_fidelidade_screen.dart';
import 'package:bora_app/services/cartao_fidelidade_service.dart';
import 'package:bora_app/stores/cart_store.dart';
import 'package:bora_app/widgets/cartao_fidelidade.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _app(Widget filho) =>
    MaterialApp(home: Scaffold(body: SingleChildScrollView(child: filho)));

void main() {
  group('cartão do parceiro: ver o exemplo, escolher a regra e só então ligar', () {
    testWidgets('desligado por defeito: Novidade, exemplo com carimbos, sem interruptor nem regra',
        (t) async {
      final gravadas = <RegraCartaoFidelidade>[];
      await t.pumpWidget(_app(EditorCartaoFidelidade(
        inicial: const RegraCartaoFidelidade(ligado: false),
        textos: CartaoFidelidadeTextos.parceiro,
        onGuardar: (r) async {
          gravadas.add(r);
          return null;
        },
      )));
      expect(find.text('Cartão de fidelidade'), findsOneWidget);
      expect(find.byKey(const Key('cartao_fidelidade_novidade')), findsOneWidget);
      expect(find.byKey(const Key('cartao_fidelidade_exemplo')), findsOneWidget);
      expect(find.byIcon(Icons.card_giftcard), findsOneWidget);
      expect(find.text('À 6.ª compra: um prato à escolha até 10,00 €'), findsOneWidget);
      expect(find.text('Desligado: a tua loja fica como está.'), findsOneWidget);
      expect(find.byKey(const Key('cartao_fidelidade_interruptor')), findsNothing);
      expect(find.byKey(const Key('cartao_fidelidade_compras')), findsNothing);
      expect(gravadas, isEmpty);
    });

    testWidgets('escolhe a regra (8.ª compra, 15 %) e liga: grava uma vez, já ligado', (t) async {
      final gravadas = <RegraCartaoFidelidade>[];
      await t.pumpWidget(_app(EditorCartaoFidelidade(
        inicial: const RegraCartaoFidelidade(ligado: false),
        textos: CartaoFidelidadeTextos.parceiro,
        onGuardar: (r) async {
          gravadas.add(r);
          return null;
        },
      )));
      await t.tap(find.byKey(const Key('cartao_fidelidade_escolher')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('cartao_fidelidade_compras')), findsOneWidget);

      await t.tap(find.byKey(const Key('cartao_fidelidade_compras')));
      await t.pumpAndSettle();
      await t.tap(find.text('À 8.ª compra').last);
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('cartao_fidelidade_tipo')));
      await t.pumpAndSettle();
      await t.tap(find.text('Desconto').last);
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('cartao_fidelidade_pct')));
      await t.pumpAndSettle();
      await t.tap(find.text('15 %').last);
      await t.pumpAndSettle();
      // Escolher não grava nada: a loja continua desligada até carregar em "Ligar".
      expect(gravadas, isEmpty);
      expect(find.text('À 8.ª compra: 15 % de desconto'), findsOneWidget);

      await t.tap(find.byKey(const Key('cartao_fidelidade_ligar')));
      await t.pumpAndSettle();
      expect(gravadas, hasLength(1));
      expect(gravadas.single.ligado, isTrue);
      expect(gravadas.single.comprasNecessarias, 8);
      expect(gravadas.single.premioTipo, TipoPremioCartao.descontoPct);
      expect(gravadas.single.premioPct, 15);
      expect(find.text('Ligado: os clientes já veem o cartão na tua loja.'), findsOneWidget);
      expect(find.byKey(const Key('cartao_fidelidade_interruptor')), findsOneWidget);
    });

    testWidgets('cancelar a escolha não grava nada', (t) async {
      final gravadas = <RegraCartaoFidelidade>[];
      await t.pumpWidget(_app(EditorCartaoFidelidade(
        inicial: const RegraCartaoFidelidade(ligado: false),
        textos: CartaoFidelidadeTextos.parceiro,
        onGuardar: (r) async {
          gravadas.add(r);
          return null;
        },
      )));
      await t.tap(find.byKey(const Key('cartao_fidelidade_escolher')));
      await t.pumpAndSettle();
      await t.tap(find.text('Cancelar'));
      await t.pumpAndSettle();
      expect(gravadas, isEmpty);
      expect(find.byKey(const Key('cartao_fidelidade_compras')), findsNothing);
      expect(find.byKey(const Key('cartao_fidelidade_escolher')), findsOneWidget);
    });

    testWidgets('erro do servidor ao ligar: fica desligado e avisa', (t) async {
      await t.pumpWidget(_app(EditorCartaoFidelidade(
        inicial: const RegraCartaoFidelidade(ligado: false),
        textos: CartaoFidelidadeTextos.parceiro,
        onGuardar: (_) async => 'so_lojas_parceiras',
      )));
      await t.tap(find.byKey(const Key('cartao_fidelidade_escolher')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('cartao_fidelidade_ligar')));
      await t.pumpAndSettle();
      expect(find.text('Desligado: a tua loja fica como está.'), findsOneWidget);
      expect(find.byKey(const Key('cartao_fidelidade_interruptor')), findsNothing);
      expect(find.text('Não foi possível guardar. Tenta outra vez.'), findsOneWidget);
    });

    testWidgets('ligado: o interruptor desliga e mudar a regra grava logo (admin)', (t) async {
      final gravadas = <RegraCartaoFidelidade>[];
      await t.pumpWidget(_app(EditorCartaoFidelidade(
        inicial: const RegraCartaoFidelidade(ligado: true, comprasNecessarias: 5),
        textos: textosCartaoAdmin,
        mostrarNovidade: false,
        onGuardar: (r) async {
          gravadas.add(r);
          return null;
        },
      )));
      expect(find.byKey(const Key('cartao_fidelidade_novidade')), findsNothing);
      await t.tap(find.byKey(const Key('cartao_fidelidade_tipo')));
      await t.pumpAndSettle();
      await t.tap(find.text('Desconto').last);
      await t.pumpAndSettle();
      expect(gravadas.single.premioTipo, TipoPremioCartao.descontoPct);
      expect(find.byKey(const Key('cartao_fidelidade_pct')), findsOneWidget);

      await t.tap(find.byKey(const Key('cartao_fidelidade_interruptor')));
      await t.pumpAndSettle();
      expect(gravadas.last.ligado, isFalse);
      expect(find.text('Desligado: a loja fica como está.'), findsOneWidget);
    });
  });

  group('prova do Danilo (05/12 09:32): ligar numa loja faz aparecer ao cliente', () {
    testWidgets('loja A liga o cartão → cliente vê "Faltam N compras"; loja B desligada: nada',
        (t) async {
      final servidor = _ServidorFalso();
      // Antes de ligar: nenhuma loja mostra nada ao cliente.
      await t.pumpWidget(_app(Column(children: [
        CartaoFidelidadeClienteBanner(
            key: const ValueKey('a0'), restaurantId: 'loja-a', servico: servidor),
        CartaoFidelidadeClienteBanner(
            key: const ValueKey('b0'), restaurantId: 'loja-b', servico: servidor),
      ])));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('cartao_fidelidade_banner')), findsNothing);

      // O parceiro da loja A abre o cartão no painel, escolhe a 5.ª compra e liga.
      await t.pumpWidget(_app(
          ParceiroCartaoFidelidadeCard(restaurantId: 'loja-a', servico: servidor)));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('cartao_fidelidade_escolher')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('cartao_fidelidade_compras')));
      await t.pumpAndSettle();
      await t.tap(find.text('À 5.ª compra').last);
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('cartao_fidelidade_ligar')));
      await t.pumpAndSettle();
      expect(servidor.regras['loja-a']!.ligado, isTrue);
      expect(servidor.regras.containsKey('loja-b'), isFalse);

      // O cliente (3 pedidos entregues na loja A) vê o cartão na A e nada na B.
      servidor.carimbos['loja-a'] = 3;
      await t.pumpWidget(_app(Column(children: [
        CartaoFidelidadeClienteBanner(
            key: const ValueKey('a1'), restaurantId: 'loja-a', servico: servidor),
        CartaoFidelidadeClienteBanner(
            key: const ValueKey('b1'), restaurantId: 'loja-b', servico: servidor),
      ])));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('cartao_fidelidade_banner')), findsOneWidget);
      expect(find.text('Faltam 2 compras para o teu prémio'), findsOneWidget);

      await t.pumpWidget(_app(CartaoFidelidadeClienteBanner(
          key: const ValueKey('b2'), restaurantId: 'loja-b', servico: servidor)));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('cartao_fidelidade_banner')), findsNothing);
      expect(find.textContaining('Faltam'), findsNothing);
    });
  });

  group('faltam N compras (cliente)', () {
    test('a frase certa para cada caso', () {
      final p = ProgressoCartao.fromJson({
        'ativo': true, 'compras_necessarias': 5, 'carimbos': 3, 'faltam': 2,
        'premio_tipo': 'prato_ate', 'premio_valor_cents': 1000, 'premios_por_usar': 0,
      });
      expect(p.frase, 'Faltam 2 compras para o teu prémio');
      expect(p.textoPremio, 'um prato à escolha até 10,00 €');
      expect(ProgressoCartao.fromJson({'ativo': true, 'compras_necessarias': 5, 'carimbos': 4, 'faltam': 1}).frase,
          'Falta 1 compra para o teu prémio');
      final ganho = ProgressoCartao.fromJson({
        'ativo': true, 'compras_necessarias': 5, 'carimbos': 0, 'faltam': 5,
        'premio_tipo': 'desconto_pct', 'premio_pct': 15, 'premios_por_usar': 1, 'desconto_automatico': true,
      });
      expect(ganho.frase, contains('15 % de desconto'));
      expect(ganho.frase, contains('descontado no teu próximo pedido'));
    });

    testWidgets('loja com cartão: mostra "Faltam 2 compras" e os carimbos', (t) async {
      await t.pumpWidget(_app(FaltamComprasBanner(
        progresso: ProgressoCartao.fromJson({
          'ativo': true, 'compras_necessarias': 5, 'carimbos': 3, 'faltam': 2,
          'premio_tipo': 'prato_ate', 'premio_valor_cents': 800,
        }),
      )));
      expect(find.text('Faltam 2 compras para o teu prémio'), findsOneWidget);
      expect(find.byIcon(Icons.check_circle), findsNWidgets(3));
      expect(find.byIcon(Icons.circle_outlined), findsNWidgets(2));
      expect(find.text('Prémio: um prato à escolha até 8,00 €'), findsOneWidget);
    });

    testWidgets('loja sem cartão (ou erro): não aparece nada', (t) async {
      await t.pumpWidget(_app(FaltamComprasBanner(
          progresso: ProgressoCartao.fromJson({'ativo': false}))));
      expect(find.byKey(const Key('cartao_fidelidade_banner')), findsNothing);
      await t.pumpWidget(_app(const FaltamComprasBanner(progresso: ProgressoCartao.inativo)));
      expect(find.byKey(const Key('cartao_fidelidade_banner')), findsNothing);
    });
  });

  group('prémio no pedido', () {
    testWidgets('B4: descontado — a loja vê quanto sai do acerto, sem "Já ofereci"', (t) async {
      await t.pumpWidget(_app(PremioDoPedidoAviso(
        premio: PremioDoPedido.fromJson({
          'tem_premio': true, 'estado': 'usado', 'premio_id': 'p1',
          'premio_tipo': 'prato_ate', 'premio_valor_cents': 1000, 'desconto_cents': 1000,
        }),
      )));
      expect(find.text('Prémio do cartão: o cliente pagou menos 10,00 €. Sai do teu acerto.'), findsOneWidget);
      expect(find.byKey(const Key('cartao_fidelidade_ja_ofereci')), findsNothing);
    });

    testWidgets('à mão (B4 desligado): "oferecer X" e o botão Já ofereci', (t) async {
      var oferecido = 0;
      await t.pumpWidget(_app(PremioDoPedidoAviso(
        premio: PremioDoPedido.fromJson({
          'tem_premio': true, 'estado': 'ganho', 'premio_id': 'p1',
          'premio_tipo': 'desconto_pct', 'premio_pct': 10,
        }),
        onOferecido: () => oferecido++,
      )));
      expect(find.text('Cliente com prémio do cartão: oferecer 10 % de desconto'), findsOneWidget);
      await t.tap(find.byKey(const Key('cartao_fidelidade_ja_ofereci')));
      expect(oferecido, 1);
    });

    testWidgets('cliente: só vê o desconto já aplicado', (t) async {
      await t.pumpWidget(_app(PremioDoPedidoAviso(
        paraCliente: true,
        premio: PremioDoPedido.fromJson({
          'tem_premio': true, 'estado': 'usado', 'desconto_cents': 500,
        }),
      )));
      expect(find.text('Prémio do cartão da loja: menos 5,00 € neste pedido.'), findsOneWidget);
      await t.pumpWidget(_app(PremioDoPedidoAviso(
        paraCliente: true,
        premio: PremioDoPedido.fromJson({'tem_premio': true, 'estado': 'ganho'}),
      )));
      expect(find.byKey(const Key('cartao_fidelidade_premio_pedido')), findsNothing);
    });
  });

  group('carrinho: o prémio nunca passa o que falta pagar', () {
    ResumoDoCarrinho resumo(double premio) => ResumoDoCarrinho(
          subtotal: 20, taxaServico: 0, entrega: 2.5, apartamento: 0, saco: 0.3,
          taxaPedidoPequeno: 0, total: 25, doServidor: true, descontoCartaoLoja: premio);

    test('cabe inteiro, corta ao que falta, e zero sem nada a pagar', () {
      expect(resumo(10).cartaoLojaQueCabe(25), 10);
      expect(resumo(10).cartaoLojaQueCabe(6), 6);
      expect(resumo(10).cartaoLojaQueCabe(0), 0);
      expect(resumo(0).cartaoLojaQueCabe(25), 0);
    });
  });
}

/// Servidor de mentira com a mesma resposta das RPCs `cartao_fidelidade_da_loja`,
/// `cartao_fidelidade_guardar` e `cartao_fidelidade_progresso` (loja sem regra ou
/// desligada = `{'ativo': false}`).
class _ServidorFalso extends CartaoFidelidadeService {
  final Map<String, RegraCartaoFidelidade> regras = {};
  final Map<String, int> carimbos = {};

  @override
  Future<RegraCartaoFidelidade?> regraDaLoja(String restaurantId) async =>
      regras[restaurantId] ?? const RegraCartaoFidelidade(ligado: false);

  @override
  Future<String?> guardar(String restaurantId, RegraCartaoFidelidade regra) async {
    regras[restaurantId] = regra;
    return null;
  }

  @override
  Future<ProgressoCartao> progresso(String restaurantId) async {
    final r = regras[restaurantId];
    if (r == null || !r.ligado) return ProgressoCartao.fromJson({'ativo': false});
    final c = carimbos[restaurantId] ?? 0;
    return ProgressoCartao.fromJson({
      'ativo': true,
      'compras_necessarias': r.comprasNecessarias,
      'carimbos': c,
      'faltam': r.comprasNecessarias - c,
      'premio_tipo': r.premioTipo.valor,
      'premio_valor_cents': r.premioValorCents,
      'premio_pct': r.premioPct,
      'premios_por_usar': 0,
    });
  }
}
