// professora-live (08/12/2026, missão professora-bora-2026-12-08) — servidor da Professora Bora v1.
// O navegador fala DIRETO com o Gemini Live (voz entra, voz sai). Esta função:
//  - identifica o aparelho pelo código aleatório que o navegador guarda (aqui só passa o sha256);
//  - só entrega um token de uso único do Gemini se o aparelho ainda tiver minutos hoje, se o teto
//    global do dia não foi atingido e se a professora está ligada no painel (tudo em SQL, professora_*);
//  - o token só serve para o modelo da professora e morre com o tempo que resta (a chave do Gemini
//    nunca sai do servidor);
//  - guarda perfil e progresso no Supabase e liga o progresso a um número de telefone + código.
// Ações: entrar | token | pulso | guardar | telefone_ligar | telefone_entrar | selftest.
// Não substitui a tradutor-live (o tradutor continua a usar essa).
import 'jsr:@supabase/functions-js/edge-runtime.d.ts';

const ambiente = (n: string) => Deno.env.get(n) ?? '';
const MODELO = 'models/gemini-4-live';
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

async function sha256(txt: string): Promise<string> {
  const d = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(txt));
  return [...new Uint8Array(d)].map((x) => x.toString(16).padStart(2, '0')).join('');
}

// deno-lint-ignore no-explicit-any
async function rpc(nome: string, args: Record<string, unknown>): Promise<any> {
  const servico = ambiente('SUPABASE_SERVICE_ROLE_KEY');
  const r = await fetch(`${ambiente('SUPABASE_URL')}/rest/v1/rpc/${nome}`, {
    method: 'POST',
    headers: { apikey: servico, Authorization: `Bearer ${servico}`, 'Content-Type': 'application/json' },
    body: JSON.stringify(args),
  });
  const t = await r.text();
  if (!r.ok) throw new Error(`${nome} ${r.status}: ${t.slice(0, 300)}`);
  return JSON.parse(t);
}

async function criarToken(segundos: number): Promise<string> {
  const agora = Date.now();
  const body = {
    uses: 1,
    // o token (e a ligação que ele abre) acaba quando acaba o tempo que resta hoje (+1 min de folga para o resumo)
    expireTime: new Date(agora + (segundos + 60) * 1000).toISOString(),
    newSessionExpireTime: new Date(agora + 2 * 60_000).toISOString(),
    // só abre o modelo da professora, em áudio; o resto (instrução, voz, ferramentas) vem da página
    bidiGenerateContentSetup: { model: MODELO, generationConfig: { responseModalities: ['AUDIO'] } },
    fieldMask: 'model,generationConfig.responseModalities',
  };
  const r = await fetch(`${G}/v1alpha/auth_tokens`, {
    method: 'POST',
    headers: { 'x-goog-api-key': ambiente('GEMINI_API_KEY'), 'Content-Type': 'application/json' },
    body: JSON.stringify(body),
  });
  const t = await r.text();
  if (!r.ok) throw new Error(`auth_tokens ${r.status}: ${t.slice(0, 500)}`);
  return JSON.parse(t).name as string;
}

// deno-lint-ignore no-explicit-any
function resumir(m: any) {
  return JSON.parse(JSON.stringify(m, (k, v) => (k === 'data' && typeof v === 'string' && v.length > 80 ? `<${v.length} b64>` : v)));
}

// Abre uma ligação Live a partir do servidor com um token igual ao da página (prova de ponta a ponta).
// deno-lint-ignore no-explicit-any
function selftest(tok: string, setup: any, send: any[], waitMs: number): Promise<unknown> {
  return new Promise((resolve) => {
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
      if (!soAudio || audio <= 1) { if (log.length < 120) log.push(resumir(m)); }
      if (m.setupComplete) for (const s of send) ws.send(JSON.stringify(s));
      // ferramentas: responde ok para a conversa continuar, como a página faz
      if (m.toolCall?.functionCalls?.length) {
        // deno-lint-ignore no-explicit-any
        const resp = m.toolCall.functionCalls.map((c: any) => ({ id: c.id, name: c.name, response: { result: 'ok' } }));
        ws.send(JSON.stringify({ toolResponse: { functionResponses: resp } }));
      }
      if (m.serverContent?.turnComplete) { clearTimeout(timer); acabar('turnComplete'); }
    };
    ws.onerror = (e) => log.push({ erro: String((e as ErrorEvent)?.message ?? e) });
    ws.onclose = (e) => { clearTimeout(timer); acabar(`close ${e.code} ${e.reason}`); };
  });
}

