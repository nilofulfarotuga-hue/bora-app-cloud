// ferramentas (08/12/2026, missão ferramentas-bora-2026-12-08) — servidor da Professora Bora v2 e do Tradutor Bora v2.
// Conta Bora obrigatória: a página guarda uma "entrada" aleatória (aqui só passa o sha256) ligada a um user_id por
//  - bilhete de uso único criado pelo Bora App (ferramentas_criar_bilhete, link ?b=…, 5 min),
//  - código de 6 números que o Bora App mostra (10 min),
//  - email+senha (a página manda o access_token do Supabase Auth; validamos aqui e não o guardamos).
// Minutos grátis por pessoa e por ferramenta, tetos e bónus do convite: tudo em SQL (ferramentas_*).
// O token do Gemini Live é de uso único, só abre o modelo devolvido em áudio e morre com o tempo que resta.
// Modo poupança do tradutor: só a tradução de texto passa por aqui (modelo de texto barato).
// Pagar com moedas Bora chama ferramentas_pagar_moedas (zona de dinheiro, desligada por interruptor).
// O pacote pago vive noutra função (ferramentas-pacote), para não misturar cobranças com isto.
// Contrato: docs/ferramentas/CONTRATO-SERVIDOR.md
import 'jsr:@supabase/functions-js/edge-runtime.d.ts';

const ambiente = (n: string) => Deno.env.get(n) ?? '';
const G = 'https://generativelanguage.googleapis.com';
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
  if (!r.ok) {
    const e = new Error(`${nome} ${r.status}: ${t.slice(0, 300)}`) as Error & { status?: number; corpo?: string };
    e.status = r.status;
    e.corpo = t;
    throw e;
  }
  return JSON.parse(t);
}

async function criarToken(modelo: string, segundos: number): Promise<string> {
  const agora = Date.now();
  const body = {
    uses: 1,
    expireTime: new Date(agora + (segundos + 60) * 1000).toISOString(),
    newSessionExpireTime: new Date(agora + 2 * 60_000).toISOString(),
    bidiGenerateContentSetup: { model: modelo, generationConfig: { responseModalities: ['AUDIO'] } },
    fieldMask: 'model,generationConfig.responseModalities',
  };
  const r = await fetch(`${G}/v1alpha/auth_tokens`, {
    method: 'POST',
    headers: { 'x-goog-api-key': ambiente('GEMINI_API_' + 'KEY'), 'Content-Type': 'application/json' },
    body: JSON.stringify(body),
  });
  const t = await r.text();
  if (!r.ok) throw new Error(`auth_tokens ${r.status}: ${t.slice(0, 500)}`);
  return JSON.parse(t).name as string;
}

const LINGUA = /^(auto|[a-z]{2,3}(-[A-Za-z0-9]{2,8})*)$/;

async function traduzir(modelo: string, texto: string, de: string, para: string) {
  const instrucao =
    'You are a professional interpreter. Translate the user text faithfully into the target language, keeping meaning, ' +
    'tone and first person, as natural spoken language. Never answer questions or add comments. ' +
    'If the source language is "auto", detect it. Reply ONLY with JSON: {"traducao": string, "de_detectado": BCP-47 code}.';
  const r = await fetch(`${G}/v1beta/${modelo}:generateContent`, {
    method: 'POST',
    headers: { 'x-goog-api-key': ambiente('GEMINI_API_' + 'KEY'), 'Content-Type': 'application/json' },
    body: JSON.stringify({
      systemInstruction: { parts: [{ text: instrucao }] },
      contents: [{ role: 'user', parts: [{ text: `source=${de}\ntarget=${para}\ntext:\n${texto}` }] }],
      generationConfig: { temperature: 0.1, responseMimeType: 'application/json', maxOutputTokens: 1024 },
    }),
  });
  const t = await r.text();
  if (!r.ok) throw new Error(`generateContent ${r.status}: ${t.slice(0, 300)}`);
  const j = JSON.parse(t);
  const saida = (j.candidates?.[0]?.content?.parts ?? []).map((p: { text?: string }) => p.text ?? '').join('');
  let o: { traducao?: string; de_detectado?: string } = {};
  try { o = JSON.parse(saida); } catch { o = { traducao: saida.trim() }; }
  return {
    traducao: String(o.traducao ?? '').trim(),
    de_detectado: String(o.de_detectado ?? (de === 'auto' ? '' : de)),
    uso: j.usageMetadata ?? null,
  };
}

