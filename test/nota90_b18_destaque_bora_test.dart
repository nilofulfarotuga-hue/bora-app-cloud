// nota-90 B18 (06/12/2026): Destaque Bora — anúncios dos parceiros.
// Modelo (preços e conta igual à do servidor), serviço (fontes falsas), faixa
// do cliente com "Patrocinado", ecrã do parceiro, painel admin e paridade.
import 'package:bora_app/models/destaque_bora.dart';
import 'package:bora_app/screens/admin/admin_destaque_bora_screen.dart';
import 'package:bora_app/screens/admin/admin_menu_registry.dart';
import 'package:bora_app/screens/admin/admin_platform_settings_screen.dart';
import 'package:bora_app/screens/partner/partner_destaque_bora_screen.dart';
import 'package:bora_app/services/destaque_bora_service.dart';
import 'package:bora_app/services/interruptores_app.dart';
import 'package:bora_app/widgets/destaque_bora_faixa.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _FonteCliente implements DestaquesAtivosFonte {
  _FonteCliente(this.itens);
  final List<DestaqueAtivo> itens;
  final List<String> registos = [];

  @override
  Future<List<DestaqueAtivo>> ativos(DestaqueLugar lugar, {String? categoria}) async {
    registos.add('ativos:${lugar.chave}:${categoria ?? ''}');
    return itens;
  }

  @override
  Future<void> registar(String id, String tipo) async => registos.add('$tipo:$id');
}

class _FonteParceiro implements DestaqueParceiroFonte {
  final List<Map<String, Object?>> pedidos = [];
  final List<String> cancelados = [];
  List<DestaqueBora> meusAgora = [];

  @override
  Future<DestaquePrecos> precos() async => DestaquePrecos.fromJson(const {
        'ligado': true,
        'preco_semana_categoria': 5,
        'preco_semana_pesquisa': 5,
        'preco_semana_inicio': 7,
        'max_por_lugar': 3,
      });

  @override
  Future<List<String>> fotosDaLoja(String restaurantId) async =>
      const ['https://fotos/fachada.jpg', 'https://fotos/sala.jpg'];

  @override
  Future<List<DestaqueBora>> meus(String restaurantId) async => meusAgora;

  @override
  Future<double> pedir({
    required String restaurantId,
    required DestaqueLugar lugar,
    String? categoria,
    required int dias,
    required DateTime inicio,
    required String fotoUrl,
    String? titulo,
    double? valorVisto,
  }) async {
    pedidos.add({
      'loja': restaurantId,
      'lugar': lugar.chave,
      'categoria': categoria,
      'dias': dias,
      'inicio': inicio,
      'foto': fotoUrl,
      'valorVisto': valorVisto,
    });
    return 10;
  }

  @override
  Future<void> cancelar(String id) async => cancelados.add(id);
}

class _FonteAdmin implements AdminDestaqueFonte {
  final List<String> decisoes = [];

  @override
  Future<Map<String, dynamic>> lista({String? estado}) async => {
        'ligado': true,
        'cobrar_no_acerto': false,
        'precos': {'categoria': 5, 'pesquisa': 5, 'inicio': 7, 'max_por_lugar': 3},
        'destaques': [
          {
            'id': 'd1',
            'restaurant_id': 'loja-teste',
            'loja': 'Loja Teste',
            'lugar': 'categoria',
            'categoria': 'restaurantes',
            'dias': 14,
            'inicio': '2026-12-07',
            'fim': '2026-12-20',
            'foto_url': 'https://fotos/fachada.jpg',
            'preco_semana': 5,
            'valor_total': 10,
            'estado': 'pendente',
            'foto_da_loja': true,
            'a_cobrar': 5,
            'cobrado': 5,
            'metricas': {'vistas': 0, 'cliques': 0, 'pedidos': 0},
          },
        ],
      };

  @override
  Future<void> decidir(String id, String decisao, {String? motivo}) async =>
      decisoes.add('$id:$decisao');

  @override
  Future<void> gravarPrecos({
    required double categoria,
    required double pesquisa,
    required double inicio,
    required int maximo,
    required String motivo,
  }) async {}

