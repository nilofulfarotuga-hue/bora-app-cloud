// whatsapp-cloud-ligar (22/12/2026): inscreve a app Bora Atendimento na conta de mensagens (WABA), liga as chamadas e diz o estado.
// Sem a inscrição a Meta não manda as mensagens ao whatsapp-cloud-webhook. Só o servidor a chama (chave secreta).
// POST {acao:'ver'} só lê. POST {acao:'inscrever'} inscreve. Só no número de teste da Meta: {acao:'registar', pin} regista-o
// (o PIN vem do cofre, vault wa_teste_pin), {acao:'chamadas'} liga as chamadas, {acao:'sip'} manda-as para o Asterisk da VPS
// (TLS 5061, SDES) e {acao:'sip-desligar'} volta atrás.
// Nunca devolve nem regista a chave, o PIN nem a senha SIP. A conta e o servidor são fixos: não aceita outros vindos de fora.
const GRAPH = 'https://graph.facebook.com/v23.0';
const WABA = '1209566364972058';
const NUMERO_DE_TESTE = '1619766457879570';
const SERVIDOR_SIP = 'srv1786862.hstgr.cloud';
const SO_TESTE = ['registar', 'chamadas', 'sip', 'sip-desligar'];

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
  const { acao, pin } = await req.json().catch(() => ({ acao: 'ver', pin: '' }));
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
    return { estado: r.status, corpo: e ? { codigo: e.code, sub: e.error_subcode, mensagem: String(e.message ?? '').slice(0, 200), detalhe: String(e.error_data?.details ?? e.error_user_msg ?? '').slice(0, 300) } : j };
  };
  if (SO_TESTE.includes(acao) && phone !== NUMERO_DE_TESTE) return json(409, { ok: false, erro: 'só no número de teste' });
  const inscrever = acao === 'inscrever' ? await chamar(`${WABA}/subscribed_apps`, 'POST') : null;
  let mudanca = null;
  if (acao === 'registar') {
    if (!/^\d{6}$/.test(String(pin ?? ''))) return json(400, { ok: false, erro: 'falta o pin' });
    mudanca = await chamar(`${phone}/register`, 'POST', { messaging_product: 'whatsapp', pin: String(pin) });
  } else if (acao === 'chamadas') {
    mudanca = await chamar(`${phone}/settings`, 'POST', { calling: { status: 'ENABLED', call_icon_visibility: 'DEFAULT' } });
  } else if (acao === 'sip') {
    mudanca = await chamar(`${phone}/settings`, 'POST', { calling: { status: 'ENABLED', srtp_key_exchange_protocol: 'SDES', sip: { status: 'ENABLED', servers: [{ hostname: SERVIDOR_SIP, port: 5061 }] } } });
  } else if (acao === 'sip-desligar') {
    mudanca = await chamar(`${phone}/settings`, 'POST', { calling: { status: 'ENABLED', sip: { status: 'DISABLED' } } });
  }
  const numero = await chamar(`${phone}?fields=display_phone_number,verified_name,platform_type,account_mode,status,messaging_limit_tier`);
  const definicoes = await chamar(`${phone}/settings`);
  return json(200, { ok: true, inscrever, mudanca, numero, definicoes });
});
