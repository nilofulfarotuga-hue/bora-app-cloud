// whatsapp-voz (22/12/2026): texto -> voz humana da Google (Gemini TTS) para TODOS os áudios da Bora:
// notas de voz do WhatsApp (voz_wa.py) e chamadas da atendente (central.py na VPS). Uma voz só: VOZ, aqui em baixo.
// Só o servidor a chama (chave de servidor no cabeçalho apikey, ou a senha da central em x-voz-token). A chave da Google fica aqui e nunca sai.
// POST {acao:'vozes', lingua?} -> vozes da biblioteca para essa língua
// POST {acao:'falar', texto, voz?, estilo?, modelos?, guardar?} -> {ok, modelo, voz, ms, bytes, audio_b64 (WAV) | ficheiro}
// POST {acao:'fluxo', texto} -> som em contínuo, PCM 16 bits mono 8 kHz (telefone); começa a sair em menos de 1 s
// POST {acao:'medir', texto} -> faz o fluxo e devolve só os tempos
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
const senhasBoas = new Map<string, number>(); // senha já conferida: não se pergunta à base em cada frase (10 min)
async function daCentral(req: Request): Promise<boolean> {
  const senha = req.headers.get('x-voz-token') ?? '';
  if (senha.length < 32) return false;
  const hash = [...await resumo(senha)].map((b) => b.toString(16).padStart(2, '0')).join('');
  if ((senhasBoas.get(hash) ?? 0) > Date.now()) return true;
  const k = chavesServidor()[0];
  const r = await fetch(`${Deno.env.get('SUPABASE_URL')}/rest/v1/voz_ferramentas_tokens?select=hash&ativo=eq.true&hash=eq.${hash}`,
    { headers: { apikey: k, Authorization: `Bearer ${k}` }, signal: AbortSignal.timeout(5000) }).catch(() => null);
  const l = r?.ok ? await r.json().catch(() => []) : [];
  if (!Array.isArray(l) || l.length !== 1) return false;
  senhasBoas.set(hash, Date.now() + 600_000);
  return true;
}

// 24 kHz -> 8 kHz com filtro passa-baixo (sinc com janela, corte 3,6 kHz), sem perder amostras entre pedaços.
const FIR = (() => {
  const n = 63, fc = 3600 / 24000, h = new Float64Array(n);
  let soma = 0;
  for (let i = 0; i < n; i++) {
    const x = i - (n - 1) / 2;
    const sinc = x === 0 ? 2 * fc : Math.sin(2 * Math.PI * fc * x) / (Math.PI * x);
    h[i] = sinc * (0.54 - 0.46 * Math.cos((2 * Math.PI * i) / (n - 1)));
    soma += h[i];
  }
  return h.map((v) => v / soma);
})();
export function redutor() {
  let cauda = new Uint8Array(0);                       // byte solto entre pedaços
  let hist: number[] = new Array(FIR.length - 1).fill(0);
  return (b: Uint8Array): Uint8Array => {
    const junto = new Uint8Array(cauda.length + b.length);
    junto.set(cauda); junto.set(b, cauda.length);
    const pares = junto.length >> 1;
    cauda = junto.slice(pares * 2);
    const dv = new DataView(junto.buffer);
    const x = hist;
    for (let i = 0; i < pares; i++) x.push(dv.getInt16(i * 2, true));
    const fora: number[] = [];
    let i = 0;
    for (; i + FIR.length <= x.length; i += 3) {
      let v = 0;
      for (let k = 0; k < FIR.length; k++) v += FIR[k] * x[i + k];
      fora.push(Math.max(-32768, Math.min(32767, Math.round(v))));
    }
    hist = x.slice(i);
    const s = new DataView(new ArrayBuffer(fora.length * 2));
    fora.forEach((v, j) => s.setInt16(j * 2, v, true));
    return new Uint8Array(s.buffer);
  };
}

/** Abre o fluxo num modelo e espera pelo 1.º pedaço de som. Lança se falhar antes de sair som. */
async function abrirFluxo(modelo: string, texto: string, voz: string, estilo: string, chaveG: string) {
  const corte = new AbortController();
  const relogio = setTimeout(() => corte.abort(), 3000);
  const r = await fetch(`${G}/interactions`, {
    method: 'POST', headers: { 'Content-Type': 'application/json', 'x-goog-api-key': chaveG }, signal: corte.signal,
    body: JSON.stringify({
      model: modelo, stream: true,
      input: [{ type: 'user_input', content: [{ type: 'text', text: texto, annotations: [{ type: 'speech_metadata', style: estilo }] }] }],
      response_format: { type: 'audio', mime_type: 'audio/l16', sample_rate: 24000 },
      generation_config: { speech_config: [{ voice: voz }] },
    }),
  });
  if (!r.ok || !r.body) { clearTimeout(relogio); throw new Error(`${r.status} ${(await r.text()).slice(0, 160)}`); }
  const leitor = r.body.pipeThrough(new TextDecoderStream()).getReader();
  let resto = '';
  let mime = '';
  const reduzir = redutor();
  async function* pedacos() {
    while (true) {
      const { value, done } = await leitor.read();
      if (done) return;
      resto += value;
      let i: number;
      while ((i = resto.indexOf('\n')) >= 0) {
        const linha = resto.slice(0, i).trim();
        resto = resto.slice(i + 1);
        if (!linha.startsWith('data:')) continue;
        // deno-lint-ignore no-explicit-any
        let j: any;
        try { j = JSON.parse(linha.slice(5)); } catch { continue; }
        if (j?.error) throw new Error(String(j.error.message ?? 'erro').slice(0, 160));
        const d = j?.delta;                                    // só os pedaços: o evento final pode repetir o som todo
        if (d?.type === 'audio' && typeof d.data === 'string') {
          mime = String(d.mime_type ?? mime);
          const som = reduzir(Uint8Array.from(atob(d.data), (c) => c.charCodeAt(0)));
          if (som.length) yield som;
        }
      }
    }
  }
  const it = pedacos();
  const primeiro = await it.next();
  clearTimeout(relogio);
  if (primeiro.done || !primeiro.value?.length) throw new Error('sem som');
  return { primeiro: primeiro.value, it, mime: () => mime, parar: () => corte.abort() };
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
  if (!entra) entra = await daCentral(req);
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

  if (d.acao === 'fluxo' || d.acao === 'medir') {
    const t0 = Date.now();
    for (const modelo of modelos) {
      try {
        const f = await abrirFluxo(modelo, texto, voz, estilo, chaveG);
        const primeiroMs = Date.now() - t0;
        if (d.acao === 'medir') {
          let bytes = f.primeiro.length;
          let n = 1;
          for await (const p of f.it) { bytes += p.length; n++; }
          return json(200, { ok: true, modelo, voz, primeiro_ms: primeiroMs, total_ms: Date.now() - t0, bytes, pedacos: n, segundos: bytes / 16000, mime: f.mime(), falhas });
        }
        const corpo = new ReadableStream<Uint8Array>({
          start(c) { c.enqueue(f.primeiro); },
          async pull(c) {
            try {
              const p = await f.it.next();
              if (p.done) c.close(); else c.enqueue(p.value);
            } catch (e) { c.error(e); }
          },
          cancel() { f.parar(); },
        });
        return new Response(corpo, { status: 200, headers: { 'Content-Type': 'application/octet-stream', 'x-voz-modelo': modelo, 'x-voz-ms': String(primeiroMs) } });
      } catch (e) {
        falhas.push(`${modelo}: ${String(e).slice(0, 160)}`);
      }
    }
    return json(502, { ok: false, falhas });
  }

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
