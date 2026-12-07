// nota-90 · B0.1 parte A (05/12/2026) — sistema visual v2 e modo escuro.
//
// O que isto prova:
//  1. CONTRASTE: percorre TODOS os pares texto/fundo do tema (v2 claro e v2
//     escuro) e falha se algum ficar abaixo do WCAG AA (4,5:1 texto normal;
//     3:1 texto grande e ícones).
//  2. v1 = HOJE: cada campo do conjunto v1 é a constante que os ecrãs já
//     usavam (é isto que garante que trocar `AppColors.x` por `context.tema.y`
//     não muda um píxel com os interruptores desligados).
//  3. QUEM ESCOLHE: os dois interruptores desligados = v1, sempre claro; só o
//     visual v2 = v2 claro sem escolha; os dois = Automático/Claro/Escuro,
//     guardado no aparelho.
//  4. INTERRUPTORES: nascem desligados na app, estão no painel admin com
//     explicação em PT-BR e na PROPOSTA de SQL (a nascer `false`).
//  5. COMPONENTES: montam nos três conjuntos; o esqueleto e o respirar das
//     categorias param com "reduzir movimento".
//  6. RESPIRAR DAS CATEGORIAS: escalonado, discreto, pára fora de vista, com
//     o interruptor desligado e com o dedo no ecrã; toque a 0,97 no v2.
//  7. LARANJA: no código dos 10 ecrãs, no máximo um elemento de destaque.
import 'dart:io';

import 'package:bora_app/config/app_colors.dart';
import 'package:bora_app/config/app_spacing.dart';
import 'package:bora_app/config/app_theme.dart';
import 'package:bora_app/config/bora_tema.dart';
import 'package:bora_app/screens/admin/admin_platform_settings_screen.dart';
import 'package:bora_app/services/aparencia.dart';
import 'package:bora_app/services/interruptores_app.dart';
import 'package:bora_app/widgets/bora/bora.dart';
import 'package:bora_app/widgets/home/respirar_categorias.dart';
import 'package:bora_app/widgets/perfil_aparencia.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

String _ler(String caminho) =>
    File(caminho).readAsStringSync().replaceAll(String.fromCharCode(13), '');

Widget _app(BoraTema tema, Widget filho, {bool semMovimento = false}) =>
    MaterialApp(
      theme: temaDados(tema),
      home: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: semMovimento),
          child: Scaffold(body: filho),
        ),
      ),
    );

