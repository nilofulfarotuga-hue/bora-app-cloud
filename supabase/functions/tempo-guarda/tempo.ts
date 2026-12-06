// Página inicial viva (nota-90 B10, 05/12/2026) — a parte pura da leitura do tempo na Guarda.
// Sem rede e sem Deno: só transforma a resposta da fonte no que se guarda em
// public.inicio_vivo_tempo. Testes: deno test supabase/functions/tempo-guarda/tempo_test.ts

/** Centro da Guarda. É a única coisa que se manda à fonte: nada de pessoas nem de pedidos. */
export const GUARDA = { latitude: 40.5373, longitude: -7.2658 };

export const FONTE = 'open-meteo';

/** O que se guarda: graus com uma casa decimal, se chove (ou neva), e o código da fonte. */
export type TempoLido = { temperatura: number; chuva: boolean; codigo: number | null };

/** Endereço da leitura "agora" (fonte pública, sem chave). */
export function urlDoTempo(): string {
  const p = new URLSearchParams({
    latitude: String(GUARDA.latitude),
    longitude: String(GUARDA.longitude),
    current: 'temperature_2m,precipitation,weather_code',
    timezone: 'Europe/Lisbon',
  });
  return `https://api.open-meteo.com/v1/forecast?${p.toString()}`;
}

/**
 * Códigos WMO que contam como "está a cair água": chuvisco (51-57), chuva (61-67),
 * neve (71-77), aguaceiros (80-86) e trovoada (95-99). Nevoeiro e céu nublado não contam.
 */
export function codigoMolhado(codigo: number | null): boolean {
  if (codigo === null) return false;
  return (codigo >= 51 && codigo <= 67) || (codigo >= 71 && codigo <= 77) ||
    (codigo >= 80 && codigo <= 86) || (codigo >= 95 && codigo <= 99);
}

function numero(v: unknown): number | null {
  return typeof v === 'number' && Number.isFinite(v) ? v : null;
}

/**
 * Lê a resposta da fonte. Devolve null quando não dá para confiar (sem temperatura, ou uma
 * temperatura impossível): nesse caso NÃO se grava nada e a página segue sem a parte do tempo.
 */
export function lerTempo(resposta: unknown): TempoLido | null {
  if (!resposta || typeof resposta !== 'object') return null;
  const agora = (resposta as { current?: unknown }).current;
  if (!agora || typeof agora !== 'object') return null;
  const c = agora as Record<string, unknown>;
  const graus = numero(c.temperature_2m);
  if (graus === null || graus < -40 || graus > 60) return null;
  const bruto = numero(c.weather_code);
  const codigo = bruto === null ? null : Math.trunc(bruto);
  const precipitacao = numero(c.precipitation) ?? 0;
  return {
    temperatura: Math.round(graus * 10) / 10,
    chuva: precipitacao > 0 || codigoMolhado(codigo),
    codigo,
  };
}
