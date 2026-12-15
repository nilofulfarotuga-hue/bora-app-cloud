-- Missão erros-visitante-2026-12-15 (relatório docs/testes/forcar-erro-2026-12-15.md).
--
-- 1) O visitante sem conta vê o preço da limpeza, como na Uber e na Glovo.
--    cleaning_quote / cleaning_quote_at / cleaning_qualidade_definicoes_ler só fazem contas
--    com platform_settings e cleaning_qualidade_definicoes: não leem nem devolvem dados de
--    ninguém (nome, telefone, morada, pedidos). Ficaram fechadas ao anon pela ronda 04/10
--    (20261005092316, regra geral das SECURITY DEFINER) — o carwash_quote, gémeo, ficou
--    aberto nessa mesma ronda.
-- 5) destaques_ativos (lojas em destaque no início: só nome, foto e título de lojas aprovadas)
--    e texto_pede_maior_18 (função pura: diz se um texto fala de álcool/tabaco) também
--    davam 401 ao visitante.
--
-- Fica tudo o resto como estava: avaliacoes_loja_cliente continua fechada ao anon de propósito
-- (20261205154249) e a app pede a entrada na conta; client_create_free_reservation idem.
--
-- 6) Caça-clientes: a 15/12 o carteiro mandou 5 emails a hotéis de Lisboa a pedir reunião
--    ("Em vez de pedir uma reunião…", "Faz sentido conversarmos uns minutos?"). Regras do
--    Danilo: nunca apontar falhas legais nem falar de coimas, nunca pedir reunião nem
--    telefonema (contacto só por escrito), assinar sempre Bora e nunca o nome do Danilo,
--    mostrar trabalho feito em vez de pedir, começar pela Guarda.
--    - _caca_texto_proibido(): a mesma lista do carteiro, aqui no servidor;
--    - carteiro_fila(): o carteiro antigo (sem p_versao) deixa de receber o que enviar até a
--      VPS ter o remendo ferramentas/vps/patch_carteiro_so_por_escrito.py (que chama com
--      p_versao = 2); nenhum texto proibido sai; os da Guarda vão primeiro;
--    - as propostas por enviar com texto proibido voltam ao redator.
--
-- Voltar atrás: revoke execute … from anon nas 5 funções; recriar carteiro_fila(text, boolean)
-- a partir de 20261026090843_caca_clientes_lingua_e_seguimento_final.sql (corpo igual, sem os
-- filtros) e grant a anon; as propostas que esta migração passou a 'rascunho' (atualizado_em de 15/12/2026,
-- texto proibido) podem voltar a 'pronta' — mas não se deve: o texto é o que o Danilo proibiu.

grant execute on function public.cleaning_quote(text, text, text, integer, text, text) to anon;
grant execute on function public.cleaning_quote_at(text, text, text, integer, text, text, double precision, double precision) to anon;
grant execute on function public.cleaning_qualidade_definicoes_ler() to anon;
grant execute on function public.destaques_ativos(text, text) to anon;
grant execute on function public.texto_pede_maior_18(text) to anon;

-- ── 6) caça-clientes: só por escrito ─────────────────────────────────────────

create or replace function public._caca_texto_proibido(p_texto text)
returns boolean
language sql
immutable
set search_path to 'public'
as $$
  select coalesce(lower(p_texto), '') ~ (
    'reuni[aã]o|reunir|\mconvers(a|ar|armos|amos)\M|telefon|\mchamada|\mligar\M|\mligamos\M|'
    || '\mliguem\M|liga[- ]vos|ligar[- ]vos|passamos a[ií]|passar a[ií]|visit[aá]-?los|\mencontro\M|'
    || '\mlei\M|\mleis\M|\mlegal|ilegal|coima|\mmultas?\M|livro de reclama|obrigat[oó]rio por|\mdanilo\M'
  );
$$;
revoke all on function public._caca_texto_proibido(text) from public, anon, authenticated;
grant execute on function public._caca_texto_proibido(text) to service_role;

drop function if exists public.carteiro_fila(text, boolean);

create or replace function public.carteiro_fila(p_chave text, p_forcar boolean default false, p_versao integer default 1)
returns jsonb
language plpgsql
security definer
set search_path to 'public', 'vault'
as $function$
declare v_on boolean; v_hoje integer; v_resto integer; v_local timestamp := now() at time zone 'Europe/Lisbon';
        v_janela boolean; v_novas jsonb; v_seg jsonb; v_agora jsonb; v_max integer;