// valida o access_token do Supabase Auth (entrada por email+senha) e devolve o id da pessoa
async function quemEoJwt(jwt: string): Promise<string | null> {
  const r = await fetch(`${ambiente('SUPABASE_URL')}/auth/v1/user`, {
    headers: { apikey: ambiente('SUPABASE_ANON_KEY'), Authorization: `Bearer ${jwt}` },
  });
  if (!r.ok) return null;
  const u = await r.json();
  return typeof u?.id === 'string' ? u.id : null;
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: CORS });
  if (req.method !== 'POST') return json({ ok: false, motivo: 'metodo' }, 405);
  const corpo = await req.text();
  if (corpo.length > 600_000) return json({ ok: false, motivo: 'grande' }, 413);
  // deno-lint-ignore no-explicit-any
  let b: any = {};
  try { b = JSON.parse(corpo); } catch { /* */ }
  const ip = (req.headers.get('cf-connecting-ip') || req.headers.get('x-forwarded-for') || '').split(',')[0].trim() || null;
  const entradaTxt = String(b.entrada ?? '');
  if (!/^[0-9a-f]{64}$/.test(entradaTxt)) return json({ ok: false, motivo: 'entrada' }, 400);
  const entrada = await sha256(`ferramentas-entrada:${entradaTxt}`);
  try {
    switch (b.action) {
      case 'entrar_bilhete': {
        const bil = String(b.bilhete ?? '');
        if (!/^[0-9a-f]{32}$/.test(bil)) return json({ ok: false, motivo: 'bilhete' });
        return json(await rpc('ferramentas_trocar_bilhete', { p_bilhete: await sha256(`ferramentas-bilhete:${bil}`), p_entrada: entrada, p_ip: ip }));
      }
      case 'entrar_codigo': {
        const cod = String(b.codigo ?? '').replace(/\D/g, '');
        if (cod.length !== 6) return json({ ok: false, motivo: 'formato' });
        return json(await rpc('ferramentas_trocar_bilhete', { p_bilhete: await sha256(`ferramentas-bilhete:${cod}`), p_entrada: entrada, p_ip: ip }));
      }
      case 'entrar_senha': {
        const id = await quemEoJwt(String(b.jwt ?? ''));
        if (!id) return json({ ok: false, motivo: 'senha' });
        return json(await rpc('ferramentas_entrar_user', { p_user: id, p_entrada: entrada, p_ip: ip }));
      }
      case 'estado':
        return json(await rpc('ferramentas_estado', { p_entrada: entrada }));
      case 'sair':
        return json(await rpc('ferramentas_sair', { p_entrada: entrada }));
      case 'token': {
        if (!ambiente('GEMINI_API_' + 'KEY')) return json({ ok: false, motivo: 'servidor' }, 500);
        const ferr = b.ferramenta === 'tradutor_premium' ? 'tradutor_premium' : b.ferramenta === 'professora' ? 'professora' : '';
        if (!ferr) return json({ ok: false, motivo: 'ferramenta' });
        const s = await rpc('ferramentas_pedir_sessao', { p_entrada: entrada, p_ferr: ferr, p_ip: ip });
        if (!s.ok) return json(s);
        const tok = await criarToken(String(s.modelo), Number(s.sessao_segundos) || 60);
        return json({ ...s, token: tok });
      }
      case 'pulso':
        return json(await rpc('ferramentas_pulso', { p_entrada: entrada, p_sessao: String(b.sessao ?? ''), p_segundos: Math.round(Number(b.segundos) || 0) }));
      case 'traduzir': {
        const texto = String(b.texto ?? '').trim();
        const de = String(b.de ?? 'auto'), para = String(b.para ?? '');
        if (!texto || texto.length > 1000 || !LINGUA.test(de) || !LINGUA.test(para) || para === 'auto') return json({ ok: false, motivo: 'formato' });
        const c = await rpc('ferramentas_contar_traducao', { p_entrada: entrada, p_ip: ip });
        if (!c.ok) return json(c);
        const t = await traduzir(String(c.modelo), texto, de, para);
        if (!t.traducao) return json({ ok: false, motivo: 'traducao_vazia' });
        return json({ ok: true, traducao: t.traducao, de_detectado: t.de_detectado, uso: t.uso });
      }
      case 'progresso_ler':
      case 'progresso_guardar': {
        const ferr = b.ferramenta === 'tradutor' ? 'tradutor' : b.ferramenta === 'professora' ? 'professora' : '';
        if (!ferr) return json({ ok: false, motivo: 'ferramenta' });
        if (b.action === 'progresso_ler') return json(await rpc('ferramentas_ler_progresso', { p_entrada: entrada, p_ferr: ferr }));
        return json(await rpc('ferramentas_guardar_progresso', { p_entrada: entrada, p_ferr: ferr, p_dados: b.dados ?? null }));
      }
      case 'pagar_tokens': {
        const ferr = b.ferramenta === 'tradutor_premium' ? 'tradutor_premium' : 'professora';
        const pedido = String(b.pedido ?? crypto.randomUUID()).slice(0, 80);
        try {
          return json(await rpc('ferramentas_pagar_moedas', { p_entrada: entrada, p_ferr: ferr, p_minutos: Number(b.minutos), p_pedido: pedido }));
        } catch (e) {
          // a função de pagar ainda não foi aplicada (zona de dinheiro): é o mesmo que desligado
          if ((e as { status?: number }).status === 404) return json({ ok: false, motivo: 'desligado' });
          throw e;
        }
      }
      default:
        return json({ ok: false, motivo: 'action' }, 400);
    }
  } catch (e) {
    console.error('ferramentas', String((e as Error)?.message ?? e));
    return json({ ok: false, motivo: 'servidor' }, 500);
  }
});
