// Painel admin — "Sons do app" (missão sons-bora-2026-12-05, B8) e o
// interruptor do alerta crítico do iPhone (B7).
//
// Paridade admin: os sons novos têm de ter tela no painel para ver a tabela,
// ouvir, testar no celular de alguém e ver/mudar o alerta crítico.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bora_app/screens/admin/admin_menu_registry.dart';
import 'package:bora_app/screens/admin/admin_sons_app_screen.dart';
import 'package:bora_app/services/incoming_job_alert.dart';
import 'package:bora_app/services/push_token_service.dart';

class _FonteDeTeste extends FonteDosSonsDoApp {
  _FonteDeTeste({this.critico = false});

  bool? critico;
  final buscas = <String>[];
  final testes = <(String, SomBora)>[];
  final gravados = <bool>[];

  @override
  Future<List<PessoaComAparelhos>> pessoas(String busca) async {
    buscas.add(busca);
    return const [
      PessoaComAparelhos(
          userId: 'u-1',
          nome: 'Valdemir',
          papel: 'estafeta',
          aparelhos: 2,
          android: 1,
          ios: 1,
          web: 0,
          comSonsNovos: 1),
      PessoaComAparelhos(
          userId: 'u-2',
          nome: 'Goola Açaí',
          papel: 'parceiro',
          aparelhos: 1,
          android: 1,
          ios: 0,
          web: 0,
          comSonsNovos: 0),
    ];
  }

  @override
  Future<ResultadoDoTesteDeSom> testar(String userId, SomBora som) async {
    testes.add((userId, som));
    return ResultadoDoTesteDeSom.fromResposta(<String, dynamic>{
      'ok': true,
      'aparelhos': 2,
      'enviados': 2,
      'plataformas': {'android': 1, 'ios': 1},
      'detalhe': const [],
    });
  }

  @override
  Future<bool?> alertaCritico() async => critico;

  @override
  Future<void> gravarAlertaCritico(bool ligado) async {
    gravados.add(ligado);
    critico = ligado;
  }
}

Future<void> _abrir(WidgetTester t, _FonteDeTeste fonte,
    {List<SomBora>? tocados, List<int>? paragens}) async {
  t.view.physicalSize = const Size(1200, 5200);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(
    home: AdminSonsAppScreen(
      fonte: fonte,
      tocar: (s) async => tocados?.add(s),
      parar: () async => paragens?.add(1),
    ),
  ));
  await t.pumpAndSettle();
}

