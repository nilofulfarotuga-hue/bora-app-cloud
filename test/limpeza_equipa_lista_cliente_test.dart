// Limpeza em equipa — o que o cliente vê na lista (B4 da missão
// fechar-pendentes-2026-12-03; reportado em relatorios/limpeza-longe-equipa.md
// a 19/11 e nunca corrigido).
//
// O cron _cleaning_cron_expire_no_cleaner cancela à hora marcada cada vaga sem
// profissional. Se cair a vaga 1 e a vaga 2 tiver profissional, a equipa vai
// trabalhar — mas a lista mostrava a vaga 1: "Cancelada — sem profissional".
import 'package:bora_app/models/cleaning_models.dart';
import 'package:flutter_test/flutter_test.dart';

CleaningBooking _vaga(String id,
        {String? grupo, int slot = 1, String status = 'accepted', String hora = '2026-12-05T09:00:00Z'}) =>
    CleaningBooking.fromSupabase({
      'id': id,
      'client_user_id': 'u1',
      'scheduled_at': hora,
      'status': status,
      'total_cents': slot == 1 ? 15400 : 0,
      if (grupo != null) 'team_group_id': grupo,
      if (grupo != null) 'team_size': 2,
      if (grupo != null) 'team_total_cents': 15400,
      'team_slot': slot,
    });

void main() {
  test('equipa normal: uma linha só, a vaga 1', () {
    final lista = reservasParaListaDoCliente([
      _vaga('v1', grupo: 'g'),
      _vaga('v2', grupo: 'g', slot: 2),
      _vaga('sozinha', hora: '2026-12-04T09:00:00Z'),
    ]);
    expect(lista.map((b) => b.id), ['v1', 'sozinha']);
  });

  test('vaga 1 caiu sem profissional e a vaga 2 tem: a linha é a vaga 2, ativa',
      () {
    final lista = reservasParaListaDoCliente([
      _vaga('v1', grupo: 'g', status: 'cancelled_no_cleaner'),
      _vaga('v2', grupo: 'g', slot: 2, status: 'accepted'),
    ]);
    expect(lista.map((b) => b.id), ['v2']);
    expect(lista.single.status.isActive, isTrue);
    expect(lista.single.clientTotalCents, 15400,
        reason: 'o cliente continua a ver o total da equipa');
  });

  test('todas as vagas caíram: fica a vaga 1, cancelada', () {
    final lista = reservasParaListaDoCliente([
      _vaga('v1', grupo: 'g', status: 'cancelled_no_cleaner'),
      _vaga('v2', grupo: 'g', slot: 2, status: 'cancelled_no_cleaner'),
    ]);
    expect(lista.map((b) => b.id), ['v1']);
  });

  test('o cliente cancelou a equipa: fica a vaga 1 (não se troca)', () {
    final lista = reservasParaListaDoCliente([
      _vaga('v1', grupo: 'g', status: 'cancelled_client'),
      _vaga('v2', grupo: 'g', slot: 2, status: 'accepted'),
    ]);
    expect(lista.map((b) => b.id), ['v1']);
  });
}
