// "Ver as avaliações" para o visitante sem conta (missão erros-visitante-2026-12-15, ponto 3).
//
// Cicatriz (relatório forcar-erro-2026-12-15, captura 01-loja-fechada/01-loja.png):
// `avaliacoes_loja_cliente` está fechada a quem não tem conta, de propósito
// (migração 20261205154249). O botão aparecia na mesma, o ecrã mostrava um erro
// de rede e o "Tentar outra vez" nunca resultava.
//
// O que se prova aqui:
//  - o ecrã pede a entrada na conta (nada de erro de rede nem "Tentar outra vez");
//  - depois de entrar, as avaliações carregam;
//  - uma recusa por permissão do servidor (sessão caducada) também pede a conta;
//  - um erro de rede a sério continua a ser erro de rede.
import 'dart:async';

import 'package:bora_app/models/avaliacao_loja.dart';
import 'package:bora_app/screens/avaliacoes_loja_screen.dart';
import 'package:bora_app/services/avaliacoes_loja_service.dart';
import 'package:bora_app/stores/avaliacoes_loja_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _Porta implements AvaliacoesLojaPorta {
  bool temConta = false;
  Object? erro;
  int chamadas = 0;

  @override
  Future<AvaliacoesLoja> carregar(String restaurantId,
      {int limite = 20, int offset = 0}) async {
    chamadas++;
    // Visitante: o servidor responde 401 com o código 42501.
    if (!temConta) {
      throw const PostgrestException(
          message: 'permission denied for function avaliacoes_loja_cliente',
          code: '42501');
    }
    final e = erro;
    if (e != null) throw e;
    return const AvaliacoesLoja(ligado: true);
  }

  @override
  Future<ResultadoAvaliacao> denunciar(String ratingId, MotivoDenuncia motivo,
          {String? detalhe}) async =>
      const ResultadoAvaliacao.ok();

  @override
  Future<ResultadoAvaliacao> votarPrato(
          {required String orderId,
          required String productId,
          required VotoPrato? voto}) async =>
      const ResultadoAvaliacao.ok();

  @override
  Future<bool> polegarAplicavel(String orderId) async => false;

  @override
  Future<Map<String, VotoPrato>> meusVotos(List<String> productIds) async =>
      const {};

  @override
  Future<List<PratoMaisGostado>> maisGostados(String restaurantId) async =>
      const [];
}

Future<void> _abre(WidgetTester t, _Porta porta,
    {Future<bool> Function(BuildContext)? pedirConta}) async {
  final store = AvaliacoesLojaStore(
    restaurantId: 'loja-1',
    porta: porta,
    interruptor: () async => true,
  );
  await t.pumpWidget(MaterialApp(
    home: AvaliacoesLojaScreen(
      restaurantId: 'loja-1',
      restaurantName: 'Tasca da Prova',
      store: store,
      pedirConta: pedirConta,
    ),
  ));
  await t.pumpAndSettle();
}

void main() {
  testWidgets('visitante: pede a conta, sem erro de rede', (t) async {
    final porta = _Porta();
    await _abre(t, porta);

    expect(find.byKey(const Key('avaliacoes-precisa-conta')), findsOneWidget);
    expect(find.text('Entra na tua conta para ler as avaliações.'),
        findsOneWidget);
    expect(find.text('Entrar ou criar conta'), findsOneWidget);
    expect(find.textContaining('ligação'), findsNothing);
    expect(find.textContaining('Tenta outra vez'), findsNothing);
  });

  testWidgets('depois de entrar, as avaliações carregam', (t) async {
    final porta = _Porta();
    var pedidos = 0;
    await _abre(t, porta, pedirConta: (_) async {
      pedidos++;
      porta.temConta = true;
      return true;
    });

    await t.tap(find.text('Entrar ou criar conta'));
    await t.pumpAndSettle();

    expect(pedidos, 1);
    expect(find.byKey(const Key('avaliacoes-precisa-conta')), findsNothing);
    expect(porta.chamadas, 2);
  });

  testWidgets('token caducado (PGRST301) também pede a conta', (t) async {
    final porta = _Porta()
      ..temConta = true
      ..erro = const PostgrestException(message: 'JWT expired', code: 'PGRST301');
    await _abre(t, porta);
    expect(find.byKey(const Key('avaliacoes-precisa-conta')), findsOneWidget);
  });

  testWidgets('sem rede continua a ser erro de rede', (t) async {
    final porta = _Porta()
      ..temConta = true
      ..erro = TimeoutException('lento');
    await _abre(t, porta);
    expect(find.byKey(const Key('avaliacoes-precisa-conta')), findsNothing);
    expect(
        find.text(
            'As avaliações estão a demorar a chegar. Verifica a ligação e tenta outra vez.'),
        findsOneWidget);
  });
}
