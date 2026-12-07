// supabase/functions/ajuda-estafeta/index.ts  v1  2026-12-06 (nota-90 B28)
//
// AJUDA POR IA PARA ESTAFETAS. O estafeta pergunta por texto ou voz (a app dita para texto)
// "onde deixo o saco?", "o cliente não atende"… e recebe a resposta com as regras do Bora
// (tabela ajuda_estafeta_regras, editável no painel) e o pedido em curso dele
// (RPC ajuda_estafeta_contexto, sem nome, telefone nem morada do cliente).
//
// Quem chama: estafeta aprovado, com sessão (verify_jwt). Corpo: { pergunta, order_id?, lingua?: 'pt'|'en' }.
// Interruptor platform_settings.feature_ajuda_ia_estafeta desligado → { ok:false, reason:'desligado' }.
//
// IA: SÓ Claude Haiku (robo 'edge-ajuda-estafeta', classe 'pessoas', modelo forçado), pelo porteiro
// ia_claude_pode dentro de _shared/claude.ts; cada chamada fica em ia_gastos. Sem Claude (porteiro diz
// não, sem crédito, erro, timeout, resposta que não se lê) responde a regra escrita que bate pelas
// palavras (RPC ajuda_estafeta_regra_para) — nunca um motor grátis. Ração por pessoa:
// ajuda_ia_estafeta_max_dia perguntas nas últimas 24 h; passado o limite oferece uma pessoa.
//
// Cada pergunta fica em ajuda_estafeta_conversas (o estafeta vê as dele; o admin todas). "Falar com
// uma pessoa" é a RPC ajuda_estafeta_passar_humano, chamada pela app com o JWT do estafeta.
//
// Resposta: { ok:true, conversa_id, resposta, tema, passar_humano, motor: 'claude'|'regras'|'sem_regra'|'limite' }
//
// Precisa da PROPOSTA supabase/migrations/PROPOSTA_20261206_nota90_b28_ajuda_ia_estafeta.sql aplicada.

import { createClient } from 'https://esm.sh/@supabase/supabase-js@2.45.0';
import { corsHeaders } from '../_shared/cors.ts';
import { secretKey } from '../_shared/keys.ts';
import { claudePrimeiro } from '../_shared/claude.ts';
import {
  EM_INGLES,
  LIMITE,
  PROMPT_SISTEMA,
  type RegraAjuda,
  lerRespostaClaude,
  limparPergunta,
  mensagensParaClaude,
  respostaSemClaude,
  textoDaDica,
  textoDasRegras,
  textoDoContexto,
} from './logica.ts';

const ROBO = 'edge-ajuda-estafeta';
const MODELO = 'claude-haiku-5-5' as const;
const UM_DIA_MS = 24 * 60 * 60 * 1000;
const MEIA_HORA_MS = 30 * 60 * 1000;

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...corsHeaders, 'Content-Type': 'application/json' } });

function comoBool(v: unknown): boolean {
  return v === true || v === 'true' || v === '"true"';
}

