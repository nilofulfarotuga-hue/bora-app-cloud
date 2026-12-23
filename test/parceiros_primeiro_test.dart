// parceiros-primeiro (pedido do Danilo, 23/12/2026 12:19) — a ordem
// "Recomendadas" da lista de Restaurantes, sem ecrã.
//
//   1. abertas antes das fechadas;
//   2. parceiros antes dos não-parceiros;
//   3. entre os parceiros abertos, a loja do painel no topo até ao dia "ate"
//      (inclusive, relógio de Lisboa);
//   4. os outros parceiros rodam um lugar por dia (o mesmo para todos);
//   5. não-parceiros por distância.
// A escolha do cliente manda; as outras listas não mudam.
//
// O ecrã que a usa está provado em nota90_b7_listas_ordenadas_test.dart
// (grupo "parceiros primeiro").
import 'package:bora_app/l10n/bora_lang.dart';
import 'package:bora_app/models/ordem_lojas.dart';
import 'package:bora_app/screens/admin/admin_discovery_filters_screen.dart';
import 'package:bora_app/utils/ordenar_lojas.dart';
import 'package:bora_app/widgets/folha_ordenar_lojas.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _mileu = 'churrasqueira-do-mileu-guarda';

DadosOrdenacao _d(
  String id, {
  bool parceiro = false,
  bool aberta = true,
  double? km,
}) =>
    DadosOrdenacao(
      id: id,
      nome: id,
      aberta: aberta,
      parceiro: parceiro,
      distanciaKm: km,
    );

List<String> _rec(
  List<DadosOrdenacao> lojas, {
  String? emPrimeiro,
  required DateTime agora,
}) =>
    ordenarLojas<DadosOrdenacao>(lojas, OrdemLojas.recomendadas, (l) => l,
            emPrimeiro: emPrimeiro, agora: agora)
        .map((l) => l.id)
        .toList();

List<String> _rec2(
  List<DadosOrdenacao> lojas, {
  required List<String> roda,
  required DateTime agora,
}) =>
    ordenarLojas<DadosOrdenacao>(lojas, OrdemLojas.recomendadas, (l) => l,
            roda: roda, agora: agora)
        .map((l) => l.id)
        .toList();

final _painel = RestauranteEmPrimeiro.fromJson(
    const {'loja': _mileu, 'ate': '2027-01-06'})!;

// No inverno Lisboa está em UTC+0; no verão em UTC+1.
final _hoje = DateTime.utc(2026, 12, 23, 13);