  @override
  Future<void> ligar(bool ligado) async {}
}

Map<String, dynamic> _json({String estado = 'aprovado'}) => {
      'id': 'a1',
      'lugar': 'categoria',
      'categoria': 'restaurantes',
      'dias': 14,
      'inicio': '2026-12-06',
      'fim': '2026-12-19',
      'foto_url': 'https://fotos/fachada.jpg',
      'titulo': 'Hambúrguer da casa',
      'preco_semana': 5.00,
      'valor_total': 10.00,
      'estado': estado,
      'a_correr': estado == 'aprovado',
      'metricas': {'vistas': 2, 'cliques': 1, 'pedidos': 1},
    };

void main() {
  group('modelo', () {
    test('preços iniciais 5/5/7 e máximo 3', () {
      const p = DestaquePrecos.inicial;
      expect(p.porSemana(DestaqueLugar.categoria), 5);
      expect(p.porSemana(DestaqueLugar.pesquisa), 5);
      expect(p.porSemana(DestaqueLugar.inicio), 7);
      expect(p.maxPorLugar, 3);
      expect(p.ligado, isFalse);
    });

    test('a conta é a do servidor: preço/semana × dias ÷ 7, a 2 casas', () {
      const p = DestaquePrecos.inicial;
      expect(p.valorEstimado(DestaqueLugar.categoria, 7), 5.00);
      expect(p.valorEstimado(DestaqueLugar.categoria, 14), 10.00);
      expect(p.valorEstimado(DestaqueLugar.categoria, 30), 21.43);
      expect(p.valorEstimado(DestaqueLugar.inicio, 30), 30.00);
      expect(kDestaqueDias, [7, 14, 30]);
    });

    test('lê o destaque do servidor com as métricas', () {
      final d = DestaqueBora.fromJson(_json())!;
      expect(d.lugar, DestaqueLugar.categoria);
      expect(d.estado, DestaqueEstado.aprovado);
      expect(d.valorTotal, 10.0);
      expect(d.aCorrer, isTrue);
      expect(d.metricas.vistas, 2);
      expect(d.metricas.cliques, 1);
      expect(d.metricas.pedidos, 1);
      expect(d.metricas.taxaClique, 50);
      expect(DestaqueBora.lista([_json(), {'lixo': 1}, 'x']).length, 1);
    });

    test('só as fotos reais da loja, sem repetidas nem vazias', () {
      expect(
        fotosReaisDaLoja(
          photoUrl: 'a.jpg',
          coverUrl: '',
          heroImageUrl: 'a.jpg',
          galeria: const ['b.jpg', ' '],
        ),
        ['a.jpg', 'b.jpg'],
      );
    });

    test('erros do servidor em texto para o parceiro', () {
      expect(DestaqueBoraService.motivoDoErro('P0001: lugar_cheio'), contains('máximo'));
      expect(DestaqueBoraService.motivoDoErro('foto_nao_e_da_loja'), contains('fotos da tua loja'));
      expect(DestaqueBoraService.motivoDoErro('P0001: preco_mudou'), contains('preço mudou'));
    });

    test('admin: pedido expirado e datas que se pisam explicados (PT-BR)', () {
      expect(AdminDestaqueBoraScreen.avisoDoErro('P0001: pedido_expirado'), contains('já acabou'));
      expect(AdminDestaqueBoraScreen.avisoDoErro('P0001: ja_tem_destaque_nestas_datas'), contains('começar hoje'));
      expect(AdminDestaqueBoraScreen.avisoDoErro('P0001: lugar_cheio'), contains('máximo'));
    });
  });

  group('interruptor e paridade', () {
    test('feature_destaque_bora nasce desligado na app', () {
      InterruptoresApp.instance.esquecer();
      expect(InterruptoresApp.destaqueBora, 'feature_destaque_bora');
      expect(InterruptoresApp.instance.ligadoAgora(InterruptoresApp.destaqueBora), isFalse);
    });

    test('está na lista do painel; preços e cobrança vão pelo caminho do dinheiro', () {
      expect(kInterruptoresApp, contains('feature_destaque_bora'));
      expect(kChavesDinheiroSemMarca, containsAll(<String>[
        'destaque_preco_semana_categoria',
        'destaque_preco_semana_pesquisa',
        'destaque_preco_semana_inicio',
        'destaque_cobrar_no_acerto',
      ]));
      expect(kInterruptoresApp, isNot(contains('destaque_cobrar_no_acerto')));
    });

    test('entrada no menu do painel admin', () {
      final item = adminMenuAllItems().where((i) => i.id == 'parceiros_destaque_bora').toList();
      expect(item, hasLength(1));
      expect(item.single.builder(), isA<AdminDestaqueBoraScreen>());
      expect(item.single.matches('patrocinado'), isTrue);
    });
  });

  group('faixa do cliente', () {
    const itens = [
      DestaqueAtivo(id: 'a1', restaurantId: 'loja-teste', nome: 'Loja Teste', fotoUrl: 'https://fotos/fachada.jpg', titulo: 'Hambúrguer da casa'),
      DestaqueAtivo(id: 'a2', restaurantId: 'loja2', nome: 'Loja Dois', fotoUrl: 'https://fotos/l2.jpg'),
    ];

    testWidgets('desligada: não aparece nem pergunta ao servidor', (t) async {
      final fonte = _FonteCliente(itens);
      await t.pumpWidget(MaterialApp(
        home: Scaffold(
          body: DestaqueBoraFaixa(lugar: DestaqueLugar.inicio, fonte: fonte, ligadoParaTeste: false),
        ),
      ));
      await t.pump();
      expect(find.text('Patrocinado'), findsNothing);
      expect(fonte.registos, isEmpty);
    });

    testWidgets('ligada: cada cartão diz "Patrocinado", conta vistas e o clique', (t) async {
      final fonte = _FonteCliente(itens);
      DestaqueAtivo? aberto;
      await t.pumpWidget(MaterialApp(
        home: Scaffold(
          body: DestaqueBoraFaixa(
            lugar: DestaqueLugar.categoria,
            categoria: 'restaurantes',
            fonte: fonte,
            ligadoParaTeste: true,
            aoAbrir: (d) => aberto = d,
          ),
        ),
      ));
      await t.pump();
      await t.pump();
      expect(find.byKey(const Key('etiqueta_patrocinado')), findsNWidgets(2));
      expect(find.text('Loja Teste'), findsOneWidget);
      expect(find.text('Hambúrguer da casa'), findsOneWidget);
      expect(fonte.registos, ['ativos:categoria:restaurantes', 'vista:a1', 'vista:a2']);
      await t.tap(find.text('Loja Teste'));
      await t.pump();
      expect(aberto?.restaurantId, 'loja-teste');
      expect(fonte.registos.last, 'clique:a1');
    });

    testWidgets('sem destaques a correr: nada', (t) async {
      await t.pumpWidget(MaterialApp(
        home: Scaffold(
          body: DestaqueBoraFaixa(
              lugar: DestaqueLugar.pesquisa, fonte: _FonteCliente(const []), ligadoParaTeste: true),
        ),
      ));
      await t.pump();
      expect(find.byKey(const Key('destaque_bora_faixa')), findsNothing);
    });
  });

  group('ecrã do parceiro', () {
    testWidgets('escolhe 14 dias, vê o total e pede com a foto real', (t) async {
      t.view.physicalSize = const Size(1080, 2600);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      final fonte = _FonteParceiro()..meusAgora = [DestaqueBora.fromJson(_json())!];
      await t.pumpWidget(MaterialApp(
        home: PartnerDestaqueBoraScreen(
          restaurantId: 'loja-teste',
          fonte: fonte,
          hoje: DateTime(2026, 12, 6),
        ),
      ));
      await t.pumpAndSettle();
      expect(find.text('Total: 5,00 € · pago no acerto semanal'), findsOneWidget);
      await t.tap(find.byKey(const Key('destaque_dias_14')));
      await t.pump();
      expect(find.text('Total: 10,00 € · pago no acerto semanal'), findsOneWidget);
      // Métricas do destaque que já está no ar.
      expect(find.text('No ar'), findsOneWidget);
      expect(find.text('vistas'), findsOneWidget);
      await t.ensureVisible(find.byKey(const Key('destaque_pedir')));
      await t.tap(find.byKey(const Key('destaque_pedir')));
      await t.pumpAndSettle();
      expect(fonte.pedidos, hasLength(1));
      expect(fonte.pedidos.single['lugar'], 'categoria');
      expect(fonte.pedidos.single['categoria'], 'restaurantes');
      expect(fonte.pedidos.single['dias'], 14);
      expect(fonte.pedidos.single['foto'], 'https://fotos/fachada.jpg');
      expect(fonte.pedidos.single['inicio'], DateTime(2026, 12, 6));
      // O total que o parceiro viu vai para o servidor (recusa se o preço mudou).
      expect(fonte.pedidos.single['valorVisto'], 10.0);
    });

    testWidgets('pedido pendente pode ser cancelado', (t) async {
      t.view.physicalSize = const Size(1080, 2600);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      final fonte = _FonteParceiro()..meusAgora = [DestaqueBora.fromJson(_json(estado: 'pendente'))!];
      await t.pumpWidget(MaterialApp(
        home: PartnerDestaqueBoraScreen(restaurantId: 'loja-teste', fonte: fonte, hoje: DateTime(2026, 12, 6)),
      ));
      await t.pumpAndSettle();
      expect(find.text('À espera de aprovação'), findsOneWidget);
      await t.ensureVisible(find.text('Cancelar pedido'));
      await t.tap(find.text('Cancelar pedido'));
      await t.pumpAndSettle();
      expect(fonte.cancelados, ['a1']);
    });

    testWidgets('cartão do separador Loja some com o interruptor desligado', (t) async {
      await t.pumpWidget(const MaterialApp(
        home: Scaffold(body: ParceiroDestaqueBoraCard(restaurantId: 'x', ligadoParaTeste: false)),
      ));
      await t.pump();
      expect(find.byKey(const Key('parceiro_destaque_bora_card')), findsNothing);
      await t.pumpWidget(const MaterialApp(
        home: Scaffold(body: ParceiroDestaqueBoraCard(key: ValueKey('y'), restaurantId: 'y', ligadoParaTeste: true)),
      ));
      await t.pump();
      expect(find.byKey(const Key('parceiro_destaque_bora_card')), findsOneWidget);
    });
  });

  group('painel admin (PT-BR)', () {
    testWidgets('lista, aprova e mostra a cobrança no acerto desligada', (t) async {
      t.view.physicalSize = const Size(1200, 2600);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      final fonte = _FonteAdmin();
      await t.pumpWidget(MaterialApp(home: AdminDestaqueBoraScreen(fonte: fonte)));
      await t.pumpAndSettle();
      expect(find.text('Loja Teste'), findsOneWidget);
      expect(find.text('Cobrança no acerto: desligada'), findsOneWidget);
      expect(find.textContaining('MEXE EM DINHEIRO'), findsOneWidget);
      // Rasto: o que já entrou num acerto pago desce do "falta cobrar".
      expect(find.text('Falta cobrar no acerto: 5,00 €'), findsOneWidget);
      expect(find.text('Já cobrado (acerto pago): 5,00 €'), findsOneWidget);
      await t.tap(find.text('Aprovar'));
      await t.pumpAndSettle();
      expect(fonte.decisoes, ['d1:aprovar']);
    });

    test('exportar CSV (planilha) com as métricas', () {
      final csv = destaquesParaCsv([DestaqueBora.fromJson(_json())!]);
      final linhas = csv.split('\n');
      expect(linhas.first, startsWith('loja;lugar;categoria;inicio;fim;dias;preco_semana;valor_total'));
      expect(linhas[1], contains('"categoria";"restaurantes";"06/12/2026";"19/12/2026";14;5,00;10,00'));
      expect(linhas[1], contains(';2;1;1;'));
    });
  });
}