function comoInt(v: unknown, recurso: number): number {
  const n = typeof v === 'number' ? v : Number.parseInt(String(v ?? '').replaceAll('"', ''), 10);
  return Number.isFinite(n) && n > 0 ? Math.min(n, 200) : recurso;
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders });
  if (req.method !== 'POST') return json({ ok: false, error: 'metodo' }, 405);

  const url = Deno.env.get('SUPABASE_URL');
  const anon = Deno.env.get('SUPABASE_ANON_KEY');
  const servico = secretKey();
  if (!url || !anon || !servico) return json({ ok: false, error: 'env_em_falta' }, 500);

  const auth = req.headers.get('Authorization') ?? '';
  const comoEstafeta = createClient(url, anon, { global: { headers: { Authorization: auth } } });
  const { data: dadosUser, error: erroUser } = await comoEstafeta.auth.getUser();
  if (erroUser || !dadosUser?.user) return json({ ok: false, error: 'sem_sessao' }, 401);
  const uid = dadosUser.user.id;

  // deno-lint-ignore no-explicit-any
  let corpo: any;
  try {
    corpo = await req.json();
  } catch {
    return json({ ok: false, error: 'json_invalido' }, 400);
  }
  const pergunta = limparPergunta(corpo?.pergunta);
  if (pergunta.length < 2) return json({ ok: false, error: 'pergunta_vazia' }, 400);
  const ingles = corpo?.lingua === 'en';
  const pedidoPedido = typeof corpo?.order_id === 'string' && corpo.order_id.trim() ? corpo.order_id.trim() : null;

  const bd = createClient(url, servico, { auth: { persistSession: false } });

  const { data: cfg } = await bd.from('platform_settings').select('key, value')
    .in('key', ['feature_ajuda_ia_estafeta', 'ajuda_ia_estafeta_max_dia']);
  const valor = (k: string) => (cfg ?? []).find((c: { key: string }) => c.key === k)?.value;
  if (!comoBool(valor('feature_ajuda_ia_estafeta'))) return json({ ok: false, reason: 'desligado' });
  const maxDia = comoInt(valor('ajuda_ia_estafeta_max_dia'), 40);

  // Só estafetas aprovados, não banidos, não apagados (user_id manda: identidade-estafeta).
  const { data: estafeta } = await bd.from('drivers').select('id')
    .eq('user_id', uid).eq('approval_status', 'approved').eq('is_banned', false).is('deleted_at', null)
    .maybeSingle();
  if (!estafeta) return json({ ok: false, error: 'nao_e_estafeta' }, 403);

  // O pedido em curso (com o JWT do estafeta: a função só devolve o que é dele).
  const { data: contexto } = await comoEstafeta.rpc('ajuda_estafeta_contexto', { p_order_id: pedidoPedido });
  // deno-lint-ignore no-explicit-any
  const orderId: string | null = (contexto as any)?.tem_pedido === true ? (contexto as any)?.pedido?.id ?? null : null;

  const gravar = async (linha: {
    resposta: string; tema: string | null; motor: string; modelo?: string | null; custo?: number; passarHumano: boolean;
  }) => {
    const { data, error } = await bd.from('ajuda_estafeta_conversas').insert({
      driver_user_id: uid,
      order_id: orderId,
      pergunta,
      resposta: linha.resposta,
      tema: linha.tema,
      motor: linha.motor,
      modelo: linha.modelo ?? null,
      custo_usd: linha.custo ?? 0,
    }).select('id').single();
    if (error) console.warn(`[ajuda-estafeta] gravar conversa falhou: ${error.message}`);
    return json({
      ok: true,
      conversa_id: data?.id ?? null,
      resposta: linha.resposta,
      tema: linha.tema,
      passar_humano: linha.passarHumano,
      motor: linha.motor,
    });
  };

  // Ração por pessoa: perguntas nas últimas 24 h.
  const desde = new Date(Date.now() - UM_DIA_MS).toISOString();
  const { count } = await bd.from('ajuda_estafeta_conversas').select('id', { count: 'exact', head: true })
    .eq('driver_user_id', uid).gte('criado_em', desde);
  if ((count ?? 0) >= maxDia) {
    return await gravar({ resposta: LIMITE, tema: null, motor: 'limite', passarHumano: true });
  }

  const { data: regrasDados } = await bd.from('ajuda_estafeta_regras')
    .select('tema, titulo, resposta, passa_humano').eq('ativa', true).order('ordem').order('tema');
  const regras = (regrasDados ?? []) as RegraAjuda[];
  const { data: base } = await bd.rpc('ajuda_estafeta_regra_para', { p_pergunta: pergunta });
  const regraBase = (Array.isArray(base) && base.length > 0 ? base[0] : null) as RegraAjuda | null;

  // Conversa da última meia hora, para "e se mesmo assim não abrir?" fazer sentido.
  const { data: recentes } = await bd.from('ajuda_estafeta_conversas').select('pergunta, resposta, motor')
    .eq('driver_user_id', uid).gte('criado_em', new Date(Date.now() - MEIA_HORA_MS).toISOString())
    .neq('motor', 'limite').order('criado_em', { ascending: false }).limit(3);
  const historico = ((recentes ?? []) as Array<{ pergunta: string; resposta: string }>).reverse();

  const claude = regras.length === 0 ? null : await claudePrimeiro({
    robo: ROBO,
    prioridade: 1,
    modelo: MODELO,
    system: [PROMPT_SISTEMA, textoDasRegras(regras)],
    contexto: `${textoDoContexto(contexto)}\n\n${textoDaDica(regraBase)}${ingles ? `\n\n${EM_INGLES}` : ''}`,
    messages: mensagensParaClaude(historico, pergunta),
    maxTokens: 1024,
    timeoutMs: 15_000,
    utilizadorId: uid,
  });
  const lida = claude ? lerRespostaClaude(claude.texto, regras) : null;
  if (claude && lida) {
    return await gravar({
      resposta: lida.resposta, tema: lida.tema, motor: 'claude', modelo: claude.modelo, custo: claude.custoUsd,
      passarHumano: lida.passarHumano,
    });
  }
  if (claude && !lida) console.warn('[ajuda-estafeta] resposta do Claude sem JSON que se leia: segue a regra escrita');

  const sem = respostaSemClaude(regraBase);
  return await gravar({
    resposta: sem.resposta, tema: sem.tema, motor: sem.motor, modelo: claude?.modelo ?? null,
    custo: claude?.custoUsd ?? 0, passarHumano: sem.passarHumano,
  });
});
