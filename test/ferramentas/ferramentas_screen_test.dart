// Ferramentas (missão ferramentas-bora-2026-12-08): ecrã com 3 cartões, interruptores, minutos de hoje,
// abrir com bilhete num separador dentro da app e código para outro aparelho.
import 'package:bora_app/screens/ferramentas_screen.dart';
import 'package:bora_app/services/ferramentas_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:url_launcher/url_launcher.dart';

class _Falso extends FerramentasService {
  _Falso(this._estado, {this.sessao = true}) : super(abrirUrl: null);

  final FerramentasEstado _estado;
  final bool sessao;
  final abertos = <String>[];
  final modos = <LaunchMode>[];
  int bilhetes = 0;

  @override
  bool get temSessao => sessao;

  @override
  Future<FerramentasEstado> estado() async => _estado;

  @override
  Future<String?> criarBilhete(String tipo) async {
    bilhetes++;
    return tipo == 'codigo' ? '123456' : 'ab' * 16;
  }

  @override
  Future<bool> abrir(Ferramenta f) async {
    final uri = await enderecoDe(f);
    abertos.add(uri.toString());
    modos.add(FerramentasService.modoPara(f));
    return true;
  }
}

Future<void> _montar(WidgetTester t, FerramentasService s) async {
  t.view.physicalSize = const Size(1080, 2400);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(home: FerramentasScreen(key: UniqueKey(), servico: s)));
  await t.pumpAndSettle();
}

void main() {
  testWidgets('três cartões, minutos de hoje e abre a Professora com bilhete dentro da app', (t) async {
    final s = _Falso(const FerramentasEstado(
      professoraLigada: true, tradutorLigado: true, emDiaLigado: true, professoraRestanteMin: 7, tradutorRestanteMin: 0));
    await _montar(t, s);
    expect(find.byKey(const ValueKey('ferramenta-professora')), findsOneWidget);
    expect(find.byKey(const ValueKey('ferramenta-tradutor')), findsOneWidget);
    expect(find.byKey(const ValueKey('ferramenta-emdia')), findsOneWidget);
    expect(find.textContaining('7 min grátis hoje'), findsOneWidget);
    expect(find.textContaining('Minutos grátis de hoje acabaram'), findsOneWidget);
    expect(find.textContaining('Modo poupança sempre grátis'), findsOneWidget);

    await t.tap(find.byKey(const ValueKey('ferramenta-professora')));
    await t.pumpAndSettle();
    expect(s.abertos.single, 'https://bora-professor.pages.dev/?b=${'ab' * 16}');
    expect(s.modos.single, LaunchMode.inAppBrowserView);
  });

  testWidgets('Em Dia abre a página de descarregar fora da app', (t) async {
    final s = _Falso(FerramentasEstado.porOmissao);
    await _montar(t, s);
    await t.tap(find.byKey(const ValueKey('ferramenta-emdia')));
    await t.pumpAndSettle();
    expect(s.abertos.single, 'https://emdia.boraguarda.com/baixar');
    expect(s.modos.single, LaunchMode.externalApplication);
  });

  testWidgets('interruptor desligado esconde o cartão; tudo desligado mostra aviso', (t) async {
    await _montar(t, _Falso(const FerramentasEstado(professoraLigada: false, tradutorLigado: true, emDiaLigado: false)));
    expect(find.byKey(const ValueKey('ferramenta-professora')), findsNothing);
    expect(find.byKey(const ValueKey('ferramenta-tradutor')), findsOneWidget);
    expect(find.byKey(const ValueKey('ferramenta-emdia')), findsNothing);

    await _montar(t, _Falso(const FerramentasEstado(professoraLigada: false, tradutorLigado: false, emDiaLigado: false)));
    expect(find.textContaining('voltam em breve'), findsOneWidget);
  });

  testWidgets('código de 6 números para entrar noutro aparelho', (t) async {
    final s = _Falso(FerramentasEstado.porOmissao);
    await _montar(t, s);
    await t.tap(find.byKey(const ValueKey('ferramentas-outro-aparelho')));
    await t.pumpAndSettle();
    expect(find.text('123 456'), findsOneWidget);
    expect(find.textContaining('10 minutos'), findsOneWidget);
  });

  testWidgets('sem sessão: sem botão de outro aparelho e com aviso para entrar', (t) async {
    await _montar(t, _Falso(FerramentasEstado.porOmissao, sessao: false));
    expect(find.byKey(const ValueKey('ferramentas-outro-aparelho')), findsNothing);
    expect(find.textContaining('Entra na tua conta Bora'), findsOneWidget);
  });

  test('estado lido do servidor: restante em minutos arredondado para cima', () {
    final e = FerramentasEstado.deJson({
      'professora': {'ligada': true, 'segundos_hoje': 61, 'limite_segundos': 600},
      'tradutor_premium': {'ligado': false, 'segundos_hoje': 700, 'limite_segundos': 600},
      'emdia_ligado': true,
    });
    expect(e.professoraRestanteMin, 9);
    expect(e.tradutorLigado, isFalse);
    expect(e.tradutorRestanteMin, 0);
  });
}
