import 'package:bora_app/services/definicoes_cache.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// [servidor-leve · 07/12/2026] A app não pede a mesma definição várias vezes:
/// menos de metade das chamadas de `get_setting` por utilizador.
void main() {
  late DateTime agora;

  setUp(() {
    agora = DateTime.utc(2026, 12, 7, 10);
    DefinicoesCache.relogio = () => agora;
    DefinicoesCache.esquecerTudo();
    DefinicoesCache.pedidosAoServidor = 0;
  });

  test('a mesma chave 10 vezes em 5 min: 1 pedido ao servidor', () async {
    var chamadas = 0;
    for (var i = 0; i < 10; i++) {
      final v = await DefinicoesCache.ler('tvde_max_stops', () async {
        chamadas++;
        return 2;
      });
      expect(v, 2);
      agora = agora.add(const Duration(seconds: 20));
    }
    expect(chamadas, 1);
  });

  test('passados 5 min relê', () async {
    var chamadas = 0;
    Future<dynamic> carregar() async => ++chamadas;
    expect(await DefinicoesCache.ler('k_validade', carregar), 1);
    agora = agora.add(const Duration(minutes: 5, seconds: 1));
    expect(await DefinicoesCache.ler('k_validade', carregar), 2);
  });

  test('dois ecrãs ao mesmo tempo partilham um só pedido', () async {
    var chamadas = 0;
    Future<dynamic> carregar() async {
      chamadas++;
      await Future<void>.delayed(const Duration(milliseconds: 5));
      return 'x';
    }

    final r = await Future.wait([
      DefinicoesCache.ler('k_par', carregar),
      DefinicoesCache.ler('k_par', carregar),
      DefinicoesCache.ler('k_par', carregar),
    ]);
    expect(r, ['x', 'x', 'x']);
    expect(chamadas, 1);
  });

  test('um erro não fica guardado', () async {
    var chamadas = 0;
    Future<dynamic> carregar() async {
      chamadas++;
      if (chamadas == 1) throw Exception('sem rede');
      return 7;
    }

    await expectLater(DefinicoesCache.ler('k_erro', carregar), throwsException);
    expect(await DefinicoesCache.ler('k_erro', carregar), 7);
    expect(chamadas, 2);
  });

  test('null (chave inexistente) também fica guardado', () async {
    var chamadas = 0;
    Future<dynamic> carregar() async {
      chamadas++;
      return null;
    }

    expect(await DefinicoesCache.ler('k_null', carregar), isNull);
    expect(await DefinicoesCache.ler('k_null', carregar), isNull);
    expect(chamadas, 1);
  });

  test('chaves de dinheiro vão SEMPRE ao servidor', () async {
    for (final k in [
      'tvde_extra_per_km_cents',
      'tvde_stop_fee_cents',
      'cleaning_stripe_enabled',
      'tvde_card_payments_enabled',
      'tips_enabled',
      'token_value_cents_x100',
      'cancel_fee_before_dispatch_cents',
    ]) {
      expect(DefinicoesCache.chaveDeDinheiro(k), isTrue, reason: k);
      var chamadas = 0;
      Future<dynamic> carregar() async => ++chamadas;
      await DefinicoesCache.ler(k, carregar);
      await DefinicoesCache.ler(k, carregar);
      expect(chamadas, 2, reason: k);
    }
    for (final k in [
      'tvde_max_stops',
      'map_route_line_width',
      'dispatch_gps_fresh_seconds',
      'visitantes_sem_conta',
      'appointment_max_advance_days',
    ]) {
      expect(DefinicoesCache.chaveDeDinheiro(k), isFalse, reason: k);
    }
  });

  testWidgets('a app voltar ao primeiro plano esquece tudo e relê',
      (t) async {
    DefinicoesCache.instalarRelerAoVoltar();
    var chamadas = 0;
    Future<dynamic> carregar() async => ++chamadas;
    await t.runAsync(() => DefinicoesCache.ler('k_volta', carregar));
    await t.runAsync(() => DefinicoesCache.ler('k_volta', carregar));
    expect(chamadas, 1);
    // ignore: invalid_use_of_protected_member
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    // ignore: invalid_use_of_protected_member
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.runAsync(() => DefinicoesCache.ler('k_volta', carregar));
    expect(chamadas, 2);
  });

  test('simulação de uma sessão: menos de metade dos pedidos', () async {
    // Um estafeta abre 6 ecrãs em 10 min, cada um lê as mesmas 8 chaves.
    const chaves = [
      'tvde_nav_zoom',
      'tvde_nav_tilt',
      'tvde_nav_offroute_meters',
      'tvde_nav_offroute_fixes',
      'tvde_nav_reroute_min_seconds',
      'tvde_nav_camera_follow_ms',
      'map_route_line_width',
      'tvde_ride_gps_interval_seconds',
    ];
    var antes = 0;
    for (var ecra = 0; ecra < 6; ecra++) {
      for (final k in chaves) {
        antes++;
        await DefinicoesCache.ler(k, () async => 1);
      }
      agora = agora.add(const Duration(minutes: 2));
    }
    expect(DefinicoesCache.pedidosAoServidor, lessThan(antes / 2));
  });
}