const _dezEcras = [
  'client_home_screen',
  'restaurants_screen',
  'restaurant_menu_screen',
  'cart_screen',
  'payment_method_screen',
  'order_tracking_screen',
  'profile_screen',
  'wallet_history_screen',
  'driver_home_screen',
  'partner_dashboard_screen',
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // ── 1. Contraste ─────────────────────────────────────────────────────────
  group('contraste WCAG AA', () {
    test('a conta do contraste está certa (casos conhecidos)', () {
      expect(razaoDeContraste(Colors.black, Colors.white), closeTo(21, 0.01));
      expect(
          razaoDeContraste(const Color(0xFF767676), Colors.white),
          closeTo(4.54, 0.01));
      // texto meio transparente conta como fica DEPOIS de assente no fundo
      expect(
          razaoDeContraste(const Color(0x00000000), Colors.white),
          closeTo(1, 0.001));
    });

    for (final tema in [BoraTema.v2Claro, BoraTema.v2Escuro]) {
      test('${tema.nome}: todos os pares texto/fundo cumprem AA', () {
        final pares = tema.paresDeTexto;
        expect(pares.length, greaterThan(80),
            reason: 'o tema tem de declarar os pares que os ecrãs usam');
        final maus = [
          for (final p in pares)
            if (!p.cumpre)
              '${p.nomeTexto} sobre ${p.nomeFundo}: '
                  '${p.razao.toStringAsFixed(2)}:1 (mínimo ${p.minimo}:1)',
        ];
        expect(maus, isEmpty,
            reason: '${tema.nome} tem pares abaixo do AA:\n${maus.join('\n')}');
      });
    }

    test('o laranja de destaque leva texto escuro por cima (branco falhava)',
        () {
      for (final t in [BoraTema.v2Claro, BoraTema.v2Escuro]) {
        expect(razaoDeContraste(Colors.white, t.destaque), lessThan(4.5));
        expect(razaoDeContraste(t.sobreDestaque, t.destaque),
            greaterThanOrEqualTo(4.5));
      }
    });
  });

  // ── 2. v1 = hoje ─────────────────────────────────────────────────────────
  group('o conjunto v1 é a app de hoje, valor a valor', () {
    test('cores', () {
      final t = BoraTema.v1;
      final esperado = <String, (Color, Color)>{
        'fundo': (t.fundo, AppColors.background),
        'superficie': (t.superficie, AppColors.surface),
        'superficie = branco': (t.superficie, Colors.white),
        'superficie2': (t.superficie2, AppColors.surface2),
        'divisor': (t.divisor, AppColors.divider),
        'divisorForte': (t.divisorForte, AppColors.dividerStrong),
        'texto': (t.texto, AppColors.textPrimary),
        'textoSecundario': (t.textoSecundario, AppColors.textSecondary),
        'textoSuave': (t.textoSuave, AppColors.textSubtle),
        'marca': (t.marca, AppColors.primary),
        'marcaTexto': (t.marcaTexto, AppColors.primary),
        'acao': (t.acao, AppColors.primary),
        'barraTopo': (t.barraTopo, AppColors.primary),
        'sobreAcao': (t.sobreAcao, Colors.white),
        'sobreBarraTopo': (t.sobreBarraTopo, Colors.white),
        'marcaSuave': (t.marcaSuave, AppColors.primaryLight),
        'marcaLavada': (t.marcaLavada, AppColors.primaryWash),
        'destaque': (t.destaque, AppColors.accent),
        'destaqueForte': (t.destaqueForte, AppColors.accentDark),
        'sobreDestaque': (t.sobreDestaque, Colors.white),
        'destaque2': (t.destaque2, AppColors.accent),
        'sobreDestaque2': (t.sobreDestaque2, Colors.white),
        'nota': (t.nota, AppColors.accent),
        'notaForte': (t.notaForte, AppColors.accentDark),
        'notaSuave': (t.notaSuave, AppColors.accent.withValues(alpha: 0.10)),
        'seloNeutroFundo': (
          t.seloNeutroFundo,
          AppColors.accent.withValues(alpha: 0.10)
        ),
        'seloNeutroTexto': (t.seloNeutroTexto, AppColors.accent),
        'sucesso': (t.sucesso, AppColors.success),
        'sucessoVivo': (t.sucessoVivo, Colors.green),
        'sucessoTexto': (t.sucessoTexto, Colors.green.shade700),
        'sucessoFundo': (t.sucessoFundo, Colors.green.shade50),
        'sucessoTraco': (t.sucessoTraco, Colors.green.shade200),
        'erro': (t.erro, AppColors.error),
        'erroVivo': (t.erroVivo, Colors.red),
        'erroTexto': (t.erroTexto, Colors.red.shade700),
        'erroForte': (t.erroForte, Colors.red.shade900),
        'erroFundo': (t.erroFundo, Colors.red.shade50),
        'erroTraco': (t.erroTraco, Colors.red.shade300),
        'aviso': (t.aviso, AppColors.warning),
        'avisoVivo': (t.avisoVivo, Colors.orange.shade700),
        'avisoTexto': (t.avisoTexto, Colors.orange.shade800),
        'avisoTextoForte': (t.avisoTextoForte, Colors.orange.shade900),
        'avisoFundo': (t.avisoFundo, Colors.orange.shade50),
        'avisoTraco': (t.avisoTraco, Colors.orange.shade300),
        'info': (t.info, AppColors.info),
        'infoFundo': (t.infoFundo, Colors.blue.shade50),
        'ouro': (t.ouro, Colors.amber),
        'ouroTexto': (t.ouroTexto, Colors.amber.shade700),
        'ouroFundo': (t.ouroFundo, Colors.amber.shade50),
        'ouroTraco': (t.ouroTraco, Colors.amber.shade200),
        'tintaForte': (t.tintaForte, Colors.black87),
        'tintaMedia': (t.tintaMedia, Colors.black54),
        'tintaLeve': (t.tintaLeve, Colors.black45),
        'tintaApagada': (t.tintaApagada, Colors.black38),
        'pedra100': (t.pedra100, Colors.grey.shade100),
        'pedra200': (t.pedra200, Colors.grey.shade200),
        'pedra300': (t.pedra300, Colors.grey.shade300),
        'pedra400': (t.pedra400, Colors.grey.shade400),
        'pedra500': (t.pedra500, Colors.grey),
        'pedra600': (t.pedra600, Colors.grey.shade600),
        'pedra700': (t.pedra700, Colors.grey.shade700),
      };
      for (final e in esperado.entries) {
        // toARGB32: uma cor de paleta (MaterialColor) e a mesma cor "simples"
        // pintam igual, mas não são `==`.
        expect(e.value.$1.toARGB32(), e.value.$2.toARGB32(), reason: e.key);
      }
      expect(t.contornoCartao, isNull, reason: 'hoje os cartões não têm contorno');
      expect(t.ehV2, isFalse);
      expect(t.escuro, isFalse);
    });

    test('cantos, sombras, respiro e toque', () {
      final t = BoraTema.v1;
      expect([t.raioSm, t.raioMd, t.raioLg, t.raioXl, t.raioXxl],
          [Radii.sm, Radii.md, Radii.lg, Radii.xl, Radii.xxl]);
      expect([t.raioSm, t.raioMd, t.raioLg, t.raioXl, t.raioXxl],
          [8.0, 12.0, 16.0, 20.0, 24.0]);
      expect(t.raioBotao, 14);
      expect(t.raioCampo, 12);
      expect(t.sombraSm, AppColors.shadowSm);
      expect(t.sombraCartao, AppColors.shadowCard);
      expect(t.sombraLg, AppColors.shadowLg);
      expect(t.sombraNav, AppColors.shadowNav);
      expect(t.respiroCartao, Spacing.md);
      expect(t.entreCartoes, Spacing.sm);
      expect(t.escalaToque, 0.96);
    });

    test('o ThemeData do v1 é o AppTheme.lightTheme de sempre', () {
      final novo = temaDados(BoraTema.v1);
      final antigo = AppTheme.lightTheme;
      expect(novo.extension<BoraTema>(), same(BoraTema.v1));
      expect(novo.useMaterial3, antigo.useMaterial3);
      expect(novo.brightness, Brightness.light);
      expect(novo.scaffoldBackgroundColor, antigo.scaffoldBackgroundColor);
      expect(novo.primaryColor, antigo.primaryColor);
      expect(novo.colorScheme, antigo.colorScheme);
      expect(novo.textTheme, antigo.textTheme);
      expect(novo.appBarTheme.backgroundColor, antigo.appBarTheme.backgroundColor);
      expect(novo.appBarTheme.foregroundColor, antigo.appBarTheme.foregroundColor);
      expect(novo.appBarTheme.titleTextStyle, antigo.appBarTheme.titleTextStyle);
      expect(novo.dividerTheme, antigo.dividerTheme);
      expect(novo.cardTheme, antigo.cardTheme);
      // e é construído a partir dele, não reescrito
      expect(_ler('lib/config/bora_tema.dart'),
          contains('AppTheme.lightTheme.copyWith('));
    });

    testWidgets('um MaterialApp sem a extensão (testes antigos) lê o v1',
        (tester) async {
      late BoraTema lido;
      await tester.pumpWidget(MaterialApp(
        home: Builder(builder: (context) {
          lido = context.tema;
          return const SizedBox();
        }),
      ));
      expect(lido, same(BoraTema.v1));
    });

    test('os três conjuntos existem e o v2 tem UMA escala de cantos', () {
      expect(BoraTema.todos.map((t) => t.nome).toList(),
          ['v1', 'v2-claro', 'v2-escuro']);
      for (final t in [BoraTema.v2Claro, BoraTema.v2Escuro]) {
        expect(t.ehV2, isTrue);
        final escala = [t.raioSm, t.raioMd, t.raioLg, t.raioXl, t.raioXxl];
        expect(escala, [10.0, 14.0, 20.0, 24.0, 28.0]);
        expect(t.escalaToque, 0.97);
        expect(t.respiroCartao, greaterThan(BoraTema.v1.respiroCartao),
            reason: 'cartões com mais respiro');
      }
      expect(BoraTema.v2Escuro.escuro, isTrue);
      expect(BoraTema.v2Claro.escuro, isFalse);
      // o verde e o laranja da marca não mudam de valor
      expect(BoraTema.v2Claro.marca, const Color(0xFF16A34A));
      expect(BoraTema.v2Claro.destaque, const Color(0xFFF97316));
      expect(BoraTema.v2Escuro.marca, const Color(0xFF16A34A));
      expect(BoraTema.v2Escuro.destaque, const Color(0xFFF97316));
    });

    test('as constantes de sempre não mudaram (outros blocos usam-nas)', () {
      expect(AppColors.primary, const Color(0xFF16A34A));
      expect(AppColors.accent, const Color(0xFFF97316));
      expect(AppColors.background, const Color(0xFFF0F2EF));
      expect(AppColors.textPrimary, const Color(0xFF111111));
      expect([Spacing.xs, Spacing.sm, Spacing.md, Spacing.lg, Spacing.xl],
          [4.0, 8.0, 12.0, 16.0, 20.0]);
    });
  });

  // ── 3. Quem escolhe o conjunto ───────────────────────────────────────────
  group('Aparencia — interruptores e escolha da pessoa', () {
    final a = Aparencia.instance;
    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      a.definirParaTeste();
    });
    tearDown(a.definirParaTeste);

    test('os dois desligados: v1, sempre claro, sem escolha', () {
      expect(a.claro, same(BoraTema.v1));
      expect(a.escuro, isNull);
      expect(a.modo, ThemeMode.light);
      expect(a.podeEscolher, isFalse);
    });

    test('modo escuro ligado SEM o visual v2: continua v1, sempre claro', () {
      a.definirParaTeste(modoEscuro: true, escolha: EscolhaAparencia.escuro);
      expect(a.claro, same(BoraTema.v1));
      expect(a.escuro, isNull);
      expect(a.modo, ThemeMode.light);
      expect(a.podeEscolher, isFalse);
    });

    test('só o visual v2: v2 claro, sempre claro, sem escolha', () {
      a.definirParaTeste(visualV2: true, escolha: EscolhaAparencia.escuro);
      expect(a.claro, same(BoraTema.v2Claro));
      expect(a.escuro, isNull);
      expect(a.modo, ThemeMode.light);
      expect(a.podeEscolher, isFalse);
    });

    test('os dois ligados: Automático / Claro / Escuro', () {
      a.definirParaTeste(visualV2: true, modoEscuro: true);
      expect(a.podeEscolher, isTrue);
      expect(a.claro, same(BoraTema.v2Claro));
      expect(a.escuro, same(BoraTema.v2Escuro));
      expect(a.escolha, EscolhaAparencia.claro,
          reason: 'nasce em Claro enquanto os outros ecrãs não leem o tema');
      expect(a.modo, ThemeMode.light, reason: 'nasce em Claro');
      a.definirParaTeste(
          visualV2: true, modoEscuro: true, escolha: EscolhaAparencia.automatico);
      expect(a.modo, ThemeMode.system);
      a.definirParaTeste(
          visualV2: true, modoEscuro: true, escolha: EscolhaAparencia.claro);
      expect(a.modo, ThemeMode.light);
      a.definirParaTeste(
          visualV2: true, modoEscuro: true, escolha: EscolhaAparencia.escuro);
      expect(a.modo, ThemeMode.dark);
    });

    test('a escolha fica guardada no aparelho e volta ao abrir', () async {
      a.definirParaTeste(visualV2: true, modoEscuro: true);
      var avisos = 0;
      void ouvir() => avisos++;
      a.addListener(ouvir);
      await a.escolher(EscolhaAparencia.escuro);
      a.removeListener(ouvir);
      expect(avisos, 1, reason: 'o MaterialApp é avisado para trocar de tema');
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(Aparencia.chaveEscolha), 'escuro');

      // "fecha e abre a app": o estado em memória perde-se, o aparelho lembra
      await prefs.setBool(Aparencia.chaveV2, true);
      await prefs.setBool(Aparencia.chaveEscuro, true);
      a.definirParaTeste();
      await a.carregarDoAparelho();
      expect(a.escolha, EscolhaAparencia.escuro);
      expect(a.modo, ThemeMode.dark);
    });

    test('aparelho sem nada guardado: v1 claro (a app de sempre)', () async {
      await a.carregarDoAparelho();
      expect(a.claro, same(BoraTema.v1));
      expect(a.modo, ThemeMode.light);
    });

    test(
        'ligar o feature_modo_escuro não põe ninguém no escuro sem escolher '
        '(por omissão Claro, mesmo com o telemóvel em escuro)', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        Aparencia.chaveV2: true,
        Aparencia.chaveEscuro: true,
      });
      await a.carregarDoAparelho();
      expect(a.podeEscolher, isTrue);
      expect(Aparencia.escolhaPorOmissao, EscolhaAparencia.claro);
      expect(a.escolha, EscolhaAparencia.claro);
      expect(a.modo, ThemeMode.light,
          reason: 'Automático seguiria o telemóvel e pintava de escuro só os '
              '10 ecrãs que já leem o tema');
      // escolha guardada que não se percebe: também Claro
      SharedPreferences.setMockInitialValues(<String, Object>{
        Aparencia.chaveV2: true,
        Aparencia.chaveEscuro: true,
        Aparencia.chaveEscolha: 'coisa-estranha',
      });
      await a.carregarDoAparelho();
      expect(a.modo, ThemeMode.light);
    });

    test(
        'sem rede: NÃO apaga o que está guardado nem salta de visual '
        '(não deu para ler não é "desligado")', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        Aparencia.chaveV2: true,
        Aparencia.chaveEscuro: true,
        Aparencia.chaveLetraGrande: true,
        Aparencia.chaveEscolha: 'escuro',
      });
      await a.carregarDoAparelho();
      expect(a.modo, ThemeMode.dark);
      // Sem nada lido do servidor (sem rede): a leitura falha e cada chave
      // ficaria com o recurso `false`.
      InterruptoresApp.instance.esquecer();
      addTearDown(InterruptoresApp.instance.esquecer);
      expect(
          await InterruptoresApp.instance
              .lidoDoServidor(InterruptoresApp.visualV2),
          isNull);
      var avisos = 0;
      void ouvir() => avisos++;
      a.addListener(ouvir);
      await a.atualizarInterruptores();
      a.removeListener(ouvir);
      expect(avisos, 0, reason: 'a app não salta de visual a meio');
      expect(a.visualV2, isTrue);
      expect(a.podeEscolher, isTrue);
      expect(a.podeEscolherLetra, isTrue);
      expect(a.modo, ThemeMode.dark);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool(Aparencia.chaveV2), isTrue);
      expect(prefs.getBool(Aparencia.chaveEscuro), isTrue);
      expect(prefs.getBool(Aparencia.chaveLetraGrande), isTrue);
      expect(prefs.getString(Aparencia.chaveEscolha), 'escuro');
    });

    test(
        'resposta real "false" do servidor desliga e grava; chave que não veio '
        'fica como estava', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        Aparencia.chaveV2: true,
        Aparencia.chaveEscuro: true,
        Aparencia.chaveLetraGrande: true,
      });
      await a.carregarDoAparelho();
      // O servidor respondeu: visual v2 desligado ("false" em texto, como
      // vem do jsonb), modo escuro ligado; a letra grande não veio.
      InterruptoresApp.instance.definirParaTeste({
        InterruptoresApp.visualV2: '"false"',
        InterruptoresApp.modoEscuro: true,
      });
      addTearDown(InterruptoresApp.instance.esquecer);
      await a.atualizarInterruptores();
      expect(a.visualV2, isFalse);
      expect(a.podeEscolherLetra, isTrue, reason: 'não veio: fica');
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool(Aparencia.chaveV2), isFalse);
      expect(prefs.getBool(Aparencia.chaveEscuro), isTrue);
      expect(prefs.getBool(Aparencia.chaveLetraGrande), isTrue);
    });

    test('lê os interruptores do servidor e guarda-os para a abertura seguinte',
        () async {
      InterruptoresApp.instance.definirParaTeste({
        InterruptoresApp.visualV2: true,
        InterruptoresApp.modoEscuro: true,
      });
      addTearDown(InterruptoresApp.instance.esquecer);
      await a.atualizarInterruptores();
      expect(a.podeEscolher, isTrue);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool(Aparencia.chaveV2), isTrue);
      expect(prefs.getBool(Aparencia.chaveEscuro), isTrue);
    });

    testWidgets('Perfil > Aparência só existe com os dois interruptores',
        (tester) async {
      await tester.pumpWidget(
          _app(BoraTema.v1, const Column(children: [PerfilAparenciaLinha()])));
      expect(find.byKey(const Key('perfil_aparencia')), findsNothing);
      expect(tester.getSize(find.byType(PerfilAparenciaLinha)).height, 0,
          reason: 'desligado não ocupa espaço: o Perfil fica igual');

      a.definirParaTeste(visualV2: true);
      await tester.pump();
      expect(find.byKey(const Key('perfil_aparencia')), findsNothing);

      a.definirParaTeste(visualV2: true, modoEscuro: true);
      await tester.pump();
      expect(find.byKey(const Key('perfil_aparencia')), findsOneWidget);
      expect(find.text('Aparência'), findsOneWidget);
      expect(find.text('Claro'), findsOneWidget,
          reason: 'nasce em Claro (nota-90 B0.1, 06/12/2026)');

      await tester.tap(find.byKey(const Key('perfil_aparencia')));
      await tester.pumpAndSettle();
      for (final nome in ['Automático', 'Claro', 'Escuro']) {
        expect(find.text(nome), findsWidgets, reason: nome);
      }
      await tester.tap(find.byKey(const Key('aparencia_escuro')));
      await tester.pumpAndSettle();
      expect(a.escolha, EscolhaAparencia.escuro);
      expect(a.modo, ThemeMode.dark);
    });
  });

  // ── 3b. Letra grande ─────────────────────────────────────────────────────
  group('Perfil > Tamanho da letra (feature_letra_grande)', () {
    final a = Aparencia.instance;
    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      a.definirParaTeste();
    });
    tearDown(a.definirParaTeste);

    test('desligado: fator 1 mesmo com "muito grande" escolhido antes', () {
      a.definirParaTeste(tamanhoLetra: TamanhoLetra.muitoGrande);
      expect(a.podeEscolherLetra, isFalse);
      expect(a.fatorLetra, 1.0);
    });

    test('ligado: normal 1,0 · grande 1,15 · muito grande 1,3', () {
      for (final (t, f) in [
        (TamanhoLetra.normal, 1.0),
        (TamanhoLetra.grande, 1.15),
        (TamanhoLetra.muitoGrande, 1.3),
      ]) {
        a.definirParaTeste(letraGrande: true, tamanhoLetra: t);
        expect(a.fatorLetra, f, reason: t.name);
      }
    });

    test('independente do visual v2 e do modo escuro', () {
      a.definirParaTeste(letraGrande: true, tamanhoLetra: TamanhoLetra.grande);
      expect(a.claro, same(BoraTema.v1));
      expect(a.modo, ThemeMode.light);
      expect(a.fatorLetra, 1.15);
    });

    test('a escolha fica guardada no aparelho e volta ao abrir', () async {
      a.definirParaTeste(letraGrande: true);
      await a.escolherLetra(TamanhoLetra.muitoGrande);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(Aparencia.chaveTamanhoLetra), 'muitoGrande');
      await prefs.setBool(Aparencia.chaveLetraGrande, true);
      a.definirParaTeste();
      await a.carregarDoAparelho();
      expect(a.tamanhoLetra, TamanhoLetra.muitoGrande);
      expect(a.fatorLetra, 1.3);
    });

    test('lê o interruptor do servidor e guarda-o para a abertura seguinte',
        () async {
      InterruptoresApp.instance.definirParaTeste({
        InterruptoresApp.letraGrande: true,
      });
      addTearDown(InterruptoresApp.instance.esquecer);
      await a.atualizarInterruptores();
      expect(a.podeEscolherLetra, isTrue);
      expect(a.visualV2, isFalse);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool(Aparencia.chaveLetraGrande), isTrue);
    });

    testWidgets('desligado: a árvore passa tal e qual (a app de sempre)',
        (tester) async {
      late Widget devolvido;
      const filho = Text('olá');
      await tester.pumpWidget(MaterialApp(
        home: Builder(builder: (context) {
          devolvido = a.aplicarLetra(context, filho);
          return devolvido;
        }),
      ));
      expect(identical(devolvido, filho), isTrue);
    });

    testWidgets('ligado: multiplica a letra que o telemóvel já pede',
        (tester) async {
      a.definirParaTeste(letraGrande: true, tamanhoLetra: TamanhoLetra.grande);
      late double escala;
      await tester.pumpWidget(MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(1.2)),
          child: Builder(
            builder: (context) => a.aplicarLetra(
              context,
              Builder(builder: (context) {
                escala = MediaQuery.textScalerOf(context).scale(10) / 10;
                return const SizedBox();
              }),
            ),
          ),
        ),
      ));
      expect(escala, closeTo(1.2 * 1.15, 1e-9));
    });

    testWidgets('a linha do Perfil só existe com o interruptor e muda a letra',
        (tester) async {
      await tester.pumpWidget(
          _app(BoraTema.v1, const Column(children: [PerfilLetraLinha()])));
      expect(find.byKey(const Key('perfil_letra')), findsNothing);
      expect(tester.getSize(find.byType(PerfilLetraLinha)).height, 0,
          reason: 'desligado não ocupa espaço: o Perfil fica igual');

      a.definirParaTeste(letraGrande: true);
      await tester.pump();
      expect(find.byKey(const Key('perfil_letra')), findsOneWidget);
      expect(find.text('Tamanho da letra'), findsOneWidget);
      expect(find.text('Normal'), findsOneWidget);

      await tester.tap(find.byKey(const Key('perfil_letra')));
      await tester.pumpAndSettle();
      for (final nome in ['Normal', 'Grande', 'Muito grande']) {
        expect(find.text(nome), findsWidgets, reason: nome);
      }
      await tester.tap(find.byKey(const Key('letra_grande')));
      await tester.pumpAndSettle();
      expect(a.tamanhoLetra, TamanhoLetra.grande);
      expect(a.fatorLetra, 1.15);
    });

    test('o MaterialApp passa pelo aplicarLetra e o Perfil mostra a linha', () {
      expect(_ler('lib/main.dart'),
          contains('Aparencia.instance.aplicarLetra('));
      expect(_ler('lib/screens/profile_screen.dart'),
          contains('const PerfilLetraLinha()'));
    });
  });

  // ── 3c. Acessibilidade ───────────────────────────────────────────────────
  group('rótulos para o leitor de ecrã', () {
    test('nos 10 ecrãs, todo o botão só de ícone tem rótulo (tooltip)', () {
      final semRotulo = <String>[];
      for (final ecra in _dezEcras) {
        final fonte = _ler('lib/screens/$ecra.dart');
        for (final m in RegExp(r'IconButton(\.\w+)?\(').allMatches(fonte)) {
          var nivel = 1;
          var j = m.end;
          while (nivel > 0 && j < fonte.length) {
            final c = fonte[j];
            if (c == '(') nivel++;
            if (c == ')') nivel--;
            j++;
          }
          if (!fonte.substring(m.end, j).contains('tooltip:')) {
            final linha = '\n'.allMatches(fonte.substring(0, m.start)).length + 1;
            semRotulo.add('$ecra:$linha');
          }
        }
      }
      expect(semRotulo, isEmpty);
    });

    testWidgets('o leitor de ecrã lê o rótulo do botão de ícone',
        (tester) async {
      final semantica = tester.ensureSemantics();
      await tester.pumpWidget(_app(
        BoraTema.v1,
        IconButton(
          tooltip: 'Ver carrinho',
          icon: const Icon(Icons.shopping_cart_outlined),
          onPressed: () {},
        ),
      ));
      // O Flutter entrega o tooltip ao TalkBack/VoiceOver no campo próprio
      // (lido a seguir ao rótulo).
      final dados =
          tester.getSemantics(find.byType(IconButton)).getSemanticsData();
      expect('${dados.label} ${dados.tooltip}', contains('Ver carrinho'));
      expect(dados.hasAction(SemanticsAction.tap), isTrue);
      semantica.dispose();
    });
  });

  // ── 4. Interruptores ─────────────────────────────────────────────────────
  group('interruptores', () {
    test('nascem DESLIGADOS na app (sem servidor = visual de sempre)', () {
      InterruptoresApp.instance.esquecer();
      expect(InterruptoresApp.visualV2, 'feature_visual_v2');
      expect(InterruptoresApp.modoEscuro, 'feature_modo_escuro');
      expect(InterruptoresApp.instance.ligadoAgora(InterruptoresApp.visualV2),
          isFalse);
      expect(InterruptoresApp.instance.ligadoAgora(InterruptoresApp.modoEscuro),
          isFalse);
      expect(InterruptoresApp.letraGrande, 'feature_letra_grande');
      expect(
          InterruptoresApp.instance.ligadoAgora(InterruptoresApp.letraGrande),
          isFalse);
    });

    test('estão no painel admin, com explicação em PT-BR', () {
      for (final chave in [
        'feature_visual_v2',
        'feature_modo_escuro',
        'feature_letra_grande',
      ]) {
        expect(kInterruptoresApp, contains(chave));
        final rotulo = kRotulosVisualV2[chave];
        expect(rotulo, isNotNull, reason: chave);
        expect(rotulo!.length, greaterThan(60), reason: 'explicação simples');
        expect(rotulo.toLowerCase(), contains('desligado'),
            reason: 'diz o que acontece desligado');
      }
      // PT-BR no painel: "tela", "celular", "app" — nunca "ecrã"/"telemóvel".
      final tudo = kRotulosVisualV2.values.join(' ');
      expect(tudo, isNot(contains('ecrã')));
      expect(tudo, isNot(contains('telemóvel')));
      expect(tudo, contains('celular'));
    });

    test('a busca do painel encontra-os por "tema", "escuro" e "aparencia"', () {
      final fonte = _ler('lib/screens/admin/admin_menu_registry.dart');
      final linha = fonte
          .split('\n')
          .firstWhere((l) => l.contains("'aparencia'") && l.contains('keywords'));
      for (final palavra in ['aparencia', 'escuro', 'tema', 'visual']) {
        expect(linha, contains("'$palavra'"), reason: palavra);
      }
      // e essa entrada é mesmo a das Configurações da plataforma
      final entrada = fonte.substring(
          fonte.indexOf("id: 'sistema_configuracoes'"), fonte.indexOf(linha));
      expect('id: '.allMatches(entrada).length, 1);
    });

    test('a PROPOSTA de SQL cria os dois a nascer false e é idempotente', () {
      final sql = _ler(
          'supabase/migrations/PROPOSTA_20261205_nota90_b01_visual_v2.sql');
      final corpo = sql
          .split('\n')
          .where((l) => !l.trimLeft().startsWith('--'))
          .join('\n');
      expect(corpo, contains("('feature_visual_v2',\n   'false'::jsonb,"));
      expect(corpo, contains("('feature_modo_escuro',\n   'false'::jsonb,"));
      expect(corpo, contains("('feature_letra_grande',\n   'false'::jsonb,"));
      expect(corpo, contains('on conflict (key) do nothing'));
      expect(corpo.toLowerCase(), isNot(contains('true')));
      expect(sql, contains('COMO SE REVERTE'));
      expect(sql, contains('NÃO MEXE EM DINHEIRO'));
    });
  });

  // ── 5. Componentes partilhados ───────────────────────────────────────────
  group('componentes de lib/widgets/bora', () {
    for (final tema in BoraTema.todos) {
      testWidgets('montam todos no conjunto ${tema.nome}', (tester) async {
        final campo = TextEditingController();
        addTearDown(campo.dispose);
        await tester.pumpWidget(_app(
          tema,
          SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                BoraCartao(onTap: () {}, child: const Text('cartão')),
                BoraPrimaryButton(label: 'Continuar', onPressed: () {}),
                BoraBotaoSecundario(label: 'Voltar', onPressed: () {}),
                BoraAccentButton(label: 'Finalizar', onPressed: () {}),
                BoraCampo(rotulo: 'Nome', controller: campo),
                Row(children: [
                  BoraChip(label: 'Aberto agora', selecionado: true, onTap: () {}),
                  BoraChip(
                      label: 'Ir buscar', selecionado: false, onTap: () {}),
                ]),
                const Row(children: [
                  BoraEtiqueta(texto: 'Novo'),
                  BoraEtiqueta(texto: 'Aberto', tom: TomEtiqueta.sucesso),
                  BoraEtiqueta(texto: 'Esgotado', tom: TomEtiqueta.erro),
                ]),
                BoraLinhaLista(
                    titulo: 'Histórico', subtitulo: 'Os teus pedidos', onTap: () {}),
                const SizedBox(height: 120, child: BoraEsqueletoLista(linhas: 1)),
              ],
            ),
          ),
          semMovimento: true,
        ));
        expect(tester.takeException(), isNull);
        for (final texto in [
          'cartão',
          'Continuar',
          'Voltar',
          'Finalizar',
          'Aberto agora',
          'Novo',
          'Histórico',
        ]) {
          expect(find.text(texto), findsOneWidget, reason: texto);
        }
      });
    }

    testWidgets('botão principal: verde de ação com letra que se lê (v2)',
        (tester) async {
      await tester.pumpWidget(_app(BoraTema.v2Claro,
          BoraPrimaryButton(label: 'Continuar', onPressed: () {})));
      final botao = tester.widget<ElevatedButton>(find.byType(ElevatedButton));
      final fundo = botao.style!.backgroundColor!.resolve(<WidgetState>{});
      final letra = botao.style!.foregroundColor!.resolve(<WidgetState>{});
      expect(fundo, BoraTema.v2Claro.acao);
      expect(razaoDeContraste(letra!, fundo!), greaterThanOrEqualTo(4.5));
    });

    testWidgets('estado vazio: desenho, o que se passa, o que fazer e o botão',
        (tester) async {
      var toques = 0;
      await tester.pumpWidget(_app(
        BoraTema.v2Claro,
        BoraEstadoVazio(
          icon: Icons.receipt_long_outlined,
          titulo: 'Ainda não tens pedidos',
          frase: 'Quando pedires, aparecem aqui.',
          acao: 'Ver restaurantes',
          aoTocarAcao: () => toques++,
        ),
      ));
      expect(find.byKey(const Key('bora_estado_vazio_ilustracao')),
          findsOneWidget);
      expect(find.text('Ainda não tens pedidos'), findsOneWidget);
      expect(find.text('Quando pedires, aparecem aqui.'), findsOneWidget);
      // parado: paisagem, não enfeite animado
      await tester.pump(const Duration(seconds: 1));
      expect(tester.binding.hasScheduledFrame, isFalse);
      await tester.tap(find.text('Ver restaurantes'));
      expect(toques, 1);
    });

    testWidgets('esqueleto: brilha, e pára com "reduzir movimento"',
        (tester) async {
      await tester.pumpWidget(_app(BoraTema.v2Claro,
          const BoraEsqueleto(child: BoraOsso(largura: 120, altura: 16))));
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.binding.hasScheduledFrame, isTrue,
          reason: 'o brilho anda');
      expect(find.bySemanticsLabel('A carregar'), findsOneWidget);

      await tester.pumpWidget(_app(
          BoraTema.v2Claro,
          const BoraEsqueleto(child: BoraOsso(largura: 120, altura: 16)),
          semMovimento: true));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.binding.hasScheduledFrame, isFalse,
          reason: 'com reduzir movimento não há relógio a correr');
    });

    testWidgets('folha de baixo: abre com título e pega, fecha ao tocar fora',
        (tester) async {
      await tester.pumpWidget(_app(
        BoraTema.v2Escuro,
        Builder(
          builder: (context) => TextButton(
            onPressed: () => mostrarBoraFolha<void>(
              context: context,
              titulo: 'Ordenar por',
              builder: (_) => const Text('conteúdo da folha'),
            ),
            child: const Text('abrir'),
          ),
        ),
      ));
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
      expect(find.text('Ordenar por'), findsOneWidget);
      expect(find.text('conteúdo da folha'), findsOneWidget);
      expect(find.byKey(const Key('bora_folha_pega')), findsOneWidget);
      await tester.tapAt(const Offset(20, 20));
      await tester.pumpAndSettle();
      expect(find.text('conteúdo da folha'), findsNothing);
    });
  });

  // ── 6. As categorias a respirar ──────────────────────────────────────────
  group('categorias a respirar (só no visual v2)', () {
    Widget grelha({
      required ValueNotifier<bool> ligado,
      bool semMovimento = false,
      double espacoAntes = 0,
    }) =>
        _app(
          BoraTema.v2Claro,
          SingleChildScrollView(
            child: Column(
              children: [
                SizedBox(height: espacoAntes),
                RespirarCategorias(
                  colunas: 4,
                  total: 8,
                  ligado: ligado,
                  child: Wrap(
                    children: [
                      for (var i = 0; i < 8; i++)
                        RespirarMosaico(
                          indice: i,
                          child: SizedBox(
                              width: 90, height: 100, child: Text('m$i')),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          semMovimento: semMovimento,
        );

    // Mexe = o Transform do mosaico tem uma matriz que NÃO é a identidade
    // (o Transform existe sempre, para o mosaico não remontar a meio do toque).
    bool mexe(WidgetTester tester, int i) {
      final achados = find.descendant(
        of: find.byKey(ValueKey('respirar-mosaico-$i')),
        matching: find.byType(Transform),
      );
      if (achados.evaluate().isEmpty) return false;
      return !tester.widget<Transform>(achados.first).transform.isIdentity();
    }

    Future<void> arruma(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 30));
    }

    testWidgets('escalonado: o primeiro mosaico respira antes do último',
        (tester) async {
      final ligado = ValueNotifier<bool>(true);
      await tester.pumpWidget(grelha(ligado: ligado));
      expect(mexe(tester, 0), isFalse, reason: 'antes da espera inicial, parado');

      await tester.pump(RespirarCategorias.esperaInicial);
      await tester.pump(const Duration(milliseconds: 250));
      expect(mexe(tester, 0), isTrue);
      expect(mexe(tester, 7), isFalse,
          reason: 'o da última coluna da 2.ª linha só começa aos 410 ms');

      await tester.pump(const Duration(milliseconds: 600));
      expect(mexe(tester, 7), isTrue);

      // muito discreto: nunca passa de 1,025 nem de 0,54 graus
      final t = tester.widget<Transform>(find.descendant(
          of: find.byKey(const ValueKey('respirar-mosaico-7')),
          matching: find.byType(Transform)));
      expect(t.transform.getMaxScaleOnAxis(),
          lessThanOrEqualTo(RespirarCategorias.escalaMaxima + 0.0001));
      expect(RespirarCategorias.escalaMaxima, lessThanOrEqualTo(1.03));
      expect(RespirarCategorias.inclinacaoMaxima * 360, lessThan(1.0));

      // acaba, e no descanso NÃO se desenha nada (bateria)
      await tester.pump(const Duration(seconds: 3));
      await tester.pump();
      for (var i = 0; i < 8; i++) {
        expect(mexe(tester, i), isFalse, reason: 'mosaico $i em descanso');
      }
      expect(tester.binding.hasScheduledFrame, isFalse,
          reason: 'entre duas aragens o relógio está parado');
      await arruma(tester);
    });

    testWidgets('com "reduzir movimento" nunca mexe', (tester) async {
      final ligado = ValueNotifier<bool>(true);
      await tester.pumpWidget(grelha(ligado: ligado, semMovimento: true));
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 500));
        expect(mexe(tester, 0), isFalse);
      }
      expect(tester.binding.hasScheduledFrame, isFalse);
      await arruma(tester);
    });

    testWidgets('com o interruptor das categorias desligado nunca mexe',
        (tester) async {
      final ligado = ValueNotifier<bool>(false);
      await tester.pumpWidget(grelha(ligado: ligado));
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 500));
        expect(mexe(tester, 0), isFalse);
      }
      await arruma(tester);
    });

    testWidgets('fora de vista (a pessoa desceu a página) salta a aragem',
        (tester) async {
      final ligado = ValueNotifier<bool>(true);
      await tester.pumpWidget(grelha(ligado: ligado, espacoAntes: 3000));
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 500));
        expect(mexe(tester, 0), isFalse);
        expect(tester.binding.hasScheduledFrame, isFalse,
            reason: 'fora de vista não gasta um único fotograma');
      }
      await arruma(tester);
    });

    testWidgets('o dedo no ecrã recolhe a aragem', (tester) async {
      final ligado = ValueNotifier<bool>(true);
      await tester.pumpWidget(grelha(ligado: ligado));
      await tester.pump(RespirarCategorias.esperaInicial);
      await tester.pump(const Duration(milliseconds: 300));
      expect(mexe(tester, 0), isTrue);
      final gesto = await tester.startGesture(const Offset(200, 500));
      await tester.pump();
      expect(mexe(tester, 0), isFalse);
      await gesto.up();
      await arruma(tester);
    });

    testWidgets(
        'tocar num mosaico a meio da aragem abre-o (o mosaico não remonta)',
        (tester) async {
      final ligado = ValueNotifier<bool>(true);
      var toques = 0;
      await tester.pumpWidget(_app(
        BoraTema.v2Claro,
        RespirarCategorias(
          colunas: 4,
          total: 4,
          ligado: ligado,
          child: Row(
            children: [
              for (var i = 0; i < 4; i++)
                RespirarMosaico(
                  indice: i,
                  child: GestureDetector(
                    onTap: () => toques++,
                    child: SizedBox(width: 90, height: 100, child: Text('t$i')),
                  ),
                ),
            ],
          ),
        ),
      ));
      // Parado também tem o Transform (identidade): a árvore nunca muda.
      expect(
          find.descendant(
              of: find.byKey(const ValueKey('respirar-mosaico-0')),
              matching: find.byType(Transform)),
          findsOneWidget);
      final antes = tester.element(find.byType(GestureDetector).first);

      await tester.pump(RespirarCategorias.esperaInicial);
      await tester.pump(const Duration(milliseconds: 300));
      expect(mexe(tester, 0), isTrue, reason: 'a meio da aragem');

      // Um toque de dedo a sério: carrega, passam fotogramas, levanta.
      final gesto =
          await tester.startGesture(tester.getCenter(find.text('t0')));
      await tester.pump(const Duration(milliseconds: 16));
      expect(mexe(tester, 0), isFalse, reason: 'a aragem recolheu');
      await tester.pump(const Duration(milliseconds: 60));
      await gesto.up();
      await tester.pump();
      expect(toques, 1, reason: 'o toque que recolhe a aragem não se perde');
      expect(identical(tester.element(find.byType(GestureDetector).first), antes),
          isTrue,
          reason: 'o mesmo mosaico, sem remontar');
      await arruma(tester);
    });

    testWidgets('no máximo ${RespirarCategorias.maximoDeAragens} aragens por visita',
        (tester) async {
      final ligado = ValueNotifier<bool>(true);
      await tester.pumpWidget(grelha(ligado: ligado));
      var aragens = 0;
      var aMexer = false;
      // 3 minutos, de 100 em 100 ms
      for (var i = 0; i < 1800; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        final agora = mexe(tester, 0);
        if (agora && !aMexer) aragens++;
        aMexer = agora;
      }
      expect(aragens, RespirarCategorias.maximoDeAragens);
      expect(tester.binding.hasScheduledFrame, isFalse);
      await arruma(tester);
    });

    testWidgets('toque nos mosaicos: 0,97 no v2 (0,96 no visual de sempre)',
        (tester) async {
      Widget mosaico(BoraTema tema) => _app(
            tema,
            Center(
              child: SizedBox(
                width: 90,
                height: 102,
                child: BoraTileCard.image(
                  label: 'Restaurantes',
                  gradient: AppColors.tileRestaurants,
                  imageAsset: 'assets/categories/cat_restaurantes.png',
                  onTap: () {},
                  compacto: true,
                ),
              ),
            ),
          );
      double escala() => tester
          .widget<AnimatedScale>(find.byKey(const Key('bora_tile_toque')))
          .scale;

      await tester.pumpWidget(mosaico(BoraTema.v2Claro));
      var gesto = await tester.press(find.text('Restaurantes'));
      await tester.pump(const Duration(milliseconds: 150));
      expect(escala(), 0.97);
      await gesto.up();
      await tester.pumpAndSettle();

      await tester.pumpWidget(mosaico(BoraTema.v1));
      gesto = await tester.press(find.text('Restaurantes'));
      await tester.pump(const Duration(milliseconds: 150));
      expect(escala(), 0.96);
      await gesto.up();
      await tester.pumpAndSettle();
    });

    test('a página inicial só usa o respirar no v2; fora dele fica a onda', () {
      final fonte = _ler('lib/screens/client_home_screen.dart');
      expect(fonte, contains('final respira = context.tema.ehV2;'));
      expect(fonte, contains('? RespirarMosaico(indice: inicio + i, child: card)'));
      expect(fonte, contains(': ConviteMosaico(indice: inicio + i, child: card)'));
      expect(fonte, contains('return ConviteCategorias('));
    });
  });

  // ── 7. Os 10 ecrãs ───────────────────────────────────────────────────────
  group('os 10 ecrãs principais leem do tema', () {
    test('todos leem o tema', () {
      for (final ecra in _dezEcras) {
        final fonte = _ler('lib/screens/$ecra.dart');
        expect(fonte, contains("config/bora_tema.dart'"), reason: ecra);
        expect('context.tema.'.allMatches(fonte).length, greaterThan(3),
            reason: '$ecra devia ler cor/raio/sombra do tema');
      }
    });

    test('regra do laranja: no máximo UM elemento de destaque por ecrã', () {
      // O laranja que conta é o de destaque: o botão `BoraAccentButton`, a
      // constante de sempre e o campo `destaque`/`destaqueForte` do tema. Os
      // laranjas secundários de hoje passaram a `nota`/`destaque2`/`seloNeutro`
      // (laranja no visual de sempre, NÃO laranja no v2).
      final laranja = RegExp(r'BoraAccentButton\(|AppColors\.accent(Dark|Light)?\b|'
          r'AppColors\.secondary\w*|context\.tema\.destaque(Forte)?\b|'
          r'0xFFF97316|0xFFFB923C|0xFFEA580C');
      final contagem = <String, int>{};
      for (final ecra in _dezEcras) {
        final linhas = _ler('lib/screens/$ecra.dart')
            .split('\n')
            .where((l) => !l.trimLeft().startsWith('//'));
        contagem[ecra] =
            linhas.where((l) => laranja.hasMatch(l)).length;
      }
      // O carrinho tem o MESMO botão em dois ramos de um if/else (loja "em
      // breve" = desligado; senão = ligado): no ecrã só aparece um.
      final carrinho = _ler('lib/screens/cart_screen.dart');
      expect(contagem['cart_screen'], 2);
      expect(
          RegExp(r'if \(cartStore\.vendorBlocksAddToCart\) \.\.\.\[[\s\S]*?'
                  r'BoraAccentButton\([\s\S]*?\] else\s+BoraAccentButton\(')
              .hasMatch(carrinho),
          isTrue,
          reason: 'os dois botões de destaque do carrinho são if/else');
      contagem.remove('cart_screen');
      // A loja (07/12/2026, cara nova do cliente): na cara nova o "Ver
      // carrinho" é o botão laranja; no v2 o laranja é o número do carrinho.
      // São os dois ramos de um mesmo if (`caraNova`/`ehCaraNova`): no ecrã
      // só aparece um. A foto da cara nova confere o único laranja no ecrã.
      final loja = _ler('lib/screens/restaurant_menu_screen.dart');
      expect(contagem['restaurant_menu_screen'], 2);
      expect(
          RegExp(r'caraNova\s*\?\s*BoraAccentButton\([\s\S]*?:\s*BoraPrimaryButton\(')
              .hasMatch(loja),
          isTrue,
          reason: 'o botão laranja da loja só existe na cara nova');
      expect(
          RegExp(r'ehCaraNova\s*\?\s*context\.tema\.sobreBarraTopo\s*:\s*'
                  r'context\.tema\.destaque\b')
              .hasMatch(loja),
          isTrue,
          reason: 'o número laranja do carrinho só existe fora da cara nova');
      contagem.remove('restaurant_menu_screen');
      for (final e in contagem.entries) {
        expect(e.value, lessThanOrEqualTo(1),
            reason: '${e.key} tem ${e.value} elementos de destaque laranja');
      }
    });

    test('no v2 os laranjas secundários deixam de ser laranja', () {
      const laranjas = {0xFFF97316, 0xFFEA580C, 0xFFFB923C};
      for (final t in [BoraTema.v2Claro, BoraTema.v2Escuro]) {
        for (final c in [
          t.nota,
          t.notaForte,
          t.destaque2,
          t.seloNeutroTexto,
        ]) {
          expect(laranjas, isNot(contains(c.toARGB32())), reason: t.nome);
        }
      }
    });
  });
}
