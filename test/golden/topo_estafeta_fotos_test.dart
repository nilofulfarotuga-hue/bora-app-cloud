// topo-estafeta-uber (08/12/2026) — prova visual do topo novo do estafeta.
//
// Fotografa, em memória, o mapa do estafeta com o topo FECHADO e ABERTO nas
// três páginas (Hoje, Metas da semana, Última entrega), em claro e escuro, e
// grava os PNG em docs/missoes/topo-estafeta-uber-2026-12-08/. O mapa é um
// desenho simples (o Google Maps a sério precisa do aparelho); o chip
// Online, o chip dos tokens e o cartão de baixo são cópias fiéis dos do ecrã.
// Estouro (overflow) em qualquer foto falha o teste.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:bora_app/config/bora_tema.dart';
import 'package:bora_app/l10n/bora_lang.dart';
import 'package:bora_app/services/interruptores_app.dart';
import 'package:bora_app/services/metas_semana_service.dart';
import 'package:bora_app/widgets/driver/topo_estafeta.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fabrica_de_fotos.dart';

const _pasta = 'docs/missoes/topo-estafeta-uber-2026-12-08';

final _ganhos = <String, dynamic>{
  'ok': true,
  'hoje': '2026-12-08',
  'hoje_cents': 1244,
  'lista': [
    {
      'papel': 'entregas',
      'quando_txt': '08/12 14:22',
      'dia': '2026-12-08',
      'descricao': 'Entrega · Tasca do Teste',
      'ganhou_cents': 512,
      'tokens': 40,
    },
    {
      'papel': 'entregas',
      'quando_txt': '08/12 12:10',
      'dia': '2026-12-08',
      'descricao': 'Entrega · Pizzaria Teste',
      'ganhou_cents': 732,
      'tokens': 50,
    },
  ],
};

const _metas = {
  'ok': true,
  'ligado': true,
  'degraus': [
    {'degrau': 1, 'cortado': false, 'atingido': false, 'entregas': 15, 'pago_cents': 0, 'bonus_cents': 500},
    {'degrau': 2, 'cortado': false, 'atingido': false, 'entregas': 30, 'pago_cents': 0, 'bonus_cents': 700},
  ],
  'entregas': 2,
  'teto_esgotado': false,
  'bonus_ganho_cents': 0,
};

/// Um mapa desenhado à mão: quarteirões, ruas e um jardim.
class _MapaFalso extends CustomPainter {
  _MapaFalso(this.escuro);
  final bool escuro;

  @override
  void paint(Canvas c, Size s) {
    c.drawRect(Offset.zero & s,
        Paint()..color = escuro ? const Color(0xFF1F2933) : const Color(0xFFF2EFE9));
    final quarteirao = Paint()
      ..color = escuro ? const Color(0xFF27323D) : const Color(0xFFE8E4DC);
    for (var y = 0.0; y < s.height; y += 120) {
      for (var x = 0.0; x < s.width; x += 110) {
        c.drawRRect(
            RRect.fromRectAndRadius(Rect.fromLTWH(x + 12, y + 12, 86, 96), const Radius.circular(6)),
            quarteirao);
      }
    }
    c.drawRRect(
        RRect.fromRectAndRadius(const Rect.fromLTWH(122, 252, 86, 96), const Radius.circular(6)),
        Paint()..color = escuro ? const Color(0xFF1E3A2B) : const Color(0xFFCDE8C4));
    final avenida = Paint()
      ..color = escuro ? const Color(0xFF3B4754) : Colors.white
      ..strokeWidth = 14;
    c.drawLine(Offset(0, s.height * 0.42), Offset(s.width, s.height * 0.30), avenida);
    c.drawLine(Offset(s.width * 0.62, 0), Offset(s.width * 0.48, s.height), avenida);
    // O estafeta no mapa.
    final p = Offset(s.width * 0.52, s.height * 0.5);
    c.drawCircle(p, 18, Paint()..color = const Color(0x3316A34A));
    c.drawCircle(p, 8, Paint()..color = const Color(0xFF16A34A));
    c.drawCircle(p, 8, Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2);
  }

  @override
  bool shouldRepaint(covariant _MapaFalso old) => old.escuro != escuro;
}