const soDigitos = (s: unknown) => String(s ?? '').replace(/\D/g, '');

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: CORS });
  if (req.method !== 'POST') return json({ error: 'metodo' }, 405);
  const corpo = await req.text();
  if (corpo.length > 400_000) return json({ error: 'grande' }, 413);
  // deno-lint-ignore no-explicit-any
  let b: any = {};
  try { b = JSON.parse(corpo); } catch { /* */ }
  const ip = (req.headers.get('cf-connecting-ip') || req.headers.get('x-forwarded-for') || '').split(',')[0].trim() || null;
  const aparelhoTxt = String(b.aparelho ?? '');
  if (!/^[0-9a-f]{32,64}$/.test(aparelhoTxt)) return json({ ok: false, motivo: 'aparelho' }, 400);
  const aparelho = await sha256(`professora:${aparelhoTxt}`);
  try {
    switch (b.action) {
      case 'entrar':
        return json(await rpc('professora_entrar', { p_aparelho: aparelho, p_ip: ip }));
      case 'token':
      case 'selftest': {
        if (!ambiente('GEMINI_API_KEY')) return json({ ok: false, motivo: 'servidor' }, 500);
        const s = await rpc('professora_pedir_sessao', { p_aparelho: aparelho, p_ip: ip });
        if (!s.ok) return json(s);
        const tok = await criarToken(Number(s.sessao_segundos) || 60);
        if (b.action === 'token') return json({ ...s, token: tok });
        const resultado = await selftest(tok, { model: MODELO, ...(b.setup ?? {}) }, Array.isArray(b.send) ? b.send : [], Math.min(Number(b.waitMs) || 20000, 55000));
        // o teste conta o tempo que usou, como uma aula a sério
        await rpc('professora_pulso', { p_aparelho: aparelho, p_sessao: s.sessao, p_segundos: Math.ceil((Number(b.waitMs) || 20000) / 1000) });
        return json({ ...s, resultado });
      }
      case 'pulso':
        return json(await rpc('professora_pulso', { p_aparelho: aparelho, p_sessao: String(b.sessao ?? ''), p_segundos: Math.round(Number(b.segundos) || 0) }));
      case 'guardar':
        return json(await rpc('professora_guardar', { p_aparelho: aparelho, p_perfil: b.perfil ?? null, p_progresso: b.progresso ?? null }));
      case 'telefone_ligar':
      case 'telefone_entrar': {
        const tel = soDigitos(b.telefone), cod = soDigitos(b.codigo);
        if (tel.length < 9 || tel.length > 15 || cod.length !== 4) return json({ ok: false, motivo: 'formato' });
        const telHash = await sha256(`professora-tel:${tel.slice(-9)}`);
        const codHash = await sha256(`professora-cod:${tel.slice(-9)}:${cod}`);
        if (b.action === 'telefone_ligar') return json(await rpc('professora_ligar_telefone', { p_aparelho: aparelho, p_tel: telHash, p_codigo: codHash }));
        return json(await rpc('professora_entrar_telefone', { p_aparelho: aparelho, p_tel: telHash, p_codigo: codHash, p_ip: ip }));
      }
      default:
        return json({ ok: false, motivo: 'action' }, 400);
    }
  } catch (e) {
    console.error('professora-live', String((e as Error)?.message ?? e));
    return json({ ok: false, motivo: 'servidor', detalhe: String((e as Error)?.message ?? e).slice(0, 300) }, 500);
  }
});
