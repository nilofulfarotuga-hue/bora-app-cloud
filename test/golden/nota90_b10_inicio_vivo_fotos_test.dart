// nota-90-2026-12-05 · B10 — AS 4 FOTOS DA PÁGINA INICIAL VIVA (critério de pronto).
//
// O relógio é injetado (08:00, 13:00, 17:00, 21:00, hora de Lisboa) e cada hora
// tem de dar uma página diferente: outra saudação, outro destaque, outra ordem.
// As fotos ficam em .claude/.ai/provas/nota-90-2026-12-05/b10/ (não em
// test/golden/_fotos: este teste não toca nas fotos dos outros ecrãs).
//
// Como nos outros testes da página inicial (ver grelha_categorias_test.dart), não
// se monta o ClientHomeScreen inteiro, que arrastaria Supabase, GPS e todos os
// providers. A página é montada aqui com:
//   · o cabeçalho verdadeiro (BoraAppBar) com a saudação verdadeira do store;
//   · o InicioVivoStore verdadeiro, com o relógio e as leituras do servidor trocados;
//   · as quatro secções vivas verdadeiras (SeccaoVivaInicio: evento, tempo,
//     destaque da hora e "Para ti");
//   · as seis secções de sempre (habituais, check-in, categorias, receita, faixas,
//     lojas) como caixas com o nome, na posição que o store lhes dá. Esses widgets
//     não mudaram neste bloco e têm os seus próprios testes.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:bora_app/config/app_colors.dart';
import 'package:bora_app/config/app_spacing.dart';
import 'package:bora_app/config/app_theme.dart';
import 'package:bora_app/models/inicio_vivo.dart';
import 'package:bora_app/models/restaurant_model.dart';
import 'package:bora_app/services/interruptores_app.dart';
import 'package:bora_app/stores/inicio_vivo_store.dart';
import 'package:bora_app/utils/inicio_vivo.dart';
import 'package:bora_app/widgets/bora/bora_app_bar.dart';
import 'package:bora_app/widgets/home/inicio_vivo_seccoes.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fabrica_de_fotos.dart';

const _pasta = '.claude/.ai/provas/nota-90-2026-12-05/b10';
const _ecra = Size(390, 1180);
final _chaveFoto = GlobalKey();

RestaurantModel _loja(String id, String nome, String cozinha) => RestaurantModel(
      id: id,
      name: nome,
      phone: '',
      address: '',
      email: '',
      photoUrl: '',
      cuisineType: cozinha,
      isPartner: true,
      category: BusinessCategory.restaurant,
    );

final _lojas = [
  _loja('piz', 'Pizzaria da Sé', 'Pizzas · Massas'),
  _loja('sus', 'Sushi da Praça', 'Sushi · Japonesa'),
  _loja('bur', 'Hambúrgueres do Jardim', 'Hambúrgueres'),
  _loja('keb', 'Kebab da Estação', 'Kebab'),
  _loja('aca', 'Açaí da Avenida', 'Açaí'),
];

const _paraTiDaAna = ParaTi(
  pratos: [
    PratoParaTi(productId: 'p-marg', restaurantId: 'piz', nome: 'Pizza Margherita', vezes: 3),
  ],
  lojas: [
    LojaParaTi(id: 'piz', vezes: 4, habitual: true),
    LojaParaTi(id: 'sus', vezes: 0, habitual: false),
  ],
);

const _feriado = EventoInicio(
  id: 'e-feriado',
  tipo: 'feriado_nacional',
  titulo: 'Imaculada Conceição',
  subtitulo: 'Hoje é feriado: pede sem saíres de casa.',
  tipoDestino: 'categoria',
  destino: 'restaurantes',
);

const _feriadoMunicipal = EventoInicio(
  id: 'e-municipal',
  tipo: 'feriado_municipal',
  titulo: 'Feriado municipal da Guarda',
  subtitulo: 'Hoje é feriado na Guarda: pede sem saíres de casa.',
  tipoDestino: 'cozinha',
  destino: 'pizza',
);