/// O ecrã ocioso do estafeta, com as peças que o rodeiam.
Widget _ecra(bool escuro) {
  return Builder(builder: (context) {
    final t = context.tema;
    return Scaffold(
      body: Stack(children: [
        // Como o GoogleMap no ecrã: filho sem posição que dá o tamanho à pilha.
        SizedBox.expand(child: CustomPaint(painter: _MapaFalso(escuro))),
        // Chip dos tokens (à direita, como no ecrã).
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(children: [
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: t.superficie,
                  borderRadius: BorderRadius.circular(t.raioXl),
                  boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 6, offset: Offset(0, 2))],
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.monetization_on, color: t.ouro, size: 16),
                  const SizedBox(width: 4),
                  Text('130 tokens', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: t.texto)),
                ]),
              ),
            ]),
          ),
        ),
        // Cartão de baixo (Online).
        Positioned(
          left: 16,
          right: 16,
          bottom: 16,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
            decoration: BoxDecoration(
              color: t.superficie,
              borderRadius: BorderRadius.circular(t.raioXl),
              boxShadow: const [BoxShadow(color: Color(0x26000000), blurRadius: 16, offset: Offset(0, -2))],
            ),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  Text('À espera de pedidos…', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15, color: t.texto)),
                  const SizedBox(height: 2),
                  Text('Novos pedidos aparecerão aqui.', style: TextStyle(fontSize: 12, color: t.textoSecundario)),
                ]),
              ),
              Switch(value: true, onChanged: (_) {}, activeTrackColor: t.sucessoTraco),
            ]),
          ),
        ),
        Positioned.fill(
          child: TopoEstafeta(
            lerGanhos: () async => _ganhos,
            metasServico: MetasSemanaService(chamar: (f, p) async => _metas),
            metasLigadoParaTeste: true,
            faltaConta: const SizedBox.shrink(),
            aoAbrirGanhos: () {},
            aoAbrirPedidos: () {},
            reservaDireita: 132, // como no ecrã
          ),
        ),
      ]),
    );
  });
}

final _moldura = GlobalKey();

Future<void> _foto(WidgetTester t, String nome, bool escuro,
    {Future<void> Function(WidgetTester t)? interagir}) async {
  // 360x780 lógicos (o ecrã do pedido); o PNG sai a 2x para se ler bem.
  t.view.physicalSize = const Size(360, 780);
  t.view.devicePixelRatio = 1.0;
  t.view.padding = const FakeViewPadding(top: 24); // barra de estado
  t.view.viewPadding = const FakeViewPadding(top: 24);
  addTearDown(() {
    t.view.resetPhysicalSize();
    t.view.resetDevicePixelRatio();
    t.view.resetPadding();
    t.view.resetViewPadding();
  });
  final tema = escuro ? BoraTema.v2Escuro : BoraTema.v1;
  // Cada foto parte do ecrã acabado de abrir (topo fechado).
  await t.pumpWidget(const SizedBox());
  await t.pumpWidget(RepaintBoundary(
    key: _moldura,
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: temaDados(tema),
      home: _ecra(escuro),
    ),
  ));
  await t.pumpAndSettle();
  if (interagir != null) {
    await interagir(t);
    await t.pumpAndSettle();
  }
  expect(t.takeException(), isNull, reason: '$nome estourou');
  final boundary = _moldura.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await t.runAsync(() async {
    final img = await boundary.toImage(pixelRatio: 2.0);
    final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
    final dir = Directory(_pasta)..createSync(recursive: true);
    File('${dir.path}/$nome.png').writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

Future<void> _abrir(WidgetTester t) async {
  await t.tap(find.byKey(const Key('topo_pastilha')));
  await t.pumpAndSettle();
}

Future<void> _passar(WidgetTester t, int vezes) async {
  for (var i = 0; i < vezes; i++) {
    await t.drag(find.byKey(const Key('topo_paginas')), const Offset(-300, 0));
    await t.pumpAndSettle();
  }
}

void main() {
  setUpAll(() async {
    await carregaFonteInter();
    await carregaFontesSdk();
  });
  setUp(() {
    BoraLang.notifier.value = AppLang.pt;
    SharedPreferences.setMockInitialValues({});
    InterruptoresApp.instance.definirParaTeste({
      InterruptoresApp.mapaProcuraEstafeta: true,
      InterruptoresApp.caminhoCasa: true,
      InterruptoresApp.pedidosAEspera: true,
      InterruptoresApp.agendaEstafeta: true,
    });
  });
  tearDown(() => InterruptoresApp.instance.definirParaTeste(const {}));

  for (final escuro in [false, true]) {
    final modo = escuro ? 'escuro' : 'claro';
    testWidgets('fotos $modo', (t) async {
      await _foto(t, '01_fechado_$modo', escuro);
      await _foto(t, '02_aberto_hoje_$modo', escuro, interagir: _abrir);
      await _foto(t, '03_aberto_metas_$modo', escuro, interagir: (t) async {
        await _abrir(t);
        await _passar(t, 1);
      });
      await _foto(t, '04_aberto_ultima_$modo', escuro, interagir: (t) async {
        await _abrir(t);
        await _passar(t, 2);
      });
    });
  }
}
