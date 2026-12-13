// 13/12/2026 — MODO ESCURO NAS LOJAS (o dono viu no iPhone: texto preto no
// fundo preto e branco no branco, na loja, na ficha e no carrinho).
//
// Monta, em CLARO e em ESCURO (v2), as peças que estavam com cores fixas:
//  · o cartão do mercado (MarketProductCard) com o preço;
//  · a caixa "loja fechada" do carrinho (AvisoLojaFechadaCarrinho);
//  · o seletor "Quando queres receber?" (AgendarPedidoSeletor);
//  · a loja de mercado verdadeira (StoreCategoriesScreen → MarketStoreTab:
//    nome, números, pesquisa e categorias).
// Grava a foto de cada uma em test/golden/_fotos/lojas_modo_escuro_*.png
// (como os outros goldens desta casa: a foto é GRAVADA para o juiz de visão,
// não comparada ao píxel entre máquinas) e, além da foto, CONFERE POR CÓDIGO
// que o texto tem contraste com o fundo que tem por trás (WCAG ≥ 4,5:1).
//
// Nada toca em produção: o servidor é o de brincar da fábrica B0.1.
import 'package:bora_app/config/bora_tema.dart';
import 'package:bora_app/models/partner_product.dart';
import 'package:bora_app/models/restaurant_model.dart';
import 'package:bora_app/screens/store_categories_screen.dart';
import 'package:bora_app/services/agendar_pedido.dart';
import 'package:bora_app/services/agendar_pedido_service.dart';
import 'package:bora_app/widgets/agendar_pedido_seletor.dart';
import 'package:bora_app/widgets/market/market_product_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'nota90_b01_fabrica.dart';

const _loja = 'tasca-da-se';
const _avisoFechada =
    'Fechado agora. Abre amanhã às 09:00 — podes marcar já para essa hora.';

const _dia = DayHours(open: '09:00', close: '21:00');
const _horas = BusinessHours(
    mon: _dia, tue: _dia, wed: _dia, thu: _dia, fri: _dia, sat: _dia, sun: _dia);

/// Segunda 14/12/2026, 22:00 de Lisboa (inverno: Lisboa == UTC): fechado.
final DateTime _agora = DateTime.utc(2026, 12, 14, 22);

/// O servidor do agendamento, de mentira: ligado, e as janelas saem da mesma
/// regra pura que o servidor usa.
class _ApiAgendar implements AgendarPedidoApi {
  @override
  Future<ConfigAgendar> config() async => const ConfigAgendar(ligado: true);

  @override
  Future<List<JanelaAgendada>> janelas(String restaurantId, DateTime dia) async =>
      janelasDoDia(horas: _horas, dia: dia, agora: _agora);

  @override
  Future<void> gravar(String orderId, DateTime instante) async {}

  @override
  Future<List<PedidoAgendado>> pedidosDoParceiro(String restaurantId) async =>
      const [];
}

const _produto = PartnerProduct(
  id: 'p-escuro-1',
  restaurantId: _loja,
  name: 'Leite meio-gordo 1 L',
  description: '',
  price: 2.49,
  photoUrl: '',
  isAvailable: true,
);

// ── Contraste ────────────────────────────────────────────────────────────

/// Junta [cima] (pode ser translúcida) por cima de [baixo] (opaca).
Color _compoe(Color cima, Color baixo) {
  final a = cima.a;
  return Color.from(
    alpha: 1,
    red: cima.r * a + baixo.r * (1 - a),
    green: cima.g * a + baixo.g * (1 - a),
    blue: cima.b * a + baixo.b * (1 - a),
  );
}

/// A cor que está mesmo por trás de [elemento]: sobe pela árvore, junta as
/// camadas translúcidas e pára na primeira opaca (Material, ColoredBox ou a
/// caixa decorada que o Container desenha).
Color _fundoDe(Element elemento) {
  final camadas = <Color>[];
  Color? opaca;
  void junta(Color? c) {
    if (c == null || c.a == 0 || opaca != null) return;
    if (c.a >= 1) {
      opaca = c;
    } else {
      camadas.add(c);
    }
  }

  elemento.visitAncestorElements((e) {
    final w = e.widget;
    if (w is Material && w.type != MaterialType.transparency) {
      final tema = Theme.of(e);
      junta(w.color ??
          (w.type == MaterialType.card ? tema.cardColor : tema.canvasColor));
    } else if (w is ColoredBox) {
      junta(w.color);
    } else if (w is DecoratedBox && w.decoration is BoxDecoration) {
      junta((w.decoration as BoxDecoration).color);
    }
    return opaca == null;
  });
  var cor = opaca ?? Theme.of(elemento).scaffoldBackgroundColor;
  for (final c in camadas.reversed) {
    cor = _compoe(c, cor);
  }
  return cor;
}

