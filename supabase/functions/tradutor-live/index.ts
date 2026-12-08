// tradutor-live (08/12/2026, Claude.ai) — teste do tradutor em tempo real do Danilo.
// O navegador fala DIRETO com o Gemini Live (voz entra, voz sai); esta função só entrega um
// token de uso único (ephemeral token, válido 30 min, 1 sessão) para a chave GEMINI_API_KEY
// nunca sair do servidor. Ações: token | models (lista modelos Live) | selftest (abre uma sessão
// Live a partir do servidor para provar a configuração). Protegida por PIN (é um teste).
import 'jsr:@supabase/functions-js/edge-runtime.d.ts';

const KEY = Deno.env.get('GEMINI_API_KEY') ?? '';
const PIN = 'bora-tradutor-2612';
const G = 'https://generativelanguage.googleapis.com';
const WS = 'wss://generativelanguage.googleapis.com/ws/google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContentConstrained';
const CORS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'content-type, authorization, apikey, x-client-info',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};

function json(b: unknown, s = 200) {
  return new Response(JSON.stringify(b), { status: s, headers: { ...CORS, 'Content-Type': 'application/json' } });
}

async function criarToken(uses = 1, minutos = 30): Promise<string> {
  const agora = Date.now();
  const body = {
    uses,
    expireTime: new Date(agora + minutos * 60_000).toISOString(),
    newSessionExpireTime: new Date(agora + 2 * 60_000).toISOString(),
  };
  const r = await fetch(`${G}/v1beta/auth_tokens`, {
    method: 'POST',
    headers: { 'x-goog-api-key': KEY, 'Content-Type': 'application/json' },
    body: JSON.stringify(body),
  });
  const t = await r.text();
  if (!r.ok) throw new Error(`auth_tokens ${r.status}: ${t.slice(0, 500)}`);
  return JSON.parse(t).name as string;
}

async function listarModelos() {
  const out: unknown[] = [];
  let pageToken = '';
  for (let i = 0; i < 10; i++) {
    const r = await fetch(`${G}/v1beta/models?pageSize=1000${pageToken ? `&pageToken=${pageToken}` : ''}`, {
      headers: { 'x-goog-api-key': KEY },
    });
    const j = await r.json();
    // deno-lint-ignore no-explicit-any
    for (const m of (j.models ?? []) as any[]) {
      const met: string[] = m.supportedGenerationMethods ?? [];
      if (met.some((x) => /bidi/i.test(x))) out.push({ name: m.name, display: m.displayName, methods: met });
    }
    if (!j.nextPageToken) break;
    pageToken = j.nextPageToken;
  }
  return out;
}

// deno-lint-ignore no-explicit-any
function resumir(m: any) {
  return JSON.parse(JSON.stringify(m, (k, v) => (k === 'data' && typeof v === 'string' && v.length > 80 ? `<${v.length} b64>` : v)));
}

// deno-lint-ignore no-explicit-any
function selftest(setup: any, send: any[], waitMs: number): Promise<unknown> {
  return criarToken(1, 5).then((tok) => new Promise((resolve) => {
    const log: unknown[] = [];
    let audio = 0;
    let fim = false;
    const ws = new WebSocket(`${WS}?access_token=${encodeURIComponent(tok)}`);
    ws.binaryType = 'arraybuffer';
    const acabar = (motivo: string) => {
      if (fim) return;
      fim = true;
      try { ws.close(); } catch { /* */ }
      resolve({ motivo, chunks_audio: audio, log });
    };
    const timer = setTimeout(() => acabar('timeout'), waitMs);
    ws.onopen = () => ws.send(JSON.stringify({ setup }));
    ws.onmessage = (e) => {
      const txt = typeof e.data === 'string' ? e.data : new TextDecoder().decode(e.data as ArrayBuffer);
      // deno-lint-ignore no-explicit-any
      let m: any;
      try { m = JSON.parse(txt); } catch { log.push({ raw: txt.slice(0, 300) }); return; }
      // deno-lint-ignore no-explicit-any
      const partes = (m.serverContent?.modelTurn?.parts ?? []) as any[];
      const soAudio = partes.length > 0 && partes.every((p) => p.inlineData) && !m.serverContent?.outputTranscription && !m.serverContent?.inputTranscription;
      if (partes.some((p) => p.inlineData)) audio++;
      if (!soAudio || audio <= 1) { if (log.length < 80) log.push(resumir(m)); }
      if (m.setupComplete) for (const s of send) ws.send(JSON.stringify(s));
      if (m.serverContent?.turnComplete) { clearTimeout(timer); acabar('turnComplete'); }
    };
    ws.onerror = (e) => log.push({ erro: String((e as ErrorEvent)?.message ?? e) });
    ws.onclose = (e) => { clearTimeout(timer); acabar(`close ${e.code} ${e.reason}`); };
  }));
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: CORS });
  // deno-lint-ignore no-explicit-any
  let b: any = {};
  try { b = await req.json(); } catch { /* */ }
  if (b.pin !== PIN) return json({ error: 'pin' }, 403);
  if (!KEY) return json({ error: 'sem GEMINI_API_KEY' }, 500);
  try {
    if (b.action === 'token') return json({ token: await criarToken(1, 30) });
    if (b.action === 'models') return json({ models: await listarModelos() });
    if (b.action === 'selftest') return json(await selftest(b.setup, b.send ?? [], Math.min(Number(b.waitMs) || 20000, 55000)));
    return json({ error: 'action' }, 400);
  } catch (e) {
    return json({ error: String((e as Error)?.message ?? e) }, 500);
  }
});