/// Nome que o cliente vê em cada secção de sempre (só para a caixa da foto).
String _nomeDaCaixa(SeccaoInicio s) => switch (s) {
      SeccaoInicio.habituais => 'Os meus habituais',
      SeccaoInicio.checkin => 'Check-in diário',
      SeccaoInicio.categorias => 'Categorias',
      SeccaoInicio.receita => 'Receita do dia',
      SeccaoInicio.faixas => 'Faixas',
      SeccaoInicio.lojas => 'Lojas',
      _ => s.name,
    };

class _Caixa extends StatelessWidget {
  const _Caixa(this.seccao);

  final SeccaoInicio seccao;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: seccao == SeccaoInicio.categorias || seccao == SeccaoInicio.lojas ? 120 : 64,
      margin: const EdgeInsets.only(bottom: Spacing.md),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(Radii.lg),
        border: Border.all(color: AppColors.divider),
      ),
      child: Text(_nomeDaCaixa(seccao),
          style: const TextStyle(color: AppColors.textSecondary, fontSize: 14)),
    );
  }
}

/// A página inicial tal como o ClientHomeScreen a monta: cabeçalho com a saudação
/// e, por baixo, as secções pela ordem que o store dá.
class _PaginaInicial extends StatelessWidget {
  const _PaginaInicial({
    required this.store,
    required this.nome,
    required this.temHabituais,
    required this.aoAbrir,
  });

  final InicioVivoStore store;
  final String nome;
  final bool temHabituais;
  final void Function(String tipo, String destino) aoAbrir;

