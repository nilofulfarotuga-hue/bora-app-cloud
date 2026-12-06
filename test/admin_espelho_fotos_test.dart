// nota-90 B2 (05/12/2026): o robô que copia as fotos dos produtos para o nosso
// servidor tem de ter par no painel: ver o progresso, ver o que falhou e
// porquê, mandar tentar de novo e ligar/desligar. Estes testes guardam isso.
import 'dart:io';

import 'package:bora_app/screens/admin/admin_espelho_fotos_screen.dart';
import 'package:bora_app/screens/admin/admin_platform_settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _estado({bool ativo = true, int fora = 3000, List<Map<String, dynamic>>? falhas}) => {
      'ativo': ativo,
      'lote': 200,
      'max_tentativas': 3,
      'disponiveis_com_foto': 50000,
      'no_nosso_servidor': 50000 - fora,
      'fora': fora,
      'trocados': 1896,
      'por_origem': [
        {'host': 'glovo.dhmedia.io', 'fotos': 2000, 'produtos': 2100, 'na_lista': true},
        {'host': 'www.continente.pt', 'fotos': 1000, 'produtos': 1000, 'na_lista': false},
      ],
      'falhas': falhas ??
          [
            {'host': 'glovo.dhmedia.io', 'motivo': 'http_404', 'fotos': 2},
            {'host': 'imgproxy-retcat.assets.schwarz', 'motivo': 'tempo_esgotado', 'fotos': 1},
          ],
    };

