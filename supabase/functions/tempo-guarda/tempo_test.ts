// deno test supabase/functions/tempo-guarda/tempo_test.ts
import { assert, assertEquals } from 'https://deno.land/std@0.224.0/assert/mod.ts';
import { codigoMolhado, GUARDA, lerTempo, urlDoTempo } from './tempo.ts';

Deno.test('lê uma resposta normal: graus com uma casa, sem chuva', () => {
  const t = lerTempo({ current: { time: '2026-12-05T13:00', temperature_2m: 7.26, precipitation: 0, weather_code: 3 } });
  assertEquals(t, { temperatura: 7.3, chuva: false, codigo: 3 });
});

Deno.test('chove quando a fonte mede precipitação, mesmo com código de céu nublado', () => {
  const t = lerTempo({ current: { temperature_2m: 9, precipitation: 0.4, weather_code: 3 } });
  assertEquals(t?.chuva, true);
});

Deno.test('chove pelo código, mesmo sem precipitação medida', () => {
  assertEquals(lerTempo({ current: { temperature_2m: 5, precipitation: 0, weather_code: 61 } })?.chuva, true);
  assertEquals(lerTempo({ current: { temperature_2m: -1, weather_code: 73 } })?.chuva, true, 'neve também puxa pratos quentes');
});

Deno.test('códigos: chuvisco, chuva, neve, aguaceiros e trovoada contam; nevoeiro e nuvens não', () => {
  for (const c of [51, 55, 57, 61, 65, 67, 71, 77, 80, 82, 85, 86, 95, 96, 99]) assert(codigoMolhado(c), `código ${c}`);
  for (const c of [0, 1, 2, 3, 45, 48, 50, 68, 70, 78, 79, 87, 94, 100]) assert(!codigoMolhado(c), `código ${c}`);
  assert(!codigoMolhado(null));
});

Deno.test('sem código, vale só a precipitação', () => {
  assertEquals(lerTempo({ current: { temperature_2m: 30.04 } }), { temperatura: 30, chuva: false, codigo: null });
});

Deno.test('resposta em que não se pode confiar devolve null (não se grava nada)', () => {
  assertEquals(lerTempo(null), null);
  assertEquals(lerTempo('erro'), null);
  assertEquals(lerTempo({}), null);
  assertEquals(lerTempo({ current: null }), null);
  assertEquals(lerTempo({ current: { precipitation: 1, weather_code: 61 } }), null, 'sem temperatura');
  assertEquals(lerTempo({ current: { temperature_2m: '7' } }), null, 'temperatura em texto');
  assertEquals(lerTempo({ current: { temperature_2m: Number.NaN } }), null);
  assertEquals(lerTempo({ current: { temperature_2m: 75 } }), null, 'temperatura impossível');
  assertEquals(lerTempo({ current: { temperature_2m: -60 } }), null, 'temperatura impossível');
  assertEquals(lerTempo({ error: true, reason: 'x' }), null);
});

Deno.test('o pedido à fonte leva só o centro da Guarda, nada de pessoas', () => {
  const u = new URL(urlDoTempo());
  assertEquals(u.hostname, 'api.open-meteo.com');
  assertEquals(u.searchParams.get('latitude'), String(GUARDA.latitude));
  assertEquals(u.searchParams.get('longitude'), String(GUARDA.longitude));
  assertEquals(u.searchParams.get('current'), 'temperature_2m,precipitation,weather_code');
  assertEquals([...u.searchParams.keys()].sort(), ['current', 'latitude', 'longitude', 'timezone']);
});