void main() {
  group('a tabela do painel', () {
    test('tem os 8 sons, cada um com nome e os avisos que o tocam', () {
      expect(kSonsDoApp.keys.toSet(), SomBora.values.toSet());
      for (final s in SomBora.values) {
        final info = kSonsDoApp[s]!;
        expect(info.nome.trim(), isNotEmpty, reason: s.chave);
        expect(info.resumo.trim(), isNotEmpty, reason: s.chave);
        expect(info.quando, isNotEmpty, reason: s.chave);
      }
      // As linhas do pedido do Danilo estão lá, em português do painel.
      String linhas(SomBora s) => kSonsDoApp[s]!.quando.join(' | ');
      expect(linhas(SomBora.chamada), contains('Pedido novo para o entregador'));
      expect(linhas(SomBora.chamada), contains('limpeza'));
      expect(linhas(SomBora.chamadaParceiro), contains('Reserva de mesa'));
      expect(linhas(SomBora.chamadaParceiro), contains('Receita nova na farmácia'));
      expect(linhas(SomBora.cancelado), contains('retirado'));
      expect(linhas(SomBora.mensagem), contains('chat'));
      expect(linhas(SomBora.pronto), contains('pronto na loja'));
      expect(linhas(SomBora.gorjeta), contains('Gorjeta recebida'));
      expect(linhas(SomBora.jaEsta), contains('entregue'));
    });

    test('o painel fala PT-BR (entregador, celular, registrado)', () {
      final tela =
          File('lib/screens/admin/admin_sons_app_screen.dart').readAsStringSync();
      expect(tela, contains('Testar no celular de…'));
      expect(tela, contains('registrado'));
      expect(tela.contains('telemóvel'), isFalse);
      expect(tela.contains('estafeta\''), isTrue,
          reason: 'só como chave do servidor, nunca como texto do painel');
      expect(RegExp(r"Text\([^)]*[Ee]stafeta").hasMatch(tela), isFalse);
    });

    test('a tela está no menu do painel, em Sistema e Configurações', () {
      final item =
          adminMenuAllItems().where((i) => i.id == 'sistema_sons_do_app').toList();
      expect(item, hasLength(1));
      expect(item.single.title, 'Sons do app');
      expect(item.single.builder(), isA<AdminSonsAppScreen>());
      expect(item.single.keywords, containsAll(<String>['som', 'toque', 'testar']));
    });
  });

  group('a tela', () {
    testWidgets('mostra os 8 sons e o botão ▶ toca o som certo', (t) async {
      final tocados = <SomBora>[];
      final paragens = <int>[];
      await _abrir(t, _FonteDeTeste(), tocados: tocados, paragens: paragens);

      for (final s in SomBora.values) {
        expect(find.byKey(ValueKey('som-${s.chave}')), findsOneWidget);
        expect(find.text(kSonsDoApp[s]!.nome), findsWidgets);
      }
      await t.tap(find.byKey(const ValueKey('ouvir-gorjeta')));
      await t.pump();
      expect(tocados, <SomBora>[SomBora.gorjeta]);
      // Segundo toque no mesmo botão: para.
      await t.tap(find.byKey(const ValueKey('ouvir-gorjeta')));
      await t.pump();
      expect(paragens, hasLength(1));
      expect(tocados, hasLength(1));
    });

    testWidgets('"Testar no celular de…": escolhe a pessoa e o som e mostra o resultado',
        (t) async {
      final fonte = _FonteDeTeste();
      await _abrir(t, fonte);

      expect(find.text('Valdemir · Entregador'), findsOneWidget);
      expect(find.text('Goola Açaí · Parceiro'), findsOneWidget);
      expect(
          find.text('2 aparelhos · Android 1 · iPhone 1 · 1 com os sons novos'),
          findsOneWidget);
      expect(
          find.text('1 aparelho · Android 1 · ainda com a versão antiga do app'),
          findsOneWidget);

      // Sem pessoa escolhida o botão não envia.
      await t.tap(find.byKey(const ValueKey('sons-enviar-teste')));
      await t.pump();
      expect(fonte.testes, isEmpty);

      await t.tap(find.text('Valdemir · Entregador'));
      await t.pump();
      await t.tap(find.byKey(const ValueKey('sons-enviar-teste')));
      await t.pumpAndSettle();

      expect(fonte.testes, <(String, SomBora)>[('u-1', SomBora.chamada)]);
      expect(
          find.text(
              'Aparelhos: 2 · Enviados: 2 · Plataformas: Android 1, iPhone 1.'),
          findsOneWidget);
    });

    testWidgets('o alerta crítico aparece desligado e só liga com confirmação',
        (t) async {
      final fonte = _FonteDeTeste(critico: false);
      await _abrir(t, fonte);

      expect(find.text('Desligado'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('sons-alerta-critico')));
      await t.pumpAndSettle();
      expect(find.text('Ligar o alerta crítico do iPhone?'), findsOneWidget);
      // "Agora não" não grava nada.
      await t.tap(find.text('Agora não'));
      await t.pumpAndSettle();
      expect(fonte.gravados, isEmpty);
      expect(find.text('Desligado'), findsOneWidget);

      await t.tap(find.byKey(const ValueKey('sons-alerta-critico')));
      await t.pumpAndSettle();
      await t.tap(find.text('Ligar'));
      await t.pumpAndSettle();
      expect(fonte.gravados, <bool>[true]);
      expect(find.text('Ligado'), findsOneWidget);
    });
  });

  group('o resultado do teste', () {
    test('sem aparelhos, com app antiga e com erro do servidor', () {
      expect(
          ResultadoDoTesteDeSom.fromResposta(
              <String, dynamic>{'ok': true, 'aparelhos': 0, 'enviados': 0}).frase,
          'Essa pessoa não tem nenhum aparelho registrado para avisos.');
      final antiga = ResultadoDoTesteDeSom.fromResposta(<String, dynamic>{
        'ok': true,
        'aparelhos': 2,
        'enviados': 1,
        'plataformas': {'ios': 1},
        'detalhe': [
          {'ok': true, 'platform': 'ios'},
          {'ok': false, 'platform': 'android', 'erro': 'app_antiga'},
        ],
      });
      expect(antiga.comAppAntiga, 1);
      expect(antiga.frase, startsWith('Aparelhos: 2 · Enviados: 1 · Plataformas: iPhone 1.'));
      expect(antiga.frase, contains('versão antiga'));
      expect(
          ResultadoDoTesteDeSom.fromResposta(
              <String, dynamic>{'ok': false, 'error': 'forbidden'}).frase,
          contains('recusou'));
      expect(ResultadoDoTesteDeSom.fromResposta(null).erro, isNotNull);
    });
  });

  group('alerta crítico do iPhone (B7)', () {
    test('só se pede no iPhone, a quem trabalha, com o interruptor ligado', () {
      bool pede(String? plat, String papel, Object? v) =>
          PushTokenService.devePedirAlertaCritico(
              plataforma: plat, papel: papel, interruptor: v);
      expect(pede('ios', 'driver', true), isTrue);
      expect(pede('ios', 'partner', 'true'), isTrue);
      expect(pede('ios', 'cleaner', true), isTrue);
      // Desligado (como nasce): ninguém pede.
      expect(pede('ios', 'driver', false), isFalse);
      expect(pede('ios', 'driver', null), isFalse);
      // O cliente nunca; Android e web nunca.
      expect(pede('ios', 'client', true), isFalse);
      expect(pede('android', 'driver', true), isFalse);
      expect(pede('web', 'driver', true), isFalse);
      expect(pede(null, 'driver', true), isFalse);
    });

    test('a licença da Apple NÃO entra no binário antes de ser aprovada', () {
      final ent = File('ios/Runner/Runner.entitlements').readAsStringSync();
      expect(ent.contains('usernotifications.critical-alerts'), isFalse,
          reason: 'sem a aprovação da Apple o perfil não tem a licença e o '
              'build do iPhone deixa de assinar');
      // Mas o caminho para ligar está escrito.
      final doc =
          File('docs/sons-bora/ALERTA_CRITICO_IPHONE.md').readAsStringSync();
      expect(doc, contains('com.apple.developer.usernotifications.critical-alerts'));
      expect(doc, contains(PushTokenService.chaveAlertaCriticoIos));
      expect(kChaveAlertaCriticoIos, PushTokenService.chaveAlertaCriticoIos);
    });
  });
}
