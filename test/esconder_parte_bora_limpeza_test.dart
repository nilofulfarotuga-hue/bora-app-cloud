// Missão esconder-parte-bora-limpeza-2026-12-15 (ordem do Danilo, 15/12/2026 16:13):
// a parte da Bora (bora_fee_cents) e o ganho da profissional (cleaner_earnings_cents) deixam de
// sair das funções de preço da limpeza que a app chama. As reservas continuam a usar a conta
// inteira através das funções internas.
import 'dart:io';

import 'package:bora_app/models/cleaning_models.dart';
import 'package:flutter_test/flutter_test.dart';

String _migracao() {
  final f = Directory('supabase/migrations')
      .listSync()
      .whereType<File>()
      .firstWhere(
        (f) => RegExp(r'\d{14}_esconder_parte_bora_limpeza\.sql$').hasMatch(f.path),
        orElse: () => throw StateError('migração esconder_parte_bora_limpeza em falta'),
      );
  return f.readAsStringSync();
}

void main() {
  test('a app lê o preço da equipa sem precisar da parte da Bora', () {
    // Resposta real de cleaning_quote_team como authenticated depois da migração (15/12/2026).
    final q = CleaningQuote.fromJson(const {
      'shares': [
        {'slot': 1, 'share_cents': 4470, 'products_cents': 150, 'travel_fee_cents': 0},
        {'slot': 2, 'share_cents': 4470, 'products_cents': 150, 'travel_fee_cents': 0},
      ],
      'team_size': 2,
      'base_cents': 4800,
      'out_of_area': false,
      'total_cents': 8940,
      'duration_min': 240,
      'max_distance_km': 32,
      'travel_fee_cents': 0,
      'products_fee_cents': 300,
      'travel_distance_km': 6.9,
      'type_surcharge_cents': 0,
      'recurring_discount_cents': 480,
    });
    expect(q.totalCents, 8940);
    expect(q.teamSize, 2);
    expect(q.shares.map((s) => s.shareCents), [4470, 4470]);
    expect(q.recurringDiscountCents, 480);
  });

  group('migração esconder_parte_bora_limpeza', () {
    test('as contas internas ficam fechadas a anon e authenticated', () {
      final sql = _migracao();
      for (final f in ['_cleaning_quote_calc(', '_cleaning_quote_at_calc(', '_cleaning_quote_team_calc(']) {
        expect(
          RegExp('REVOKE ALL ON FUNCTION public\\.${RegExp.escape(f)}[^;]*FROM PUBLIC, anon, authenticated;')
              .hasMatch(sql),
          isTrue,
          reason: '$f tem de ficar fechada',
        );
      }
    });

    test('as reservas passam a usar as contas internas', () {
      final sql = _migracao();
      expect(sql, contains("'public.cleaning_quote_team(', 'public._cleaning_quote_team_calc(', 1, 'create_cleaning_booking'"));
      expect(sql, contains("'public.cleaning_quote_at(', 'public._cleaning_quote_at_calc(', 1, 'create_cleaning_booking_antes_equipa_20261119'"));
      expect(sql, contains("'public.cleaning_quote_team(', 'public._cleaning_quote_team_calc(', 1, 'generate_recurring_bookings'"));
    });

    test('as 3 públicas tiram bora_fee_cents e cleaner_earnings_cents, também dentro de shares', () {
      final sql = _migracao();
      for (final f in ['cleaning_quote', 'cleaning_quote_at', 'cleaning_quote_team']) {
        final corpo = RegExp(
          'CREATE OR REPLACE FUNCTION public\\.$f\\([^\$]*\\\$\\\$([^\$]*)\\\$\\\$',
        ).firstMatch(sql);
        expect(corpo, isNotNull, reason: 'falta a pública $f');
        expect(corpo!.group(1), contains('_cleaning_quote_sem_parte_bora('));
        expect(corpo.group(1), contains('public._${f}_calc('));
      }
      expect(sql, contains("p_q - 'bora_fee_cents' - 'cleaner_earnings_cents'"));
      expect(sql, contains("e.s - 'bora_fee_cents' - 'cleaner_earnings_cents'"));
    });

    test('permissões das públicas ficam como estavam (team só para quem tem conta)', () {
      final sql = _migracao();
      expect(sql, contains('cleaning_quote(text,text,text,integer,text,text) TO anon, authenticated'));
      expect(sql, contains('cleaning_quote_at(text,text,text,integer,text,text,double precision,double precision) TO anon, authenticated'));
      expect(sql, contains('cleaning_quote_team(text,text,text,integer,text,text,double precision,double precision,integer) TO authenticated, service_role'));
      expect(sql, isNot(contains('cleaning_quote_team(text,text,text,integer,text,text,double precision,double precision,integer) TO anon')));
    });
  });
}
