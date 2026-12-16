// 16/12/2026 — missão titulos-escuro-2026-12-15.
//
// Os títulos do Início que ficam DIRETO sobre o fundo da página (não dentro
// de um cartão claro) usavam uma cor de letra escura fixa: na cara nova em
// escuro quase não se viam. Agora seguem a cor de texto do tema na cara nova.
//
// Este teste mede os que as fotos do Início não apanham (os dados da fábrica
// de fotos não os têm): o título e a linha do cartão de atalhos (destaque da
// hora), o "Para ti" e o "Listas prontas de mercado". Em cada um:
//  · cara nova (claro e escuro): contraste de pelo menos 4,5 contra o fundo;
//  · desenho antigo (v1, v2 claro e v2 escuro): a mesma cor de sempre.
// Os títulos das faixas (Novidades, Todas as lojas...) medem-se no
// test/golden/cara_nova_cliente_fotos_test.dart.
import 'package:bora_app/config/app_colors.dart';
import 'package:bora_app/config/bora_tema.dart';
import 'package:bora_app/models/descobrir.dart';
import 'package:bora_app/models/inicio_vivo.dart';
import 'package:bora_app/models/partner_product.dart';
import 'package:bora_app/models/restaurant_model.dart';
import 'package:bora_app/services/descobrir_service.dart';
import 'package:bora_app/utils/inicio_vivo.dart';
import 'package:bora_app/widgets/home/descobrir_secao.dart';
import 'package:bora_app/widgets/home/inicio_vivo_seccoes.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';

class _FonteDescobrir implements DescobrirFonte {
  @override
  Future<bool> ligado() async => true;

  @override
  Future<List<ColecaoLojas>> colecoes() async => const [];

  @override
  Future<List<ListaPronta>> listas() async => const [
        ListaPronta(
          slug: 'pequeno-almoco',
          titulo: 'Pequeno-almoço',
          itens: [ItemListaPronta(nome: 'Leite', pesquisa: 'leite')],
        ),
      ];

  @override
  Future<ListaResolvida> resolver(String slug, String restaurantId,
          PartnerProduct? Function(Map<String, dynamic>) produto) async =>
      const ListaResolvida();
}

RestaurantModel _loja(String id) => RestaurantModel(
      id: id,
      name: 'Loja $id',
      phone: '',
      address: '',
      email: '',
      photoUrl: '',
      cuisineType: 'Pizzas',
      isPartner: true,
      category: BusinessCategory.restaurant,
      isOnline: true,
    );

final _temas = <String, BoraTema>{
  'v1': BoraTema.v1,
  'v2-claro': BoraTema.v2Claro,
  'v2-escuro': BoraTema.v2Escuro,
  'cara-nova-claro': BoraTema.caraNovaClaro,
  'cara-nova-escuro': BoraTema.caraNovaEscuro,
};

Future<void> _monta(WidgetTester t, BoraTema tema, Widget filho) async {
  t.view.physicalSize = const Size(1400, 1600);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(
    theme: temaDados(tema),
    home: Scaffold(
      backgroundColor: tema.fundo,
      body: SingleChildScrollView(child: filho),
    ),
  ));
  await t.pump();
  await t.pump();
}

Color _corDe(WidgetTester t, String texto) {
  final p = t.renderObject<RenderParagraph>(find.descendant(
      of: find.text(texto), matching: find.byType(RichText)).first);
  final cor = p.text.style?.color;
  expect(cor, isNotNull, reason: '"$texto" sem cor');
  return cor!;
}

void _confere(WidgetTester t, String nome, BoraTema tema,
    Map<String, Color> antigas) {
  for (final e in antigas.entries) {
    expect(find.text(e.key), findsOneWidget, reason: '"${e.key}" ($nome)');
    final cor = _corDe(t, e.key);
    if (tema.ehCaraNova) {
      final r = razaoDeContraste(cor, tema.fundo);
      expect(r, greaterThanOrEqualTo(4.5),
          reason: '"${e.key}" ($nome) = ${r.toStringAsFixed(2)}:1');
    } else {
      expect(cor, e.value,
          reason: '"${e.key}" ($nome): o desenho antigo fica igual');
    }
  }
}

void main() {
  final cartao = destaqueDaHora(FaixaHoraria.almoco);

  for (final MapEntry(key: nome, value: tema) in _temas.entries) {
    testWidgets('cartão de atalhos ($nome): título e linha lêem-se',
        (t) async {
      await _monta(
          t,
          tema,
          CartaoAtalhosInicio(
            cartao: cartao,
            icone: Icons.restaurant,
            aoAbrir: (_, __) {},
          ));
      _confere(t, nome, tema, {
        cartao.titulo: AppColors.textPrimary,
        cartao.subtitulo: AppColors.textSecondary,
      });
    });

    testWidgets('"Para ti" ($nome): o título lê-se', (t) async {
      await _monta(
          t,
          tema,
          ParaTiInicio(
            dados: const ParaTi(
              lojas: [LojaParaTi(id: 'piz', vezes: 2, habitual: true)],
            ),
            lojasPorId: {'piz': _loja('piz')},
            aoAbrirLoja: (_) {},
          ));
      _confere(t, nome, tema, {'Para ti': AppColors.textPrimary});
    });

    testWidgets('"Listas prontas de mercado" ($nome): lê-se', (t) async {
      await _monta(
          t,
          tema,
          DescobrirSecao(
            fonte: _FonteDescobrir(),
            lojas: [_loja('piz')],
            aoAbrirLista: (_) {},
          ));
      _confere(
          t, nome, tema, {'Listas prontas de mercado': AppColors.textSecondary});
    });
  }
}