void main() {
  test('o resumo diz quantas já são nossas e quantas faltam', () {
    expect(espelhoResumo(const {}), 'Nenhum produto disponível com foto.');
    final r = espelhoResumo(_estado());
    expect(r, contains('47000 de 50000 produtos'));
    expect(r, contains('(94,0%)'));
    expect(r, contains('Faltam 3000.'));
    expect(espelhoResumo(_estado(fora: 1)), contains('Falta 1.'));
    expect(espelhoResumo(_estado(fora: 0)), contains('Não falta nenhuma.'));
    // Números como texto ou a faltar não rebentam.
    expect(espelhoResumo({'disponiveis_com_foto': '10', 'no_nosso_servidor': null}),
        contains('0 de 10 produtos'));
  });

  test('o ritmo diz se está ligado e quanto falta em tempo', () {
    expect(espelhoRitmo(_estado(ativo: false)), contains('Cópia desligada'));
    expect(espelhoRitmo(_estado()), contains('até 200 fotos por minuto'));
    expect(espelhoRitmo(_estado()), contains('cerca de 15 min'));
    expect(espelhoRitmo(_estado(fora: 33000)), contains('cerca de 2,8 h'));
    expect(espelhoRitmo(_estado(fora: 0)), 'Cópia ligada. Não há fotos por copiar.');
    expect(espelhoRitmo({'ativo': true, 'fora': 5, 'lote': 0}), 'Cópia ligada.');
  });

  test('achado-45: o tempo que falta conta as fotos que o robô vai mesmo copiar, não os produtos de fora', () {
    // 3000 produtos de fora, mas só 400 fotos por copiar: 2 min, não 15.
    final e = {..._estado(), 'por_copiar': 400, 'paradas': 23, 'fora_da_lista': 1000};
    expect(espelhoRitmo(e), contains('Faltam copiar 400 fotos'));
    expect(espelhoRitmo(e), contains('cerca de 2 min'));
    expect(espelhoSemCopia(e), contains('23 falharam todas as tentativas'));
    expect(espelhoSemCopia(e), contains('1000 são de origens que o robô não copia'));
    // Acabou o que dava para copiar, mas ainda há fotos de fora: não promete "termina em".
    final fim = {..._estado(), 'por_copiar': 0, 'paradas': 1, 'fora_da_lista': 0};
    expect(espelhoRitmo(fim), 'Cópia ligada. O robô já copiou tudo o que conseguia.');
    expect(espelhoSemCopia(fim), contains('1 falhou todas as tentativas'));
    expect(espelhoRitmo({..._estado(), 'por_copiar': 0, 'paradas': 0, 'fora_da_lista': 0}),
        'Cópia ligada. Não há fotos por copiar.');
    expect(espelhoSemCopia(_estado()), '');
    expect(espelhoRitmo({..._estado(), 'por_copiar': 1}), contains('Falta copiar 1 foto'));
  });

  test('achado-44: o robô não segue redirecionamentos às cegas nem engole ficheiros sem fim', () {
    final edge = File('supabase/functions/espelho-fotos-lote/index.ts').readAsStringSync();
    expect(edge, contains("redirect: 'manual'"));
    expect(edge, isNot(contains("redirect: 'follow'")));
    expect(edge, contains('destinoDoSalto(atual, r.headers.get(\'location\'), permitidos)'));
    expect(edge, contains('lerAteLimite(r.body, MAX_BYTES)'));
    expect(edge, isNot(contains('r.arrayBuffer()')));
    // Os dois motivos novos têm frase no painel.
    expect(espelhoMotivo('redireciona_para_fora'), contains('fora da lista permitida'));
    expect(espelhoMotivo('redireciona_demais'), isNot(contains('redireciona')));
  });

  test('achado-43: o painel diz a verdade sobre as fotos da Glovo (versão leve de 800 px)', () {
    final codigo = File('lib/screens/admin/admin_espelho_fotos_screen.dart').readAsStringSync();
    expect(codigo, contains('lado até 800 px'));
    expect(codigo, isNot(contains('A foto não é alterada')));
  });

  test('cada motivo do robô lê-se em português', () {
    expect(espelhoMotivo('http_404'), contains('apagou a foto'));
    expect(espelhoMotivo('http_403'), contains('recusou'));
    expect(espelhoMotivo('http_500'), 'A origem respondeu com erro 500');
    expect(espelhoMotivo('tempo_esgotado'), contains('demorou demais'));
    expect(espelhoMotivo('nao_e_imagem'), contains('não é uma imagem'));
    // Todos os motivos que a função do servidor grava têm texto próprio.
    final edge = File('supabase/functions/espelho-fotos-lote/index.ts').readAsStringSync();
    for (final m in [
      'maior_que_3mb', 'vazia', 'nao_e_imagem', 'tempo_esgotado', 'rede', 'url_insegura',
      'guardar_falhou', 'nao_se_leu_de_volta', 'troca_falhou', 'erro_inesperado',
    ]) {
      expect(edge, contains("'$m'"), reason: 'o robô deixou de usar "$m"?');
      expect(espelhoMotivo(m), isNot(m), reason: 'falta o texto de "$m"');
    }
    expect(espelhoMotivo('coisa_nova'), 'coisa_nova');
  });

  testWidgets('o ecrã mostra o resumo, as origens, as falhas e manda tentar de novo', (t) async {
    // Ecrã alto: a lista só desenha o que cabe, e queremos ver até às falhas.
    await t.binding.setSurfaceSize(const Size(800, 2400));
    addTearDown(() => t.binding.setSurfaceSize(null));
    var repeticoes = 0;
    var cargas = 0;
    await t.pumpWidget(MaterialApp(
      home: AdminEspelhoFotosScreen(
        carregar: () async {
          cargas++;
          return _estado();
        },
        repetir: () async {
          repeticoes++;
          return 3;
        },
      ),
    ));
    await t.pumpAndSettle();
    expect(find.text('Fotos no nosso servidor'), findsOneWidget);
    expect(find.byKey(const Key('espelho_fotos_resumo')), findsOneWidget);
    expect(find.text('glovo.dhmedia.io'), findsNWidgets(2)); // origem + falha
    expect(find.text('2000 foto(s) em 2100 produto(s)'), findsOneWidget);
    expect(find.textContaining('Fora da lista de origens'), findsOneWidget);
    expect(find.text('Falhas por resolver: 3'), findsOneWidget);
    expect(find.text('A origem apagou a foto (erro 404)'), findsOneWidget);

    await t.ensureVisible(find.byKey(const Key('espelho_fotos_repetir')));
    await t.tap(find.byKey(const Key('espelho_fotos_repetir')));
    await t.pumpAndSettle();
    expect(repeticoes, 1);
    expect(cargas, 2, reason: 'depois de mandar tentar de novo, o ecrã atualiza');
    expect(find.textContaining('3 fotos voltam para a fila'), findsOneWidget);
  });

  testWidgets('sem falhas não há botão de tentar de novo; erro do servidor aparece no ecrã', (t) async {
    await t.pumpWidget(MaterialApp(
      home: AdminEspelhoFotosScreen(carregar: () async => _estado(falhas: const [])),
    ));
    await t.pumpAndSettle();
    expect(find.text('Sem falhas por resolver'), findsOneWidget);
    expect(find.byKey(const Key('espelho_fotos_repetir')), findsNothing);

    await t.pumpWidget(MaterialApp(
      key: UniqueKey(),
      home: AdminEspelhoFotosScreen(carregar: () async => throw StateError('so_admin')),
    ));
    await t.pumpAndSettle();
    expect(find.textContaining('Erro ao carregar'), findsOneWidget);
  });

  test('o ecrã está no menu, tem rota e as 3 definições editam-se sem motivo de dinheiro', () {
    final menu = File('lib/screens/admin/admin_menu_registry.dart').readAsStringSync();
    expect(menu, contains("id: 'operacao_fotos_nosso_servidor'"));
    expect(menu, contains('const AdminEspelhoFotosScreen()'));
    final main = File('lib/main.dart').readAsStringSync();
    expect(main, contains("'/admin/fotos-nosso-servidor': (_) => const AdminEspelhoFotosScreen()"));
    expect(kChavesEspelhoFotos,
        ['espelho_fotos_ativo', 'espelho_fotos_lote', 'espelho_fotos_max_tentativas']);
    final painel = File('lib/screens/admin/admin_platform_settings_screen.dart').readAsStringSync();
    expect(painel, contains('if (kChavesEspelhoFotos.contains(key)) return true;'));
    // Nenhuma das chaves tem marca de dinheiro no nome (iriam pedir "motivo").
    const marcas = ['cents', '_ratio', '_pct', 'pct_', 'price', 'fee_', '_fee', 'wallet', 'token',
      'payout', 'reward', 'markup', 'commission', 'cut_', '_cut', 'share', 'stripe_'];
    for (final k in kChavesEspelhoFotos) {
      expect(marcas.any(k.contains), isFalse, reason: k);
    }
    // As chaves existem na migração que criou o robô.
    final sql = File('supabase/migrations/20261205114944_nota90_b2_espelho_fotos_lote_2026_12_05.sql')
        .readAsStringSync();
    for (final k in kChavesEspelhoFotos) {
      expect(sql, contains("'$k'"));
    }
  });
}
