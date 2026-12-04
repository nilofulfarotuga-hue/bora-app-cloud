// =============================================================================
// viagem-tempos — tempos pela ESTRADA (Google, com trânsito) para a viagem do estafeta
// (missão viagem-varios-pedidos-2026-12-03, Bloco 1, regra 4 do Danilo: "nunca linha reta").
// =============================================================================
// Chamada pela app do estafeta (com a sessão dele) quando a viagem muda e, a andar, no
// máximo de 2 em 2 minutos. Passos:
//   1. viagem_do_estafeta() com a sessão do estafeta → troços sem tempo do Google
//      (tempos_em_falta: estafeta→paragem e paragem→paragem);
//   2. viagem_tempos_pode_pedir(estafeta) — trava de 2 min por estafeta (não gastar Google);
//   3. Distance Matrix do Google com departure_time=now (trânsito), um pedido por origem;
//      se a Matrix não responder, Directions troço a troço (a mesma credencial do servidor
//      que a places-proxy e a tvde-dest-change já usam);
//   4. viagem_tempos_gravar (servidor) e volta a pedir a viagem, já com os tempos reais.
// Não mexe em pedidos nem em valores. Sem Google, a viagem continua com a estimativa
// marcada tempo_estimado=true (a app mostra "~").
// =============================================================================
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';

const cors = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors, 'Content-Type': 'application/json' } });

const ler = (nome: string): string => Deno.env.get(nome) ?? '';

/** Credencial do servidor: 'backend-2026-10' → 'default' → variável antiga (como _shared/keys.ts). */
function credencialServidor(): string {
  try {
    const d = JSON.parse(ler('SUPABASE_SECRET_KEYS') || '{}');
    return d['backend-2026-10'] ?? d['default'] ?? ler('SUPABASE_SERVICE_ROLE_KEY');
  } catch {
    return ler('SUPABASE_SERVICE_ROLE_KEY');
  }
}

// deno-lint-ignore no-explicit-any
async function credencialGoogle(admin: any): Promise<string | null> {
  const doAmbiente = ler('GOOGLE_MAPS_SERVER_KEY');
  if (doAmbiente) return doAmbiente;
  const { data } = await admin.from('server_config').select('valor')
    .eq('chave', 'google_maps_server_key').maybeSingle();
  return data?.valor ? String(data.valor) : null;
}

type Ponto = [number, number];
type Par = { o: Ponto; oc: number; d: Ponto; segundos: number; metros: number | null };

/** Uma origem → vários destinos (Distance Matrix, com trânsito). null = a Matrix falhou. */
async function matriz(o: Ponto, ds: Ponto[], g: string): Promise<({ s: number; m: number } | null)[] | null> {
  const url = 'https://maps.googleapis.com/maps/api/distancematrix/json' +
    `?origins=${o[0]},${o[1]}&destinations=${ds.map((d) => `${d[0]},${d[1]}`).join('|')}` +
    `&mode=driving&departure_time=now&key=${g}`;
  const res = await fetch(url);
  if (!res.ok) return null;
  const j = await res.json().catch(() => null);
  if (j?.status !== 'OK') return null;
  // deno-lint-ignore no-explicit-any
  const els: any[] = j.rows?.[0]?.elements ?? [];
  return ds.map((_, i) => {
    const e = els[i];
    if (e?.status !== 'OK') return null;
    const s = Number(e.duration_in_traffic?.value ?? e.duration?.value);
    return Number.isFinite(s) ? { s, m: Number(e.distance?.value ?? 0) } : null;
  });
}

/** Um troço pelo Directions (reserva da Matrix). */
async function direcoes(o: Ponto, d: Ponto, g: string): Promise<{ s: number; m: number } | null> {
  const url = 'https://maps.googleapis.com/maps/api/directions/json' +
    `?origin=${o[0]},${o[1]}&destination=${d[0]},${d[1]}&mode=driving&departure_time=now&key=${g}`;
  const res = await fetch(url);
  if (!res.ok) return null;
  const j = await res.json().catch(() => null);
  if (j?.status !== 'OK') return null;
  const leg = j.routes?.[0]?.legs?.[0];
  const s = Number(leg?.duration_in_traffic?.value ?? leg?.duration?.value);
  return Number.isFinite(s) ? { s, m: Number(leg?.distance?.value ?? 0) } : null;
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: cors });
  const sessao = req.headers.get('Authorization') ?? '';
  if (!sessao.startsWith('Bearer ')) return json({ ok: false, erro: 'auth_required' }, 401);

  const projeto = ler('SUPABASE_URL');
  const utilizador = createClient(projeto, ler('SUPABASE_ANON_KEY'),
    { global: { headers: { Authorization: sessao } } });
  const admin = createClient(projeto, credencialServidor());

  const { data: v1, error } = await utilizador.rpc('viagem_do_estafeta');
  if (error || !v1?.ok) return json({ ok: false, erro: error?.message ?? v1?.erro ?? 'sem_viagem' });

  const faltam: { o: Ponto; oc: number; d: Ponto }[] = (v1.tempos_em_falta ?? []).slice(0, 12);
  if (faltam.length === 0) return json({ ...v1, google: 'nada_a_pedir' });

  const { data: pode, error: e2 } = await admin.rpc('viagem_tempos_pode_pedir', { p_driver: v1.driver_uid });
  if (e2) return json({ ...v1, google: 'erro', detalhe: e2.message });
  if (pode !== true) return json({ ...v1, google: 'cedo' });

  const g = await credencialGoogle(admin);
  if (!g) return json({ ...v1, google: 'sem_credencial' });

  // Um pedido à Matrix por origem (só se paga o que falta).
  const porOrigem = new Map<string, { o: Ponto; oc: number; ds: Ponto[] }>();
  for (const f of faltam) {
    const k = `${f.o[0]},${f.o[1]},${f.oc}`;
    const grupo = porOrigem.get(k) ?? { o: f.o, oc: f.oc, ds: [] };
    grupo.ds.push(f.d);
    porOrigem.set(k, grupo);
  }
  const pares: Par[] = [];
  let fonte = 'matrix';
  for (const grupo of porOrigem.values()) {
    let r = await matriz(grupo.o, grupo.ds, g).catch(() => null);
    if (!r) {
      fonte = 'directions';
      r = await Promise.all(grupo.ds.map((d) => direcoes(grupo.o, d, g).catch(() => null)));
    }
    grupo.ds.forEach((d, i) => {
      const x = r?.[i];
      if (x) pares.push({ o: grupo.o, oc: grupo.oc, d, segundos: Math.round(x.s), metros: Math.round(x.m) });
    });
  }
  if (pares.length > 0) {
    const { error: e3 } = await admin.rpc('viagem_tempos_gravar', { p_pares: pares });
    if (e3) return json({ ...v1, google: 'erro_gravar', detalhe: e3.message });
  }
  const { data: v2 } = await utilizador.rpc('viagem_do_estafeta');
  return json({ ...(v2?.ok ? v2 : v1), google: pares.length > 0 ? fonte : 'sem_resposta', pares: pares.length });
});
