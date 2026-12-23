// Missão vigias-painel-2026-12-23 (bloco 4): falar com o robô. As 10 perguntas de teste com a resposta esperada
// (a mesma arrumação de intenções da função admin_robo_perguntar; a prova no servidor corre as mesmas 10 em rollback),
// a leitura da resposta (tarefa, abrir ecrã, não sabe) e a caixa de conversa com fonte falsa.
import 'package:bora_app/models/painel_novo_model.dart';
import 'package:bora_app/stores/painel_novo_store.dart';
import 'package:bora_app/widgets/admin/robo_conversa.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// As 10 perguntas de teste e o que se espera do robô.
const List<(String, String)> kPerguntasDeTeste = [
  ('O que fizeste hoje?', 'fez'),
  ('Quais foram as tuas últimas tarefas?', 'fez'),
  ('Porque estás parado?', 'parado'),
  ('Porque é que estás desligado desde ontem?', 'parado'),
  ('O que falhou esta semana?', 'falhou'),
  ('Quanto custaste nos últimos 7 dias?', 'custo'),
  ('Quem és tu e o que fazes?', 'quem'),
  ('Trata do pedido parado da Jyosmi', 'ordem'),
  ('Mostra as contas da Jyosmi', 'abrir'),
  ('Qual é a capital da Mongólia?', 'nao_sei'),
];

class _Fonte implements PainelNovoFonte {
  _Fonte({this.podeIa = false});
  final bool podeIa;
  final perguntas = <String>[];
  @override
  Future<Object?> roboPerguntar(String agente, String pergunta) async {
    perguntas.add(pergunta);
    final tipo = classificarPerguntaAoRobo(pergunta);
    return switch (tipo) {
      'ordem' => {'sabe': true, 'resposta': 'Tarefa criada: número 4242.', 'tarefa_id': 4242},
      'abrir' => {'sabe': true, 'resposta': 'Abro as contas de Jyosmi Sushi.', 'abrir': '/admin/acertos-semana', 'abrir_params': {'loja': 'Jyosmi Sushi'}},
      'nao_sei' => {'sabe': false, 'resposta': 'Não sei responder a isso pelo meu registo.'},
      _ => {'sabe': true, 'resposta': 'Resposta do registo ($tipo).'},
    };
  }
  @override
  Future<Object?> roboQuota() async => {'limite': 50, 'usadas': podeIa ? 1 : 50, 'pode_ia': podeIa};
  @override
  Future<String> roboIa(String agente, String contexto, String pergunta) async => 'A IA diz: Ulan Bator.';
  @override
  Future<Object?> hoje() async => {};
  @override
  Future<Object?> metricsV2() async => {};
  @override
  Future<Object?> casos(String? area, String estado) async => {};
  @override
  Future<Object?> casoAcao(int id, String acao, String? motivo) async => {};
  @override
  Future<Object?> fichaEstafeta(String userId) async => {};
  @override
  Future<Object?> fichaLoja(String restaurantId) async => {};
}

void main() {
  test('as 10 perguntas de teste caem na intenção esperada', () {
    for (final (pergunta, esperado) in kPerguntasDeTeste) {
      expect(classificarPerguntaAoRobo(pergunta), esperado, reason: pergunta);
    }
  });

  test('a resposta do servidor lê-se com tarefa, ecrã a abrir e não sabe', () {
    final t = RespostaRobo.deJson({'sabe': true, 'resposta': 'ok', 'tarefa_id': 7});
    expect(t.tarefaId, 7);
    expect(t.sabe, isTrue);
    final a = RespostaRobo.deJson({'sabe': true, 'resposta': 'abro', 'abrir': '/admin/casos', 'abrir_params': {'area': 'loja'}});
    expect(a.abrir, '/admin/casos');
    expect(a.abrirParams['area'], 'loja');
    final n = RespostaRobo.deJson({'sabe': false, 'resposta': 'não sei'});
    expect(n.sabe, isFalse);
    expect(RespostaRobo.deJson(null).sabe, isFalse);
  });

  test('sem saber e sem quota de IA, o robô diz que não sabe; com quota, pergunta à IA e marca pelaIa', () async {
    final sem = PainelNovoStore(fonte: _Fonte(podeIa: false));
    final r1 = await sem.perguntarAoRobo('torre', 'Qual é a capital da Mongólia?');
    expect(r1.sabe, isFalse);
    expect(r1.texto, contains('limite diário'));
    final com = PainelNovoStore(fonte: _Fonte(podeIa: true));
    final r2 = await com.perguntarAoRobo('torre', 'Qual é a capital da Mongólia?');
    expect(r2.sabe, isTrue);
    expect(r2.pelaIa, isTrue);
    expect(r2.texto, contains('Ulan Bator'));
    final ordem = await com.perguntarAoRobo('torre', 'Trata do pedido parado da Jyosmi');
    expect(ordem.tarefaId, 4242);
  });

  test('o contexto do robô para a IA leva o essencial do lugar', () {
    final c = contextoDoRobo({'nome': 'Vigia dos Pedidos', 'estado': 'livre', 'estado_cena': 'no-sofa', 'ultimo_sinal': '2026-12-23T10:00:00Z', 'tarefa': {'id': 1, 'titulo': 'x', 'estado': 'feita', 'resultado': 'ok'}});
    expect(c, contains('nome: Vigia dos Pedidos'));
    expect(c, contains('na cena: no-sofa'));
    expect(c, contains('última tarefa: #1 x (feita): ok'));
  });

  testWidgets('a caixa de conversa: ordem mostra o número da tarefa; "mostra as contas" mostra o botão de abrir', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final fonte = _Fonte();
    final store = PainelNovoStore(fonte: fonte);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: RoboConversa(agente: 'torre', nome: 'Vigia dos Pedidos', store: store))));
    await tester.pump();
    await tester.enterText(find.byKey(const Key('robo-conversa-caixa')), 'Trata do pedido parado da Jyosmi');
    await tester.tap(find.byKey(const Key('robo-conversa-enviar')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Tarefa número 4242'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('robo-conversa-caixa')), 'Mostra as contas da Jyosmi');
    await tester.tap(find.byKey(const Key('robo-conversa-enviar')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Abrir /admin/acertos-semana'), findsOneWidget);
    expect(fonte.perguntas.length, 2);
    expect(tester.takeException(), isNull);
  });
}
