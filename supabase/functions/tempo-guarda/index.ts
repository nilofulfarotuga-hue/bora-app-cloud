// Página inicial viva (nota-90 B10, 05/12/2026) — lê o tempo na Guarda e guarda-o no banco.
//
// Chamada pelo cron `inicio-vivo-tempo-guarda` (de 30 em 30 minutos) e pelo botão
// "Atualizar agora" do painel admin — os dois passam por public.inicio_vivo_tempo_pedir(),
// que manda a chave do servidor. verify_jwt=false: só o servidor entra (exigirServidor).
//
// O que faz: pede a leitura "agora" a uma fonte pública e sem chave (Open-Meteo) para o centro
// da Guarda e grava UMA linha em public.inicio_vivo_tempo (id = 1). A app nunca fala com a
// fonte: lê o valor por public.inicio_vivo_estado(). Se a fonte falhar ou responder mal, não
// se grava nada; o valor antigo deixa de valer ao fim de 3 horas e a página segue sem o tempo.
//
// Não mexe em pedidos, pessoas nem dinheiro. À fonte vão só as coordenadas da cidade.

import { createClient } from 'https://esm.sh/@supabase/supabase-js@2.45.0';
import { exigirServidor, respostaAoPing } from '../_shared/chaves.ts';
import { secretKey } from '../_shared/keys.ts';
import { FONTE, lerTempo, urlDoTempo } from './tempo.ts';

const SUPABASE_URL = Deno.env.get('SUPABASE_URL')!;

const cors = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};

function resposta(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), { status, headers: { ...cors, 'Content-Type': 'application/json' } });
}

Deno.serve(async (req: Request) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: cors });
  if (req.method !== 'POST') return resposta({ ok: false, error: 'method not allowed' }, 405);
  const recusa = await exigirServidor(req, cors);
  if (recusa) return recusa;
  const pong = await respostaAoPing(req, cors);
  if (pong) return pong;

  let corpo: unknown;
  try {
    const r = await fetch(urlDoTempo(), { signal: AbortSignal.timeout(10_000) });
    if (!r.ok) {
      console.error(`[tempo-guarda] a fonte respondeu ${r.status}`);
      return resposta({ ok: false, erro: 'fonte_falhou', estado: r.status }, 502);
    }
    corpo = await r.json();
  } catch (e) {
    console.error('[tempo-guarda] sem resposta da fonte:', e);
    return resposta({ ok: false, erro: 'fonte_sem_resposta' }, 502);
  }

  const tempo = lerTempo(corpo);
  if (!tempo) {
    console.error('[tempo-guarda] resposta da fonte sem temperatura válida');
    return resposta({ ok: false, erro: 'resposta_invalida' }, 502);
  }

  const admin = createClient(SUPABASE_URL, secretKey());
  const lidoEm = new Date().toISOString();
  const { error } = await admin
    .from('inicio_vivo_tempo')
    .upsert({ id: 1, ...tempo, fonte: FONTE, lido_em: lidoEm }, { onConflict: 'id' });
  if (error) {
    console.error('[tempo-guarda] não gravou:', error.message);
    return resposta({ ok: false, erro: 'nao_gravou', detalhe: error.message }, 500);
  }

  return resposta({ ok: true, ...tempo, fonte: FONTE, lido_em: lidoEm });
});
