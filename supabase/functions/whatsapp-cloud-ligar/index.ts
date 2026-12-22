// whatsapp-cloud-ligar (22/12/2026): inscreve a app Bora Atendimento na conta de mensagens (WABA), liga as chamadas e diz o estado.
// Sem a inscrição a Meta não manda as mensagens ao whatsapp-cloud-webhook. Só o servidor a chama (chave secreta).
// POST {acao:'ver'} só lê. POST {acao:'inscrever'} inscreve. POST {acao:'chamadas'} liga as chamadas, só no número de teste da Meta.
// Nunca devolve nem regista a chave. A conta é fixa: não aceita outra vinda de fora.
const GRAPH = 'https://graph.facebook.com/v23.0';
const WABA = '1209566364972058';
const NUMERO_DE_TESTE = '1619766457879570';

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

async function doServidor(req: Request) {
  let chaves: string[] = [];
  try { chaves = Object.values(JSON.parse(Deno.env.get('SUPABASE_SECRET_KEYS') ?? '{}')) as string[]; } catch { /* fica vazio */ }
  chaves.push(Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? '');
  const dada = req.headers.get('apikey') ?? '';
  for (const c of chaves) if (typeof c === 'string' && c.startsWith('sb_secret_') && await iguais(dada, c)) return true;
  return false;
}

Deno.serve(async (req: Request) => {
  if (req.method !== 'POST') return json(405, { ok: false });
  if (!(await doServidor(req))) return json(401, { ok: false, erro: 'só o servidor' });
  const { acao } = await req.json().catch(() => ({ acao: 'ver' }));
  const token = (Deno.env.get('WA_CLOUD_TOKEN') ?? '').trim();
  const phone = (Deno.env.get('WA_CLOUD_PHONE_ID') ?? '').trim();
  if (!token || !phone) return json(503, { ok: false, erro: 'faltam segredos' });
  const chamar = async (caminho: string, method = 'GET', corpo?: unknown) => {
    const r = await fetch(`${GRAPH}/${caminho}`, {
      method, headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' },
      body: corpo ? JSON.stringify(corpo) : undefined,
    });
    const j = await r.json().catch(() => ({}));
    const e = j?.error;
    return { estado: r.status, corpo: e ? { codigo: e.code, sub: e.error_subcode, mensagem: String(e.message ?? '').slice(0, 200), detalhe: String(e.error_data?.details ?? '').slice(0, 300) } : j };
  };
  const inscrever = acao === 'inscrever' ? await chamar(`${WABA}/subscribed_apps`, 'POST') : null;
  let chamadas = null;
  if (acao === 'chamadas') {
    if (phone !== NUMERO_DE_TESTE) return json(409, { ok: false, erro: 'só no número de teste' });
    chamadas = await chamar(`${phone}/settings`, 'POST', { calling: { status: 'ENABLED', call_icon_visibility: 'DEFAULT' } });
  }
  const inscritas = await chamar(`${WABA}/subscribed_apps`);
  const numero = await chamar(`${phone}?fields=display_phone_number,verified_name,platform_type,account_mode,status,messaging_limit_tier`);
  const definicoes = await chamar(`${phone}/settings`);
  return json(200, { ok: true, inscrever, chamadas, inscritas, numero, definicoes });
});