void main() {
  group('Recomendadas: parceiros primeiro', () {
    test('parceiro aberto vem antes do não-parceiro mais perto', () {
      final r = _rec([
        _d('nao-parceiro-ao-lado', km: 0.1),
        _d('parceiro-longe', parceiro: true, km: 6),
      ], agora: _hoje);
      expect(r, ['parceiro-longe', 'nao-parceiro-ao-lado']);
    });

    test('não-parceiros entre si por distância; sem distância no fim', () {
      final r = _rec([
        _d('sem-morada'),
        _d('longe', km: 4),
        _d('perto', km: 1),
      ], agora: _hoje);
      expect(r, ['perto', 'longe', 'sem-morada']);
    });

    test('loja fechada nunca à frente de aberta, mesmo parceira ou fixa', () {
      final r = _rec([
        _d(_mileu, parceiro: true, aberta: false, km: 0.5),
        _d('parceiro-fechado', parceiro: true, aberta: false, km: 0.2),
        _d('nao-parceiro-aberto', km: 9),
      ], emPrimeiro: _painel.lojaEm(_hoje), agora: _hoje);
      expect(r.first, 'nao-parceiro-aberto');
      expect(r.sublist(1).toSet(), {_mileu, 'parceiro-fechado'});
    });

    test('entre as fechadas também os parceiros vêm primeiro', () {
      final r = _rec([
        _d('nao-parceiro-fechado', aberta: false, km: 0.1),
        _d('parceiro-fechado', parceiro: true, aberta: false, km: 8),
      ], agora: _hoje);
      expect(r, ['parceiro-fechado', 'nao-parceiro-fechado']);
    });
  });

  group('Churrasqueira do Mileu em primeiro até 6 de janeiro', () {
    final lojas = [
      _d('a-parceiro', parceiro: true, km: 1),
      _d('b-parceiro', parceiro: true, km: 2),
      _d(_mileu, parceiro: true, km: 3),
      _d('nao-parceiro', km: 0.1),
    ];

    test('hoje (23/12) está no topo', () {
      final r = _rec(lojas, emPrimeiro: _painel.lojaEm(_hoje), agora: _hoje);
      expect(r.first, _mileu);
      expect(r.last, 'nao-parceiro');
    });

    test('todos os dias até 6/1 inclusive (23:30 de Lisboa) está no topo', () {
      for (var d = DateTime.utc(2026, 12, 23, 23, 30);
          !d.isAfter(DateTime.utc(2027, 1, 6, 23, 30));
          d = d.add(const Duration(days: 1))) {
        expect(_painel.lojaEm(d), _mileu, reason: '$d');
        expect(_rec(lojas, emPrimeiro: _painel.lojaEm(d), agora: d).first,
            _mileu,
            reason: '$d');
      }
    });

    test('a 7/1 (00:30 de Lisboa) deixa de estar fixo e roda com os outros',
        () {
      final d7 = DateTime.utc(2027, 1, 7, 0, 30);
      expect(_painel.lojaEm(d7), isNull);
      final posicoes = <int>{};
      for (var i = 0; i < 3; i++) {
        final d = d7.add(Duration(days: i));
        final r = _rec(lojas, emPrimeiro: _painel.lojaEm(d), agora: d);
        posicoes.add(r.indexOf(_mileu));
        expect(r.last, 'nao-parceiro');
      }
      expect(posicoes, {0, 1, 2},
          reason: 'em 3 dias passa pelos 3 lugares dos parceiros');
    });

    test('a data conta-se no relógio de Lisboa (verão, UTC+1)', () {
      final verao =
          RestauranteEmPrimeiro.fromJson(const {'loja': 'x', 'ate': '2027-06-10'})!;
      // 23:30 UTC de 10/6 já é 00:30 de 11/6 em Lisboa.
      expect(verao.lojaEm(DateTime.utc(2027, 6, 10, 22, 30)), 'x');
      expect(verao.lojaEm(DateTime.utc(2027, 6, 10, 23, 30)), isNull);
    });

    test('a loja do painel que não está na lista não estraga a ordem', () {
      final r = _rec([
        _d('a-parceiro', parceiro: true),
        _d('nao-parceiro', km: 1),
      ], emPrimeiro: 'loja-que-nao-existe', agora: _hoje);
      expect(r, ['a-parceiro', 'nao-parceiro']);
    });

    test('valor do painel inválido ou limpo = ninguém fixo', () {
      expect(RestauranteEmPrimeiro.fromJson(null), isNull);
      expect(RestauranteEmPrimeiro.fromJson(const {'loja': null, 'ate': null}),
          isNull);
      expect(RestauranteEmPrimeiro.fromJson(const {'loja': '', 'ate': '2027-01-06'}),
          isNull);
      expect(RestauranteEmPrimeiro.fromJson(const {'loja': 'x', 'ate': 'amanhã'}),
          isNull);
      expect(RestauranteEmPrimeiro.fromJson('texto'), isNull);
    });
  });

  group('os outros parceiros rodam um lugar por dia', () {
    final parceiros = [
      for (final id in ['p1', 'p2', 'p3', 'p4']) _d(id, parceiro: true),
    ];

    test('de um dia para o outro andam todos um lugar', () {
      final dia1 = _rec(parceiros, agora: DateTime.utc(2027, 2, 1, 12));
      final dia2 = _rec(parceiros, agora: DateTime.utc(2027, 2, 2, 12));
      expect(dia2, [...dia1.sublist(1), dia1.first]);
    });

    test('no mesmo dia de Lisboa a ordem é a mesma (manhã e noite)', () {
      final manha = _rec(parceiros, agora: DateTime.utc(2027, 2, 1, 0, 5));
      final noite = _rec(parceiros, agora: DateTime.utc(2027, 2, 1, 23, 55));
      expect(noite, manha);
    });

    test('a ordem não depende da ordem em que as lojas chegam', () {
      final agora = DateTime.utc(2027, 2, 1, 12);
      expect(_rec(parceiros.reversed.toList(), agora: agora),
          _rec(parceiros, agora: agora));
    });

    // Revisão 23/12: com a roda contada só sobre as lojas recebidas, um
    // parceiro a abrir ao jantar ou um filtro do cliente faziam saltar os
    // outros de lugar no mesmo dia.
    test('o lugar não salta quando um parceiro fecha ou abre no mesmo dia', () {
      final agora = DateTime.utc(2026, 12, 24, 12);
      final roda = ['p1', 'p2', 'p3', 'p4'];
      final todas = _rec2(parceiros, roda: roda, agora: agora);
      final semP4 = _rec2([
        for (final id in ['p1', 'p2', 'p3']) _d(id, parceiro: true),
        _d('p4', parceiro: true, aberta: false),
      ], roda: roda, agora: agora);
      final abertasSemP4 = semP4.where((id) => id != 'p4').toList();
      expect(abertasSemP4, [for (final id in todas) if (id != 'p4') id]);
      expect(semP4.last, 'p4', reason: 'fechado no fim');
    });

    test('o lugar não salta quando o cliente filtra a lista', () {
      final agora = DateTime.utc(2026, 12, 24, 12);
      final roda = ['p1', 'p2', 'p3', 'p4'];
      final todas = _rec2(parceiros, roda: roda, agora: agora);
      final filtradas = _rec2(
          [for (final id in ['p2', 'p4']) _d(id, parceiro: true)],
          roda: roda,
          agora: agora);
      expect(filtradas, [for (final id in todas) if (id == 'p2' || id == 'p4') id]);
    });

    test('a loja fixa vai ao topo; os outros ficam na ordem da roda do dia',
        () {
      final lojas = [...parceiros, _d(_mileu, parceiro: true)];
      for (var i = 0; i < 6; i++) {
        final d = _hoje.add(Duration(days: i));
        final semFixa = _rec(lojas, agora: d);
        final comFixa = _rec(lojas, emPrimeiro: _mileu, agora: d);
        expect(comFixa.first, _mileu, reason: '$d');
        expect(comFixa.sublist(1), [for (final id in semFixa) if (id != _mileu) id],
            reason: '$d');
      }
    });
  });

  group('a escolha do cliente manda', () {
    test('nos Restaurantes, sem escolha, abre em "Recomendadas"', () {
      expect(
          ordemEfetiva(
              escolha: null,
              padrao: OrdemLojas.melhorNota,
              temPedidos: true,
              comRecomendadas: true),
          OrdemLojas.recomendadas);
    });

    test('com escolha do cliente vale a escolha, sem parceiros à frente', () {
      expect(
          ordemEfetiva(
              escolha: OrdemLojas.maisPerto,
              padrao: null,
              temPedidos: true,
              comRecomendadas: true),
          OrdemLojas.maisPerto);
      final r = ordenarLojas<DadosOrdenacao>([
        _d(_mileu, parceiro: true, km: 3),
        _d('nao-parceiro', km: 0.1),
      ], OrdemLojas.maisPerto, (l) => l, emPrimeiro: _mileu, agora: _hoje)
          .map((l) => l.id)
          .toList();
      expect(r, ['nao-parceiro', _mileu]);
    });

    test('na folha dos Restaurantes "Recomendadas" vem primeiro', () {
      final o = opcoesDeOrdem(temPedidos: true, comRecomendadas: true);
      expect(o.first, OrdemLojas.recomendadas);
      expect(o.length, 6);
      expect(opcoesDeOrdem(temPedidos: false, comRecomendadas: true),
          isNot(contains(OrdemLojas.maisPedidos)));
    });
  });

  group('as outras listas ficam iguais', () {
    test('sem "Recomendadas" na folha', () {
      expect(opcoesDeOrdem(temPedidos: true),
          isNot(contains(OrdemLojas.recomendadas)));
      expect(opcoesDeOrdem(temPedidos: false),
          isNot(contains(OrdemLojas.recomendadas)));
    });

    test('sem escolha vale a ordem do painel, como antes', () {
      expect(
          ordemEfetiva(
              escolha: null, padrao: OrdemLojas.maisRapido, temPedidos: true),
          OrdemLojas.maisRapido);
      expect(ordemEfetiva(escolha: null, padrao: null, temPedidos: true),
          OrdemLojas.maisPerto);
    });

    test('"Recomendadas" guardada nos Restaurantes vale a ordem do painel', () {
      expect(
          ordemEfetiva(
              escolha: OrdemLojas.recomendadas,
              padrao: OrdemLojas.melhorNota,
              temPedidos: true),
          OrdemLojas.melhorNota);
      expect(
          ordemEfetiva(
              escolha: OrdemLojas.recomendadas, padrao: null, temPedidos: true),
          OrdemLojas.maisPerto);
      expect(
          ordemEfetiva(
              escolha: null, padrao: OrdemLojas.recomendadas, temPedidos: true),
          OrdemLojas.maisPerto);
    });
  });

  group('painel admin (PT-BR)', () {
    test('salvar grava loja e dia; limpar grava ninguém', () {
      expect(
          valorRestauranteEmPrimeiro(loja: _mileu, ate: DateTime(2027, 1, 6)),
          {'loja': _mileu, 'ate': '2027-01-06'});
      expect(valorRestauranteEmPrimeiro(loja: null, ate: DateTime(2027, 1, 6)),
          {'loja': null, 'ate': null});
      // O que o painel grava é o que a app lê.
      final lido = RestauranteEmPrimeiro.fromJson(
          valorRestauranteEmPrimeiro(loja: _mileu, ate: DateTime(2027, 1, 6)))!;
      expect(lido.lojaEm(_hoje), _mileu);
      expect(
          RestauranteEmPrimeiro.fromJson(
              valorRestauranteEmPrimeiro(loja: null, ate: null)),
          isNull);
    });

    test('"Recomendadas" tem nome no painel e não é ordem padrão', () {
      expect(rotuloOrdemAdmin(OrdemLojas.recomendadas), contains('Restaurantes'));
    });
  });

  group('folha "Ordenar por" (PT-PT e EN)', () {
    tearDown(() => BoraLang.notifier.value = AppLang.pt);

    testWidgets('mostra "Recomendadas" com a linha "Parceiros do Bora primeiro"',
        (t) async {
      await t.pumpWidget(MaterialApp(
        home: Builder(
          builder: (c) => Scaffold(
            body: TextButton(
              onPressed: () => mostrarFolhaOrdenarLojas(c,
                  atual: OrdemLojas.recomendadas,
                  opcoes: opcoesDeOrdem(temPedidos: true, comRecomendadas: true)),
              child: const Text('abrir'),
            ),
          ),
        ),
      ));
      await t.tap(find.text('abrir'));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('ordem_recomendadas')), findsOneWidget);
      expect(find.text('Recomendadas'), findsOneWidget);
      expect(find.text('Parceiros do Bora primeiro'), findsOneWidget);
    });

    test('em inglês', () {
      BoraLang.notifier.value = AppLang.en;
      expect(rotuloOrdemLojas(OrdemLojas.recomendadas), 'Recommended');
      expect(explicacaoOrdemLojas(OrdemLojas.recomendadas), 'Bora partners first');
    });
  });
}