/// A cor da letra do primeiro texto que [finder] encontra (o estilo já
/// resolvido no RenderParagraph, com o DefaultTextStyle do tema).
Color _corDaLetra(WidgetTester tester, Finder finder) {
  final paragrafo = tester.renderObject<RenderParagraph>(
      find.descendant(of: finder, matching: find.byType(RichText)).first);
  Color? cor;
  paragrafo.text.visitChildren((span) {
    cor ??= span.style?.color;
    return cor == null;
  });
  return cor ?? paragrafo.text.style!.color!;
}

double _contraste(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final (claro, escuro) = la > lb ? (la, lb) : (lb, la);
  return (claro + 0.05) / (escuro + 0.05);
}

/// Afirma que o texto de [finder] se lê no fundo que tem por trás.
void _leSe(WidgetTester tester, Finder finder, String oQue, String visual) {
  expect(finder, findsWidgets, reason: '$oQue não apareceu ($visual)');
  final letra = _corDaLetra(tester, finder);
  final fundo = _fundoDe(tester.element(
      find.descendant(of: finder, matching: find.byType(RichText)).first));
  final razao = _contraste(letra, fundo);
  expect(razao, greaterThanOrEqualTo(4.5),
      reason: '$oQue ($visual): letra $letra em fundo $fundo dá '
          '${razao.toStringAsFixed(2)}:1 (mínimo 4,5:1)');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AgendarPedidoEstado agendar;

  setUpAll(() async {
    await preparaFabricaB01();
  });

  setUp(() async {
    agendar = AgendarPedidoEstado.paraTeste(_ApiAgendar());
    await agendar.carregarConfig();
  });

  final visuais = <String, BoraTema>{
    'claro': BoraTema.v2Claro,
    'escuro': BoraTema.v2Escuro,
  };

  for (final visual in visuais.keys) {
    testWidgets(
        'peças da loja e do carrinho ($visual): preço e "Quando queres receber?" '
        'com contraste', (tester) async {
      final pecas = EcraB01(
        'pecas',
        () => Scaffold(
          body: SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(
                    height: 230,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: MarketProductCard(
                        product: _produto,
                        restaurantId: _loja,
                        storeName: 'Tasca da Sé',
                        isPartnerStore: true,
                      ),
                    ),
                  ),
                  const AvisoLojaFechadaCarrinho(texto: _avisoFechada),
                  AgendarPedidoSeletor(
                    restaurantId: _loja,
                    horas: _horas,
                    lojaFechadaAgora: true,
                    estado: agendar,
                    relogio: () => _agora,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      final erros = await fotografaEcraB01(
        tester,
        ecra: pecas,
        tema: temaDados(visuais[visual]!),
        sufixo: visual,
        prefixo: 'lojas_modo_escuro_',
        depoisDaFoto: (tester) async {
          final preco = find.descendant(
              of: find.byType(MarketProductCard),
              matching: find.textContaining('2,49'));
          _leSe(tester, preco, 'preço do cartão do mercado', visual);
          _leSe(tester, find.byKey(const Key('aviso-loja-fechada-carrinho')),
              'aviso de loja fechada do carrinho', visual);
          _leSe(tester, find.text('Quando queres receber?'),
              'título "Quando queres receber?"', visual);
          _leSe(tester, find.byKey(const Key('agendar-fechada')),
              '"Loja fechada: agenda para quando abrir"', visual);
        },
      );
      expect(erros, isEmpty, reason: 'peças ($visual) lançaram: $erros');
    });

    testWidgets('loja de mercado ($visual): nome, pesquisa e categorias legíveis',
        (tester) async {
      final loja = EcraB01(
        'loja',
        () => const StoreCategoriesScreen(
          restaurantId: _loja,
          storeName: 'Tasca da Sé',
          isPartnerStore: true,
        ),
      );
      final erros = await fotografaEcraB01(
        tester,
        ecra: loja,
        tema: temaDados(visuais[visual]!),
        sufixo: visual,
        prefixo: 'lojas_modo_escuro_',
        depoisDaFoto: (tester) async {
          // O nome da loja (texto grande por baixo da capa) — o primeiro é o
          // do título da capa, o que conta é o do corpo da loja.
          _leSe(
              tester,
              find.descendant(
                  of: find.byType(CustomScrollView),
                  matching: find.text('Tasca da Sé')),
              'nome da loja',
              visual);
          _leSe(tester, find.textContaining('Procurar em'),
              'caixa de pesquisa', visual);
          _leSe(tester, find.text('Comprar por categoria'),
              'título "Comprar por categoria"', visual);
          // As caixas da categoria (por baixo da foto) e os números da loja.
          _leSe(tester, find.text('Entradas'), 'nome de categoria', visual);
          _leSe(tester, find.text('ETA'), 'números da loja (ETA)', visual);
        },
      );
      expect(erros, isEmpty, reason: 'loja ($visual) lançou: $erros');
    });
  }
}