begin
  perform public._caca_chave_ok(p_chave);
  select coalesce((value #>> '{}')::boolean, false) into v_on from public.platform_settings where key = 'caca_clientes_enabled';
  if not coalesce(v_on, false) then return jsonb_build_object('ligado', false, 'novas', '[]'::jsonb, 'seguimentos', '[]'::jsonb); end if;
  select least(20, greatest(0, coalesce((value #>> '{}')::integer, 5))) into v_max from public.platform_settings where key = 'caca_clientes_max_dia';
  v_max := coalesce(v_max, 5);
  v_janela := p_forcar or (extract(isodow from v_local) between 1 and 5 and v_local::time between time '09:30' and time '11:30');
  with f as (update public.prospect_propostas r set estado = 'sem_resposta', atualizado_em = now()
              from public.prospects_presenca p
             where p.id = r.prospect_id and r.estado = 'enviada' and r.seguimentos >= 2 and p.proximo_seguimento_em <= now()
             returning r.prospect_id)
  update public.prospects_presenca p set estado = 'sem_resposta', proximo_seguimento_em = null, atualizado_em = now() from f where p.id = f.prospect_id;

  -- 15/12/2026: o carteiro sem o remendo "só por escrito" pedia reuniões. Não recebe nada.
  if coalesce(p_versao, 1) < 2 then
    return jsonb_build_object('ligado', true, 'janela', v_janela, 'novas', '[]'::jsonb, 'seguimentos', '[]'::jsonb,
                              'aviso', 'carteiro antigo: aplicar ferramentas/vps/patch_carteiro_so_por_escrito.py');
  end if;

  select count(*) into v_hoje from public.prospect_propostas
   where canal = 'email' and enviado_em is not null and (enviado_em at time zone 'Europe/Lisbon')::date = v_local::date and destinatario not ilike 'boraappbora@%';
  v_resto := greatest(0, v_max - v_hoje);
  select coalesce(jsonb_agg(x), '[]'::jsonb) into v_agora from (
    select jsonb_build_object('proposta_id', r.id, 'prospect_id', p.id, 'nome', p.nome, 'para', p.email, 'assunto', r.assunto, 'texto', r.texto, 'lingua', p.lingua) x
      from public.prospect_propostas r join public.prospects_presenca p on p.id = r.prospect_id
     where r.estado = 'pronta' and r.canal = 'email' and r.enviar_agora and p.email_verificado and coalesce(p.email,'') <> ''
       and p.email not ilike '%.es'
       and not public._caca_texto_proibido(coalesce(r.assunto, '') || ' ' || coalesce(r.texto, ''))
       and p.estado not in ('recusou','recusado','cliente','descartado','pausado') order by r.id limit 5) q;
  if v_janela then
    select coalesce(jsonb_agg(x), '[]'::jsonb) into v_novas from (
      select jsonb_build_object('proposta_id', r.id, 'prospect_id', p.id, 'nome', p.nome, 'para', p.email, 'assunto', r.assunto, 'texto', r.texto, 'lingua', p.lingua) x
        from public.prospect_propostas r join public.prospects_presenca p on p.id = r.prospect_id
       where r.estado = 'pronta' and r.canal = 'email' and not r.enviar_agora and p.email_verificado and coalesce(p.email,'') <> ''
         and p.email not ilike '%.es'
         and not public._caca_texto_proibido(coalesce(r.assunto, '') || ' ' || coalesce(r.texto, ''))
         and p.estado not in ('recusou','recusado','cliente','descartado','pausado')
       -- Começar pela Guarda (regra do Danilo): concelho da Guarda, depois o mais perto.
       order by (coalesce(p.concelho, '') ilike 'guarda%') desc, p.km_da_guarda asc nulls last,
                p.pontuacao desc nulls last, r.id
       limit v_resto) q;
    select coalesce(jsonb_agg(x), '[]'::jsonb) into v_seg from (
      select jsonb_build_object('proposta_id', r.id, 'prospect_id', p.id, 'nome', p.nome, 'para', r.destinatario, 'assunto', r.assunto,
                                'texto', r.texto, 'thread_id', r.gmail_thread_id, 'rfc_message_id', r.rfc_message_id, 'numero', r.seguimentos + 1,
                                'texto_final', case when public._caca_texto_proibido(r.seguimento_final_texto) then null
                                                    else r.seguimento_final_texto end,
                                'lingua', p.lingua) x
        from public.prospect_propostas r join public.prospects_presenca p on p.id = r.prospect_id
       where r.estado = 'enviada' and r.canal = 'email' and r.seguimentos < 2 and p.proximo_seguimento_em <= now()
         and coalesce(r.destinatario, '') not ilike '%.es'
         and p.estado = 'enviada' order by p.proximo_seguimento_em limit 15) q;
  end if;
  return jsonb_build_object('ligado', true, 'janela', v_janela, 'enviadas_hoje', v_hoje, 'max_dia', v_max,
                            'novas', coalesce(v_agora, '[]'::jsonb) || coalesce(v_novas, '[]'::jsonb), 'seguimentos', coalesce(v_seg, '[]'::jsonb));
end $function$;

revoke all on function public.carteiro_fila(text, boolean, integer) from public;
grant execute on function public.carteiro_fila(text, boolean, integer) to anon, authenticated, service_role;

-- As propostas por enviar com texto proibido voltam a rascunho (o estado 'reescrever' não existe
-- no CHECK da tabela) e o prospect volta a "amostra pronta": o redator_fila volta a escrevê-lo.
with m as (
  update public.prospect_propostas r set estado = 'rascunho', atualizado_em = now()
   where r.estado = 'pronta' and r.canal = 'email'
     and public._caca_texto_proibido(coalesce(r.assunto, '') || ' ' || coalesce(r.texto, ''))
  returning r.prospect_id)
update public.prospects_presenca p set estado = 'amostra_pronta', atualizado_em = now()
  from m where p.id = m.prospect_id and p.estado = 'pronta';