  @override
  Widget build(BuildContext context) {
    final titulo = store.ligado
        ? store.saudacao(nome: nome)
        : (nome.isEmpty ? 'Olá!' : 'Olá, ${nome.split(' ').first}!');
    return Scaffold(
      backgroundColor: AppColors.background,
      body: Column(
        children: [
          BoraAppBar(title: titulo, subtitle: 'O que precisas hoje?'),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(Spacing.lg, Spacing.lg, Spacing.lg, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final s in store.seccoes(temHabituais: temHabituais))
                    KeyedSubtree(
                      key: Key('seccao_${s.name}'),
                      child: switch (s) {
                        SeccaoInicio.evento ||
                        SeccaoInicio.tempo ||
                        SeccaoInicio.destaqueDaHora ||
                        SeccaoInicio.paraTi =>
                          SeccaoVivaInicio(
                            seccao: s,
                            store: store,
                            lojas: _lojas,
                            aoAbrir: aoAbrir,
                            aoAbrirPrato: (p) => aoAbrir('produto', p.productId),
                            aoAbrirLoja: (l) => aoAbrir('loja', l.id),
                          ),
                        _ => _Caixa(s),
                      },
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

Future<InicioVivoStore> _store({
  required int hora,
  bool ligado = true,
  TempoGuarda? tempo,
  EventoInicio? evento,
  ParaTi paraTi = ParaTi.vazio,
  String? sessao,
}) async {
  bool valor(String chave) => chave == InterruptoresApp.inicioVivo ? ligado : true;
  final store = InicioVivoStore(
    relogio: () => DateTime(2026, 12, 8, hora),
    interruptor: (c) async => valor(c),
    interruptorAgora: valor,
    lerEstado: () async => EstadoInicioVivo(
        tempo: tempo, eventos: [if (evento != null) evento]),
    lerParaTi: () async => paraTi,
  );
  await store.carregar(sessao: sessao);
  return store;
}

Future<List<String>> _abrirEFotografar(
  WidgetTester t, {
  required String ficheiro,
  required InicioVivoStore store,
  required String nome,
  required bool temHabituais,
}) async {
  final abertos = <String>[];
  t.view.physicalSize = _ecra;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  await t.pumpWidget(RepaintBoundary(
    key: _chaveFoto,
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      home: _PaginaInicial(
        store: store,
        nome: nome,
        temHabituais: temHabituais,
        aoAbrir: (tipo, destino) => abertos.add('$tipo:$destino'),
      ),
    ),
  ));
  await t.pump(const Duration(milliseconds: 400));
  expect(t.takeException(), isNull, reason: '$ficheiro estourou');

  // As secções estão no ecrã pela ordem que o store deu, de cima para baixo.
  final ordem = store.seccoes(temHabituais: temHabituais);
  for (var i = 1; i < ordem.length; i++) {
    final cima = t.getTopLeft(find.byKey(Key('seccao_${ordem[i - 1].name}'))).dy;
    final baixo = t.getTopLeft(find.byKey(Key('seccao_${ordem[i].name}'))).dy;
    expect(cima, lessThanOrEqualTo(baixo),
        reason: '${ordem[i - 1].name} tem de ficar acima de ${ordem[i].name}');
  }

  final boundary = _chaveFoto.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await t.runAsync(() async {
    final image = await boundary.toImage();
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final dir = Directory(_pasta);
    if (!dir.existsSync()) dir.createSync(recursive: true);
    File('${dir.path}/$ficheiro').writeAsBytesSync(bytes!.buffer.asUint8List());
  });
  return abertos;
}

List<String> _nomes(InicioVivoStore store, {required bool temHabituais}) =>
    [for (final s in store.seccoes(temHabituais: temHabituais)) s.name];

void main() {
  setUpAll(() async {
    await carregaFonteInter();
    await carregaFontesSdk();
  });

  // O que cada hora mostrou, para o último teste comparar as quatro.
  final ordens = <String, List<String>>{};

  testWidgets('08:00 · feriado, chuva e frio, a Ana já pediu', (t) async {
    final store = await _store(
      hora: 8,
      tempo: const TempoGuarda(temperatura: 3, chuva: true),
      evento: _feriado,
      paraTi: _paraTiDaAna,
      sessao: 'ana',
    );
    final abertos = await _abrirEFotografar(t,
        ficheiro: 'inicio_vivo_0800.png', store: store, nome: 'Ana Silva', temHabituais: true);
    ordens['08:00'] = _nomes(store, temHabituais: true);
    expect(ordens['08:00'], [
      'evento', 'habituais', 'tempo', 'destaqueDaHora', 'checkin', 'categorias',
      'receita', 'paraTi', 'faixas', 'lojas',
    ]);
    expect(find.text('Bom dia, Ana'), findsOneWidget);
    expect(find.text('Imaculada Conceição'), findsOneWidget);
    expect(find.text('Chuva e frio na Guarda: 3 °C'), findsOneWidget);
    expect(find.text('Pequeno-almoço na Guarda'), findsOneWidget);
    expect(find.text('Para ti'), findsOneWidget);

    // tudo o que aparece é clicável e leva à página de venda certa
    await t.tap(find.byKey(const Key('inicio_vivo_evento')));
    await t.tap(find.text('Sopas'));
    await t.tap(find.text('Pão'));
    await t.tap(find.byKey(const Key('para_ti_prato_p-marg')));
    expect(abertos, ['categoria:restaurantes', 'pesquisa:sopa', 'pesquisa:pão', 'produto:p-marg']);
  });

  testWidgets('13:00 · dia ameno sem evento, a Ana já pediu', (t) async {
    final store = await _store(
      hora: 13,
      tempo: const TempoGuarda(temperatura: 18, chuva: false),
      paraTi: _paraTiDaAna,
      sessao: 'ana',
    );
    final abertos = await _abrirEFotografar(t,
        ficheiro: 'inicio_vivo_1300.png', store: store, nome: 'Ana Silva', temHabituais: true);
    ordens['13:00'] = _nomes(store, temHabituais: true);
    expect(ordens['13:00'], [
      'habituais', 'destaqueDaHora', 'categorias', 'paraTi', 'checkin', 'faixas',
      'receita', 'lojas',
    ]);
    expect(find.text('Boa tarde, Ana'), findsOneWidget);
    expect(find.text('Hora do almoço'), findsOneWidget);
    expect(find.byKey(const Key('inicio_vivo_tempo')), findsNothing);
    expect(find.byKey(const Key('inicio_vivo_evento')), findsNothing);

    await t.tap(find.text('Restaurantes'));
    await t.tap(find.text('Pizza'));
    // o segundo cartão do "Para ti" fica meio fora à direita (desliza-se): toca-se na parte à vista
    await t.tapAt(t.getTopLeft(find.byKey(const Key('para_ti_loja_piz'))) + const Offset(24, 24));
    expect(abertos, ['categoria:restaurantes', 'cozinha:pizza', 'loja:piz']);
  });

  testWidgets('17:00 · feriado municipal, frio sem chuva, a Ana já pediu', (t) async {
    final store = await _store(
      hora: 17,
      tempo: const TempoGuarda(temperatura: 6, chuva: false),
      evento: _feriadoMunicipal,
      paraTi: _paraTiDaAna,
      sessao: 'ana',
    );
    final abertos = await _abrirEFotografar(t,
        ficheiro: 'inicio_vivo_1700.png', store: store, nome: 'Ana Silva', temHabituais: true);
    ordens['17:00'] = _nomes(store, temHabituais: true);
    expect(ordens['17:00'], [
      'evento', 'habituais', 'tempo', 'destaqueDaHora', 'categorias', 'receita',
      'paraTi', 'checkin', 'faixas', 'lojas',
    ]);
    expect(find.text('Boa tarde, Ana'), findsOneWidget);
    expect(find.text('Feriado municipal da Guarda'), findsOneWidget);
    expect(find.text('Está frio na Guarda: 6 °C'), findsOneWidget);
    expect(find.text('Hora do lanche'), findsOneWidget);

    await t.tap(find.byKey(const Key('inicio_vivo_evento')));
    await t.tap(find.text('Sobremesas'));
    expect(abertos, ['cozinha:pizza', 'categoria:sobremesas']);
  });

  testWidgets('21:00 · visitante numa noite de calor', (t) async {
    final store = await _store(
      hora: 21,
      tempo: const TempoGuarda(temperatura: 27, chuva: false),
    );
    final abertos = await _abrirEFotografar(t,
        ficheiro: 'inicio_vivo_2100.png', store: store, nome: '', temHabituais: false);
    ordens['21:00'] = _nomes(store, temHabituais: false);
    expect(ordens['21:00'], [
      'tempo', 'destaqueDaHora', 'categorias', 'faixas', 'checkin', 'receita', 'lojas',
    ]);
    expect(find.text('Boa noite!'), findsOneWidget, reason: 'visitante: sem nome');
    expect(find.text('Está calor na Guarda: 27 °C'), findsOneWidget);
    expect(find.text('Jantar em casa'), findsOneWidget);
    expect(find.text('Para ti'), findsNothing);

    await t.tap(find.text('Gelados'));
    await t.tap(find.text('Sushi'));
    expect(abertos, ['pesquisa:gelado', 'cozinha:sushi']);
  });

  testWidgets('interruptor desligado · a página de sempre, a qualquer hora', (t) async {
    final store = await _store(
      hora: 13,
      ligado: false,
      tempo: const TempoGuarda(temperatura: 3, chuva: true),
      evento: _feriado,
      paraTi: _paraTiDaAna,
      sessao: 'ana',
    );
    await _abrirEFotografar(t,
        ficheiro: 'inicio_vivo_desligado.png', store: store, nome: 'Ana Silva', temHabituais: false);
    expect(_nomes(store, temHabituais: false),
        ['habituais', 'checkin', 'categorias', 'receita', 'faixas', 'lojas']);
    expect(find.text('Olá, Ana!'), findsOneWidget);
    expect(find.byKey(const Key('inicio_vivo_destaque')), findsNothing);
    expect(find.byKey(const Key('inicio_vivo_tempo')), findsNothing);
    expect(find.byKey(const Key('inicio_vivo_evento')), findsNothing);
    expect(find.byKey(const Key('inicio_vivo_para_ti')), findsNothing);
  });

  // Quantos píxeis o cabeçalho estoura (0 = cabe), montado como a página o monta,
  // com o espaço dos três botões da direita.
  Future<double> estouro(WidgetTester t, double largura, String titulo, int? linhas) async {
    t.view.physicalSize = Size(largura, 700);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      home: Scaffold(
        body: Column(children: [
          BoraAppBar(
            key: ValueKey('$largura|$titulo|$linhas'),
            title: titulo,
            titleMaxLines: linhas,
            subtitle: 'O que precisas hoje?',
            actions: const [
              SizedBox(width: 56, height: 48),
              SizedBox(width: 48, height: 48),
              SizedBox(width: 48, height: 48),
            ],
          ),
        ]),
      ),
    ));
    final erro = t.takeException();
    if (erro == null) return 0;
    final m = RegExp(r'overflowed by ([0-9.]+) pixels').firstMatch('$erro');
    expect(m, isNotNull, reason: 'erro inesperado no cabeçalho: $erro');
    return double.parse(m!.group(1)!);
  }

  for (final largura in [360.0, 390.0]) {
    testWidgets('cabeçalho a $largura px: a saudação com um nome comprido cabe', (t) async {
      for (final hora in [8, 13, 21]) {
        final titulo = saudacaoDaHora(DateTime(2026, 12, 8, hora), nome: 'Maximiliano Fernandes');
        expect(await estouro(t, largura, titulo, 2), 0, reason: '"$titulo" em $largura px');
      }
    });
  }

  testWidgets('cabeçalho a 320 px: a saudação nunca fica pior do que o "Olá, Ana!" de antes', (t) async {
    // Em 320 px o cabeçalho de antes já estourava 1 px com um nome curto (a linha
    // "O que precisas hoje?" parte-se em três) e dezenas de píxeis com um nome
    // comprido. Com o limite de 2 linhas a saudação nova nunca passa desse 1 px.
    final deAntes = await estouro(t, 320, 'Olá, Ana!', null);
    final deAntesComprido = await estouro(t, 320, 'Olá, Maximiliano!', null);
    for (final hora in [8, 13, 21]) {
      for (final nome in ['Ana', 'Maximiliano Fernandes']) {
        final titulo = saudacaoDaHora(DateTime(2026, 12, 8, hora), nome: nome);
        final agora = await estouro(t, 320, titulo, 2);
        expect(agora, lessThanOrEqualTo(deAntes), reason: '"$titulo"');
        expect(agora, lessThanOrEqualTo(deAntesComprido), reason: '"$titulo"');
      }
    }
  });

  test('as quatro horas deram quatro páginas diferentes e as fotos ficaram guardadas', () {
    expect(ordens.keys, ['08:00', '13:00', '17:00', '21:00']);
    expect({for (final o in ordens.values) o.join('>')}, hasLength(4));
    final fotos = [
      for (final f in ['0800', '1300', '1700', '2100', 'desligado'])
        File('$_pasta/inicio_vivo_$f.png'),
    ];
    for (final f in fotos) {
      expect(f.existsSync(), isTrue, reason: f.path);
      expect(f.lengthSync(), greaterThan(5000), reason: f.path);
    }
    // nenhuma foto é igual a outra
    final conteudos = {for (final f in fotos) f.readAsBytesSync().join(',').hashCode};
    expect(conteudos, hasLength(fotos.length));
  });
}
