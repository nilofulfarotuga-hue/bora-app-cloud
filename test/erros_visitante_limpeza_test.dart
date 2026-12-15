// Limpeza para o visitante sem conta (missão erros-visitante-2026-12-15, ponto 1).
//
// Cicatriz (relatório forcar-erro-2026-12-15, folha 5): o servidor recusava o
// preço ao visitante por PERMISSÃO (401 em cleaning_quote/cleaning_quote_at).
// O cartão do preço ficava a rodar para sempre e o "Continuar" dizia
// "Sem orçamento — verifica a ligação" — a pessoa tinha rede.
//
// O que se prova aqui:
//  - o erro do PostgREST "permission denied" (42501) conta como sem permissão,
//    e o fim de tempo como sem rede;
//  - sem permissão o ecrã nunca fala na ligação, o cartão deixa de rodar e
//    mostra a frase certa com "Tentar de novo";
//  - sem rede continua a frase de sempre;
//  - a migração abre as três funções ao visitante (só preço, sem dados
//    pessoais) — a Uber e a Glovo mostram o preço antes da conta.
import 'dart:async';
import 'dart:io';

import 'package:bora_app/models/cleaning_models.dart';
import 'package:bora_app/screens/client/cleaning/cleaning_wizard_screen.dart';
import 'package:bora_app/stores/cart_store.dart';
import 'package:bora_app/stores/cleaning_store.dart';
import 'package:bora_app/utils/falha_servidor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Servidor de mentira que recusa o preço com a falha dada.
class _SemPreco extends CleaningStore {
  _SemPreco(this.falha);
  final FalhaServidor falha;

  @override
  Future<int> getSettingInt(String key, int fallback) async => fallback;

  @override
  Future<void> refreshStripeEnabled() async {}

  @override
  Future<CleaningQuote?> quote({
    required String cleaningType,
    required String pricingMode,
    String? homeSize,
    int? hours,
    String recurrence = 'single',
    String productsBy = 'client',
    double? lat,
    double? lng,
    int teamSize = 1,
  }) async {
    ultimaFalhaOrcamento = falha;
    return null;
  }
}

Future<void> _abre(WidgetTester t, FalhaServidor falha) async {
  await t.binding.setSurfaceSize(const Size(900, 1600));
  addTearDown(() => t.binding.setSurfaceSize(null));
  await t.pumpWidget(MultiProvider(
    providers: [
      ChangeNotifierProvider<CleaningStore>.value(value: _SemPreco(falha)),
      ChangeNotifierProvider<CartStore>.value(value: CartStore()),
    ],
    child: MaterialApp(
      home: CleaningWizardScreen(
        agora: () => DateTime.utc(2026, 12, 15, 10),
        garantirContacto: (_) async => true,
      ),
    ),
  ));
  // Sem preço o cartão tem de parar de rodar: se ficasse a rodar para sempre
  // o pumpAndSettle rebentava por tempo (era o que acontecia).
  await t.pumpAndSettle();
}

/// O SQL da migração da missão, achado pelo nome (o número é o do servidor,
/// dado ao aplicar).
String migracaoDaMissao(String nome) {
  final f = Directory('supabase/migrations')
      .listSync()
      .whereType<File>()
      .where((f) => RegExp(r'/\d{14}_' + nome + r'\.sql$').hasMatch(f.path))
      .toList();
  expect(f, hasLength(1), reason: 'falta a migração $nome');
  return f.single.readAsStringSync().toLowerCase();
}

void main() {
  group('classificarFalha', () {
    test('permission denied do PostgREST (42501) é sem permissão', () {
      const e = PostgrestException(
        message: 'permission denied for function cleaning_quote_at',
        code: '42501',
      );
      expect(classificarFalha(e), FalhaServidor.semPermissao);
    });

    test('token em falta (PGRST301) é sem permissão', () {
      const e = PostgrestException(message: 'JWT expired', code: 'PGRST301');
      expect(classificarFalha(e), FalhaServidor.semPermissao);
    });

    test('fim de tempo e rede em baixo são sem rede', () {
      expect(classificarFalha(TimeoutException('x')), FalhaServidor.semRede);
      expect(
          classificarFalha(Exception(
              'ClientException: Failed host lookup: ojykpzwqrtusfeakzrna.supabase.co')),
          FalhaServidor.semRede);
    });

    test('dados inválidos não são nem rede nem permissão', () {
      const e = PostgrestException(message: 'invalid_home_size', code: 'P0001');
      expect(classificarFalha(e), FalhaServidor.outra);
    });
  });

  group('frase sem preço', () {
    test('sem permissão nunca culpa a ligação', () {
      final f = mensagemSemOrcamentoLimpeza(FalhaServidor.semPermissao);
      expect(f.toLowerCase(), isNot(contains('ligação')));
      expect(f, 'Para ver o preço, entra ou cria conta.');
    });

    test('sem rede continua a frase da ligação', () {
      expect(mensagemSemOrcamentoLimpeza(FalhaServidor.semRede),
          'Sem orçamento — verifica a ligação e tenta de novo.');
    });

    test('outra falha pede para tentar de novo, sem falar da ligação', () {
      final f = mensagemSemOrcamentoLimpeza(FalhaServidor.outra);
      expect(f.toLowerCase(), isNot(contains('ligação')));
    });
  });

  testWidgets(
      'visitante recusado por permissão: o cartão pára de rodar e o Continuar '
      'não fala na ligação', (t) async {
    await _abre(t, FalhaServidor.semPermissao);

    expect(find.byKey(const Key('limpeza-sem-preco')), findsOneWidget);
    expect(find.text('Para ver o preço, entra ou cria conta.'), findsOneWidget);
    expect(find.text('Tentar de novo'), findsOneWidget);

    await t.tap(find.text('Continuar'));
    await t.pumpAndSettle();
    expect(find.text('Sem orçamento — verifica a ligação e tenta de novo.'),
        findsNothing);
    expect(find.text('Para ver o preço, entra ou cria conta.'), findsWidgets);
  });

  testWidgets('sem rede: a frase da ligação continua a aparecer', (t) async {
    await _abre(t, FalhaServidor.semRede);
    expect(find.text('Sem orçamento — verifica a ligação e tenta de novo.'),
        findsOneWidget);
  });

  test('a migração abre o preço da limpeza ao visitante', () {
    final sql = migracaoDaMissao('erros_visitante_abrir_ao_visitante');
    for (final assinatura in [
      'public.cleaning_quote(text, text, text, integer, text, text)',
      'public.cleaning_quote_at(text, text, text, integer, text, text, double precision, double precision)',
      'public.cleaning_qualidade_definicoes_ler()',
    ]) {
      expect(sql, contains('grant execute on function $assinatura to anon'),
          reason: 'falta abrir $assinatura ao visitante');
    }
  });
}
