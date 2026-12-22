// whatsapp-voz (22/12/2026): texto -> voz humana da Google (Gemini TTS) para as notas de voz do WhatsApp da Bora.
// Só o servidor a chama (chave de servidor no cabeçalho apikey). A chave da Google fica aqui e nunca sai.
// POST {acao:'vozes', lingua?} -> vozes da biblioteca para essa língua
// POST {acao:'falar', texto, voz?, estilo?, modelos?, guardar?} -> {ok, modelo, voz, ms, bytes, audio_b64 (WAV) | ficheiro}
// Texto até 900 caracteres. Se um modelo falha tenta o seguinte; se todos falham responde 502 e quem chama usa a reserva.
const G = 'https://generativelanguage.googleapis.com/v1beta';
const MODELOS = ['gemini-3.8-flash-lite-tts', 'gemini-3.8-flash-tts'];
const VOZ = 'pt-pt-assistant-1'; // rapariga portuguesa, 23 anos, atendimento, calorosa
const ESTILO = 'Português de Portugal, sotaque europeu natural. Uma rapariga simpática do atendimento a falar ao telefone com um cliente conhecido: calorosa, descontraída, ritmo de conversa, com pausas naturais. Nunca soa a leitura.';

function json(status: number, corpo: unknown) {
  return new Response(JSON.stringify(corpo), { status, headers: { 'Content-Type': 'application/json' } });
}
async function resumo(t: string) {
  return new Uint8Array(await crypto.subtle.digest('SHA-256', new TextEncoder().encode(t)));
}
async function iguais(a: string, b: string) {
  if (!a || !b) return false;
  const [x, y] = await Promise.all([resumo(a), resumo(b)]);
  let dif = 0;
  for (let i = 0; i < x.length; i++) dif |= x[i] ^ y[i];
  return dif === 0;
}
function chavesServidor(): string[] {
  let c: string[] = [];
  try { c = Object.values(JSON.parse(Deno.env.get('SUPABASE_SECRET_KEYS') ?? '{}')) as string[]; } catch { /* fica vazio */ }
  c.push(Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? '');
  return c.filter((v) => typeof v === 'string' && v.length > 20);
}
// O que se lê bem e não se diz: emojis, asteriscos, moradas de internet.
function paraDizer(t: string): string {
  return t.replace(/https?:\/\/\S+/g, 'o link que segue por escrito').replace(/[\p{Extended_Pictographic}\u{FE0F}\u{200D}\u{1F3FB}-\u{1F3FF}]/gu, '')
    .replace(/[*_~`]/g, '').replace(/(\d+),(\d{2})\s*€/g, (_m, e, c) => c === '00' ? `${e} euros` : `${e} euros e ${Number(c)}`)
    .replace(/(\d+)\s*€/g, '$1 euros').replace(/\s+/g, ' ').trim();
}
// deno-lint-ignore no-explicit-any
function acharAudio(o: any): { data: string; mime: string } | null {
  if (!o || typeof o !== 'object') return null;
  if (typeof o.data === 'string' && o.data.length > 1000) return { data: o.data, mime: String(o.mime_type ?? o.mimeType ?? '') };
  for (const v of Object.values(o)) { const r = acharAudio(v); if (r) return r; }
  return null;
}

Deno.serve(async (req: Request) => {
  if (req.method !== 'POST') return json(405, { ok: false });
  const servidor = chavesServidor();
  const dada = req.headers.get('apikey') ?? '';
  let entra = false;
  for (const c of servidor) if (await iguais(dada, c)) entra = true;
  if (!entra) return json(401, { ok: false, erro: 'só o servidor' });
  const chaveG = Deno.env.get('GEMINI_API_KEY') ?? '';
  if (!chaveG) return json(503, { ok: false, erro: 'sem chave da Google' });
  const cab = { 'Content-Type': 'application/json', 'x-goog-api-key': chaveG };
  const d = await req.json().catch(() => ({}));

  if (d.acao === 'vozes') {
    const p = new URLSearchParams({ language_code: String(d.lingua ?? 'pt-PT'), page_size: '50' });
    const r = await fetch(`${G}/voices?${p}`, { headers: cab });
    return json(200, { estado: r.status, corpo: JSON.stringify(await r.json().catch(() => ({}))).slice(0, 9000) });
  }

  const texto = paraDizer(String(d.texto ?? '')).slice(0, 900);
  if (!texto) return json(400, { ok: false, erro: 'falta texto' });
  const voz = String(d.voz ?? VOZ);
  const estilo = String(d.estilo ?? ESTILO).slice(0, 600);
  const modelos: string[] = Array.isArray(d.modelos) ? d.modelos.filter((m: string) => MODELOS.includes(m)) : MODELOS;
  const falhas: string[] = [];
  for (const modelo of modelos) {
    const t0 = Date.now();
    try {
      const r = await fetch(`${G}/interactions`, {
        method: 'POST', headers: cab, signal: AbortSignal.timeout(20000),
        body: JSON.stringify({
          model: modelo,
          input: [{ type: 'user_input', content: [{ type: 'text', text: texto, annotations: [{ type: 'speech_metadata', style: estilo }] }] }],
          response_format: { type: 'audio', mime_type: 'audio/wav' },
          generation_config: { speech_config: [{ voice: voz }] },
        }),
      });
      const j = await r.json().catch(() => ({}));
      const a = r.ok ? acharAudio(j) : null;
      if (!a) { falhas.push(`${modelo}: ${r.status} ${String(j?.error?.message ?? 'sem áudio').slice(0, 160)}`); continue; }
      const base = { ok: true, modelo, voz, dito: texto, ms: Date.now() - t0, bytes: Math.floor(a.data.length * 0.75), mime: a.mime, falhas };
      if (!d.guardar) return json(200, { ...base, audio_b64: a.data });
      const nome = `provas-voz/${String(d.guardar).replace(/[^a-z0-9-]/gi, '')}.wav`;
      const bin = Uint8Array.from(atob(a.data), (c) => c.charCodeAt(0));
      const s = await fetch(`${Deno.env.get('SUPABASE_URL')}/storage/v1/object/whatsapp-audios/${nome}`, {
        method: 'POST', headers: { apikey: servidor[0], Authorization: `Bearer ${servidor[0]}`, 'Content-Type': 'audio/wav', 'x-upsert': 'true' }, body: bin,
      });
      return json(200, { ...base, ficheiro: nome, guardado: s.status, nota: s.ok ? null : (await s.text()).slice(0, 200) });
    } catch (e) {
      falhas.push(`${modelo}: ${String(e).slice(0, 120)}`);
    }
  }
  return json(502, { ok: false, falhas });
});
