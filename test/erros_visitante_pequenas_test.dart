// Missão erros-visitante-2026-12-15, ponto 5 (as pequenas).
//
// Cada teste falha no código de antes e passa no de agora:
//  - Enviar encomenda: oferecia "Guarda, Portugal" como morada de recolha
//    (inventada) e depois recusava-a por não ter coordenadas.
//  - Aviso do telemóvel cortado em Criar conta (errorMaxLines = 1 de fábrica).
//  - Botões "Agendar" e "Jantar" em turquesa: o tema herdava o
//    secondaryContainer de fábrica (0xFF03DAC6).
//  - 401 a visitante em destaques_ativos e texto_pede_maior_18.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bora_app/config/app_theme.dart';
import 'package:bora_app/config/bora_tema.dart';
import 'package:bora_app/utils/contact_validators.dart';

const _turquesaDeFabrica = Color(0xFF03DAC6);
const _roxoDeFabrica = Color(0xFF6200EE);

File _migracaoDaMissao() {
  final re = RegExp(r'^\d{14}_erros_visitante_abrir_ao_visitante\.sql$');
  final achados = Directory('supabase/migrations')
      .listSync()
      .whereType<File>()
      .where((f) => re.hasMatch(f.uri.pathSegments.last))
      .toList();
  expect(achados, hasLength(1), reason: 'a migração da missão tem de existir uma vez');
  return achados.single;
}

void main() {
  group('Enviar encomenda — sem morada inventada', () {
    final fonte = File('lib/screens/send_package_form_screen.dart').readAsStringSync();

    test('não escreve "Guarda, Portugal" no campo de recolha', () {
      expect(fonte.contains("'Guarda, Portugal'"), isFalse,
          reason: 'a morada inventada era oferecida e depois recusada');
    });

    test('recolha e entrega só aceitam morada escolhida da lista (com coordenadas)', () {
      expect('exigirCoordenadas: true'.allMatches(fonte).length, 2);
    });
  });

  group('Aviso do telemóvel não fica cortado', () {
    final aviso = validarTelemovelPt('123');

    test('o aviso é comprido (precisa de mais de uma linha)', () {
      expect(aviso, isNotNull);
      expect(aviso!.length, greaterThan(40));
    });

    for (final entrada in <String, ThemeData>{
      'tema v1 (AppTheme)': AppTheme.lightTheme,
      'tema v2 claro': temaDados(BoraTema.v2Claro),
      'tema v2 escuro': temaDados(BoraTema.v2Escuro),
    }.entries) {
      test('${entrada.key}: avisos de campo com várias linhas', () {
        final max = entrada.value.inputDecorationTheme.errorMaxLines;
        expect(max, isNotNull);
        expect(max!, greaterThanOrEqualTo(2));
      });
    }

    testWidgets('em Criar conta o aviso aparece inteiro, sem reticências', (tester) async {
      tester.view.physicalSize = const Size(360 * 3, 800 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final chave = GlobalKey<FormFieldState<String>>();
      await tester.pumpWidget(MaterialApp(
        theme: temaDados(BoraTema.v2Claro),
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: TextFormField(
              key: chave,
              initialValue: '123',
              decoration: const InputDecoration(labelText: 'Telemóvel'),
              validator: validarTelemovelPt,
            ),
          ),
        ),
      ));
      chave.currentState!.validate();
      await tester.pump();
      final texto = tester.widget<Text>(find.text(aviso!));
      expect(texto.maxLines ?? 99, greaterThanOrEqualTo(2));
      final linhas = tester.renderObject<RenderParagraph>(find.text(aviso)).didExceedMaxLines;
      expect(linhas, isFalse, reason: 'o aviso não pode ser cortado');
    });
  });

  group('Botões de escolha nas cores da marca, nunca turquesa', () {
    for (final entrada in <String, ThemeData>{
      'tema v1 (AppTheme)': AppTheme.lightTheme,
      'tema v2 claro': temaDados(BoraTema.v2Claro),
      'tema v2 escuro': temaDados(BoraTema.v2Escuro),
    }.entries) {
      test('${entrada.key}: secondaryContainer não é o turquesa de fábrica', () {
        final c = entrada.value.colorScheme;
        expect(c.secondaryContainer, isNot(_turquesaDeFabrica));
        expect(c.primaryContainer, isNot(_roxoDeFabrica));
        expect(c.tertiary, isNot(_turquesaDeFabrica));
      });
    }
  });

  group('Visitante sem 401 em destaques e aviso +18', () {
    for (final funcao in ['destaques_ativos', 'texto_pede_maior_18']) {
      test('$funcao aberta a anon', () {
        final sql = _migracaoDaMissao().readAsStringSync().toLowerCase();
        expect(
          RegExp('grant execute on function public\\.$funcao\\([^)]*\\)\\s+to\\s+anon').hasMatch(sql),
          isTrue,
        );
      });
    }
  });
}
